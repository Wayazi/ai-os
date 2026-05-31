# Security Model Reference

The layers of security protecting your AI-OS setup.

## Security Layers (Outside → Inside)

```
Layer 1: Physical Access
  └── Your computer is in your physical control

Layer 2: Host Firewall (UFW)
  └── Denies all incoming connections by default
  └── Only allows Tailscale traffic

Layer 3: Tailscale Authentication
  └── Devices must authenticate with your tailnet
  └── All traffic is WireGuard-encrypted end-to-end
  └── SSH access requires Tailscale authentication

Layer 4: Tailscale ACLs
  └── Control which devices can talk to each other
  └── Can restrict by user, tag, or port

Layer 5: DNS Filtering (Pi-hole)
  └── Blocks ads, trackers, and malware domains
  └── Only accessible from localhost (not LAN)

Layer 6: DNS Validation (Unbound)
  └── Validates DNS responses (DNSSEC)
  └── Prevents DNS spoofing attacks
  └── Queries root servers directly (no ISP)

Layer 7: VM Isolation (KVM/QEMU)
  └── VMs are isolated from the host
  └── SLIRP networking — VMs can't reach host directly
  └── VM disk images are separate files

Layer 8: VM Firewall (UFW in each VM)
  └── Each VM has its own deny-incoming firewall
  └── Only Tailscale traffic allowed

Layer 9: AppArmor (when activated)
  └── Constrains what QEMU processes can do
  └── Requires GRUB parameter + reboot

Layer 10: Systemd Resource Limits
  └── VM slice limits RAM and CPU
  └── Prevents VMs from starving the host
```

## What Each Layer Protects Against

| Threat | Protected By |
|--------|-------------|
| Random internet scanning | UFW (deny incoming) |
| Man-in-the-middle attacks | Tailscale (WireGuard encryption) |
| Unauthorized device access | Tailscale authentication + ACLs |
| Ad/tracker/malware domains | Pi-hole DNS filtering |
| DNS spoofing/poisoning | Unbound DNSSEC validation |
| ISP surveillance of DNS | Unbound queries root servers directly |
| VM escape to host | KVM isolation + SLIRP networking |
| VM resource exhaustion | Systemd vms.slice limits |
| Malicious QEMU behavior | AppArmor (when activated) |

## Secrets Management

| Secret | How Stored | Location |
|--------|-----------|----------|
| Pi-hole password | `env_file` with `umask 077` | `/srv/podman/pihole-unbound/.pihole_secret` |
| Tailscale auth key | Ephemeral, used once | Cloud-init ISO (deleted after use) |
| Windows password | `env_file` with `umask 077` | `/srv/podman/windows/.windows_secret` |
| Windows product key | `env_file` with `umask 077` | `/srv/podman/windows/.windows_secret` |
| Tailscale node key | Managed by Tailscale daemon | `/var/lib/tailscale/` |
| SSH keys | Tailscale SSH (no manual keys) | Managed by Tailscale |
| UFW rules | System config | `/etc/ufw/` |

## What's NOT Exposed

| Service | Port | Access |
|---------|------|--------|
| SSH (host) | 22 | Not running on host |
| Pi-hole DNS | 53 | 127.0.0.1 only |
| Pi-hole web | 80 | 127.0.0.1 only |
| Windows noVNC | 8006 | 127.0.0.1 only |
| Windows RDP | 3389 | 127.0.0.1 only |
| VNC | 5900+ | Localhost only |
| libvirt API | - | Polkit + kvm group only |

## Known Limitations

| Issue | Severity | Mitigation |
|-------|----------|------------|
| Tailscale ACL has `*:*` wildcard | High | Replace with specific rules when API key available |
| AppArmor not yet active | Medium | Reboot to activate GRUB params |
| No VM disk encryption | Low | Use LUKS inside the VM if needed |
| Cloud-init ISO contains auth key | Medium | Use ephemeral keys, delete ISO after use |
| Windows VM uses evaluation keys | Low | Supply your own via `--key` flag |
| Windows VM not in vms.slice | Medium | QEMU configured with RAM_SIZE/CPU_CORES but no Podman-level enforcement |
| VNC has no password | Low | VNC is localhost-only, not network-accessible |
| Ollama install via shell script | Medium | Script downloaded first, then executed |

## Recommended Hardening

1. **Replace Tailscale `*:*` ACL** with specific device-to-device rules
2. **Reboot to activate AppArmor**, then add `<seclabel>` to VM XML
3. **Tag all devices** in Tailscale for per-device access control
4. **Remove stale devices** from Tailscale admin console
5. **Enable key expiry** on non-critical devices
6. **Restrict SSH to non-root** in Tailscale ACLs
