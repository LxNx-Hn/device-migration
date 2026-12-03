#!/usr/bin/env bash
# Read-only inventory of a WSL distro (also works on a regular Linux machine).
# Usage: bash scan-wsl.sh [-o OUTDIR] [-r REPO_ROOT] [-d REPO_DEPTH] [--skip-conda-export]
set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

DISTRO="${WSL_DISTRO_NAME:-linux}"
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

[ -z "$OUT" ] && OUT="$HOME/migration-kit/wsl-$DISTRO-$STAMP"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
: > "$OUT/attention.txt"
log "output: $OUT"

# --- system ---------------------------------------------------------------
{
  echo "distro: $DISTRO"
  [ -f /etc/os-release ] && grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release
  echo "kernel: $(uname -r)"
  echo "user: $(id -un)"
  echo "cpus: $(nproc 2>/dev/null)"
  free -h 2>/dev/null | head -n 2
  if [ -d /run/systemd/system ]; then echo "systemd: enabled"; else echo "systemd: not running"; fi
} > "$OUT/system.txt"
copy_redacted /etc/wsl.conf wsl.conf >/dev/null

# --- packages ---------------------------------------------------------------
log "packages"
have apt-mark && run_to apt-manual.txt apt-mark showmanual
have dnf && run_to dnf-userinstalled.txt dnf repoquery --userinstalled
have pacman && run_to pacman-explicit.txt pacman -Qqe
have snap && run_to snap-list.txt snap list
have flatpak && run_to flatpak-list.txt flatpak list --app --columns=application
have brew && run_to brew-list.txt brew list --versions

# credentials first: running some CLIs (gcloud, az) creates their config folders
scan_credentials
scan_tool_versions
scan_python "$SKIP_CONDA"
scan_node_rust_go

# --- services / sshd ----------------------------------------------------------
log "services"
if [ -d /run/systemd/system ] && have systemctl; then
  run_to systemd-enabled-services.txt systemctl list-unit-files --type=service --state=enabled --no-legend
fi
if [ -f /etc/ssh/sshd_config ]; then
  {
    echo "# effective sshd options of interest (main file + sshd_config.d)"
    grep -hE '^[[:space:]]*(Port|ListenAddress|PasswordAuthentication|PubkeyAuthentication|PermitRootLogin|AllowUsers)\b' \
      /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null
  } > "$OUT/sshd.txt"
fi
crontab -l > "$OUT/crontab.txt" 2>/dev/null || echo "no crontab" > "$OUT/crontab.txt"

# --- GPU ------------------------------------------------------------------------
NVSMI=""
if have nvidia-smi; then NVSMI="nvidia-smi"; elif [ -x /usr/lib/wsl/lib/nvidia-smi ]; then NVSMI=/usr/lib/wsl/lib/nvidia-smi; fi
{
  if [ -n "$NVSMI" ]; then
    "$NVSMI" --query-gpu=name,driver_version,memory.total --format=csv 2>&1
  else
    echo "nvidia-smi not found"
  fi
  echo "nvcc: $(tool_version nvcc --version | tail -n 1)"
  case ":$PATH:" in *:/usr/lib/wsl/lib:*) echo "PATH includes /usr/lib/wsl/lib: yes" ;; *) echo "PATH includes /usr/lib/wsl/lib: no" ;; esac
} > "$OUT/gpu.txt"

# --- user config ------------------------------------------------------------------
log "config"
scan_ssh
scan_dotfiles

# --- docker -------------------------------------------------------------------------
if have docker && docker info >/dev/null 2>&1; then
  run_to docker-images.txt docker images --format '{{.Repository}}:{{.Tag}} {{.Size}}'
  run_to docker-volumes.txt docker volume ls --format '{{.Name}}'
fi

# --- git repositories ----------------------------------------------------------------
log "git repositories under $REPO_ROOT (depth $REPO_DEPTH)"
scan_git_repos "$REPO_ROOT" "$REPO_DEPTH"

# --- home layout (top level only, names and sizes) -------------------------------------
du -sh "$HOME"/* "$HOME"/.[!.]* 2>/dev/null | sort -h | tail -n 30 > "$OUT/home-largest.txt"

# --- report -----------------------------------------------------------------------------
log "writing report"
: > "$OUT/report.md"
md "# Migration scan: WSL/Linux ($DISTRO)"
md ""
md "Generated: $(date '+%Y-%m-%d %H:%M')  "
md "Kit folder: \`$OUT\`"
md_attention
md_file_section "System" system.txt
md_file_section "Tool versions" tool-versions.txt 60
md_file_section "Manually installed apt packages" apt-manual.txt 80
md_file_section "GPU" gpu.txt
md_file_section "sshd" sshd.txt
md_file_section "Enabled services" systemd-enabled-services.txt 40
md_file_section "SSH" ssh.txt 40
md_file_section "Credentials present (re-login needed)" credentials-present.txt
md_file_section "Git repositories" git-repos.csv 60
md_file_section "Largest items in home" home-largest.txt 30
md ""
md "Other files in this folder: python/, lang/, config/ (redacted copies), crontab.txt, dotfiles-copied.txt"

log "done: $OUT/report.md"
