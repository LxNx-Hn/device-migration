# macOS

## Migration Assistant or a clean setup

| Route | Moves | Trade-off |
|---|---|---|
| **Migration Assistant** (from the old Mac or a Time Machine backup) | Apps, user folders, `~/.ssh`, dotfiles, most settings, Homebrew installs on the same architecture | Brings old clutter along. Intel-to-Apple-silicon moves carry x86 Homebrew installs that should be reinstalled |
| **Clean setup + kit** | Only what the kit lists | More steps, cleaner result |

Even with Migration Assistant, run the scan first. It is the checklist for what to verify afterwards, and it catches unpushed git work.

## What the scan collects

| File | Content |
|---|---|
| `Brewfile` | Taps, formulae, casks, and App Store / VS Code entries when `mas` and newer Homebrew are present |
| `brew-formulae.txt`, `brew-casks.txt` | Installed versions |
| `mas-apps.txt` | App Store apps (needs `mas`) |
| `applications.csv` | Every app in `/Applications` and `~/Applications`, with version and source (`app-store` or `manual`) |
| `vscode-extensions.txt`, `config/vscode-*` | Editor extensions and settings |
| `config/` | Redacted dotfiles: `.zshrc`, `.zprofile`, `.gitconfig`, `.tmux.conf`, `~/.ssh/config`, ... |
| `ssh.txt` | Key file names and fingerprints (no private keys) |
| `launch-agents.txt` | Per-user background agents |
| `user-fonts.txt` | Fonts in `~/Library/Fonts` |
| `tailscale-status.txt` | Tailscale state |
| `git-repos.csv` | Repository status |

## Restore order (clean setup)

1. Install Xcode Command Line Tools: `xcode-select --install`.
2. Install Homebrew from brew.sh (check the current install command there).
3. Bulk install, after reviewing the Brewfile with the user:
   ```bash
   brew bundle --file=Brewfile
   ```
4. Apps with `source=manual` in `applications.csv` and not in the Brewfile: look up the official download page for each. Check whether a cask exists first (`brew search --cask <name>`).
5. App Store apps: sign in to the App Store, then install from the Purchased list (or `mas install <id>`).
6. Toolchains: conda envs, `pipx`, `npm -g`, `cargo install`, Go binaries.
7. Dotfiles and `~/.ssh/config` from `config/`. Diff against existing files.
8. VS Code: extensions (`code --install-extension`) and settings, or Settings Sync.
9. Fonts from `user-fonts.txt`.

## SSH keys

Private keys are not in the kit. Choose one:
- **New key on the new Mac (recommended):** `ssh-keygen -t ed25519`, then add the new public key to every server and to GitHub. Remove the old Mac's key from those places when the old Mac is retired.
- **Move the existing key:** only by a direct private channel (Migration Assistant, an encrypted USB drive). Never through chat, email or cloud notes.

## macOS settings checklist (manual)

| Setting | Where |
|---|---|
| Tailscale: launch at login, Use Tailscale DNS | Tailscale menu bar app > Settings |
| Login items | System Settings > General > Login Items |
| Finder: show hidden files, file extensions | Finder settings, or `Cmd+Shift+.` |
| Keyboard: key repeat, input sources | System Settings > Keyboard |
| Developer tools access for terminal apps | System Settings > Privacy & Security |
