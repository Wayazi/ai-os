# AI-OS Troubleshooting

Common issues and solutions for QEMU/KVM virtualization.

## VM Won't Start

### Check VM Status

```bash
virsh domstate my-vm
virsh start my-vm 2>&1
sudo journalctl -u libvirtd -n 50
cat /var/log/libvirt/qemu/my-vm.log
```

### Common Causes

**Permission Denied on Disk:**

```bash
ls -la /var/lib/libvirt/images/my-vm.qcow2
sudo chown $USER:libvirt /var/lib/libvirt/images/my-vm.qcow2
chmod 660 /var/lib/libvirt/images/my-vm.qcow2
```

Also check `/etc/libvirt/qemu.conf` has `group = "kvm"`.

**Missing Disk File:**

```bash
ls -la /var/lib/libvirt/images/my-vm.qcow2
virsh edit my-vm
```

**Not Enough Memory:**

```bash
free -h
virsh setmem my-vm 1G --config
```

With 12 GB total, keep at least 4 GB for the host.

**UEFI NVRAM Missing:**

If you see errors about missing NVRAM files for UEFI VMs:

```bash
sudo mkdir -p /var/lib/libvirt/qemu/nvram
```

## Pi-hole Port 53 Conflict

### Symptom

libvirt's default network fails to start, or Pi-hole stops working after enabling
libvirt NAT networking.

### Diagnosis

```bash
sudo ss -lnp '( sport = 53 )'
```

If both `pihole-FTL` and `dnsmasq` are listed, there's a conflict.

### Solution

1. **Best**: Don't use libvirt NAT network. Use SLIRP instead (`--network user`)
2. Disable DNS in libvirt's network XML (add `port=0` to dnsmasq options)
3. Change Pi-hole listening mode: `podman exec pihole pihole-FTL --config dns.listeningMode BIND`

### If libvirt Default Network Was Accidentally Enabled

```bash
sudo virsh net-autostart --disable default
sudo virsh net-destroy default
```

## No Network Connectivity

### SLIRP Network Issues

```bash
ip addr
ip route
ping 10.0.2.2
cat /etc/resolv.conf
nslookup google.com
```

**Fix:**

```bash
# Find the network interface name
ip link show

# Restart networking (Ubuntu 24.04 uses netplan)
sudo netplan apply

# Or manually request DHCP on the interface
sudo dhclient <interface-name>
```

### Host Can't Reach VM

SLIRP VMs aren't directly reachable from host IP. Use:

1. Tailscale IP (recommended)
2. Port forwarding (`hostfwd`) bound to 127.0.0.1
3. Serial console (`virsh console my-vm`)

## GPU Passthrough Issues

### AMD Mobile GPU Not Initializing

**Symptom**: VM starts but GPU shows no output, or `lspci` inside VM shows
the GPU but drivers fail to load.

**Causes and Fixes:**

1. **No UEFI GOP ROM**: Check with `rom-parser` — if no "type 3 (EFI)", the GPU
   doesn't support OVMF passthrough. Try loading a custom vBIOS via `<rom file='...'>`.

2. **IOMMU groups shared on laptop**: Check groups with the IOMMU script. If the
   GPU shares a group with unrelated devices, passthrough won't work without ACS
   override.

3. **VFIO not binding**: Verify `vfio-pci` is the driver in use:
   ```bash
   lspci -nnk -d 1002:
   ```

### Error 43 (NVIDIA)

1. Add `<kvm><hidden state='on'/></kvm>` to features
2. Add `<vendor_id state='on' value='randomid'/>` in hyperv
3. Use `host-passthrough` CPU mode

### AMD Reset Bug

**Symptom**: After VM shutdown, GPU is unusable. Next VM start fails.

**Fix:**

```bash
yay -S vendor-reset-dkms-git
```

Add to `/etc/modules-load.d/vendor-reset.conf`:

```
vendor-reset
```

If still failing, only a host reboot recovers the GPU.

### No Display on Passed-Through GPU

1. Connect monitor directly to the passed-through GPU
2. Verify VFIO driver is loaded
3. Check vBIOS UEFI compatibility
4. Try Looking Glass for remote display

### IOMMU Groups Shared

1. Enable ACS in BIOS (if available — rare on laptops)
2. Use ACS override kernel parameter (last resort):
   ```
   pcie_acs_override=downstream,multifunction
   ```

## edk2-ovmf Boot Bug

**Symptom**: After updating `edk2-ovmf` to 202505+, Linux VMs using GRUB
(Ubuntu, Debian, Fedora) fail to boot with a page fault.

**Workarounds:**

1. Downgrade: `sudo pacman -U /var/cache/pacman/pkg/edk2-ovmf-202411*`
2. Add to IgnorePkg in `/etc/pacman.conf`: `IgnorePkg = edk2-ovmf`
3. Install `edk2-ovmf-fedora` from AUR and use its firmware path

## Podman Container Issues

### Pi-hole Not Responding

```bash
podman ps --filter name=pihole
podman logs pihole --tail 50
podman restart pihole
ss -lnp '( sport = 53 )'
```

### Unbound Not Responding

```bash
podman ps --filter name=unbound
podman logs unbound --tail 50
podman restart unbound
ss -lnp '( sport = 53530 )'
```

### Pi-hole Can't Reach Unbound

```bash
podman exec pihole ping -c 3 127.0.0.1
podman exec pihole nslookup google.com 127.0.0.1#53530
```

Both containers use `--network host`, so they communicate over localhost.

## Tailscale Issues in VM

### Can't Connect to Tailscale

```bash
sudo systemctl status tailscaled
sudo tailscale status
lsmod | grep tun
```

If `tun` is missing:

```bash
sudo modprobe tun
```

### VM Not Visible on Tailnet

```bash
sudo tailscale up --advertise-tags=tag:vm
tailscale status
```

Check the Tailscale admin console for pending node approval.

## Performance Problems

### Slow VM Performance

```bash
virsh dumpxml my-vm | grep "domain type"
virsh dumpxml my-vm | grep "cpu mode"
```

Should show `<domain type='kvm'>` and `host-passthrough`.

**Fixes:**

1. Use VirtIO for disk and network
2. Set `cache='none' io='native'` for disk
3. Pin vCPUs to physical cores
4. Ensure enough free RAM on host

### High Host CPU Usage

```bash
ps aux | grep qemu
top -p $(pgrep -f "qemu.*my-vm")
```

**Fixes:**

1. Reduce vCPUs
2. Check for runaway processes in VM
3. Use CPU pinning to prevent host starvation

### Slow Disk I/O

```bash
sudo apt install fio   # In VM
fio --name=test --filename=/tmp/test --size=1G --rw=randrw --bs=4k --direct=1 --numjobs=4 --time_based --runtime=30
```

**Fixes:**

1. Use `cache='none' io='native'`
2. Add IO threads
3. Use raw disk format instead of qcow2 for AI/ML workloads

## VM Stuck/Hung

### Force Stop VM

```bash
virsh shutdown my-vm
sleep 30
virsh destroy my-vm
```

### VM Won't Shutdown

```bash
virsh qemu-agent-command my-vm '{"execute":"guest-ping"}'
virsh qemu-monitor-command my-vm --hmp "quit"
```

## Libvirt Issues

### Can't Connect to libvirtd

```bash
sudo systemctl status libvirtd
ls -la /var/run/libvirt/libvirt-sock
virsh -c qemu:///system version
```

**Fixes:**

```bash
sudo systemctl restart libvirtd
groups $USER
```

### Permission Denied on /dev/kvm

```bash
ls -la /dev/kvm
sudo usermod -aG kvm $USER
```

Verify `/etc/libvirt/qemu.conf` has `group = "kvm"` (not a numeric ID).

## Log Locations

| Log | Location |
|-----|----------|
| libvirtd | `journalctl -u libvirtd` |
| VM log | `/var/log/libvirt/qemu/<vm-name>.log` |
| Pi-hole | `podman logs pihole` |
| Unbound | `podman logs unbound` |
| Tailscale | `journalctl -u tailscaled` |
| dmesg | `sudo dmesg` |
| Audit | `/var/log/audit/audit.log` |

## Debug Mode

### Enable Verbose Logging

Edit `/etc/libvirt/libvirtd.conf`:

```
log_level = 1
log_outputs = "1:file:/var/log/libvirt/libvirtd.log"
```

```bash
sudo systemctl restart libvirtd
```

### Debug VM Startup

```bash
/usr/bin/qemu-system-x86_64 \
  -name test-vm \
  -m 2048 \
  -enable-kvm \
  -cpu host \
  -drive file=/var/lib/libvirt/images/test.qcow2,format=qcow2 \
  -netdev user,id=net0 \
  -device virtio-net-pci,netdev=net0
```

## Useful Debug Commands

```bash
virsh list --all
virsh dominfo my-vm
virsh domblklist my-vm
virsh domiflist my-vm
virsh dommemstat my-vm
virsh vcpuinfo my-vm
virsh domblkstat my-vm vda
virsh domifstat my-vm vnet0
```

## Next Steps

Proceed to [10-quick-reference.md](10-quick-reference.md) for command cheat sheet.
