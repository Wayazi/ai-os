# AI-OS Security

Security hardening for QEMU/KVM virtualization and VMs.

## Host Security

### User Permissions

**Never run VMs as root.** Use proper user/group permissions:

```bash
groups $(whoami)
```

Should include `kvm`, `libvirt`, `wheel`.

### libvirt Configuration

Edit `/etc/libvirt/qemu.conf`:

```ini
group = "kvm"
```

### Polkit Rules

For password-less VM management, create `/etc/polkit-1/rules.d/50-libvirt.rules`:

```javascript
polkit.addRule(function(action, subject) {
    if (action.id == "org.libvirt.unix.manage" &&
        subject.isInGroup("libvirt")) {
            return polkit.Result.YES;
    }
});
```

### File Permissions

```bash
sudo chown $USER:libvirt /var/lib/libvirt/images/*.qcow2
sudo chmod 660 /var/lib/libvirt/images/*.qcow2
sudo chmod 600 /etc/libvirt/qemu/*.xml
```

### Network Isolation

AI-OS uses SLIRP networking which provides automatic isolation:

- VMs are behind NAT
- No incoming connections from host network
- No dnsmasq port 53 conflict with Pi-hole

## VM Security

### SecureBoot

Enable SecureBoot for VMs with UEFI:

```xml
<os firmware='efi'>
  <type arch='x86_64' machine='pc-q35'>hvm</type>
  <boot dev='hd'/>
  <loader secure='yes'/>
</os>
```

### Tailscale SSH (Recommended Access Method)

Enable Tailscale SSH on each VM for zero-trust, key-less access:

```bash
sudo tailscale set --ssh
```

This eliminates the need to:
- Distribute SSH keys
- Expose SSH ports
- Manage `authorized_keys` files

### VM Firewall (Ubuntu)

```bash
sudo apt install ufw
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow in on tailscale0
sudo ufw allow in from 100.64.0.0/10
sudo ufw enable
```

### Encrypted VM Disks

During Ubuntu installation, choose "Use LVM with encryption" for LUKS encryption.

### Seccomp Sandbox

Add to VM XML for additional syscall filtering:

```xml
<seclabel type='dynamic' model='seccomp'/>
```

## Host Firewall (UFW)

### Rules for Pi-hole + Tailscale + KVM

```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing

# Tailscale
sudo ufw allow in on tailscale0
sudo ufw allow 41641/udp

# Pi-hole DNS (from LAN and Tailscale)
sudo ufw allow in from 192.168.0.0/16 to any port 53 proto tcp
sudo ufw allow in from 192.168.0.0/16 to any port 53 proto udp
sudo ufw allow in from 100.64.0.0/10 to any port 53 proto tcp
sudo ufw allow in from 100.64.0.0/10 to any port 53 proto udp

# Pi-hole DHCP (if using Pi-hole as DHCP server)
sudo ufw allow in from 192.168.0.0/16 to any port 67 proto udp

# Pi-hole web interface (from LAN only)
sudo ufw allow in from 192.168.0.0/16 to any port 80 proto tcp

# SSH (from Tailscale only — not from LAN)
sudo ufw allow in on tailscale0 to any port 22

sudo ufw enable
```

### Forwarding Rules for VMs

If using libvirt NAT network (not default, but if needed):

```bash
sudo ufw route allow from 192.168.122.0/24
```

Enable IP forwarding in `/etc/ufw/sysctl.conf`:

```
net/ipv4/ip_forward=1
net/ipv6/conf/all/forwarding=1
```

### UFW and Podman

Podman containers using `--network host` share the host's network namespace.
Pi-hole and Unbound are already accessible because they bind to host ports.
No additional UFW rules are needed for Podman itself.

If using Podman with bridge networks in the future, allow the container subnet:

```bash
sudo ufw allow in from 10.88.0.0/16
```

## Tailscale Access Control

### ACLs (Tailnet Policy File)

Configure in Tailscale admin console → Access Controls:

```json
{
  "grants": [
    {
      "src": ["group:admins"],
      "dst": ["tag:vm"],
      "ip": ["*"]
    }
  ],
  "ssh": [
    {
      "action": "accept",
      "src": ["group:admins"],
      "dst": ["tag:vm"],
      "users": ["root", "autogroup:nonroot"]
    },
    {
      "action": "check",
      "checkPeriod": "8h",
      "src": ["autogroup:member"],
      "dst": ["tag:vm"],
      "users": ["autogroup:nonroot"]
    }
  ],
  "tagOwners": {
    "tag:vm": ["group:admins"]
  }
}
```

### Tag VMs

```bash
sudo tailscale up --advertise-tags=tag:vm
```

Approve the tag in the admin console.

### Tailnet Lock

Enable Tailnet Lock to prevent unauthorized node key additions:

```bash
tailscale lock
```

## Podman Security

### Pi-hole Container Security

The Pi-hole container runs with `--network host`, which means it has full
access to the host's network stack. This is necessary for DNS on port 53 and
DHCP, but comes with security implications.

**Best practices:**

1. Keep the Pi-hole image updated: `podman pull docker.io/pihole/pihole:latest`
2. Restrict the web interface password
3. Don't expose the Pi-hole web interface to the internet
4. Use Tailscale ACLs to restrict DNS access if needed

### Unbound Container Security

Unbound runs on `127.0.0.1:53530` only (localhost). It's not accessible from
the network, which is secure by default.

## Resource Limits

### Systemd Slices for VMs

Create `/etc/systemd/system/vms.slice`:

```ini
[Unit]
Description=Virtual Machine Slice

[Slice]
MemoryMax=6G
MemoryHigh=5G
CPUQuota=300%
```

This prevents VMs from consuming more than 6 GB RAM (leaving 6 GB for host — a
safety margin from the 7-8 GB theoretically available) and 300% CPU (3 cores).

### Memory Limits per VM

```xml
<memory unit='GiB'>3</memory>
<currentMemory unit='GiB'>3</currentMemory>
<memtune>
  <hard_limit unit='GiB'>3</hard_limit>
  <soft_limit unit='GiB'>2</soft_limit>
</memtune>
```

## Audit Logging

### Enable Audit for libvirt

```bash
sudo bash -c 'cat > /etc/audit/rules.d/libvirt.rules << EOF
-w /etc/libvirt/ -p wa -k libvirt_config
-w /var/lib/libvirt/images/ -p wa -k libvirt_images
-w /etc/libvirt/qemu/ -p wa -k libvirt_qemu
EOF'

sudo systemctl restart auditd
```

## Security Checklist

### Host Level

- [ ] User in kvm and libvirt groups
- [ ] VMs run as non-root user
- [ ] `/etc/libvirt/qemu.conf` has `group = "kvm"`
- [ ] UFW enabled with Pi-hole + Tailscale rules
- [ ] Tailscale configured for remote access
- [ ] No SSH ports exposed to internet
- [ ] Pi-hole DNS active with ad-blocking
- [ ] Audit logging enabled
- [ ] Podman containers running with minimal privileges

### VM Level

- [ ] UEFI boot with SecureBoot
- [ ] VM firewall configured (Tailscale only)
- [ ] Tailscale SSH enabled
- [ ] qemu-guest-agent installed
- [ ] Disk encryption (if sensitive data)
- [ ] Regular security updates
- [ ] Minimal installed packages

### Network Level

- [ ] SLIRP networking (no bridge)
- [ ] Tailscale for all access
- [ ] No exposed ports on host for VMs
- [ ] DNS through Pi-hole
- [ ] UFW forwarding rules configured (if using NAT)

## Next Steps

Proceed to [08-backup-restore.md](08-backup-restore.md) for VM backup procedures.
