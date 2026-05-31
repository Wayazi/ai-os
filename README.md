# AI-OS

QEMU/KVM virtualization setup for AI workloads on CachyOS/Arch Linux. Clone it, run a script, get a VM.

## Quick Start

```bash
git clone https://github.com/Wayazi/ai-os.git
cd ai-os

# Check your system (read-only, no changes)
./scripts/safe-setup.sh

# Fix anything that's missing
./scripts/safe-setup.sh --fix

# Create your first VM
./scripts/create-vm.sh --name my-vm --type dev
```

That's it. Read the [Getting Started tutorial](docs/tutorials/01-getting-started.md) for the full walkthrough.

## What You Get

| Feature | How |
|---------|-----|
| Linux VMs | QEMU/KVM with UEFI boot |
| Windows VMs | dockur/windows in Podman (automated install) |
| Ad blocking | Pi-hole + Unbound (Podman) |
| Secure remote access | Tailscale (encrypted, no exposed ports) |
| Firewall | UFW (deny incoming, allow Tailscale) |
| AI models | Ollama in VM (CPU-only) |
| AI agents | OpenClaw (Telegram, Discord, WhatsApp) |
| Backups | Snapshot-based VM backup/restore |

## VM Templates

### Linux (libvirt)

| Type | RAM | vCPUs | Disk | Best For |
|------|-----|-------|------|----------|
| dev | 2 GB | 2 | 30 GB | Development |
| ai | 3 GB | 3 | 50 GB | AI/ML workloads |
| server | 2 GB | 2 | 40 GB | Web servers, databases |
| test | 1 GB | 1 | 20 GB | Disposable testing |

```bash
./scripts/create-vm.sh --name ai-vm --type ai
```

### Windows (Podman)

| Version | RAM | Disk | Use Case |
|---------|-----|------|----------|
| Win 11 Pro | 4 GB | 64 GB | Modern testing |
| Win 10 LTSC | 3 GB | 64 GB | Lightweight, stable |
| Server 2022 | 4 GB | 64 GB | Server workloads |

```bash
./scripts/setup-windows.sh --version 11 --ram 4G
```

## Architecture

```
Host (CachyOS)
├── Pi-hole (ad blocking, port 53)
├── Unbound (DNS resolver, port 53530)
├── Tailscale (secure access)
├── QEMU/KVM VMs (SLIRP networking)
│   ├── ai-vm (3GB, Ollama)
│   ├── dev-vm (2GB, dev tools)
│   └── server-vm (2GB, web/DB)
└── Windows VM (Podman + QEMU)
    └── windows (4GB, RDP on 127.0.0.1:3389)
```

Linux VMs use SLIRP networking because Pi-hole occupies port 53. Windows VMs run via dockur/windows in Podman. All access is via Tailscale SSH or RDP — no ports are exposed to the network.

## Scripts

| Script | Purpose |
|--------|---------|
| `safe-setup.sh` | Check/fix KVM setup (main entry point) |
| `create-vm.sh` | Create Linux VMs with `--name`, `--type`, `--memory`, `--vcpus` |
| `setup-windows.sh` | Deploy Windows VM via dockur/windows in Podman |
| `setup-openclaw.sh` | Deploy OpenClaw AI agent via Docker |
| `generate-cloud-init.sh` | Generate seed ISO for automated VM provisioning |
| `backup-vm.sh` | Backup VM disk + config |
| `restore-vm.sh` | Restore VM from backup |
| `setup-pihole.sh` | Deploy Pi-hole + Unbound in Podman |
| `setup-tailscale.sh` | Install and configure Tailscale |
| `setup-firewall.sh` | Configure UFW rules |

## Documentation

| | Section | For |
|---|---------|-----|
| 🎓 | [Tutorials](docs/tutorials/) — Step-by-step for beginners | New users |
| 🔧 | [How-to Guides](docs/how-to/) — Achieve a specific goal | Everyone |
| 🪟 | [Run Windows VM](docs/how-to/run-windows-vm.md) — Test on Windows | Developers |
| 🛡️ | [Harden Your VM](docs/how-to/harden-vm.md) — Secure after install | Everyone |
| 🤖 | [Set Up OpenClaw](docs/how-to/setup-openclaw.md) — Self-hosted AI agent | AI users |
| 📋 | [Reference](docs/reference/) — Commands, configs, specs | Lookups |
| 💡 | [Explanation](docs/explanation/) — Why things work this way | Deep understanding |
| 🐛 | [Troubleshooting](docs/troubleshooting.md) — Fix problems | Everyone |

## Security

- No SSH ports exposed — all access via Tailscale
- UFW deny-incoming firewall
- Pi-hole ad/malware blocking (localhost only)
- Unbound DNS with DNSSEC validation
- VMs isolated behind SLIRP networking
- Resource limits via systemd slices
- AppArmor sandboxing (after reboot)

See [Security Model](docs/reference/security-model.md) for details.

## Using AI Tools

AI-OS works with Claude Code, OpenCode, Cursor, Copilot, and more. The `AGENTS.md` file at the project root gives AI agents context about the project.

```bash
# With Claude Code:
claude "Set up a new dev VM"

# With OpenCode:
opencode "Create an AI VM with Ollama"
```

See [AI Agent Setup Guide](docs/how-to/ai-agent-setup.md) for all tools.

## Requirements

- CachyOS or Arch Linux
- CPU with virtualization support (`lscpu | grep Virtualization`)
- At least 8 GB RAM (12 GB recommended)
- 50 GB free disk space
- Tailscale account (free for personal use)

## License

[MIT](LICENSE)
