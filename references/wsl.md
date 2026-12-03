# WSL

## Two ways to move a distro

| Method | Keeps | Effort | When |
|---|---|---|---|
| **Export / import** | Everything in the distro: packages, home folder, sshd config and host keys, `authorized_keys`, conda envs, data | Low, but the file can be tens of GB | The user wants to continue exactly where they left off |
| **Fresh install + lists** | Only what is reinstalled from `apt-manual.txt`, `python/`, `lang/`, dotfiles | Higher | The distro is cluttered, or the Ubuntu version should change |

### Export / import

On the old machine (PowerShell):
```powershell
wsl --shutdown
wsl --export Ubuntu D:\backup\ubuntu.tar          # recent WSL can also export a VHDX directly; see `wsl --help` for the export format option
```
On the new machine:
```powershell
wsl --install --no-distribution                    # installs WSL itself if missing
wsl --import Ubuntu C:\WSL\Ubuntu D:\backup\ubuntu.tar
wsl --set-default Ubuntu
```
An imported distro logs in as root. Set the default user back:
```bash
# inside the distro, as root
printf '[user]\ndefault=<username>\n' >> /etc/wsl.conf
```
Then `wsl --terminate Ubuntu` and start it again. Keep the `[boot] systemd=true` line in `/etc/wsl.conf` if it was there.

Check the free disk space on both machines first; the tar file is roughly the size of the distro's disk use.

### Fresh install

```bash
sudo apt update
xargs -a apt-manual.txt sudo apt install -y        # review the list first; some entries are base-system packages
```
Then conda envs (`conda env create -f <env>.yml`), `pipx`, `npm -g`, `cargo install`, dotfiles from `config/dotfile_*`.

## `.wslconfig` (Windows side, `%UserProfile%\.wslconfig`)

The scan copies it to `config/dotfile_wslconfig`. Typical keys:

```ini
[wsl2]
memory=40GB              # upper limit, not a reservation
processors=16
networkingMode=mirrored  # WSL shares the Windows IP addresses
[experimental]
autoMemoryReclaim=dropCache
[general]
instanceIdleTimeout=-1   # WSL 2.5.4+: keep a started distro running with no terminal attached
```
After editing: `wsl --shutdown`. If mirrored networking fails with a `ConfigureNetworking` error and WSL falls back to `None`, run `wsl --update`, then `wsl --shutdown` and try again. If it keeps failing, go back to NAT.

## Keeping the distro running

WSL stops a distro about 15 seconds after the last Windows-side process attached to it ends. A systemd service such as sshd does not keep it alive, and tmux sessions started over SSH die with it.

To keep long jobs alive after disconnecting, use one or both:
- A startup shortcut in `shell:startup`:
  `C:\Windows\System32\conhost.exe --headless wsl.exe -d Ubuntu --exec sleep infinity`
- `instanceIdleTimeout=-1` in `.wslconfig` (WSL 2.5.4 or later; check with `wsl --version`).

The startup folder runs only after a Windows sign-in. After a Wake-on-LAN boot, sign in once (for example through Remote Desktop) before connecting over SSH.

Test: start `tmux new -d 'sleep 900; touch ~/alive'`, disconnect, and check for `~/alive` 15 minutes later.

## SSH into WSL from another machine

```bash
sudo apt install -y openssh-server
sudo sed -i 's/^#\?Port .*/Port 2222/' /etc/ssh/sshd_config   # 2222 avoids clashing with a Windows sshd on 22
sudo systemctl enable --now ssh
```
With mirrored networking, inbound connections pass the Hyper-V firewall. Allow the port once from an elevated PowerShell:
```powershell
New-NetFirewallHyperVRule -Name "WSL-SSH" -DisplayName "WSL SSH 2222" -Direction Inbound `
  -VMCreatorId '{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}' -Protocol TCP -LocalPorts 2222
```
On the client, add a key (`ssh-keygen -t ed25519`, `ssh-copy-id -p 2222 <user>@<host>`) and a `~/.ssh/config` entry.

## GPU in WSL

The NVIDIA driver is installed on Windows only. Inside WSL, `nvidia-smi` lives in `/usr/lib/wsl/lib`. SSH sessions may not have that folder on `PATH`:
```bash
echo 'export PATH=/usr/lib/wsl/lib:$PATH' >> ~/.bashrc
```
Install the CUDA toolkit inside WSL only if something needs `nvcc`; PyTorch wheels bring their own CUDA runtime.

## Docker Desktop

Docker Desktop runs its own `docker-desktop` distro and keeps the WSL VM running while it is open. If the user does not use Docker daily, turn off "Start Docker Desktop when you sign in" to save resources.
