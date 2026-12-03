#!/usr/bin/env bash
# Read-only inventory of a macOS developer machine.
# Usage: bash scan-macos.sh [-o OUTDIR] [-r REPO_ROOT] [-d REPO_DEPTH] [--skip-conda-export]
set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

HOSTNAME_SHORT="$(scutil --get LocalHostName 2>/dev/null || hostname -s)"
STAMP="$(date +%Y%m%d-%H%M)"
OUT=""
REPO_ROOT="$HOME"
REPO_DEPTH=4
SKIP_CONDA=0

while [ $# -gt 0 ]; do
  case "$1" in
    -o) OUT="$2"; shift 2 ;;
    -r) REPO_ROOT="$2"; shift 2 ;;
    -d) REPO_DEPTH="$2"; shift 2 ;;
    --skip-conda-export) SKIP_CONDA=1; shift ;;
    -h|--help) sed -n '2,3p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

[ -z "$OUT" ] && OUT="$HOME/migration-kit/macos-$HOSTNAME_SHORT-$STAMP"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
: > "$OUT/attention.txt"
log "output: $OUT"

# --- system -----------------------------------------------------------------------
{
  sw_vers 2>/dev/null
  echo "model: $(sysctl -n hw.model 2>/dev/null)"
  echo "chip: $(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
  mem=$(sysctl -n hw.memsize 2>/dev/null); [ -n "$mem" ] && echo "memory_gb: $((mem / 1073741824))"
  echo "hostname: $HOSTNAME_SHORT"
  echo "shell: $SHELL"
  df -h / 2>/dev/null | tail -n 1 | awk '{print "disk_root: size="$2" used="$3" avail="$4}'
} > "$OUT/system.txt"

# --- Homebrew / App Store ------------------------------------------------------------
log "homebrew"
if have brew; then
  # Brewfile includes taps, formulae, casks, and (when available) mas and vscode entries
  brew bundle dump --file="$OUT/Brewfile" --force >/dev/null 2>&1 \
    || echo "brew bundle dump failed" >> "$OUT/attention.txt"
  run_to brew-formulae.txt brew list --formula --versions
  run_to brew-casks.txt brew list --cask --versions
else
  echo "Homebrew not installed" > "$OUT/brew-formulae.txt"
fi
have mas && run_to mas-apps.txt mas list

# --- Applications ------------------------------------------------------------------------
log "applications"
{
  echo "name,version,source"
  for dir in /Applications "$HOME/Applications"; do
    [ -d "$dir" ] || continue
    for app in "$dir"/*.app; do
      [ -d "$app" ] || continue
      name=$(basename "$app" .app)
      ver=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null)
      src="manual"
      [ -d "$app/Contents/_MASReceipt" ] && src="app-store"
      printf '"%s","%s",%s\n' "$name" "$ver" "$src"
    done
  done
} > "$OUT/applications.csv"

# --- languages ------------------------------------------------------------------------------
# credentials first: running some CLIs (gcloud, az) creates their config folders
scan_credentials
scan_tool_versions
scan_python "$SKIP_CONDA"
scan_node_rust_go

# --- editors ----------------------------------------------------------------------------------
log "editors"
if have code; then
  run_to vscode-extensions.txt code --list-extensions --show-versions
fi
VSC="$HOME/Library/Application Support/Code/User"
copy_redacted "$VSC/settings.json" vscode-settings.json >/dev/null
copy_redacted "$VSC/keybindings.json" vscode-keybindings.json >/dev/null
[ -d "$VSC/snippets" ] && { mkdir -p "$OUT/config/vscode-snippets"; cp "$VSC/snippets"/* "$OUT/config/vscode-snippets/" 2>/dev/null; }

# --- user config ----------------------------------------------------------------------------------
log "config"
scan_ssh
scan_dotfiles

# --- background items, fonts ----------------------------------------------------------------------
ls -1 "$HOME/Library/LaunchAgents" > "$OUT/launch-agents.txt" 2>/dev/null || echo "none" > "$OUT/launch-agents.txt"
ls -1 "$HOME/Library/Fonts" > "$OUT/user-fonts.txt" 2>/dev/null || echo "none" > "$OUT/user-fonts.txt"

# --- remote access ----------------------------------------------------------------------------------
TS=""
if have tailscale; then TS=tailscale; elif [ -x /Applications/Tailscale.app/Contents/MacOS/Tailscale ]; then TS=/Applications/Tailscale.app/Contents/MacOS/Tailscale; fi
if [ -n "$TS" ]; then run_to tailscale-status.txt "$TS" status; else echo "Tailscale not installed" > "$OUT/tailscale-status.txt"; fi

# --- docker -----------------------------------------------------------------------------------------
if have docker && docker info >/dev/null 2>&1; then
  run_to docker-images.txt docker images --format '{{.Repository}}:{{.Tag}} {{.Size}}'
  run_to docker-volumes.txt docker volume ls --format '{{.Name}}'
fi

# --- git repositories ---------------------------------------------------------------------------------
log "git repositories under $REPO_ROOT (depth $REPO_DEPTH)"
scan_git_repos "$REPO_ROOT" "$REPO_DEPTH"

# --- report -------------------------------------------------------------------------------------------
log "writing report"
: > "$OUT/report.md"
md "# Migration scan: macOS ($HOSTNAME_SHORT)"
md ""
md "Generated: $(date '+%Y-%m-%d %H:%M')  "
md "Kit folder: \`$OUT\`"
md_attention
md_file_section "System" system.txt
md_file_section "Tool versions" tool-versions.txt 60
md_file_section "Brewfile" Brewfile 120
md_file_section "Applications (source=manual means reinstall by hand)" applications.csv 120
md_file_section "VS Code extensions" vscode-extensions.txt 80
md_file_section "SSH" ssh.txt 40
md_file_section "Credentials present (re-login needed)" credentials-present.txt
md_file_section "Tailscale" tailscale-status.txt 20
md_file_section "Launch agents" launch-agents.txt 30
md_file_section "Git repositories" git-repos.csv 60
md ""
md "Other files in this folder: python/, lang/, config/ (redacted copies), user-fonts.txt, dotfiles-copied.txt"

log "done: $OUT/report.md"
