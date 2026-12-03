# Shared helpers for scan-wsl.sh and scan-macos.sh.
# Compatible with bash 3.2 (macOS default): no associative arrays, no mapfile.
# All functions are read-only with respect to the system; they only write into $OUT.

have() { command -v "$1" >/dev/null 2>&1; }

log() { printf '[scan] %s\n' "$*" >&2; }

# Redact secrets from a text stream:
#  - credentials embedded in URLs (https://user:token@host)
#  - KEY=value / key = value lines whose name looks secret
#  perl is used for case-insensitive matching (BSD sed on macOS has no /I flag).
redact() {
  if have perl; then
    perl -pe 's#(://)[^/@\s:]+:[^/@\s]+@#${1}***:***@#g; s#((?:token|secret|password|passwd|api_?key|access_?key|private_?key|credential|auth)\w*\s*[=:]\s*)\S+#${1}***#gi'
  else
    sed -E \
      -e 's#(://)[^/@[:space:]:]+:[^/@[:space:]]+@#\1***:***@#g' \
      -e 's#((TOKEN|SECRET|PASSWORD|PASSWD|API_?KEY|ACCESS_?KEY|PRIVATE_?KEY|CREDENTIAL|AUTH|token|secret|password|passwd|api_?key|access_?key|private_?key|credential|auth)[A-Za-z0-9_]*[[:space:]]*[=:][[:space:]]*)[^[:space:]]+#\1***#g'
  fi
}

# run_to FILE CMD... : run a command, save stdout+stderr to FILE. Never fails.
run_to() {
  local f="$1"; shift
  { "$@" 2>&1 || true; } | redact > "$OUT/$f"
}

# first line of "<cmd> --version" or "missing"
tool_version() {
  local c="$1"; shift
  if have "$c"; then
    local v
    v=$("$c" "$@" 2>&1 | head -n 1)
    printf '%s' "${v:-installed}"
  else
    printf 'missing'
  fi
}

# Append a markdown line to the report.
md() { printf '%s\n' "$*" >> "$OUT/report.md"; }

# copy_redacted SRC DEST_NAME : copy a text config file through the redactor if it exists.
copy_redacted() {
  local src="$1" dest="$2"
  if [ -f "$src" ]; then
    mkdir -p "$OUT/config"
    redact < "$src" > "$OUT/config/$dest"
    printf '%s\n' "$dest"
  fi
}

# ---------------------------------------------------------------------------
# Toolchain versions
# ---------------------------------------------------------------------------
scan_tool_versions() {
  local f="$OUT/tool-versions.txt"
  : > "$f"
  for t in git python3 pip3 conda mamba pyenv uv pipx node npm pnpm yarn bun deno \
           java javac go rustc cargo rustup julia dotnet docker kubectl gh code \
           tmux zsh fish nvim vim nvcc tailscale terraform aws gcloud az; do
    case "$t" in
      # cloud CLIs create config folders on first run; detect them without running them
      aws|gcloud|az) if have "$t"; then v="installed (version not queried)"; else v="missing"; fi ;;
      java) v=$(tool_version java -version) ;;
      go) v=$(tool_version go version) ;;
      *) v=$(tool_version "$t" --version) ;;
    esac
    printf '%-10s %s\n' "$t" "$v" >> "$f"
  done
}

# ---------------------------------------------------------------------------
# Language package inventories
# ---------------------------------------------------------------------------
scan_python() {
  local skip_export="$1"
  mkdir -p "$OUT/python"
  if have python3; then
    run_to python/pip-user-freeze.txt python3 -m pip list --user --format=freeze
  fi
  have pipx && run_to python/pipx-list.txt pipx list --short
  have uv && run_to python/uv-tools.txt uv tool list
  have pyenv && run_to python/pyenv-versions.txt pyenv versions --bare
  if have conda; then
    run_to python/conda-env-list.txt conda env list
    if [ "$skip_export" != "1" ]; then
      mkdir -p "$OUT/python/conda-envs"
      conda env list 2>/dev/null | awk '!/^#/ && NF {print $1}' | while read -r env; do
        case "$env" in
          */*) continue ;;  # path-only entries without a name
        esac
        log "conda export: $env"
        { conda env export -n "$env" --no-builds 2>&1 || true; } \
          | grep -v '^prefix:' > "$OUT/python/conda-envs/$env.yml"
      done
    fi
  fi
}

scan_node_rust_go() {
  mkdir -p "$OUT/lang"
  have npm && run_to lang/npm-global.txt npm ls -g --depth=0
  have pnpm && run_to lang/pnpm-global.txt pnpm ls -g --depth=0
  have cargo && run_to lang/cargo-installed.txt cargo install --list
  have rustup && run_to lang/rustup-toolchains.txt rustup toolchain list
  if have go; then
    local gobin
    gobin="$(go env GOBIN 2>/dev/null)"
    [ -z "$gobin" ] && gobin="$(go env GOPATH 2>/dev/null)/bin"
    if [ -d "$gobin" ]; then ls -1 "$gobin" > "$OUT/lang/go-bin.txt" 2>/dev/null; fi
  fi
}

# ---------------------------------------------------------------------------
# SSH: config copied, public key fingerprints listed, private keys never copied
# ---------------------------------------------------------------------------
scan_ssh() {
  local d="$HOME/.ssh" f="$OUT/ssh.txt"
  : > "$f"
  if [ ! -d "$d" ]; then echo "no ~/.ssh" >> "$f"; return; fi
  echo "# files in ~/.ssh (names only; private keys are NOT copied)" >> "$f"
  ls -1 "$d" >> "$f" 2>/dev/null
  echo "" >> "$f"
  echo "# public key fingerprints" >> "$f"
  for p in "$d"/*.pub; do
    [ -f "$p" ] && ssh-keygen -lf "$p" >> "$f" 2>&1
  done
  if [ -f "$d/authorized_keys" ]; then
    echo "" >> "$f"
    echo "# authorized_keys (who can log in to this machine)" >> "$f"
    ssh-keygen -lf "$d/authorized_keys" >> "$f" 2>&1 || true
  fi
  copy_redacted "$d/config" ssh_config >/dev/null
}

# ---------------------------------------------------------------------------
# Credential locations: presence only
# ---------------------------------------------------------------------------
scan_credentials() {
  local f="$OUT/credentials-present.txt"
  echo "# Credential stores found. Values are NOT copied. Each needs a re-login or new key on the new machine." > "$f"
  for p in .aws .azure .oci .kube .docker/config.json .config/gh .config/gcloud \
           .git-credentials .netrc .npmrc .pypirc .gnupg .codex .gemini .copilot \
           .config/github-copilot .huggingface .cache/huggingface/token .wandb .netrc \
           .claude .anthropic .openai; do
    # shellcheck disable=SC2088  # literal ~ is intended for display
    [ -e "$HOME/$p" ] && echo "~/$p" >> "$f"
  done
  # .env files inside repos are reported by scan_git_repos
}

# ---------------------------------------------------------------------------
# Dotfiles (redacted copies)
# ---------------------------------------------------------------------------
scan_dotfiles() {
  local list="$OUT/dotfiles-copied.txt"
  : > "$list"
  for p in .bashrc .bash_profile .bash_aliases .profile .zshrc .zprofile .zshenv \
           .inputrc .tmux.conf .vimrc .gitconfig .gitignore_global .editorconfig \
           .condarc .npmrc.public .config/starship.toml .config/nvim/init.lua \
           .config/nvim/init.vim .config/fish/config.fish .wgetrc .curlrc; do
    name=$(printf '%s' "$p" | sed 's/^\.//' | tr '/' '_')
    copy_redacted "$HOME/$p" "dotfile_$name" >> "$list"
  done
}

# ---------------------------------------------------------------------------
# Git repositories: find, then record branch / remote / dirty / ahead / stash
# ---------------------------------------------------------------------------
scan_git_repos() {
  local root="$1" depth="$2"
  local csv="$OUT/git-repos.csv" att="$OUT/attention.txt"
  echo "path,branch,remote,uncommitted,ahead,behind,stashes,env_files" > "$csv"
  have git || { echo "git missing" >> "$att"; return; }
  find "$root" -maxdepth "$depth" \
    \( -name node_modules -o -name .cache -o -name Library -o -name AppData \
       -o -name .Trash -o -name venv -o -name .venv -o -name site-packages \) -prune \
    -o -type d -name .git -print 2>/dev/null | while read -r g; do
    r=$(dirname "$g")
    branch=$(git -C "$r" rev-parse --abbrev-ref HEAD 2>/dev/null)
    remote=$(git -C "$r" remote get-url origin 2>/dev/null | redact)
    dirty=$(git -C "$r" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
    ab=$(git -C "$r" rev-list --left-right --count '@{u}...HEAD' 2>/dev/null)
    behind=$(printf '%s' "$ab" | awk '{print $1}')
    ahead=$(printf '%s' "$ab" | awk '{print $2}')
    [ -z "$ab" ] && { ahead="no-upstream"; behind=""; }
    stashes=$(git -C "$r" stash list 2>/dev/null | wc -l | tr -d ' ')
    envs=$(find "$r" -maxdepth 3 -name '.env*' -not -name '*.example' -not -path '*/node_modules/*' 2>/dev/null | wc -l | tr -d ' ')
    printf '"%s","%s","%s",%s,%s,%s,%s,%s\n' "$r" "$branch" "${remote:-none}" "$dirty" "$ahead" "$behind" "$stashes" "$envs" >> "$csv"
    if [ "$dirty" != "0" ] || [ "$stashes" != "0" ] || [ "$ahead" = "no-upstream" ] || { [ -n "$ahead" ] && [ "$ahead" != "0" ]; }; then
      echo "$r: uncommitted=$dirty ahead=$ahead stashes=$stashes remote=${remote:-none}" >> "$att"
    fi
    if [ "$envs" != "0" ]; then
      echo "$r: $envs .env file(s) not in git history may hold secrets; move them by hand" >> "$att"
    fi
  done
}

# ---------------------------------------------------------------------------
# Report helpers
# ---------------------------------------------------------------------------
md_file_section() {
  # md_file_section "Title" relative/file [max_lines]
  local title="$1" rel="$2" max="${3:-40}"
  [ -f "$OUT/$rel" ] || return 0
  md ""
  md "## $title"
  md ""
  md "File: \`$rel\` ($(wc -l < "$OUT/$rel" | tr -d ' ') lines)"
  md ""
  md '```'
  head -n "$max" "$OUT/$rel" >> "$OUT/report.md"
  md '```'
}

md_attention() {
  md ""
  md "## ATTENTION (check before wiping the old machine)"
  md ""
  if [ -s "$OUT/attention.txt" ]; then
    sed 's/^/- /' "$OUT/attention.txt" >> "$OUT/report.md"
  else
    md "- Nothing flagged."
  fi
  if [ -s "$OUT/credentials-present.txt" ]; then
    md "- Credentials to re-create on the new machine: see \`credentials-present.txt\`"
  fi
}
