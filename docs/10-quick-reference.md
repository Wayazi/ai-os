# AI-OS Quick Reference

Command cheat sheet for QEMU/KVM virtualization on CachyOS.

## VM Lifecycle

### Start/Stop

```bash
virsh start <vm>              # Start VM
virsh shutdown <vm>           # Graceful shutdown
virsh reboot <vm>             # Reboot VM
virsh destroy <vm>            # Force power off
virsh reset <vm>              # Reset VM
virsh suspend <vm>            # Pause VM
virsh resume <vm>             # Resume paused VM
virsh autostart <vm>          # Auto-start on boot
```

### List VMs

```bash
virsh list                    # Running VMs
virsh list --all              # All VMs
virsh list --state-running    # Running only
virsh list --state-shutoff    # Stopped only
```

## VM Creation

### Quick Create

```bash
./scripts/create-vm.sh --name my-vm --type dev

virt-install \
  --name my-vm \
  --memory 2048 \
  --vcpus 2 \
  --disk path=/var/lib/libvirt/images/my-vm.qcow2,size=30 \
  --os-variant ubuntu24.04 \
  --network user \
  --graphics spice \
  --boot uefi \
  --cdrom ~/ISOs/ubuntu-24.04-live-server-amd64.iso
```

### Import Existing Disk

```bash
virt-install \
  --name my-vm \
  --memory 2048 \
  --vcpus 2 \
  --disk path=/path/to/disk.qcow2 \
  --import \
  --network user
```

## VM Management

### Configuration

```bash
virsh edit <vm>               # Edit VM XML
virsh dumpxml <vm>            # Show VM config
virsh define <file.xml>       # Define VM from XML
virsh undefine <vm> --nvram   # Remove VM (use --nvram for UEFI)
```

### Resource Modification

```bash
virsh setmem <vm> 4G --config        # Set memory
virsh setvcpus <vm> 4 --config       # Set vCPUs
virsh domblklist <vm>                # List disks
```

### Console Access

```bash
virsh console <vm>            # Serial console (Ctrl+] to exit)
virt-viewer <vm>              # SPICE/VNC viewer
ssh user@<vm-tailscale-ip>    # SSH via Tailscale
```

## Disk Operations

### Create/Info

```bash
qemu-img create -f qcow2 disk.qcow2 30G
qemu-img info disk.qcow2
qemu-img check disk.qcow2
qemu-img snapshot -l disk.qcow2
```

### Resize/Convert

```bash
qemu-img resize disk.qcow2 50G
qemu-img convert -O qcow2 raw.img converted.qcow2
qemu-img convert -c -O qcow2 disk.qcow2 compressed.qcow2
```

## Snapshots

```bash
virsh snapshot-create-as <vm> --name snap1
virsh snapshot-list <vm>
virsh snapshot-revert <vm> --snapshotname snap1
virsh snapshot-delete <vm> --snapshotname snap1
```

## Networking

### SLIRP (User Mode)

```bash
--network user                                           # Basic SLIRP
--network user,hostfwd=tcp:127.0.0.1:2222-:22           # SSH forwarding
--network user,hostfwd=tcp:127.0.0.1:8080-:80           # HTTP forwarding
```

### Tailscale (In VM)

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
sudo tailscale set --ssh              # Enable Tailscale SSH
tailscale status
tailscale ip
```

## GPU Passthrough

### Check IOMMU

```bash
sudo dmesg | grep -i iommu
ls /sys/kernel/iommu_groups/

for g in /sys/kernel/iommu_groups/*; do
    echo "Group ${g##*/}:"
    for d in $g/devices/*; do
        echo -e "\t$(lspci -nn -s ${d##*/})"
    done
done
```

### VFIO Status

```bash
lspci -nnk -d 10de:    # NVIDIA
lspci -nnk -d 1002:    # AMD
```

## Podman (Pi-hole / Unbound)

```bash
podman ps                              # List running containers
podman ps -a                           # All containers (including stopped)
podman restart pihole                  # Restart Pi-hole
podman restart unbound                 # Restart Unbound
podman logs pihole --tail 50           # View Pi-hole logs
podman logs unbound --tail 50          # View Unbound logs
podman inspect pihole                  # Inspect Pi-hole config
podman exec pihole pihole-FTL --config dns.listeningMode  # Check listening mode
```

## Monitoring

### VM Stats

```bash
virsh dominfo <vm>
virsh dommemstat <vm>
virsh vcpuinfo <vm>
virsh domblkstat <vm> vda
virsh domifstat <vm> vnet0
```

### Host Stats

```bash
virsh nodeinfo
virsh nodememstats
virt-top
```

## Storage Pools

```bash
virsh pool-list
virsh pool-info default
virsh pool-start default
virsh pool-autostart default
virsh pool-refresh default
```

## Logs

```bash
journalctl -u libvirtd                # libvirtd logs
journalctl -u tailscaled              # Tailscale logs
cat /var/log/libvirt/qemu/<vm>.log    # VM logs
podman logs pihole                    # Pi-hole logs
podman logs unbound                   # Unbound logs
sudo dmesg | grep -i kvm              # KVM messages
sudo dmesg | grep -i vfio             # VFIO messages
```

## OS Variants

```bash
osinfo-query os | grep ubuntu
osinfo-query os | grep debian
osinfo-query os | grep arch
```

| OS | Variant |
|----|---------|
| Ubuntu 24.04 | `ubuntu24.04` |
| Ubuntu 22.04 | `ubuntu22.04` |
| Debian 12 | `debian12` |
| Arch Linux | `archlinux` |
| Windows 11 | `win11` |

## VM Templates (12 GB Host)

| Type | RAM | vCPUs | Disk |
|------|-----|-------|------|
| dev | 2 GB | 2 | 30 GB |
| ai | 3 GB | 3 | 50 GB |
| server | 2 GB | 2 | 40 GB |
| test | 1 GB | 1 | 20 GB |

## File Locations

| Item | Location |
|------|----------|
| VM configs | `/etc/libvirt/qemu/` |
| Disk images | `/var/lib/libvirt/images/` |
| VM logs | `/var/log/libvirt/qemu/` |
| UEFI firmware | `/usr/share/edk2/x64/OVMF_CODE.4m.fd` |
| UEFI vars template | `/usr/share/edk2/x64/OVMF_VARS.4m.fd` |
| UEFI NVRAM | `/var/lib/libvirt/qemu/nvram/` |
| libvirt config | `/etc/libvirt/` |
| QEMU config | `/etc/libvirt/qemu.conf` |
| Network config | `/etc/libvirt/network.conf` |

## Environment Variables

```bash
export LIBVIRT_DEFAULT_URI='qemu:///system'
```

## Useful Aliases

Add to `~/.bashrc` or `~/.zshrc`:

```bash
alias vms='virsh list --all'
alias vmsr='virsh list --state-running'
alias vmc='virsh console'
alias vme='virsh edit'
alias vmd='virsh dumpxml'
alias vmon='virsh start'
alias vmoff='virsh shutdown'
alias vmkill='virsh destroy'
alias vminfo='virsh dominfo'
alias vmdisk='virsh domblklist'
alias vmnet='virsh domiflist'

alias pihole-log='podman logs pihole --tail 50'
alias pihole-restart='podman restart pihole'
alias unbound-restart='podman restart unbound'
```

## Related Documentation

- [01-prerequisites.md](01-prerequisites.md) - Hardware requirements
- [02-installation.md](02-installation.md) - Installation guide
- [03-networking.md](03-networking.md) - Network configuration
- [04-vm-creation.md](04-vm-creation.md) - Creating VMs
- [05-vm-templates.md](05-vm-templates.md) - Template customization
- [06-gpu-passthrough.md](06-gpu-passthrough.md) - GPU configuration
- [07-security.md](07-security.md) - Security hardening
- [08-backup-restore.md](08-backup-restore.md) - Backup procedures
- [09-troubleshooting.md](09-troubleshooting.md) - Issue resolution
- [11-ai-ml-workloads.md](11-ai-ml-workloads.md) - AI/ML workloads
