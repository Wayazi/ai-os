# Run a Windows VM

How to run a Windows virtual machine on AI-OS using [dockur/windows](https://github.com/dockur/windows).

## Prerequisites

- AI-OS host with KVM enabled (check: `ls -l /dev/kvm`)
- **4 GB free RAM** (shut down other VMs first if needed: `virsh shutdown ai-vm`)
- **40 GB free disk** (26 GB disk + ~8 GB ISO + overhead)
- Podman + podman-compose installed

## Quick Start

```bash
sudo ./scripts/setup-windows.sh
```

The script will:
1. Check prerequisites (KVM, `/dev/net/tun`, RAM, disk space)
2. Ask for a Windows password (stored securely, not in compose file)
3. Deploy the Windows container via podman-compose
4. Print access information

**First run takes 15–30 minutes.** The container downloads the Windows ISO (~8 GB), injects drivers, and installs Windows fully unattended.

## Monitor Installation

Open the web viewer in a browser on the host:

```
http://127.0.0.1:8006
```

This is a low-quality noVNC viewer — good enough to watch installation progress. It has no audio or clipboard support.

You can also follow the logs:

```bash
podman logs -f windows
```

When you see `Windows finished installation` in the logs, the VM is ready.

## Access via RDP

After Windows is installed, connect via RDP for full-quality display, audio, and clipboard:

1. Install an RDP client on the host:
   ```bash
   pacman -S freerdp
   ```

2. Connect from the host:
   ```bash
   xfreerdp /v:127.0.0.1:3389 /u:Docker /cert:ignore
   ```
   Replace `Docker` with your username if you changed it.

## Remote Access via Tailscale

For access from other devices on your tailnet:

1. **Inside Windows**, open PowerShell as Administrator and install Tailscale:
   ```powershell
   winget install Tailscale.Tailscale
   ```
   Or download from [tailscale.com/download/windows](https://tailscale.com/download/windows).

2. **Sign in** to Tailscale from the Windows system tray icon.

3. **Enable RDP** in Windows (if not already):
   - Settings → System → Remote Desktop → Enable Remote Desktop

4. **Connect from any device** on your tailnet:
   ```
   xfreerdp /v:100.x.x.x:3389 /u:Docker /cert:ignore
   ```
   Replace `100.x.x.x` with the Windows VM's Tailscale IP (find it in the Tailscale admin console).

## Configuration Options

Pass options to the setup script or set environment variables:

| Option | Env Variable | Default | Description |
|--------|-------------|---------|-------------|
| `--version` | `WINDOWS_VERSION` | `11` | Windows version (see table below) |
| `--ram` | `RAM_SIZE` | `4G` | RAM allocation (e.g. `4G`, `512M`) |
| `--cpus` | `CPU_CORES` | `2` | CPU cores |
| `--disk` | `DISK_SIZE` | `26G` | Virtual disk size (e.g. `26G`, `64G`) |
| `--username` | `WIN_USERNAME` | `Docker` | Windows username |
| `--key` | `WIN_KEY` | — | Windows product key (evaluation by default) |
| `--force` | — | — | Remove and regenerate |

> **Security note**: Passwords and product keys are stored in `/srv/podman/windows/.windows_secret` (mode 600), not in the compose file. Avoid setting `WIN_PASSWORD` or `WIN_KEY` as environment variables — they're visible in `/proc` to all users.

### Windows Versions

| Value | Version | ISO Size |
|-------|---------|----------|
| `11` | Windows 11 Pro | ~8 GB |
| `11l` | Windows 11 LTSC | ~5 GB |
| `11e` | Windows 11 Enterprise | ~7 GB |
| `10` | Windows 10 Pro | ~6 GB |
| `10l` | Windows 10 LTSC | ~5 GB |
| `10e` | Windows 10 Enterprise | ~5 GB |
| `2025` | Windows Server 2025 | ~8 GB |
| `2022` | Windows Server 2022 | ~6 GB |
| `2019` | Windows Server 2019 | ~5 GB |
| `xp` | Windows XP Professional | ~1 GB |

You can also pass a custom ISO URL: `--version https://example.com/windows.iso`

### Examples

```bash
# Windows 10 LTSC with less RAM
sudo ./scripts/setup-windows.sh --version 10l --ram 3G

# Windows Server 2022 with larger disk
sudo ./scripts/setup-windows.sh --version 2022 --disk 128G

# Custom ISO URL
sudo ./scripts/setup-windows.sh --version https://example.com/win11.iso

# With a product key
sudo ./scripts/setup-windows.sh --key XXXXX-XXXXX-XXXXX-XXXXX-XXXXX
```

## Shared Folder

The setup creates a shared folder at `/srv/podman/windows/shared` that appears as `Shared` on the Windows desktop. You can use it to transfer files between the host and Windows VM.

## Managing the VM

```bash
# View logs
podman logs -f windows

# Stop the VM
podman-compose -f /srv/podman/windows/podman-compose.yml down

# Start the VM
podman-compose -f /srv/podman/windows/podman-compose.yml up -d

# Restart the VM
podman restart windows
```

## RAM Budget

This host has 12 GB total RAM. With Pi-hole + Unbound running (~500 MB), here's the budget:

| Scenario | RAM Used | Free |
|----------|---------|------|
| ai-vm (3 GB) + Windows (4 GB) | ~8.5 GB | ~3.5 GB |
| Windows only (4 GB) | ~5.5 GB | ~6.5 GB |
| ai-vm (3 GB) only | ~4.5 GB | ~7.5 GB |

Running both ai-vm and Windows at 4 GB is possible but tight. If you experience slowness or crashes, shut down one VM:

```bash
virsh shutdown ai-vm    # Free up 3 GB
```

## Reinstalling

Use `--force` to remove the container and regenerate the compose file:

```bash
sudo ./scripts/setup-windows.sh --force
```

The script will ask whether to delete the disk image:
- **Keep disk**: Windows resumes from its current state
- **Delete disk**: Clean install (downloads ISO again)

To completely remove everything:

```bash
podman-compose -f /srv/podman/windows/podman-compose.yml down
sudo rm -rf /srv/podman/windows
```

## Troubleshooting

### Container exits immediately
Check logs: `podman logs windows`. Common causes:
- `/dev/kvm` not available — enable virtualization in BIOS
- `/dev/net/tun` not available — load module: `sudo modprobe tun`
- Not enough RAM — free up memory or reduce `RAM_SIZE`

### Installation seems stuck
Windows installation can take 20–30 minutes. Check the web viewer at `http://127.0.0.1:8006` to see progress. If the screen is black, the VM may still be installing.

### Can't connect to RDP
- Make sure Windows is fully installed (check logs for `Windows finished installation`)
- RDP must be enabled in Windows settings
- If connecting via Tailscale, make sure Tailscale is running inside Windows

### Port 8006 or 3389 already in use
```bash
ss -tlnp | grep -E '8006|3389'
```
If something else is using these ports, edit `/srv/podman/windows/podman-compose.yml` to use different host ports.

### Existing compose file ignores my flags
If a compose file already exists, the script won't overwrite it (your `--version` and `--ram` flags are ignored). Use `--force` to regenerate:

```bash
sudo ./scripts/setup-windows.sh --version 10l --ram 3G --force
```

### Storage permission denied
If you see `Storage folder (/storage) is not writeable`, the storage files may be owned by root from a previous sudo run. Fix ownership:

```bash
sudo chown -R $USER:$USER /srv/podman/windows/storage /srv/podman/windows/shared
```

### Container fails with "host mode networking" error
The dockur/windows container does NOT support `network_mode: host`. The setup script uses a custom bridge network (`windows-net`) to avoid DNS conflicts with Pi-hole. If you manually edited the compose file, ensure it uses:

```yaml
networks:
  - windows-net
ports:
  - "127.0.0.1:8006:8006"
  - "127.0.0.1:3389:3389/tcp"
  - "127.0.0.1:3389:3389/udp"
```

### Container fails with "short-name did not resolve"
Podman requires full registry paths. The script uses `docker.io/dockurr/windows:latest`. If you manually run the container, always specify the full image name:

```bash
podman run docker.io/dockurr/windows:latest
```

## Architecture

### Why Bridge Networking Instead of Host Mode?

The Windows VM uses a custom Podman bridge network instead of `network_mode: host` for two reasons:

1. **dockur/windows doesn't support host networking** — the container explicitly checks and rejects it
2. **Pi-hole occupies port 53** — Podman's built-in DNS (aardvark-dns) would conflict with Pi-hole

The solution is a bridge network with DNS disabled:

```yaml
networks:
  windows-net:
    driver: bridge
    internal: false
    enable_ipv6: false
```

This allows Windows to run without interfering with Pi-hole's DNS service.

### Network Flow

```
Host (127.0.0.1:8006) → Podman bridge (windows-net) → Windows container
Host (127.0.0.1:3389) → Podman bridge (windows-net) → Windows container
```

All ports are bound to localhost only. For remote access, use Tailscale inside Windows.

### How dockur/windows Works

The container runs QEMU with KVM acceleration inside a Podman container:

```
[Host Linux]
  └── [Podman container: dockur/windows]
        └── [QEMU with KVM]
              └── [Windows VM]
```

Key points:
- Uses `/dev/kvm` for hardware virtualization (required)
- Uses `/dev/net/tun` for networking
- Windows disk stored at `/srv/podman/windows/storage/data.img`
- First run downloads Windows ISO (~8 GB) automatically

### Difference from Linux VMs

| Aspect | Linux VMs | Windows VM |
|--------|-----------|------------|
| Hypervisor | libvirt/QEMU | QEMU inside Podman |
| Networking | SLIRP (user-mode) | Podman bridge |
| Access | Tailscale SSH | RDP (127.0.0.1:3389) |
| Management | `virsh` commands | `podman` commands |
| Config files | `/etc/libvirt/` | `/srv/podman/windows/` |

