# AI-OS Networking

VM networking configuration using SLIRP (user-mode), Pi-hole + Unbound in Podman,
and Tailscale for secure access.

> **Pi-hole and Unbound are already running on this system.** The sections below
> describe the existing setup for reference. Do NOT restart or reconfigure them
> unless troubleshooting a specific issue.

## Current Network Architecture

```
┌─────────────────────────────────────────────────────────────┐
│ Host (CachyOS) - 100.100.122.92                             │
│                                                              │
│  ┌─────────────────────┐    ┌────────────────────────────┐  │
│  │ Pi-hole (Podman)    │    │ Unbound (Podman)           │  │
│  │ --network host      │    │ --network host             │  │
│  │ 0.0.0.0:53          │───►│ 127.0.0.1:53530           │  │
│  │ Upstream: 53530     │    │ Recursive resolver         │  │
│  └─────────────────────┘    └────────────────────────────┘  │
│                                                              │
│  ┌─────────────────────┐    ┌────────────────────────────┐  │
│  │ Tailscale           │    │ QEMU/KVM VMs               │  │
│  │ 100.100.122.92      │    │                            │  │
│  │ Exit node: yes      │    │  ┌──────────┐              │  │
│  └─────────┬───────────┘    │  │ VM1      │              │  │
│            │                 │  │ SLIRP    │              │  │
│            │                 │  │ 10.0.2.15│              │  │
│            │                 │  │ TS:100.x │              │  │
│            │                 │  └──────────┘              │  │
│            │                 └────────────────────────────┘  │
└────────────┼─────────────────────────────────────────────────┘
             │
        Internet
```

### DNS Resolution Chain

```
VM → SLIRP DNS (10.0.2.3) → Host Pi-hole (:53) → Unbound (:53530) → Root Servers
```

## Pi-hole + Unbound Setup (Podman)

Pi-hole and Unbound run as Podman containers using `--network host` mode.
This means they share the host's network namespace directly.

### Current Configuration

**Pi-hole container:**

```bash
podman ps --filter name=pihole
```

Key environment variables (from `podman inspect pihole`):

| Variable | Value | Purpose |
|----------|-------|---------|
| `FTLCONF_dns_listeningMode` | `ALL` | Binds to all interfaces (0.0.0.0:53) |
| `PIHOLE_DNS_` | `127.0.0.1#53530` | Upstream DNS = Unbound |
| `DNSSEC` | `true` | DNSSEC validation enabled |
| `FTLCONF_webserver_api_password` | (set) | Web interface password |

**Unbound container:**

```bash
podman ps --filter name=unbound
```

| Setting | Value |
|---------|-------|
| Image | `docker.io/mvance/unbound:latest` |
| Network | `--network host` |
| Listen | `127.0.0.1:53530` (TCP + UDP) |
| Health | `healthy` |

### Restarting Pi-hole or Unbound

```bash
podman restart pihole
podman restart unbound
```

### Viewing Pi-hole Logs

```bash
podman logs pihole --tail 50
```

### Accessing Pi-hole Web Interface

Open `http://127.0.0.1/admin` in your browser.

### Port 53 Conflict with libvirt

Pi-hole binds to `0.0.0.0:53`. If you enable libvirt's default NAT network, it
starts its own dnsmasq that also tries to bind port 53, causing a conflict.

**Solutions** (pick one):

1. **Don't enable libvirt default network** (recommended) — use SLIRP instead
2. **Change Pi-hole listening mode** to bind only to specific interfaces:

```bash
podman exec pihole pihole-FTL --config dns.listeningMode BIND
podman exec pihole pihole-FTL --config dns.bindAddress 127.0.0.1,192.168.1.X
```

Replace `192.168.1.X` with your host's LAN IP. This prevents Pi-hole from
binding to `virbr0` and conflicting with libvirt's dnsmasq.

3. **Disable DNS in libvirt's network** by adding `port=0` to dnsmasq options
   in the network XML.

### If You Must Use libvirt NAT Network

If you need libvirt's NAT network (e.g., for bridge networking), disable its DNS:

```bash
sudo virsh net-edit default
```

Add `dnsmasq:options` to disable DNS:

```xml
<network dnsmasq:options xmlns:dnsmasq='http://libvirt.org/schemas/network/dnsmasq/1.0'>
  <name>default</name>
  <forward mode='nat'/>
  <bridge name='virbr0' stp='on' delay='0'/>
  <ip address='192.168.122.1' netmask='255.255.255.0'>
    <dhcp>
      <range start='192.168.122.2' end='192.168.122.254'/>
    </dhcp>
  </ip>
  <dnsmasq:options>
    <dnsmasq:option value='port=0'/>
  </dnsmasq:options>
</network>
```

Then restart the network:

```bash
sudo virsh net-destroy default
sudo virsh net-start default
```

## Why SLIRP Networking?

AI-OS uses **QEMU user-mode networking (SLIRP)** instead of libvirt's default NAT bridge.

**Reasons:**

1. **Pi-hole Conflict**: libvirt's default network uses dnsmasq on port 53,
   which conflicts with Pi-hole
2. **No Bridge Required**: No need to configure network bridges
3. **Zero Root for Network**: No root privileges needed for network setup
4. **Host Independence**: VMs don't depend on host network configuration changes
5. **Works on WiFi**: Bridge networking doesn't work with WiFi; SLIRP does

**SLIRP Limitations:**

| Limitation | Detail |
|------------|--------|
| No inbound connections | Host cannot reach VM services by default |
| IPv4 only for hostfwd | Port forwarding only supports IPv4 |
| Performance overhead | Userspace TCP/IP stack is slower than bridge |
| No ICMP | Guest cannot ping external hosts |
| No multicast | Broadcast/multicast not supported |

## How SLIRP Works

```
┌─────────────────────────────────────────────┐
│ Host (CachyOS)                              │
│                                             │
│  ┌──────────────┐     ┌──────────────────┐  │
│  │ Pi-hole      │     │ QEMU Process     │  │
│  │ 0.0.0.0:53   │     │                  │  │
│  └──────────────┘     │  ┌────────────┐  │  │
│                       │  │ VM         │  │  │
│  ┌──────────────┐     │  │ 10.0.2.15  │  │  │
│  │ Tailscale    │     │  │ GW:10.0.2.2│  │  │
│  │ 100.x.x.x    │◄────┼──┤ TS:100.x.x │  │  │
│  └──────────────┘     │  │ DNS:10.0.2.3│  │  │
│                       │  └────────────┘  │  │
│                       └──────────────────┘  │
└─────────────────────────────────────────────┘
```

### VM Network Details

| Setting | Value |
|---------|-------|
| VM IP | 10.0.2.15 (default) |
| Gateway | 10.0.2.2 (host) |
| DNS | 10.0.2.3 (SLIRP DNS proxy → host Pi-hole) |
| DHCP | Automatic (10.0.2.x) |

The VM sees the SLIRP stack as its network. Outbound connections work.
Inbound requires port forwarding or Tailscale.

## Creating VMs with SLIRP

### Using virt-install

```bash
virt-install \
  --name my-vm \
  --memory 2048 \
  --vcpus 2 \
  --disk path=/var/lib/libvirt/images/my-vm.qcow2,size=30 \
  --os-variant ubuntu24.04 \
  --network user \
  --graphics spice
```

The key is `--network user` which enables SLIRP.

### Using virt-manager GUI

1. Create new VM
2. At "Choose virtualization method", select "Customize configuration before install"
3. In NIC settings, set "Network source" to "Usermode"

### Using AI-OS create-vm.sh

```bash
./scripts/create-vm.sh --name dev-server --type dev
```

This script already uses SLIRP by default.

## Port Forwarding (Optional)

With Tailscale installed in VMs, you typically **don't need port forwarding**.
Reserve it for initial Tailscale setup or emergency access only.

### Emergency SSH Access

```bash
virt-install \
  --name my-vm \
  --network user,hostfwd=tcp:127.0.0.1:60022-:22 \
  ...
```

Connect from host:

```bash
ssh user@127.0.0.1 -p 60022
```

> **Security**: Bind `hostfwd` to `127.0.0.1` only (not `0.0.0.0`) to prevent
> LAN access to the forwarded port.

### Multiple Port Forwards

```bash
--network user,hostfwd=tcp:127.0.0.1:60022-:22,hostfwd=tcp:127.0.0.1:8080-:80
```

### In libvirt XML

```xml
<interface type='user'>
  <model type='virtio'/>
  <portForward proto='tcp'>
    <range start='22' to='2222'/>
  </portForward>
</interface>
```

## Tailscale for Secure Access

Tailscale provides secure, authenticated access to VMs without exposing any ports.

### Install Tailscale in VM

**Ubuntu/Debian:**

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo systemctl enable --now tailscaled
sudo tailscale up
```

**Arch Linux:**

```bash
sudo pacman -S tailscale
sudo systemctl enable --now tailscaled
sudo tailscale up
```

**Important**: The `tun` kernel module must be available in the VM. Most Linux
kernels include it by default. If not:

```bash
sudo modprobe tun
```

### Authenticate VM

When you run `tailscale up`, it prints a URL. Visit that URL to authenticate the VM.

Or use an auth key for automated provisioning:

```bash
sudo tailscale up --authkey tskey-auth-xxxxx
```

### Tailscale SSH (Recommended)

Tailscale SSH eliminates the need for SSH key management. It uses WireGuard keys
for authentication and Tailscale ACLs for authorization.

**Enable on the VM:**

```bash
sudo tailscale set --ssh
```

**Connect from any tailnet device:**

```bash
ssh user@my-vm
ssh user@100.100.122.xxx
```

**Configure in Tailscale ACL** (admin console → Access Controls):

```json
{
  "ssh": [
    {
      "action": "accept",
      "src": ["autogroup:member"],
      "dst": ["autogroup:self"],
      "users": ["autogroup:nonroot", "root"]
    }
  ]
}
```

### Access VM via Tailscale

Once connected, the VM gets a Tailscale IP (100.x.x.x). Access it from any
device on your tailnet:

```bash
ssh user@100.100.122.xxx

ssh user@my-vm.tail254b19.ts.net
```

### Tagging VMs

Tag VMs for ACL-based access control:

```bash
sudo tailscale up --advertise-tags=tag:vm
```

Approve the tag in the Tailscale admin console.

### Disabling Key Expiry

For server VMs that run unattended, disable key expiry in the Tailscale admin
console: Machines → find the VM → menu → "Disable key expiry".

## DNS Configuration

### VM Uses Host's Pi-hole (Automatic)

SLIRP's DNS proxy (10.0.2.3) forwards DNS queries to the host. The host resolves
them via Pi-hole. So VMs automatically use Pi-hole for DNS — no manual configuration
needed.

**Verify in VM:**

```bash
cat /etc/resolv.conf
nslookup google.com
```

### Tailscale Split DNS to Pi-hole

For VMs on Tailscale that want to explicitly use Pi-hole for DNS (including
ad-blocking and local domain resolution):

1. Go to Tailscale admin console → DNS
2. Add nameserver: Pi-hole's Tailscale IP (`100.100.122.92`)
3. Optionally restrict to your internal domain (e.g., `home.lan`)
4. Enable "Override DNS servers" to force all VM DNS through Pi-hole

This ensures VM DNS queries go through the WireGuard tunnel to Pi-hole,
benefiting from ad-blocking and local DNS records.

### DNS Rebinding Protection

If Pi-hole blocks responses containing private IP addresses, disable DNS
rebinding protection for your internal domain:

Pi-hole web interface → Settings → DNS → uncheck "Never forward non-FQDNs"

## Network Performance

SLIRP has overhead compared to bridge networking. For most use cases it's acceptable.

### Optimization Tips

1. **Use virtio NIC**: Always use `model type='virtio'` in VM config
2. **Enable multiqueue**: Add `<driver queues='4'/>` to NIC config
3. **Use passt**: Modern replacement for SLIRP with better performance

### Using passt (Alternative to SLIRP)

passt provides better performance, full IPv6 support, and no ICMP limitations:

```bash
sudo pacman -S passt
```

**With libvirt XML:**

```xml
<interface type='user'>
  <backend type='passt'/>
  <model type='virtio'/>
</interface>
```

**With QEMU directly:**

```bash
# Terminal 1: Start passt
passt -f -u -U /tmp/passt_1.socket

# Terminal 2: Start QEMU with passt
qemu-system-x86_64 \
  -netdev stream,id=net0,addr.type=unix,addr.path=/tmp/passt_1.socket \
  -device virtio-net-pci,netdev=net0 \
  ...
```

**passt vs SLIRP comparison:**

| Feature | SLIRP | passt |
|---------|-------|-------|
| Root required | No | No |
| IPv6 | Partial | Full |
| ICMP | No | Yes |
| Inbound from host | hostfwd only | Yes |
| Inbound from LAN | No | Yes |
| Performance | Low | Good |
| Setup complexity | Zero | Low |

## Network Architecture (Complete)

```
┌──────────────────────────────────────────────────────────────┐
│                       Internet                               │
└──────────────────────────┬───────────────────────────────────┘
                           │
┌──────────────────────────┼───────────────────────────────────┐
│ Host (CachyOS)           │                                   │
│                          │                                   │
│  ┌───────────────────────┴──────────────────┐                │
│  │ Network Interface (wlan0/eth0)           │                │
│  └───────────────────────┬──────────────────┘                │
│                          │                                   │
│  ┌───────────────────────┴──────────────────┐                │
│  │ Tailscale (100.100.122.92)               │                │
│  │ Exit node: advertised                    │                │
│  └───────────────────────┬──────────────────┘                │
│                          │                                   │
│  ┌───────────────────────┴──────────────────┐                │
│  │ Pi-hole DNS (0.0.0.0:53)                 │                │
│  │ Upstream → Unbound (127.0.0.1:53530)     │                │
│  └──────────────────────────────────────────┘                │
│                                                              │
│  ┌──────────────────────────────────────────────────────┐    │
│  │ QEMU/KVM VMs                                         │    │
│  │                                                      │    │
│  │  ┌─────────┐  ┌─────────┐  ┌─────────┐              │    │
│  │  │ VM 1    │  │ VM 2    │  │ VM 3    │              │    │
│  │  │ SLIRP   │  │ SLIRP   │  │ SLIRP   │              │    │
│  │  │10.0.2.15│  │10.0.2.15│  │10.0.2.15│              │    │
│  │  │         │  │         │  │         │              │    │
│  │  │Tailscale│  │Tailscale│  │Tailscale│              │    │
│  │  │100.x.x.x│  │100.x.x.y│  │100.x.x.z│              │    │
│  │  └─────────┘  └─────────┘  └─────────┘              │    │
│  └──────────────────────────────────────────────────────┘    │
│                                                              │
└──────────────────────────────────────────────────────────────┘

Access patterns:
  Host → VM:        tailscale ssh user@vm1
  VM → Internet:    SLIRP NAT → Host → Internet
  VM → Pi-hole DNS: SLIRP DNS (10.0.2.3) → Host Pi-hole (:53)
  Remote → VM:      tailscale ssh user@vm1 (from any tailnet device)
```

## Security Considerations

### No Exposed Ports

VMs using SLIRP don't have ports exposed to the local network. Access is only via:

1. **Tailscale**: Secure, authenticated access from tailnet devices
2. **Host port forwarding**: Explicitly configured, bound to 127.0.0.1 only

### Firewall

No additional firewall rules needed for SLIRP VMs. Host UFW rules don't affect
VM traffic (handled by QEMU process internally).

### Isolation

Each VM runs its own SLIRP instance. VMs cannot directly communicate unless:

1. Both are on your Tailscale network
2. You configure port forwarding between them

## Troubleshooting

### VM Has No Internet

```bash
ip addr
ip route
cat /etc/resolv.conf
ping 10.0.2.2
```

### Can't Access VM from Host

SLIRP VMs can't be accessed directly from host IP. Use:

1. Tailscale IP (recommended)
2. Port forwarding (`hostfwd`) bound to 127.0.0.1
3. SPICE/VNC console (`virt-viewer my-vm`)

### Tailscale Not Working in VM

```bash
sudo systemctl status tailscaled
sudo tailscale status
sudo tailscale debug
lsmod | grep tun
```

If `tun` module is missing:

```bash
sudo modprobe tun
```

### Pi-hole Not Resolving for VMs

```bash
podman ps --filter name=pihole
podman logs pihole --tail 20
ss -lnp '( sport = 53 )'
```

Ensure Pi-hole container is running and port 53 is bound.

### Unbound Not Responding

```bash
podman ps --filter name=unbound
podman logs unbound --tail 20
ss -lnp '( sport = 53530 )'
```

## Next Steps

Proceed to [04-vm-creation.md](04-vm-creation.md) to create your first VM.
