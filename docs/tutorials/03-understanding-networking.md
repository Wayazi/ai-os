# Understanding Networking in AI-OS

**What you'll learn**: How your virtual machines connect to the internet and why AI-OS uses a specific networking setup.

**Why it matters**: Understanding the networking helps you troubleshoot when a VM can't reach the internet or when DNS isn't working. It also helps you understand the security model.

**Time needed**: 10 minutes (reading only — no commands to run)

---

## The Big Picture

Think of networking like a hotel:

```
Your Computer (the hotel)
├── Main system (the lobby)
│   ├── Pi-hole (the receptionist who screens calls)
│   └── Unbound (the phone directory)
├── VM 1 (a hotel room)
└── VM 2 (another hotel room)
```

Each VM is like a hotel room — it has its own phone line (network connection), but all calls go through the receptionist (Pi-hole) first.

## How a VM Reaches the Internet

When a VM needs to visit a website, here's what happens:

```
1. VM wants to visit "github.com"
   ↓
2. VM asks the SLIRP network (built-in QEMU networking)
   "Hey, where is github.com?"
   ↓
3. SLIRP forwards the question to Pi-hole on the host
   "Someone's asking about github.com"
   ↓
4. Pi-hole checks its block list
   "Is github.com blocked? No? OK, let me look it up."
   ↓
5. Pi-hole asks Unbound (the DNS resolver)
   "What's the IP address for github.com?"
   ↓
6. Unbound asks the root DNS servers on the internet
   "What's the IP address for github.com?"
   ↓
7. Unbound gets the answer: "140.82.121.4"
   ↓
8. Pi-hole gives the answer back to the VM
   "github.com is at 140.82.121.4"
   ↓
9. VM connects to 140.82.121.4
```

This whole process happens in milliseconds.

## Why This Setup?

### Why Not Use Regular Networking (Bridges)?

Most virtualization setups use a "bridge" — it connects VMs directly to your local network, like giving each VM its own direct phone line.

**AI-OS doesn't use bridges because**:

Pi-hole already uses port 53 on your computer (that's the DNS port). If libvirt creates a bridge, it starts its own DNS service on port 53 — which conflicts with Pi-hole. Two programs can't use the same port.

Instead, AI-OS uses **SLIRP** (QEMU's built-in networking). SLIRP works like a hotel switchboard — the VM doesn't have a direct line, but the switchboard forwards calls on its behalf.

| Feature | Bridge | SLIRP |
|---------|--------|-------|
| VM gets its own IP | Yes | No (shares host IP) |
| Other devices see VM | Yes | No |
| DNS port 53 conflict | Yes (broken) | No (works) |
| Setup complexity | High | Zero |
| Download speed | Fast | Slow (~2 MB/s) |
| VM-to-VM networking | Direct | Needs Tailscale |

### Why Pi-hole?

Pi-hole is an ad blocker that works at the network level. It blocks ads and trackers before they even reach your VM. Think of it as a spam filter for your internet connection.

Benefits:
- Blocks ads in every app on every VM (not just browsers)
- Blocks known malware domains
- Shows you what domains each VM is connecting to
- Uses very little RAM (~100 MB)

### Why Unbound?

Unbound is a DNS resolver — it translates website names (like "github.com") into IP addresses. It does this by asking the root DNS servers directly, instead of trusting your ISP's DNS.

Benefits:
- Privacy: your ISP can't see which websites you visit
- Security: validates DNS responses (DNSSEC)
- Speed: caches responses for faster lookups

### Why Tailscale?

SLIRP networking doesn't give VMs their own IP addresses. That means you can't connect to a VM from another device — unless you use Tailscale.

Tailscale creates a secure, private network between all your devices. Each VM gets its own Tailscale IP (like `100.x.x.x`) that you can connect to from anywhere.

## The DNS Chain (Reference)

```
VM
  → 10.0.2.3 (SLIRP default DNS)
    → 127.0.0.1:53 (Pi-hole on host)
      → 127.0.0.1:53530 (Unbound on host)
        → Root DNS servers (internet)
```

If any link in this chain breaks, your VM won't be able to resolve website names. The VM will think the internet is down, even though the connection works — it just can't find anything by name.

## Quick Troubleshooting

**VM can't reach the internet?**

1. Check if Pi-hole is running: `podman ps` (should show `pihole` container)
2. Check if Unbound is running: `podman ps` (should show `unbound` container)
3. Inside the VM, test DNS: `nslookup github.com`
4. If DNS fails but ping works by IP: Pi-hole or Unbound is down
5. If ping fails entirely: SLIRP networking issue, restart the VM

**VM internet is very slow?**

SLIRP networking has a speed limit of about 2 MB/s for downloads. This is normal. For large downloads (like AI models), start the download and be patient.

## Where to Go Next

- [Why SLIRP Networking?](../explanation/why-slirp-networking.md) — deeper technical explanation
- [DNS Resolution Chain](../explanation/dns-resolution-chain.md) — how DNS works in detail
- [Set up Pi-hole](../how-to/setup-pi-hole.md) — install and configure Pi-hole + Unbound
- [Configure Tailscale](../how-to/configure-tailscale.md) — secure remote access
