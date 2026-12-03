# Windows

## What the scan collects

| File | Content | Used for |
|---|---|---|
| `winget-packages.json` | Packages winget can reinstall, with IDs and versions | `winget import` on the new machine |
| `winget-export.log` | Programs winget could not match | Manual reinstall list |
| `programs.csv` | Every program in the uninstall registry (name, version, publisher) | Finding programs without a winget ID |
| `store-apps.csv` | Microsoft Store and side-loaded apps | Store reinstall |
| `tool-versions.txt` | git, Python, Node, Rust, Go, Java, Docker, CUDA, ... | Rebuilding toolchains at matching versions |
| `python/`, `lang/` | pip, conda envs, npm global, cargo, Go binaries | Language package restore |
| `vscode-extensions.txt`, `config/vscode-*` | Extensions and settings | Editor restore |
| `config/` | Redacted copies of `.gitconfig`, `.wslconfig`, PowerShell profile, Windows Terminal settings, `~/.ssh/config` | Config restore |
| `remote-access.txt` | Remote Desktop, Windows Hello-only sign-in, sshd/Tailscale/remote-tool services, Hyper-V firewall rules | Remote access checklist |
| `power.txt` | Active power plan, sleep timeout, available sleep states | Power checklist |
| `network-adapters.txt` | Physical adapters, MAC, Wake-on-LAN properties | WOL checklist |
| `startup-items.txt`, `scheduled-tasks.txt` | Startup folder/Run keys, non-Microsoft scheduled tasks | Re-creating automations |
| `user-env.txt` | User environment variables (secret-looking values masked) | Re-creating variables |
| `user-fonts.txt` | Fonts installed per user | Font reinstall |
| `git-repos.csv` | Repos, branch, remote, uncommitted/unpushed/stash counts, `.env` file count | Clone list and loss check |

## Restore order

1. **Windows Update** first, then the GPU driver from the vendor (NVIDIA/AMD/Intel). CUDA work in WSL depends on the Windows driver only.
2. **winget bulk install.** Review the JSON first and remove anything unwanted:
   ```powershell
   winget import -i winget-packages.json --accept-package-agreements --accept-source-agreements
   ```
   Add `--ignore-versions` to take the latest versions. Packages that fail are listed at the end; retry or install by hand.
3. **Programs without an ID.** Compare `programs.csv` with the winget list. For each remaining program, search the publisher's official site for the current installer and give the user the link. Skip drivers, runtimes and components that other installers bring along (Visual C++ redistributables, .NET runtimes, vendor utilities that come with drivers).
4. **Store apps** from `store-apps.csv` through the Microsoft Store.
5. **Toolchains**: Python/conda (see below), Node global packages, Rust (`rustup` then `cargo install` list), Go binaries (`go install <module>@latest`; the scan records binary names, look up the module path for each).
6. **Configs**: copy back `.gitconfig`, PowerShell profile, Windows Terminal settings, VS Code settings. Diff against any file that already exists.
7. **Fonts** from `user-fonts.txt`. Coding fonts are usually on GitHub releases or the vendor site.
8. **Environment variables** from `user-env.txt`; secret values were masked and must be re-entered by the user.
9. **Startup items and scheduled tasks**: re-create only the ones the user still wants.

### Python and conda

```powershell
conda env create -f python\conda-envs\<env>.yml
python -m pip install -r <list>      # build from pip-global-freeze.txt if the user wants global packages back
```
GPU builds (PyTorch with CUDA) often need the install command from the framework site instead of the exported pin. If an env export fails to solve, create the env with the main packages only and let the user add the rest.

### VS Code

```powershell
Get-Content vscode-extensions.txt | ForEach-Object { code --install-extension ($_ -split '@')[0] }
```
Copy `config\vscode-settings.json` to `%APPDATA%\Code\User\settings.json` after checking for an existing file. Settings Sync (signed in with GitHub or Microsoft) is the easier route when the user already uses it.

## Windows settings checklist (manual)

| Setting | Where | Why it matters |
|---|---|---|
| Sleep when idle | Settings > System > Power > Screen and sleep | A remote machine that sleeps drops Tailscale and stops training jobs |
| Active hours / pause updates | Settings > Windows Update > Advanced options | Automatic restarts end long jobs |
| Remote Desktop | Settings > System > Remote Desktop | Needed for RDP; Pro edition or higher only |
| Windows Hello-only sign-in | Settings > Accounts > Sign-in options | When on, RDP password login fails; PIN still works locally after turning it off |
| Fast startup | Control Panel > Power Options > Choose what the power buttons do | Can block Wake-on-LAN from shutdown on some boards |
| Network adapter Wake-on-LAN | Device Manager > adapter > Power Management and Advanced tabs | "Wake on Magic Packet" and, if present, "Shutdown Wake-On-Lan" enabled |
| Startup programs | `shell:startup`, Task Manager > Startup apps | Re-create automations such as a WSL keeper |

## Licenses and accounts

Ask the user which paid programs they use (IDEs, Office, Adobe, games, VPN clients). Many limit active devices: deactivate on the old machine before activating on the new one.
