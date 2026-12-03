# Remote access between devices

Covers the common setup where a laptop works on a desktop's GPU from anywhere: Tailscale for the network, Remote Desktop for the screen, SSH for code, Wake-on-LAN for power. Re-do the parts tied to the device being replaced.

## What is tied to which device

| Item | Lives on | Redo when replacing |
|---|---|---|
| Tailscale node, key expiry setting | Each device + admin console | Either device. Remove the old node in the admin console |
| Tailscale IP | Each device | Either device. Update the laptop's `~/.ssh/config` and Remote Desktop entry if they use the IP |
| Remote Desktop on, Hello-only sign-in off | Desktop | Desktop |
| SSH server, `authorized_keys` | Desktop (WSL distro) | Desktop, unless the distro is exported and imported |
| SSH key pair, `~/.ssh/config` | Laptop | Laptop |
| Wake-on-LAN: firmware, network adapter | Desktop | Desktop |
| Wake-on-LAN target (MAC address) | Router | Desktop: the new network card has a new MAC |
| DDNS, router remote management | Router | Only if the router changes |

## Tailscale

1. Install and sign in with the same account on every device.
2. On an always-on desktop: turn on **Run unattended** (Windows) so it connects before anyone signs in.
3. In the admin console (Machines): **Disable key expiry** for the desktop.
4. On laptops: **Launch at login** and **Use Tailscale DNS** (needed for MagicDNS names such as `desktop`; the full name `desktop.<tailnet>.ts.net` also works).
5. Remove the retired device from the Machines list.

If a connection times out, first check that Tailscale is running on the client. A stopped client causes both "could not resolve hostname" and timeouts.

## Remote Desktop (Windows Pro or higher)

1. Settings > System > Remote Desktop: on.
2. Settings > Accounts > Sign-in options: turn off "only allow Windows Hello sign-in for Microsoft accounts". Local PIN sign-in keeps working.
3. Sign in once with the Microsoft account password (lock with Win+L, choose password). Remote Desktop checks the password, not the PIN.
4. On the Mac: Windows App, add the PC by Tailscale name or IP, save the credentials in the keychain.

Closing the Remote Desktop window only disconnects; programs keep running. Signing out ends them.

## SSH to the desktop

See `wsl.md` for the server side. Client side:
```bash
ssh-keygen -t ed25519
ssh-copy-id -p 2222 <user>@<desktop-tailscale-ip>
cat >> ~/.ssh/config << 'EOF'
Host desktop
  HostName <desktop-tailscale-ip-or-name>
  User <user>
  Port 2222
EOF
```
Run these on the client machine, not inside an SSH session on the desktop. A prompt that already shows the desktop's user and host means you are on the wrong machine.

VS Code: install Remote - SSH, then Connect to Host > `desktop`.

## Wake-on-LAN

1. Firmware (BIOS/UEFI): Wake on LAN / Power On By PCI-E on, ErP off, Restore on AC Power Loss = Power On (optional).
2. Windows network adapter: Wake on Magic Packet on; "Only allow a magic packet to wake the computer" on; Shutdown Wake-On-Lan on if present.
3. Wired connection. Wi-Fi wake is unreliable.
4. Router: register the desktop's MAC address (from `network-adapters.txt` or `getmac /v`) in the router's WOL page.
5. Test inside the home network first (router page > WOL > wake). Only then set up remote wake.

### Waking from outside

A powered-off desktop has no Tailscale connection, so the wake signal must come from inside the home network:
- **Router remote management:** DDNS name + a non-default remote management port + a strong admin password, then the router's WOL page or the vendor's WOL app. Keep router firmware updated.
- **An always-on device at home** (old phone, Raspberry Pi) on Tailscale that sends the magic packet. No router port is opened.

Behind an ISP gateway that also routes (double NAT), remote router access may need DMZ or bridge mode on the ISP device.

### After a wake

The Windows startup folder runs only after a sign-in. Sign in through Remote Desktop once, disconnect, then use SSH.

## Retiring the old device

1. Remove it from the Tailscale admin console.
2. Delete its public key from the desktop's `~/.ssh/authorized_keys`, from GitHub/GitLab and from servers.
3. Sign out of cloud accounts, deactivate licenses, then wipe the disk.
4. If it was the desktop: remove its MAC address from the router's WOL list.
