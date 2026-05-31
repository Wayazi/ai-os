# Architecture Overview

How all the pieces of AI-OS fit together.

## The Big Picture

AI-OS turns a single CachyOS computer into a platform that can run multiple isolated virtual machines. Each VM is like a separate computer living inside your main one.

```
┌──────────────────────────────────────────────┐
│                YOUR COMPUTER                  │
│                (The Host)                     │
│                                              │
│  Services that always run:                   │
│  ┌──────────┐ ┌──────────┐ ┌──────────────┐ │
│  │ Pi-hole  │ │ Unbound  │ │  Tailscale   │ │
│  │ Ad block │ │ DNS      │ │  VPN mesh    │ │
│  └──────────┘ └──────────┘ └──────────────┘ │
│                                              │
│  Virtualization layer:                       │
│  ┌──────────────────────────────────────┐    │
│  │         libvirt / QEMU / KVM         │    │
│  │  ┌─────────┐ ┌─────────┐ ┌────────┐ │    │
│  │  │  ai-vm  │ │ dev-vm  │ │server  │ │    │
│  │  │ 3GB RAM │ │ 2GB RAM │ │2GB RAM │ │    │
│  │  │ Ollama  │ │ dev     │ │web/DB  │ │    │
│  │  └─────────┘ └─────────┘ └────────┘ │    │
│  └──────────────────────────────────────┘    │
│                                              │
│  Windows VM (Podman):                        │
│  ┌──────────────────────────────────────┐    │
│  │     dockur/windows (QEMU in Podman)  │    │
│  │  ┌──────────────────────────────────┐│    │
│  │  │  Windows 11   │ 4GB RAM, 26GB   ││    │
│  │  │  noVNC + RDP  │ testing/Windows ││    │
│  │  └──────────────────────────────────┘│    │
│  └──────────────────────────────────────┘    │
│                                              │
│  Protection:                                 │
│  ┌──────────┐ ┌──────────┐ ┌──────────────┐ │
│  │   UFW    │ │ AppArmor │ │ vms.slice    │ │
│  │ Firewall │ │ Sandboxing│ │ RAM/CPU limit│ │
│  └──────────┘ └──────────┘ └──────────────┘ │
└──────────────────────────────────────────────┘
```

## The Three Layers

### Layer 1: Host Services (Always Running)

These services run directly on your main computer and provide shared infrastructure:

- **Pi-hole** — Blocks ads and malware domains for all VMs. Think of it as a bouncer at the door of the internet.
- **Unbound** — Resolves DNS queries by asking root servers directly. Think of it as a phone book that goes straight to the source.
- **Tailscale** — Creates a secure private network between all your devices. Think of it as a private tunnel that only your devices can use.

### Layer 2: Virtualization (QEMU/KVM/libvirt)

These programs create and run virtual machines:

- **KVM** — The Linux kernel feature that makes virtualization fast (near-native speed)
- **QEMU** — The program that actually runs the VMs (CPU emulation, devices)
- **libvirt** — The manager that controls QEMU (start, stop, configure VMs)
- **virt-manager** — A graphical interface for libvirt (point and click)

### Layer 3: Security (UFW/AppArmor/Resource Limits)

These protect the host from VMs and the outside world:

- **UFW** — Firewall that blocks all incoming connections except Tailscale
- **AppArmor** — Constrains what QEMU processes can do (limits damage if a VM is compromised)
- **vms.slice** — Systemd unit that limits total RAM and CPU for all VMs

## How VMs Get Internet Access

```
VM application
    → VM network interface (10.0.2.15)
        → SLIRP (QEMU built-in networking, 10.0.2.0/24)
            → Host network interface
                → Internet
```

SLIRP acts as a translator — the VM sends network requests, and SLIRP forwards them as if they came from the host. The VM doesn't have its own IP address on your local network.

This is different from a "bridge" setup where VMs get their own IP address. SLIRP is used because Pi-hole needs port 53, and a bridge would conflict.

## How You Access VMs

```
Your laptop (anywhere)
    → Tailscale encrypted tunnel
        → Host Tailscale daemon
            → VM Tailscale daemon
                → VM SSH server
```

No ports are exposed on the host or VMs. All access goes through Tailscale's encrypted WireGuard tunnel.

## How DNS Works

```
VM asks "What's the IP for github.com?"
    → SLIRP forwards to 10.0.2.3 (host)
        → Pi-hole checks block list
            → If blocked: returns 0.0.0.0
            → If allowed: asks Unbound
                → Unbound asks root DNS servers
                    → Returns the real IP
```

This chain is critical — if Pi-hole or Unbound stops, VMs lose DNS resolution. They'll think the internet is down even though connectivity works.

## Resource Management

Your host has ~12 GB RAM. Here's how it's divided:

```
┌─────────────────────────────────────────┐
│ 12 GB Total RAM                         │
│                                         │
│ ┌──────────────────┐ ┌───────────────┐  │
│ │ Host + Services  │ │ VMs (max 8GB) │  │
│ │ ~4 GB            │ │               │  │
│ │                  │ │ • ai-vm: 3GB  │  │
│ │ • Desktop: ~1GB  │ │ • dev-vm: 2GB │  │
│ │ • Pi-hole: ~0.1GB│ │ • server: 2GB │  │
│ │ • Unbound: ~0.05GB│ │              │  │
│ │ • Tailscale: ~0.05GB│              │  │
│ │ • System: ~2GB   │ │               │  │
│ └──────────────────┘ └───────────────┘  │
└─────────────────────────────────────────┘
```

The `vms.slice` systemd unit enforces this limit. If VMs try to use more than their allocation, the kernel throttles them before they can crash the host.

## Why This Architecture

| Decision | Reason |
|----------|--------|
| SLIRP not bridge | Pi-hole needs port 53 — bridge would conflict |
| Tailscale not SSH | No ports exposed, encrypted, works from anywhere |
| Pi-hole + Unbound | Ad blocking + DNS privacy for all VMs |
| UEFI not BIOS | Modern, secure boot support, required for Windows 11 |
| VirtIO devices | Near-native performance for disk and network |
| CPU-only ML | Hardware doesn't support viable GPU passthrough |
| Podman not Docker | Daemonless containers; currently rootful for device access (/dev/kvm) |
