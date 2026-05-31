# Security Layers Explained

Why AI-OS uses multiple layers of security and how they work together.

## Defense in Depth

The core principle: **no single security measure is enough**. If one layer fails, the next one catches the threat. This is called "defense in depth" — like a castle with a moat, walls, and a keep.

```
Internet
  │
  ▼
┌──────────────┐
│  Layer 1:    │  UFW Firewall
│  Gatekeeper  │  Denies everything by default
└──────┬───────┘
       │
┌──────▼───────┐
│  Layer 2:    │  Tailscale Authentication
│  ID Check    │  Only authenticated devices enter
└──────┬───────┘
       │
┌──────▼───────┐
│  Layer 3:    │  Tailscale Encryption
│  Encrypted   │  All traffic is WireGuard-encrypted
│  Tunnel      │
└──────┬───────┘
       │
┌──────▼───────┐
│  Layer 4:    │  DNS Filtering
│  Content     │  Pi-hole blocks malicious domains
│  Filter      │
└──────┬───────┘
       │
┌──────▼───────┐
│  Layer 5:    │  VM Isolation
│  Containment │  KVM keeps VMs separate from host
└──────┬───────┘
       │
┌──────▼───────┐
│  Layer 6:    │  Resource Limits
│  Safety Net  │  vms.slice prevents resource exhaustion
└──────┬───────┘
       │
┌──────▼───────┐
│  Layer 7:    │  AppArmor
│  Sandbox     │  Constrains QEMU process capabilities
└──────────────┘
```

## Layer 1: UFW Firewall

**What it does**: Blocks all incoming connections unless explicitly allowed.

**Why it matters**: Without a firewall, any program on any computer can try to connect to your machine. With UFW in "deny incoming" mode, only the connections you've approved can get through.

**What's allowed**:
- Tailscale WireGuard (port 41641/udp) — needed for Tailscale to work
- All traffic on the `tailscale0` interface — once authenticated, Tailscale traffic flows freely
- Pi-hole DNS (53/tcp+udp) and web UI (80/tcp) on 127.0.0.1 only — your ad blocker works but isn't exposed to the network
- Port 443/tcp on 127.0.0.1 — allowed for future HTTPS use (reverse proxy), but Pi-hole itself only uses HTTP on port 80

**What's blocked**:
- Everything else — SSH from the internet, file sharing, remote desktop, etc.

**What happens if it fails**: If UFW is disabled, your computer is visible to the local network. Pi-hole's web interface, DNS service, and any running VM services could be accessed by anyone on the same network.

## Layer 2: Tailscale Authentication

**What it does**: Only devices that have authenticated with your Tailscale account can communicate.

**Why it matters**: Even if the firewall allowed traffic, Tailscale won't route it unless the device is authenticated. This is like a keycard system — you need the right card to enter.

**How it works**:
1. Each device authenticates with Tailscale's coordination server
2. The server distributes encryption keys to authenticated devices
3. Devices establish direct WireGuard tunnels to each other
4. Unauthenticated devices can't even see the tunnel

**What happens if it fails**: If someone gets your Tailscale credentials, they can add their device to your network. Mitigated by using ACLs to limit what each device can access.

## Layer 3: WireGuard Encryption

**What it does**: All Tailscale traffic is encrypted end-to-end using WireGuard.

**Why it matters**: Even on public WiFi, no one can read or modify your VM traffic. The encryption is handled by the kernel — it's fast and audited.

**What happens if it fails**: WireGuard is considered unbreakable with current technology. If a quantum computer could break it, Tailscale would need to update their protocol.

## Layer 4: Pi-hole DNS Filtering

**What it does**: Blocks DNS queries for known ad, tracker, and malware domains.

**Why it matters**: Even if an attacker tricks you into visiting a malicious website, Pi-hole may block the DNS resolution. The site simply won't load.

**Limitations**: Pi-hole only blocks DNS queries. If an attacker uses an IP address directly (instead of a domain name), Pi-hole can't block it. This is why it's one layer, not the only layer.

## Layer 5: VM Isolation (KVM)

**What it does**: VMs are completely isolated from the host. A compromised VM can't access the host's files, memory, or devices.

**Why it matters**: If someone breaks into your VM (e.g., a vulnerability in a web server), they're trapped inside the VM. They can't escape to the host.

**SLIRP adds extra isolation**: With SLIRP networking, the VM can't even directly reach the host. It can only make outgoing connections through SLIRP's translation layer. There's no path from VM to host.

**What happens if it fails**: VM escapes (breaking out of KVM) are extremely rare but theoretically possible. AppArmor (Layer 7) provides an additional constraint.

## Layer 6: Resource Limits (vms.slice)

**What it does**: Limits all VMs to a maximum amount of RAM and CPU.

**Why it matters**: If a VM goes haywire (memory leak, infinite loop, crypto mining malware), it can't consume all the host's resources. The host stays responsive enough to shut down the VM.

**How it works**:
- `MemoryMax`: Hard limit — VMs are killed if they exceed this
- `MemoryHigh`: Soft limit — VMs are throttled if they exceed this
- `CPUQuota`: Limits total CPU time for all VMs

## Layer 7: AppArmor

**What it does**: Restricts what the QEMU process can do on the host — which files it can access, which system calls it can make.

**Why it matters**: Even if a VM escape occurs, AppArmor limits the damage. The compromised QEMU process can only do what AppArmor allows.

**Current status**: AppArmor is configured but needs a reboot to activate. After reboot, add `<seclabel type='dynamic' model='apparmor'/>` to VM XML.

## The Weakest Link

Currently, the weakest link in the security chain is:

1. **Tailscale ACL `*:*` wildcard** — allows all devices to access all other devices on the tailnet. Should be replaced with specific rules.
2. **AppArmor not active** — needs a reboot.
3. **Stale devices** — old devices on the tailnet that could be compromised.

These are documented in [Security Model Reference](../reference/security-model.md) with recommended fixes.
