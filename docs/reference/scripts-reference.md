# Scripts Reference

All scripts in `scripts/` with their flags and usage.

## safe-setup.sh

Check and fix KVM/libvirt setup. The main entry point.

```bash
./scripts/safe-setup.sh           # Check only (read-only)
./scripts/safe-setup.sh --fix     # Check and fix
```

**What it checks (16 items):**

1. Packages (10 packages: qemu-base, libvirt, virt-manager, virt-install, edk2-ovmf, swtpm, guestfs-tools, libosinfo, passt, virt-viewer)
2. Services (libvirtd running, libvirtd enabled, libvirt-guests enabled)
3. User groups (kvm, libvirt)
4. QEMU configuration (`group = "kvm"` in qemu.conf)
5. Network configuration (`firewall_backend = "iptables"` in network.conf)
6. Shell configuration (`LIBVIRT_DEFAULT_URI` in bashrc/zshrc/fish config)
7. Polkit rules (`50-libvirt.rules` for passwordless libvirt)
8. Storage pools (default pool, ISO pool, NVRAM directory)
9. Kernel modules (kvm_intel/kvm_amd, tun, modules-load.d configs)
10. IOMMU (`intel_iommu=on` / `amd_iommu=on`)
11. Default network (must be inactive — Pi-hole port 53 conflict)
12. Running services (Pi-hole on :53, Unbound on :53530, Tailscale)
13. AppArmor (kernel parameter check)
14. UFW firewall (active with Tailscale rules)
15. VM resource limits (`vms.slice` — MemoryHigh, MemoryMax, CPUQuota)
16. edk2-ovmf version (check for 202505+ GRUB boot bug)

## create-vm.sh

Create a new virtual machine.

```bash
./scripts/create-vm.sh --name <name> --type <type> [options]
```

| Flag | Default | Description |
|------|---------|-------------|
| `--name` | (required) | VM name (alphanumeric, dashes, underscores) |
| `--type` | (required) | `dev`, `ai`, `server`, or `test` |
| `--iso` | None | ISO file for OS installation |
| `--memory` | Per type | RAM in MB |
| `--vcpus` | Per type | Number of CPU cores |
| `--disk-size` | Per type | Disk size in GB |
| `--os-variant` | `ubuntu24.04` | OS variant for virt-install |
| `--cloud-init` | None | Path to cloud-init seed ISO |

## backup-vm.sh

Backup a VM's disk and configuration.

```bash
./scripts/backup-vm.sh <vm-name> [backup-dir]
./scripts/backup-vm.sh -k 14 <vm-name>
```

| Flag | Default | Description |
|------|---------|-------------|
| `<vm-name>` | (required) | VM to backup |
| `[backup-dir]` | `../backups/` | Backup directory |
| `-k, --keep` | 7 | Number of backups to keep |

**Safety features:**
- Disk space check before starting
- Cleanup trap on interrupt (Ctrl+C)
- Live backup uses external snapshots + quiesce
- Integrity check after backup (`qemu-img check`)

## restore-vm.sh

Restore a VM from a backup.

```bash
./scripts/restore-vm.sh --name <vm-name> --backup-dir <dir>
```

| Flag | Default | Description |
|------|---------|-------------|
| `--name` | (required) | Name for the restored VM |
| `--backup-dir` | (required) | Directory containing the backup |

## generate-cloud-init.sh

Generate a cloud-init seed ISO for automated VM provisioning.

```bash
./scripts/generate-cloud-init.sh [options]
```

| Flag | Default | Description |
|------|---------|-------------|
| `--hostname` | `ai-vm` | VM hostname |
| `--username` | `ai-os` | VM username |
| `--tailscale-key` | None | Tailscale auth key |
| `--ssh-key` | `~/.ssh/id_ed25519.pub` | SSH public key |
| `--output` | `./seed-<hostname>.iso` | Output ISO path |

**What it installs in the VM:**
- qemu-guest-agent
- Tailscale (via official apt repo, GPG-verified)
- Ollama (via official install script)
- UFW firewall (deny incoming, allow Tailscale)

## setup-pihole.sh

Deploy Pi-hole + Unbound as Podman containers.

```bash
./scripts/setup-pihole.sh
```

Interactive — asks for timezone and Pi-hole password.

**What it creates:**
- `/srv/podman/pihole-unbound/` — all Pi-hole data
- Pi-hole container on port 53 (host network)
- Unbound container on port 53530 (host network)
- Password stored in `.pihole_secret` (umask 077, root-owned)

## setup-tailscale.sh

Install and configure Tailscale on the host.

```bash
./scripts/setup-tailscale.sh
```

**What it does:**
1. Installs Tailscale via pacman
2. Authenticates with your account
3. Enables Tailscale SSH
4. Optionally sets as exit node
5. Sets Tailscale operator to your user

## setup-firewall.sh

Configure UFW firewall rules.

```bash
./scripts/setup-firewall.sh
```

**Rules added:**
- Default: deny incoming, allow outgoing
- Allow 41641/udp (Tailscale WireGuard)
- Allow all on tailscale0 interface
- Allow SSH on tailscale0
- Allow Pi-hole on 127.0.0.1 only

## setup-windows.sh

Deploy a Windows VM using dockur/windows in Podman.

```bash
./scripts/setup-windows.sh [options]
```

| Flag | Default | Description |
|------|---------|-------------|
| `--version` | `11` | Windows version (11, 10, 10l, 2022, xp, etc.) |
| `--ram` | `4G` | RAM allocation (e.g. `4G`, `512M`) |
| `--cpus` | `2` | CPU cores |
| `--disk` | `26G` | Virtual disk size (e.g. `26G`, `64G`) |
| `--username` | `Docker` | Windows username |
| `--key` | — | Windows product key (evaluation by default) |
| `--force` | — | Remove and regenerate |

**Environment variables:** `WINDOWS_VERSION`, `RAM_SIZE`, `CPU_CORES`, `DISK_SIZE`, `WIN_USERNAME`, `WIN_PASSWORD`, `WIN_KEY`

> **Security**: Passwords and keys are stored in `.windows_secret` (mode 600), not in the compose file. Avoid env vars for secrets — they're visible in `/proc`.

**What it creates:**
- `/srv/podman/windows/` — storage, shared folder, compose file
- Windows container with noVNC (127.0.0.1:8006) and RDP (127.0.0.1:3389)
- First run downloads ISO (~8 GB) and installs Windows unattended (~20 min)

**Access:**
- Web viewer (setup): `http://127.0.0.1:8006`
- RDP (after install): `127.0.0.1:3389`
- For remote access, install Tailscale inside Windows

## Deprecated Scripts

| Script | Replacement | Why Deprecated |
|--------|------------|----------------|
| `setup-kvm.sh` | `safe-setup.sh --fix` | Overlapping functionality |
| `check-and-fix.sh` | `safe-setup.sh --fix` | Overlapping functionality |

Both scripts require `--force` flag to run.
