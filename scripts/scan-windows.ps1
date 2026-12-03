<#
.SYNOPSIS
  Read-only inventory of a Windows developer machine for migration.

.DESCRIPTION
  Writes a kit folder with report.md, package lists (winget export), installed programs,
  developer tool versions, redacted config copies, remote-access and power settings,
  network adapters (Wake-on-LAN), startup items and a git repository status list.
  Nothing on the system is changed. Secrets (keys, tokens, passwords) are never copied.

.PARAMETER OutDir
  Output folder. Default: .\migration-kit\<COMPUTERNAME>-<yyyyMMdd-HHmm>

.PARAMETER RepoRoots
  Folders searched for git repositories. Default: the user profile folder.

.PARAMETER RepoDepth
  Folder depth for the git repository search. Default: 4.

.PARAMETER SkipCondaExport
  Skip per-environment conda exports (they can be slow).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scan-windows.ps1 -RepoRoots C:\dev,$HOME
#>
[CmdletBinding()]
param(
  [string]$OutDir,
  [string[]]$RepoRoots = @($HOME),
  [int]$RepoDepth = 4,
  [switch]$SkipCondaExport
)

$ErrorActionPreference = 'Continue'
$env:WSL_UTF8 = '1'   # make wsl.exe print UTF-8 instead of UTF-16
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

if (-not $OutDir) {
  $OutDir = Join-Path (Get-Location) ('migration-kit\{0}-{1}' -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd-HHmm'))
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path
$Attention = New-Object System.Collections.Generic.List[string]

function Write-Log([string]$m) { Write-Host "[scan] $m" }
function Test-Cmd([string]$n) { [bool](Get-Command $n -ErrorAction SilentlyContinue) }

function Protect-Text {
  param([Parameter(ValueFromPipeline = $true)][AllowNull()][AllowEmptyString()][string]$Line)
  process {
    if ($null -eq $Line) { return }
    $l = $Line -replace '(://)[^/@\s:]+:[^/@\s]+@', '$1***:***@'
    $l -replace '(?i)((?:token|secret|password|passwd|api_?key|access_?key|private_?key|credential|auth)\w*\s*[=:]\s*)\S+', '$1***'
  }
}

function Save-Lines([string]$Name, $Lines) {
  $path = Join-Path $OutDir $Name
  $dir = Split-Path $path -Parent
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
  @($Lines) | ForEach-Object { "$_" } | Protect-Text | Out-File -FilePath $path -Encoding utf8
}

function Invoke-Capture([string]$Name, [scriptblock]$Block) {
  try { $out = & $Block 2>&1 | ForEach-Object { "$_" } }
  catch { $out = "ERROR: $($_.Exception.Message)" }
  Save-Lines $Name $out
}

function Copy-Redacted([string]$Src, [string]$DestName) {
  if (Test-Path -LiteralPath $Src -PathType Leaf) {
    Save-Lines (Join-Path 'config' $DestName) (Get-Content -LiteralPath $Src -ErrorAction SilentlyContinue)
    return $true
  }
  return $false
}

function First-Line([string]$Cmd, [string[]]$CmdArgs) {
  if (-not (Test-Cmd $Cmd)) { return 'missing' }
  try {
    $o = & $Cmd @CmdArgs 2>&1 | Select-Object -First 1
    if ($o) { return "$o".Trim() } else { return 'installed' }
  } catch { return 'error' }
}

Write-Log "output: $OutDir"

# --- system -------------------------------------------------------------------
Write-Log 'system'
$sys = [ordered]@{}
try {
  $os = Get-CimInstance Win32_OperatingSystem
  $sys.os = "$($os.Caption) $($os.Version) build $($os.BuildNumber)"
  $sys.computer = $env:COMPUTERNAME
  $sys.user = $env:USERNAME
  $sys.cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
  $sys.memory_gb = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
  $sys.gpu = (Get-CimInstance Win32_VideoController | ForEach-Object { "$($_.Name) (driver $($_.DriverVersion))" }) -join '; '
  $sys.board = (Get-CimInstance Win32_BaseBoard | ForEach-Object { "$($_.Manufacturer) $($_.Product)" }) -join '; '
  $sys.disks = (Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object {
      '{0} {1:N0}GB free of {2:N0}GB' -f $_.DeviceID, ($_.FreeSpace / 1GB), ($_.Size / 1GB) }) -join '; '
} catch { $sys.error = $_.Exception.Message }
Save-Lines 'system.txt' ($sys.GetEnumerator() | ForEach-Object { '{0}: {1}' -f $_.Key, $_.Value })

# --- credential locations (presence only) ---------------------------------------
# Checked before running CLIs: some (gcloud, az) create their config folders on first run.
$credCandidates = '.aws','.azure','.oci','.kube','.docker\config.json','.config\gh','.config\gcloud','.git-credentials',
                  '.netrc','_netrc','.npmrc','.pypirc','.gnupg','.codex','.gemini','.copilot','.huggingface','.cache\huggingface\token',
                  '.claude','.anthropic','.openai','.wandb','.netrc'
$creds = @('# Credential stores found. Values are NOT copied. Each needs a re-login or new key on the new machine.')
foreach ($c in $credCandidates | Select-Object -Unique) { if (Test-Path (Join-Path $HOME $c)) { $creds += "~\$c" } }
if (Test-Path (Join-Path $env:APPDATA 'gcloud')) { $creds += '%APPDATA%\gcloud' }
Save-Lines 'credentials-present.txt' $creds

# --- installed programs (registry) ---------------------------------------------
Write-Log 'installed programs'
$uninstallKeys = @(
  'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
  'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
  'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
$programs = foreach ($k in $uninstallKeys) {
  Get-ItemProperty -Path $k -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -and -not $_.SystemComponent -and -not $_.ParentKeyName } |
    ForEach-Object {
      [pscustomobject]@{
        name      = $_.DisplayName
        version   = $_.DisplayVersion
        publisher = $_.Publisher
        scope     = $(if ($k -like 'HKCU*') { 'user' } else { 'machine' })
      }
    }
}
$programs = $programs | Sort-Object name, version -Unique
$programs | Export-Csv -Path (Join-Path $OutDir 'programs.csv') -NoTypeInformation -Encoding UTF8
Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { -not $_.IsFramework -and $_.SignatureKind -ne 'System' } |
  Select-Object Name, Version, Publisher |
  Export-Csv -Path (Join-Path $OutDir 'store-apps.csv') -NoTypeInformation -Encoding UTF8

# --- package managers ----------------------------------------------------------
Write-Log 'package managers'
if (Test-Cmd winget) {
  $wingetOut = Join-Path $OutDir 'winget-packages.json'
  Invoke-Capture 'winget-export.log' { winget export -o $wingetOut --include-versions --accept-source-agreements }
} else { $Attention.Add('winget not found: programs.csv is the only program list') }
if (Test-Cmd scoop) { Invoke-Capture 'scoop-list.txt' { scoop list } }
if (Test-Cmd choco) { Invoke-Capture 'choco-list.txt' { choco list } }

# --- developer tools --------------------------------------------------------------
Write-Log 'developer tools'
$tools = 'git','python','py','conda','pip','node','npm','pnpm','yarn','bun','java','go','rustc','cargo','rustup','julia',
         'dotnet','docker','kubectl','gh','code','cursor','pwsh','tailscale','wsl','nvidia-smi','nvcc','terraform','az','aws','gcloud'
$versions = foreach ($t in $tools) {
  $v = switch ($t) {
    'java' { First-Line 'java' @('-version') }
    'go'   { First-Line 'go' @('version') }
    'wsl'  { First-Line 'wsl' @('--version') }
    { $_ -in 'az','aws','gcloud' } { if (Test-Cmd $t) { 'installed (version not queried)' } else { 'missing' } }
    'nvidia-smi' { First-Line 'nvidia-smi' @('--query-gpu=name,driver_version', '--format=csv,noheader') }
    default { First-Line $t @('--version') }
  }
  '{0,-11} {1}' -f $t, $v
}
Save-Lines 'tool-versions.txt' $versions

if (Test-Cmd npm)    { Invoke-Capture 'lang\npm-global.txt' { npm ls -g --depth=0 } }
if (Test-Cmd cargo)  { Invoke-Capture 'lang\cargo-installed.txt' { cargo install --list } }
if (Test-Cmd rustup) { Invoke-Capture 'lang\rustup-toolchains.txt' { rustup toolchain list } }
if (Test-Cmd pipx)   { Invoke-Capture 'python\pipx-list.txt' { pipx list --short } }
if (Test-Cmd python) { Invoke-Capture 'python\pip-global-freeze.txt' { python -m pip list --format=freeze } }
if (Test-Cmd go) {
  $gobin = (& go env GOPATH 2>$null)
  if ($gobin -and (Test-Path (Join-Path $gobin 'bin'))) { Save-Lines 'lang\go-bin.txt' (Get-ChildItem (Join-Path $gobin 'bin') -Name) }
}
if (Test-Cmd conda) {
  Invoke-Capture 'python\conda-env-list.txt' { conda env list }
  if (-not $SkipCondaExport) {
    $envNames = & conda env list 2>$null | Where-Object { $_ -and $_ -notmatch '^\s*#' } |
      ForEach-Object { ($_ -split '\s+')[0] } | Where-Object { $_ -and $_ -notmatch '[\\/:]' }
    foreach ($e in $envNames) {
      Write-Log "conda export: $e"
      Invoke-Capture "python\conda-envs\$e.yml" { conda env export -n $e --no-builds | Where-Object { $_ -notmatch '^prefix:' } }
    }
  }
}

# --- editors ----------------------------------------------------------------------
Write-Log 'editors'
if (Test-Cmd code) { Invoke-Capture 'vscode-extensions.txt' { code --list-extensions --show-versions } }
$vsc = Join-Path $env:APPDATA 'Code\User'
[void](Copy-Redacted (Join-Path $vsc 'settings.json') 'vscode-settings.json')
[void](Copy-Redacted (Join-Path $vsc 'keybindings.json') 'vscode-keybindings.json')
if (Test-Path (Join-Path $vsc 'snippets')) {
  $snipDest = Join-Path $OutDir 'config\vscode-snippets'
  New-Item -ItemType Directory -Force -Path $snipDest | Out-Null
  Copy-Item (Join-Path $vsc 'snippets\*') $snipDest -ErrorAction SilentlyContinue
}

# --- user config, SSH, credentials --------------------------------------------------
Write-Log 'config'
$copied = @(foreach ($f in '.gitconfig','.gitignore_global','.wslconfig','.condarc','.editorconfig','.bashrc','.vimrc') {
  if (Copy-Redacted (Join-Path $HOME $f) ('dotfile_' + $f.TrimStart('.'))) { $f }
})
$psProfile = $PROFILE.CurrentUserAllHosts
if (Copy-Redacted $PROFILE 'powershell_profile.ps1') { $copied += 'PowerShell profile' }
if (Copy-Redacted $psProfile 'powershell_profile_allhosts.ps1') { $copied += 'PowerShell profile (all hosts)' }
$wtSettings = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
if (Copy-Redacted $wtSettings 'windows-terminal-settings.json') { $copied += 'Windows Terminal settings' }
Save-Lines 'dotfiles-copied.txt' $copied

$sshDir = Join-Path $HOME '.ssh'
$sshLines = @()
if (Test-Path $sshDir) {
  $sshLines += '# files in ~/.ssh (names only; private keys are NOT copied)'
  $sshLines += (Get-ChildItem $sshDir -Name -Force)
  $sshLines += ''
  $sshLines += '# public key fingerprints'
  if (Test-Cmd ssh-keygen) {
    Get-ChildItem $sshDir -Filter '*.pub' -ErrorAction SilentlyContinue | ForEach-Object { $sshLines += (& ssh-keygen -lf $_.FullName 2>&1) }
  }
  [void](Copy-Redacted (Join-Path $sshDir 'config') 'ssh_config')
} else { $sshLines += 'no ~/.ssh' }
Save-Lines 'ssh.txt' $sshLines


# user environment variables (values of secret-looking names are masked)
$envLines = @()
try {
  $u = Get-Item 'HKCU:\Environment'
  foreach ($n in $u.GetValueNames()) {
    $val = $u.GetValue($n, $null, 'DoNotExpandEnvironmentNames')
    if ($n -match '(?i)token|secret|password|passwd|key|credential|auth') { $val = '***' }
    $envLines += "$n=$val"
  }
} catch { $envLines += "ERROR: $($_.Exception.Message)" }
Save-Lines 'user-env.txt' $envLines

# home folder tool directories (names only) helps spot forgotten toolchains
Save-Lines 'home-dot-folders.txt' (Get-ChildItem $HOME -Force -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '.*' } | ForEach-Object { $_.Name })

# --- WSL ----------------------------------------------------------------------------
Write-Log 'WSL'
if (Test-Cmd wsl) {
  Invoke-Capture 'wsl.txt' { wsl --version; ''; wsl -l -v }
}

# --- remote access --------------------------------------------------------------------
Write-Log 'remote access'
$ra = [ordered]@{}
try {
  $deny = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -ErrorAction Stop).fDenyTSConnections
  $ra.remote_desktop = $(if ($deny -eq 0) { 'enabled' } else { 'disabled' })
} catch { $ra.remote_desktop = 'unknown' }
try {
  $pl = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\PasswordLess\Device' -ErrorAction Stop).DevicePasswordLessBuildVersion
  $ra.windows_hello_only_signin = $(if ($pl -eq 2) { 'on (Remote Desktop password sign-in blocked)' } else { 'off' })
} catch { $ra.windows_hello_only_signin = 'unknown' }
foreach ($svc in 'sshd','Tailscale','chromoting','TeamViewer','AnyDesk') {
  $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
  $ra["service_$svc"] = $(if ($s) { "$($s.Status) / $($s.StartType)" } else { 'not installed' })
}
$raLines = $ra.GetEnumerator() | ForEach-Object { '{0}: {1}' -f $_.Key, $_.Value }
if (Test-Cmd tailscale) { $raLines += ''; $raLines += '# tailscale status'; $raLines += (& tailscale status 2>&1) }
try {
  $hv = Get-NetFirewallHyperVRule -ErrorAction Stop | Select-Object Name, Enabled, Action, Direction, LocalPorts
  if ($hv) { $raLines += ''; $raLines += '# Hyper-V firewall rules (WSL)'; $raLines += ($hv | Format-Table -AutoSize | Out-String) }
} catch { }
Save-Lines 'remote-access.txt' $raLines

# --- power -------------------------------------------------------------------------------
Write-Log 'power'
Invoke-Capture 'power.txt' {
  '# active scheme'; powercfg /getactivescheme
  ''; '# sleep timeouts (STANDBYIDLE, seconds; 0 = never)'
  powercfg /query SCHEME_CURRENT SUB_SLEEP STANDBYIDLE
  ''; '# available sleep states (fast startup needs hibernation)'
  powercfg /a
}

# --- network adapters / Wake-on-LAN ----------------------------------------------------------
Write-Log 'network'
$net = @()
try {
  $adapters = Get-NetAdapter -Physical -ErrorAction Stop
  foreach ($a in $adapters) {
    $net += '{0} | {1} | MAC {2} | {3} {4}' -f $a.Name, $a.InterfaceDescription, $a.MacAddress, $a.Status, $a.LinkSpeed
    $pm = Get-NetAdapterPowerManagement -Name $a.Name -ErrorAction SilentlyContinue
    if ($pm) { $net += "  power: WakeOnMagicPacket=$($pm.WakeOnMagicPacket) WakeOnPattern=$($pm.WakeOnPattern) AllowComputerToTurnOffDevice=$($pm.AllowComputerToTurnOffDevice)" }
    Get-NetAdapterAdvancedProperty -Name $a.Name -ErrorAction SilentlyContinue |
      Where-Object { $_.RegistryKeyword -match '(?i)wake|wol' } |
      ForEach-Object { $net += "  advanced: $($_.DisplayName) = $($_.DisplayValue)" }
  }
} catch { $net += "ERROR: $($_.Exception.Message)" }
Save-Lines 'network-adapters.txt' $net

# --- startup items, scheduled tasks, fonts ------------------------------------------------------
Write-Log 'startup'
$startup = Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue | ForEach-Object { '{0} | {1} | {2}' -f $_.Name, $_.Command, $_.Location }
Save-Lines 'startup-items.txt' $startup
$tasks = Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskPath -notlike '\Microsoft\*' } | ForEach-Object {
  $acts = ($_.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments)".Trim() }) -join ' ; '
  '{0}{1} | {2} | {3}' -f $_.TaskPath, $_.TaskName, $_.State, $acts
}
Save-Lines 'scheduled-tasks.txt' $tasks
$userFonts = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
if (Test-Path $userFonts) { Save-Lines 'user-fonts.txt' (Get-ChildItem $userFonts -Name) }

# --- docker -------------------------------------------------------------------------------------
if (Test-Cmd docker) {
  & docker info *> $null
  if ($LASTEXITCODE -eq 0) {
    Invoke-Capture 'docker-images.txt' { docker images --format '{{.Repository}}:{{.Tag}} {{.Size}}' }
    Invoke-Capture 'docker-volumes.txt' { docker volume ls --format '{{.Name}}' }
  }
}

# --- git repositories ------------------------------------------------------------------------------
Write-Log "git repositories (depth $RepoDepth)"
$skip = '\\(node_modules|AppData|\.cache|\.venv|venv|site-packages|Library)(\\|$)'
$skipTop = '^(AppData|node_modules|\.cache|Library|OneDrive.*)$'
$repoRows = @()
if (Test-Cmd git) {
  foreach ($root in $RepoRoots) {
    if (-not (Test-Path $root)) { continue }
    # Enumerate top-level folders first so large trees such as AppData are never walked.
    $gitDirs = @()
    $rootGit = Join-Path $root '.git'
    if (Test-Path $rootGit) { $gitDirs += Get-Item $rootGit -Force }
    $tops = Get-ChildItem -Path $root -Directory -Force -ErrorAction SilentlyContinue |
      Where-Object { $_.Name -ne '.git' -and $_.Name -notmatch $skipTop }
    foreach ($t in $tops) {
      if (Test-Path (Join-Path $t.FullName '.git')) { $gitDirs += Get-Item (Join-Path $t.FullName '.git') -Force }
      if ($RepoDepth -gt 1) {
        $gitDirs += Get-ChildItem -Path $t.FullName -Directory -Recurse -Depth ($RepoDepth - 1) -Force -Filter '.git' -ErrorAction SilentlyContinue
      }
    }
    $gitDirs = $gitDirs | Where-Object { $_ -and $_.FullName -notmatch $skip } | Sort-Object FullName -Unique
    foreach ($g in $gitDirs) {
      $r = $g.Parent.FullName
      $branch = (& git -C $r rev-parse --abbrev-ref HEAD 2>$null)
      $remote = (& git -C $r remote get-url origin 2>$null) | Protect-Text
      $dirty = @(& git -C $r status --porcelain 2>$null).Count
      $ab = (& git -C $r rev-list --left-right --count '@{u}...HEAD' 2>$null)
      if ($ab) { $parts = "$ab" -split '\s+'; $behind = $parts[0]; $ahead = $parts[1] } else { $behind = ''; $ahead = 'no-upstream' }
      $stashes = @(& git -C $r stash list 2>$null).Count
      $envFiles = @(Get-ChildItem -Path $r -Recurse -Depth 3 -Force -File -Filter '.env*' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike '*.example' -and $_.FullName -notmatch '\\node_modules\\' }).Count
      $repoRows += [pscustomobject]@{ path = $r; branch = $branch; remote = $(if ($remote) { $remote } else { 'none' })
        uncommitted = $dirty; ahead = $ahead; behind = $behind; stashes = $stashes; env_files = $envFiles }
      if ($dirty -gt 0 -or $stashes -gt 0 -or $ahead -eq 'no-upstream' -or ($ahead -and $ahead -ne '0' -and $ahead -ne 'no-upstream')) {
        $Attention.Add("${r}: uncommitted=$dirty ahead=$ahead stashes=$stashes remote=$(if ($remote) { $remote } else { 'none' })")
      }
      if ($envFiles -gt 0) { $Attention.Add("${r}: $envFiles .env file(s) outside git may hold secrets; move them by hand") }
    }
  }
}
$repoRows | Export-Csv -Path (Join-Path $OutDir 'git-repos.csv') -NoTypeInformation -Encoding UTF8

# --- checks that need attention -----------------------------------------------------------------------
if ($ra.windows_hello_only_signin -like 'on*' -and $ra.remote_desktop -eq 'enabled') {
  $Attention.Add('Windows Hello-only sign-in is on: Remote Desktop password login will fail on a fresh setup with the same option')
}
Save-Lines 'attention.txt' $Attention

# --- report -----------------------------------------------------------------------------------------------
Write-Log 'writing report'
$R = New-Object System.Collections.Generic.List[string]
function Add-Section([string]$Title, [string]$Rel, [int]$Max = 40) {
  $p = Join-Path $OutDir $Rel
  if (-not (Test-Path $p)) { return }
  $lines = Get-Content $p -Encoding UTF8
  $R.Add(''); $R.Add("## $Title"); $R.Add('')
  $R.Add("File: ``$Rel`` ($(@($lines).Count) lines)"); $R.Add('')
  $R.Add('```'); @($lines) | Select-Object -First $Max | ForEach-Object { $R.Add("$_") }; $R.Add('```')
}
$R.Add("# Migration scan: Windows ($env:COMPUTERNAME)")
$R.Add('')
$R.Add("Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm')  ")
$R.Add("Kit folder: ``$OutDir``")
$R.Add(''); $R.Add('## ATTENTION (check before wiping the old machine)'); $R.Add('')
if ($Attention.Count -gt 0) { $Attention | ForEach-Object { $R.Add("- $_") } } else { $R.Add('- Nothing flagged.') }
if ($creds.Count -gt 1) { $R.Add('- Credentials to re-create on the new machine: see `credentials-present.txt`') }
$wingetCount = 0
$wj = Join-Path $OutDir 'winget-packages.json'
if (Test-Path $wj) {
  try { $wingetCount = @((Get-Content $wj -Raw | ConvertFrom-Json).Sources | ForEach-Object { $_.Packages }).Count } catch { }
}
$R.Add(''); $R.Add('## Summary'); $R.Add('')
$R.Add("- Installed programs (registry): $(@($programs).Count) -> ``programs.csv``")
$R.Add("- Reinstallable with winget: $wingetCount -> ``winget-packages.json``")
$R.Add('- Programs in programs.csv without a winget ID need a manual reinstall (see winget-export.log for the ones winget could not match).')
$R.Add("- Git repositories: $(@($repoRows).Count) -> ``git-repos.csv``")
Add-Section 'System' 'system.txt'
Add-Section 'Tool versions' 'tool-versions.txt' 60
Add-Section 'WSL' 'wsl.txt'
Add-Section 'Remote access' 'remote-access.txt' 60
Add-Section 'Network adapters (Wake-on-LAN)' 'network-adapters.txt'
Add-Section 'Power' 'power.txt' 60
Add-Section 'Startup items' 'startup-items.txt'
Add-Section 'Scheduled tasks (non-Microsoft)' 'scheduled-tasks.txt'
Add-Section 'VS Code extensions' 'vscode-extensions.txt' 80
Add-Section 'SSH' 'ssh.txt'
Add-Section 'Credentials present (re-login needed)' 'credentials-present.txt'
Add-Section 'Home dot-folders' 'home-dot-folders.txt' 80
$R.Add('')
$R.Add('Other files: programs.csv, store-apps.csv, winget-export.log, python\, lang\, config\ (redacted copies), user-env.txt, user-fonts.txt, git-repos.csv')
$R | Out-File -FilePath (Join-Path $OutDir 'report.md') -Encoding utf8

Write-Log "done: $(Join-Path $OutDir 'report.md')"
