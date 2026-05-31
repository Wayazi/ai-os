# Network Architecture Reference

How all the networking pieces fit together.

## Network Topology

```
┌─────────────────────────────────────────────┐
│                   HOST                       │
│  (CachyOS, 12GB RAM, Intel i7-8550U)        │
│                                              │
│  ┌─────────┐  ┌─────────┐  ┌─────────────┐ │
│  │ Pi-hole │  │ Unbound │  │  Tailscale   │ │
│  │  :53    │──│  :53530 │  │  :41641/udp  │ │
│  └────┬────┘  └─────────┘  └──────┬───────┘ │
│       │                            │         │
│  ┌────┴────────────────────────────┴──────┐  │
│  │           UFW Firewall                  │  │
│  │  • Deny all incoming                   │  │
│  │  • Allow tailscale0                    │  │
│  │  • Allow Pi-hole on 127.0.0.1 only    │  │
│  └────────────────────────────────────────┘  │
│                                              │
│  ┌──────────┐  ┌──────────┐  ┌───────────┐ │
│  │ libvirtd │  │  VMs     │  │ Podman    │ │
│  │ (QEMU)   │  │ (KVM)    │  │ Windows   │ │
│  └─────┬────┘  └────┬─────┘  └─────┬─────┘ │
│        │            │              │         │
└────────┼────────────┼──────────────┼─────────┘
         │            │
    SLIRP network     │
    (10.0.2.0/24)    │
         │            │
┌────────┴────────────┴────────────────────────┐
│                    VM                          │
│                                                │
│  ┌──────────┐  ┌──────────┐  ┌─────────────┐ │
│  │ NIC      │  │ Tailscale│  │  UFW         │ │
│  │ 10.0.2.15│  │ 100.x.x.x│  │  deny incoming│ │
│  └──────────┘  └──────────┘  └─────────────┘ │
│                                                │
│  DNS: 10.0.2.3 → host Pi-hole → Unbound       │
│  Gateway: 10.0.2.2 → host SLIRP               │
└────────────────────────────────────────────────┘
```

## DNS Resolution Chain

```
Application in VM
    │
    ▼
/etc/resolv.conf → 10.0.2.3 (SLIRP DNS)
    │
    ▼
Host Pi-hole (127.0.0.1:53)
    │
    ├── Blocked? → Return 0.0.0.0 (ad/tracker blocked)
    │
    └── Not blocked?
         │
         ▼
    Unbound (127.0.0.1:53530)
         │
         ▼
    Root DNS servers (internet)
         │
         ▼
    Authoritative DNS (github.com, etc.)
         │
         ▼
    Response cached by Unbound + Pi-hole
```

## Port Map

| Port | Protocol | Service | Access |
|------|----------|---------|--------|
| 53 | TCP/UDP | Pi-hole DNS | 127.0.0.1 only |
| 80 | TCP | Pi-hole web | 127.0.0.1 only |
| 53530 | TCP/UDP | Unbound DNS | 127.0.0.1 only |
| 41641 | UDP | Tailscale WireGuard | Any (required) |
| - | - | Tailscale SSH | tailscale0 only |
| 8006 | TCP | Windows noVNC | 127.0.0.1 only |
| 3389 | TCP/UDP | Windows RDP | 127.0.0.1 only |
| 22 | TCP | SSH | tailscale0 only |

## SLIRP Network Details

SLIRP is QEMU's built-in user-mode networking:

| Property | Value |
|----------|-------|
| VM IP | 10.0.2.15 |
| Gateway | 10.0.2.2 |
| DNS | 10.0.2.3 (forwards to host) |
| DHCP | Built-in (automatic) |
| Speed | ~2 MB/s download |
| VM-to-VM | Not possible directly |
| Host-to-VM | Not possible directly |

For VM-to-VM and host-to-VM communication, use Tailscale.

## Windows VM Network

The Windows VM uses Docker bridge networking inside Podman (not SLIRP):

| Property | Value |
|----------|-------|
| Ports | 8006 (noVNC), 3389 (RDP) |
| Binding | 127.0.0.1 only (not on LAN) |
| DNS | Uses host DNS via container bridge |
| Remote access | Install Tailscale inside Windows |

```
Host browser
    → 127.0.0.1:8006 (noVNC web viewer)
    → Podman port mapping
        → Windows VM display

Remote device
    → Tailscale encrypted tunnel
        → Windows Tailscale daemon
            → Windows RDP (3389)
```

## Tailscale Network

| Property | Value |
|----------|-------|
| IP range | 100.64.0.0/10 (CGNAT range) |
| Protocol | WireGuard (encrypted) |
| Coordination | Tailscale control server |
| DNS | MagicDNS (*.ts.net) |
| SSH | Built-in (no sshd config needed) |
| Exit nodes | Supported |

## Firewall Rules (Host)

```
DEFAULT:
  Incoming: DENY
  Outgoing: ALLOW

RULES:
  41641/udp     ALLOW IN    Anywhere         # Tailscale WireGuard
  Anywhere      ALLOW IN    on tailscale0     # Tailscale traffic
  22/tcp        ALLOW IN    on tailscale0     # SSH via Tailscale
  53/tcp        ALLOW IN    127.0.0.1         # Pi-hole DNS (localhost)
  80/tcp        ALLOW IN    127.0.0.1         # Pi-hole web (localhost)
  443/tcp       ALLOW IN    127.0.0.1         # HTTPS (localhost, future use)
  # Windows VM ports (8006, 3389) are bound to 127.0.0.1 in compose file
  # No UFW rules needed — loopback traffic is allowed by default
```
