# AGENTS.md — AI-OS

AI-OS is a reproducible QEMU/KVM virtualization setup for AI workloads on CachyOS/Arch Linux.
The host runs Pi-hole + Unbound (Podman) and Tailscale. Linux VMs use SLIRP networking with
Tailscale for secure access. Windows VMs run via dockur/windows in Podman.
This project is shell scripts, libvirt XML, and Podman compose — no compiled code.

## Setup Commands

```bash
# Check current setup (read-only, no changes)
sudo ./scripts/safe-setup.sh

# Check and fix everything
sudo ./scripts/safe-setup.sh --fix

# Create a VM
sudo ./scripts/create-vm.sh --name my-vm --type ai

# Validate all scripts
for f in scripts/*.sh; do bash -n "$f"; done

# Validate XML templates
for f in vm-templates/*.xml; do xmllint --noout "$f"; done
```

## Scripts

All scripts are in `scripts/`. Run from project root.

| Script | Purpose |
|--------|---------|
| `safe-setup.sh` | Check/fix KVM/libvirt setup (main entry point) |
| `create-vm.sh` | Create Linux VMs: `--name`, `--type`, `--memory`, `--vcpus`, `--disk-size` |
| `generate-cloud-init.sh` | Generate cloud-init ISO for VM provisioning |
| `backup-vm.sh` | Backup VM: `<vm-name> [backup-dir]`, `-k N` keep count |
| `restore-vm.sh` | Restore VM from backup |
| `setup-pihole.sh` | Deploy Pi-hole + Unbound in Podman |
| `setup-tailscale.sh` | Install and configure Tailscale |
| `setup-firewall.sh` | Configure UFW (Pi-hole localhost-only, Tailscale allow) |
| `setup-windows.sh` | Deploy Windows VM via dockur/windows in Podman |
| `setup-openclaw.sh` | Deploy OpenClaw AI agent via Docker: `--provider`, `--model`, `--tailscale-ip`, `--tailscale-sidecar`, `--ts-authkey`, `--hostname` |
| `setup-kvm.sh` | DEPRECATED — use `safe-setup.sh --fix` |
| `check-and-fix.sh` | DEPRECATED — use `safe-setup.sh --fix` |

## VM Templates

### Linux (libvirt XML)

| Type | RAM | vCPUs | Disk | Use Case |
|------|-----|-------|------|----------|
| dev | 2 GB | 2 | 30 GB | Development environment |
| ai | 3 GB | 3 | 50 GB | AI/ML workloads (CPU-only) |
| server | 2 GB | 2 | 40 GB | Web servers, databases |
| test | 1 GB | 1 | 20 GB | Disposable testing |

### Windows (Podman compose)

| Config | Default | Description |
|--------|---------|-------------|
| Version | Win 11 Pro | `--version` flag: 11, 10, 10l, 2022, xp, etc. |
| RAM | 4 GB | `--ram` flag |
| vCPUs | 2 | `--cpus` flag |
| Disk | 26 GB | `--disk` flag |
| Access | noVNC (8006), RDP (3389) | Bound to 127.0.0.1 |
| Storage | `/srv/podman/windows/` | Podman volumes |

## Repository Structure

```
ai-os/
├── README.md              # Landing page + quick start
├── scripts/           # Shell scripts (run from project root)
│   └── lib/           # Shared shell functions (common.sh)
├── vm-templates/      # libvirt XML templates (dev, ai, server, test) + windows-compose.yml
├── configs/           # Configuration file snippets
├── inventory/         # VM inventory tracking
├── docs/              # Documentation (Diátaxis-organized)
│   ├── tutorials/     # Beginner step-by-step guides
│   ├── how-to/        # Task-oriented guides
│   ├── reference/     # Quick lookup tables and commands
│   └── explanation/   # Deep dives and architecture
├── docs-private/      # Personal notes (gitignored)
├── backups/           # VM backup storage (gitignored)
├── AGENTS.md          # This file — AI agent context
├── CLAUDE.md          # Claude Code instructions
├── .claude/rules/     # Path-scoped AI agent rules
├── CONTRIBUTING.md    # Contribution guidelines
├── CHANGELOG.md       # Version history
└── LICENSE            # MIT license
```

## Architecture Constraints

- **Total RAM: ~12 GB** — all VMs share host RAM; keep total VM allocation under 8 GB
- **CPU-only ML** — no viable GPU passthrough on this hardware
- **SLIRP networking for Linux VMs** — Pi-hole occupies port 53, so no libvirt NAT bridges
- **Windows VMs use Podman** — dockur/windows runs QEMU inside a container, not via libvirt
- **DNS chain**: VM → SLIRP (10.0.2.3) → Pi-hole (:53) → Unbound (:53530) → Root servers
- **Tailscale-only access** — no SSH/RDP ports exposed, all VM access via Tailscale
- **CachyOS/Arch Linux** — use `pacman` for packages, `systemctl` for services

## Security Rules

- **Never commit** secrets, passwords, Tailscale auth keys, or API tokens
- **Never expose** SSH ports — all VM access is via Tailscale
- **Never modify** Pi-hole or Unbound configs without understanding the DNS chain
- **Never disable** UFW or Pi-hole in scripts without explicit warning
- Always back up GRUB config before modifying it
- Use `umask 077` when writing files containing passwords
- Use `env_file` for secrets in compose files — never embed in YAML

## Known Gotchas

- Pi-hole occupies port 53 — this is why SLIRP is used instead of libvirt bridges
- `edk2-ovmf 202505+` has a GRUB boot bug for Linux VMs (use 202411-1 or AUR package)
- SLIRP downloads are slow (~2 MB/s) — be patient with large downloads in VMs
- `/dev/kvm` permissions may reset after libvirt package updates
- `libvirt-guests` service may fail to save VM state if disk is full
- `pkexec bash -c 'command'` sometimes fails — use `pkexec command` directly (DEPRECATED: all scripts now use `sudo`)
- Cloud-init must be attached as a CD-ROM device (not a disk)
- Fish shell uses `set -gx` not `export` — scripts handle this automatically
- Windows VMs need `/dev/kvm` and `/dev/net/tun` — dockur/windows won't run without KVM
- Windows first boot downloads ~8 GB ISO — allow 15–30 min for installation
- dockur/windows uses evaluation keys by default — for production, supply your own via `KEY` env var
- Windows VM ports (8006, 3389) are bound to 127.0.0.1 only — use Tailscale for remote access
- **dockur/windows does NOT support `network_mode: host`** — must use bridge networking
- Podman requires full image path: `docker.io/dockurr/windows:latest` (not just `dockurr/windows`)
- Windows VM uses custom bridge network `windows-net` to avoid port 53 conflict with Pi-hole
- Storage files in `/srv/podman/windows/storage/` owned by root will cause permission errors — fix with `sudo chown -R $USER:$USER /srv/podman/windows/storage`
- OpenClaw Docker image is `ghcr.io/openclaw/openclaw:latest` — NOT `openclaw/openclaw:latest` (doesn't exist on Docker Hub)
- OpenClaw with Z.AI credits API requires `baseUrl: "https://api.z.ai/api/paas/v4"` in provider config — without it, uses Coding Plan which may expire
- OpenClaw browser access requires HTTPS for secure context — use Tailscale sidecar or SSH tunnel for remote access
- OpenClaw device pairing required for first browser access — approve via `openclaw devices approve <request-id>`
- Tailscale auth key should be removed from `.env` after initial OpenClaw registration for security

## Code Style

### Shell Scripts
- `set -euo pipefail` at the top of every script
- All scripts require `sudo` — they auto-elevate with `exec sudo "$0" "$@"` if not root
- `--help` works without sudo for all scripts
- Quote all variable expansions: `"$VAR"` not `$VAR`
- Validate all user input (VM names: alphanumeric, dashes, and underscores)
- Check for existing config before adding (idempotent)
- Use `shellcheck` — zero warnings required

### VM XML Templates
- UEFI firmware (OVMF) — no legacy BIOS
- VirtIO for disk/network/video
- Include `<channel>` for qemu-guest-agent
- VNC restricted to localhost: `<listen type='address' address='127.0.0.1'/>`
- Include `<rng>` device for entropy

### Documentation
- Follow Diátaxis: tutorials, how-to, reference, explanation
- Write for non-coders: friendly, no jargon without definition
- Use "you" not "we"

## Commit Conventions

Follow [Conventional Commits](https://www.conventionalcommits.org/):

- `feat:` new feature, script, or VM template
- `fix:` bug fix
- `docs:` documentation changes only
- `refactor:` restructure without behavior change
- `chore:` maintenance, updates
