# AI-OS: QEMU/KVM Virtualization Setup

A reproducible, documented virtualization setup for AI workloads and development environments on CachyOS/Arch Linux.

## System Profile

| Component | Details |
|-----------|---------|
| CPU | Intel Core i7-8550U (4 cores / 8 threads) |
| RAM | 12 GB DDR4 |
| GPU | Intel UHD 620 (iGPU) + AMD Radeon R7 M260 Mobile (dGPU) |
| Storage | 233 GB NVMe SSD |
| OS | CachyOS Linux |
| Bootloader | GRUB |

## Architecture

```
Host (CachyOS)
├── Pi-hole DNS (Podman, 0.0.0.0:53)
├── Unbound DNS (Podman, 127.0.0.1:53530)
├── Tailscale (exit node, 100.100.122.92)
└── QEMU/KVM VMs (SLIRP networking)
    ├── dev-vm (2GB RAM, 2 vCPUs)
    ├── ai-vm (3GB RAM, 3 vCPUs, CPU-only ML)
    ├── server-vm (2GB RAM, 2 vCPUs)
    └── test-vm (1GB RAM, 1 vCPU)
```

### DNS Resolution Chain

```
VM → SLIRP DNS (10.0.2.3) → Pi-hole (:53) → Unbound (:53530) → Root Servers
```

## VM Networking

Due to Pi-hole occupying port 53, VMs use **QEMU user-mode networking (SLIRP)**:
- No libvirt network bridge needed (avoids dnsmasq port 53 conflict)
- VMs get NAT internet access via 10.0.2.2
- Tailscale installed inside each VM for secure access
- No SSH ports exposed to internet

## VM Templates

| Type | RAM | vCPUs | Disk | Use Case |
|------|-----|-------|------|----------|
| dev | 2 GB | 2 | 30 GB | Development environment |
| ai | 3 GB | 3 | 50 GB | AI/ML workloads (CPU-only) |
| server | 2 GB | 2 | 40 GB | Web servers, databases |
| test | 1 GB | 1 | 20 GB | Disposable testing |

## Quick Start

```bash
# 1. Install KVM packages
sudo pacman -S --needed qemu-full libvirt virt-manager virt-install edk2-ovmf swtpm

# 2. Add user to groups
sudo usermod -aG kvm,libvirt $USER

# 3. Fix KVM group permission
# Edit /etc/libvirt/qemu.conf: group = "kvm"

# 4. Configure firewall backend
echo 'firewall_backend = "iptables"' | sudo tee -a /etc/libvirt/network.conf

# 5. Enable services
sudo systemctl enable --now libvirtd
sudo systemctl enable libvirt-guests

# 6. Verify
virt-host-validate qemu

# 7. Create a VM
./scripts/create-vm.sh --name dev-server --type dev

# 8. Access via Tailscale (after installing Tailscale in VM)
ssh user@<vm-tailscale-ip>
```

## Directory Structure

```
ai-os/
├── README.md                  # This file
├── docs/
│   ├── 01-prerequisites.md    # Hardware requirements and BIOS settings
│   ├── 02-installation.md     # KVM/libvirt installation
│   ├── 03-networking.md       # SLIRP, Pi-hole, Unbound, Tailscale
│   ├── 04-vm-creation.md      # Creating and managing VMs
│   ├── 05-vm-templates.md     # VM XML template customization
│   ├── 06-gpu-passthrough.md  # GPU passthrough (experimental on this hardware)
│   ├── 07-security.md         # UFW, Tailscale ACLs, VM hardening
│   ├── 08-backup-restore.md   # VM backup and restore
│   ├── 09-troubleshooting.md  # Common issues and fixes
│   ├── 10-quick-reference.md  # Command cheat sheet
│   └── 11-ai-ml-workloads.md  # AI/ML workloads (Ollama, llama.cpp, Docker)
├── scripts/
│   ├── setup-kvm.sh           # Install KVM packages
│   ├── create-vm.sh           # VM creation helper
│   └── backup-vm.sh           # VM backup script
├── vm-templates/              # VM XML templates
│   └── dev-vm.xml
└── inventory/
    └── vms.md                 # VM inventory
```

## Security Model

- **No SSH exposed** — All access via Tailscale
- **Pi-hole DNS** — Network-wide ad blocking (Podman container)
- **Unbound DNS** — DNSSEC-validating recursive resolver (Podman container)
- **UFW firewall** — Restrictive rules, only Tailscale ports open
- **SLIRP networking** — VMs isolated behind NAT, no bridge
- **Tailscale SSH** — Zero-trust, key-less SSH access

## Prerequisites

- CachyOS/Arch Linux
- KVM support (`lscpu | grep Virtualization`)
- User in `kvm` and `libvirt` groups
- Tailscale account for VM access
- Pi-hole + Unbound running in Podman (or install via docs)

## Installation

Follow the step-by-step guides in `docs/`:

1. [01-prerequisites.md](docs/01-prerequisites.md) — Check hardware
2. [02-installation.md](docs/02-installation.md) — Install KVM
3. [03-networking.md](docs/03-networking.md) — Configure networking
4. [04-vm-creation.md](docs/04-vm-creation.md) — Create VMs
5. [11-ai-ml-workloads.md](docs/11-ai-ml-workloads.md) — Run AI models

## License

MIT
