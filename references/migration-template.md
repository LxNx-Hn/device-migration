# MIGRATION.md template

Fill this in from the scan reports. Write it in the user's language. Delete sections that do not apply.

```markdown
# Migration guide: <old device> → <new device>

Created: <date>
Kit: <path to kit folder>

## 0. Before wiping the old device
- [ ] Repositories with unpushed or uncommitted work (from ATTENTION): <list>
- [ ] Data outside git and where it goes: <datasets, model weights, notebooks, saves>
- [ ] `.env` and other local secrets to move by hand: <list of repos>
- [ ] Licenses to deactivate: <list>
- [ ] WSL distro export (if chosen): <command, target path, size>

## 1. Base setup on the new device
- [ ] OS updates, GPU driver
- [ ] Package manager: winget (built in) / Homebrew

## 2. Bulk installs
- [ ] `winget import -i winget-packages.json ...` (<n> packages)
- [ ] `brew bundle --file=Brewfile` (<n> entries)
- [ ] apt: `xargs -a apt-manual.txt sudo apt install -y` (<n> packages)

## 3. Manual installs (no package ID)
| Program | Version on old device | Publisher | Official download (look up at restore time) |
|---|---|---|---|
| <name> | <ver> | <publisher> | |

## 4. Toolchains
- [ ] conda envs: <list> → `conda env create -f python/conda-envs/<env>.yml`
- [ ] pipx / npm -g / cargo / Go: <lists>

## 5. Config files
| File | From kit | Destination |
|---|---|---|
| Git | config/dotfile_gitconfig | ~/.gitconfig |
| SSH client | config/ssh_config | ~/.ssh/config |
| WSL | config/dotfile_wslconfig | %UserProfile%\.wslconfig |
| VS Code | config/vscode-settings.json | <settings path> |

## 6. Repositories
- [ ] Clone list (from git-repos.csv): <remotes>
- [ ] Copy data: <folders>

## 7. Manual checklist
- [ ] Firmware: Wake on LAN, ErP off
- [ ] Router: new MAC address in WOL list
- [ ] Tailscale: sign in, run unattended, disable key expiry, remove old node
- [ ] Remote Desktop / SSH keys
- [ ] Power: never sleep; update active hours
- [ ] Re-login: <items from credentials-present.txt>
- [ ] Licenses: <list>

## 8. Verify
- [ ] Scan the new device and run `compare_kits.py <old> <new>`
- [ ] Open a project, run its tests or a short training job
- [ ] Remote access from the laptop works (SSH, Remote Desktop, WOL)
- [ ] Old device retired: keys removed, Tailscale node removed, disk wiped
```
