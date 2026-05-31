# Why SLIRP Networking?

A deep dive into why AI-OS uses SLIRP instead of the more common bridge networking.

## The Short Answer

Pi-hole needs port 53. A libvirt bridge also needs port 53. Two things can't use the same port. So SLIRP is used instead, which doesn't need port 53.

## The Long Answer

### What is Bridge Networking?

Bridge networking connects VMs directly to your local network, like plugging them into the same WiFi router your computer uses. Each VM gets its own IP address (like `192.168.1.105`).

```
Your Router (192.168.1.1)
    ├── Your Computer (192.168.1.100)
    ├── VM 1 (192.168.1.101)     ← Its own IP
    └── VM 2 (192.168.1.102)     ← Its own IP
```

This is the most common VM networking setup. It's fast, flexible, and lets other devices on your network talk directly to VMs.

### The Problem: Port 53

When you create a libvirt bridge, it starts a DNS service (dnsmasq) on port 53 to provide DNS resolution to VMs.

But Pi-hole also uses port 53 — it's a DNS server. That's the whole point.

```
Port 53 is occupied:
  Pi-hole:  "I'm listening on port 53 for DNS queries"
  libvirt:  "I also need port 53 for VM DNS"
  Result:   CONFLICT — only one can use it
```

When both try to start, one of them fails. Usually Pi-hole fails, which means your host loses DNS resolution and can't reach the internet.

### What is SLIRP?

SLIRP is QEMU's built-in user-mode networking. It's a software network stack that runs entirely inside QEMU — no extra services, no port conflicts.

```
Your Computer
    └── QEMU process
            └── SLIRP (built-in, no port 53 needed)
                    └── VM (10.0.2.15)
```

The VM gets a private IP (10.0.2.15) that only exists inside QEMU. SLIRP translates the VM's network requests and forwards them through the host's network connection.

### Trade-offs

| | Bridge | SLIRP |
|---|--------|-------|
| **Setup** | Complex (create bridge, configure routes) | Zero (built into QEMU) |
| **Speed** | Fast (near-native) | Slow (~2 MB/s downloads) |
| **VM has own IP** | Yes | No (shares host IP) |
| **Host can reach VM** | Yes (direct) | No (need Tailscale) |
| **VM can reach host** | Yes (direct) | Limited (10.0.2.2 gateway) |
| **Other devices see VM** | Yes | No |
| **Port 53 conflict** | YES (broken with Pi-hole) | No conflict |
| **VM-to-VM networking** | Direct | Needs Tailscale |
| **mDNS/Bonjour** | Works | Doesn't work |

### Why the Trade-offs Are Acceptable

**Slow downloads**: AI models are downloaded once and cached. The 2 MB/s speed is annoying but not a dealbreaker.

**No direct host access**: Tailscale is used instead. It's actually more secure — no open ports on the host.

**No VM-to-VM**: Tailscale connects VMs securely across networks, which is better than direct networking anyway.

**No mDNS**: It's not needed. Tailscale's MagicDNS provides hostname resolution.

### Alternatives Considered

| Alternative | Why Not |
|-------------|---------|
| **Run Pi-hole on a different port** | Breaks DNS for all VMs (they expect port 53) |
| **Disable libvirt's dnsmasq** | Possible but fragile — libvirt recreates it |
| **Use a different DNS port for VMs** | Requires manual DNS config in every VM |
| **Run Pi-hole in a VM, not on host** | Loses ad-blocking for all VMs if that VM is down |
| **Use macvtap instead of bridge** | Still needs libvirt's network, still conflicts |

### Could This Change in the Future?

If Pi-hole is removed from the host (moved to a dedicated VM or removed entirely), bridge networking becomes possible. But for the current architecture, SLIRP is the right choice.
