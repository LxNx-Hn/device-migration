---
name: device-migration
description: Inventory, back up and restore a developer machine (Windows, WSL, macOS) when moving to a new computer or reinstalling the OS. Use when the user is replacing, reinstalling or migrating a dev machine, or asks to move their development environment, installed programs and settings to a new device.
---

# Device Migration

Move a developer's working environment from an old machine to a new one so they can continue work right away. This is a one-time flow run around a device change: scan the old machine, package what can be carried over, write a migration guide, then restore and verify on the new machine.

## Principles

- **Scans are read-only.** The scan scripts only read state and write into the kit folder. They never change settings, uninstall anything or touch credentials.
- **No secrets in the kit.** Never copy private keys, tokens, passwords, `.env` files or cloud credentials. Record only that they exist and that a re-login or key re-issue is needed. Details: `references/secrets.md`.
- **Record names, not download links.** Store package IDs (winget, Homebrew, apt, pip, npm, cargo) and, for everything else, the program name, version and publisher. At restore time, look up the current official download page; stored links go stale.
- **The user confirms installs.** On the new machine, show what will be installed and get a yes before running bulk installs.
- **The kit is private.** It contains machine names, IP addresses, MAC addresses, repository URLs and file paths. Keep it on a USB drive or private storage; never commit it to a public repository.

## Flow

### On the old machine

**1. Scan.** Run the matching script(s) from `scripts/`. Each writes a timestamped folder under `migration-kit/` with `report.md`, raw lists and copies of non-secret config files.

| Machine | Command |
|---|---|
| Windows (PowerShell) | `powershell -ExecutionPolicy Bypass -File scripts/scan-windows.ps1 [-OutDir <dir>] [-RepoRoots <dirs>]` |
| WSL or Linux | `bash scripts/scan-wsl.sh [-o <dir>] [-r <repo-root>]` (run once per distro you use) |
| macOS | `bash scripts/scan-macos.sh [-o <dir>] [-r <repo-root>]` |

On a Windows machine with WSL, run both `scan-windows.ps1` and `scan-wsl.sh`. Point `-o` at a Windows path such as `/mnt/c/Users/<name>/migration-kit/...` so both kits end up in one place.

Slow steps (conda environment exports, git repository search) can be skipped with `-SkipCondaExport` / `--skip-conda-export` and narrowed with the repo-root options. If a command is missing, the scripts record that and continue.

**2. Review the report with the user.** Read every `report.md` and flag, in this order:
1. Git repositories with uncommitted changes, unpushed commits or stashes (`git-repos.csv`, `ATTENTION` section). These are the most common real losses. Ask the user to commit and push, or to copy those folders.
2. Data that lives outside git: datasets, model weights, notebooks, Unity projects, game saves. Ask where large data sits and how it will move.
3. Programs with no package-manager ID (`programs.csv` minus `winget-packages.json`, or `/Applications` minus the Brewfile). These need a manual reinstall; keep them in the guide.
4. Credentials found (`credentials-present.txt`): each one is a re-login or key re-issue on the new machine.
5. Licensed software that needs deactivation on the old machine before activation on the new one.

**3. Export the heavy items** the user wants to carry over. Options and commands are in the reference files:
- WSL distro as a single file: `references/wsl.md` (export/import keeps packages, files, sshd and keys).
- Docker images and volumes, if they are not reproducible from Dockerfiles.
- Editor settings: VS Code `settings.json`/`keybindings.json` are copied by the scan; recommend Settings Sync as well.

**4. Write the migration guide.** Create `MIGRATION.md` in the kit from `references/migration-template.md`, filled in from the reports: what to install and how, what to copy, the manual checklist and the items flagged in step 2. Write it in the user's language.

**5. Move the kit** to the new machine (USB drive or private cloud folder). If the old machine is being sold or returned, remind the user to revoke its access: `references/remote-access.md`, "Retiring the old device".

### On the new machine

**6. Restore in this order**, confirming each bulk install with the user:
1. Package managers first (winget is built in on Windows 11; install Homebrew on macOS).
2. Bulk installs from the kit: `winget import`, `brew bundle`, apt manual list, then language toolchains (conda envs, pip, npm global, cargo, Go).
3. Programs without IDs: search the official site for each, give the user the current download link, and let them install.
4. Config files: dotfiles, `.gitconfig`, `~/.ssh/config`, `.wslconfig`, editor settings. Show diffs before overwriting anything that already exists on the new machine.
5. WSL distro import, if exported.
6. Clone repositories from `git-repos.csv` and copy data.

Platform details: `references/windows.md`, `references/wsl.md`, `references/macos.md`.

**7. Walk the manual checklist** that cannot be automated: firmware/BIOS (Wake-on-LAN), router (WOL target MAC address changes with the new network card), accounts and licenses, remote access (Tailscale, Remote Desktop, SSH keys). See `references/remote-access.md`.

**8. Verify.** Run the scan on the new machine, then compare the two kits:

```
python3 scripts/compare_kits.py <old-kit-dir> <new-kit-dir>
```

It lists packages, extensions and programs present on the old machine but missing on the new one. Go through the list with the user; some differences are intended (dropped tools, replaced apps). Finish with a short summary of what was restored, what is still manual, and anything that failed.

## Notes

- Scripts write UTF-8. On Windows PowerShell 5.1 the files include a BOM; the compare script handles it.
- If the user runs this through a chat session that cannot type into terminals, give them the exact commands to run and read the resulting `report.md` files they share.
- When something in the environment differs from what the references describe (renamed settings, new OS versions), trust what the scan shows on the machine and adapt; the references describe the usual layout, not a guarantee.
