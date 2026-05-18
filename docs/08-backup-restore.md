# AI-OS Backup and Restore

VM backup and restore procedures for AI-OS.

## Storage Considerations

With a 233 GB NVMe SSD, backup space is limited. Strategy:

- Keep only 1-2 VMs on disk at a time
- Archive unused VMs to external storage
- Use compressed qcow2 for backups
- Rotate backups aggressively (keep last 2-3 only)

## Backup Overview

| Type | Description | Use Case |
|------|-------------|----------|
| Full Backup | Complete disk image | Disaster recovery |
| Snapshot | Point-in-time state | Quick rollback before changes |
| Configuration | VM XML definition | Recreating VMs |
| Container Config | Pi-hole/Unbound Podman configs | Restoring DNS infrastructure |

## Quick Backup (Snapshot)

### Internal Snapshot

Stored within the qcow2 file:

```bash
virsh snapshot-create-as --domain my-vm --name "pre-upgrade" --description "Before system upgrade"
virsh snapshot-list my-vm
virsh snapshot-revert my-vm --snapshotname pre-upgrade
virsh snapshot-delete my-vm --snapshotname pre-upgrade
```

> **Warning**: Internal snapshots can degrade performance over time and don't work
> well with large disks. Use external snapshots for production VMs.

### External Snapshot (Recommended)

Creates a new overlay file, preserving original:

```bash
virsh snapshot-create-as \
  --domain my-vm \
  --name "backup-$(date +%Y%m%d)" \
  --disk-only \
  --diskspec vda,snapshot=external,file=/var/lib/libvirt/images/my-vm-snap.qcow2 \
  --atomic
```

## Full Disk Backup

### Offline Backup (VM Stopped)

```bash
virsh shutdown my-vm
virsh domstate my-vm

# Copy and compress
qemu-img convert -O qcow2 -c /var/lib/libvirt/images/my-vm.qcow2 /backup/my-vm-$(date +%Y%m%d).qcow2

virsh start my-vm
```

### Live Backup with External Snapshot

```bash
# 1. Create external snapshot (VM keeps running)
virsh snapshot-create-as \
  --domain my-vm \
  --name "live-backup" \
  --disk-only \
  --diskspec vda,snapshot=external,file=/var/lib/libvirt/images/my-vm-overlay.qcow2 \
  --atomic \
  --quiesce

# 2. Backup the frozen original disk
rsync -avhW --progress /var/lib/libvirt/images/my-vm.qcow2 /backup/my-vm-$(date +%Y%m%d).qcow2

# 3. Merge overlay back into original (pivot)
virsh blockcommit my-vm vda --active --verbose --pivot

# 4. Cleanup
rm /var/lib/libvirt/images/my-vm-overlay.qcow2
virsh snapshot-delete my-vm --snapshotname live-backup --metadata
```

## Configuration Backup

### VM Definition Backup

```bash
virsh dumpxml my-vm > /backup/my-vm.xml
```

### Backup All VMs

```bash
for vm in $(virsh list --name); do
  virsh dumpxml $vm > /backup/${vm}.xml
done
```

### Pi-hole and Unbound Backup

Since Pi-hole and Unbound run in Podman containers, back up their configuration:

```bash
# Pi-hole configuration and data
podman exec pihole tar czf - /etc/pihole /etc/dnsmasq.d > /backup/pihole-config-$(date +%Y%m%d).tar.gz

# Or copy the Pi-hole config directory directly
podman cp pihole:/etc/pihole /backup/pihole-etc-$(date +%Y%m%d)

# Unbound configuration
podman cp unbound:/opt/unbound/etc/unbound /backup/unbound-etc-$(date +%Y%m%d)
```

### Tailscale State

```bash
# Tailscale state is in /var/lib/tailscale
sudo tar czf /backup/tailscale-$(date +%Y%m%d).tar.gz /var/lib/tailscale
```

### Complete Backup Script

```bash
#!/bin/bash
BACKUP_DIR=${1:-/backup}
DATE=$(date +%Y%m%d-%H%M%S)

mkdir -p "$BACKUP_DIR"

echo "=== AI-OS Backup $DATE ==="

# VM configurations
echo "Backing up VM configurations..."
for vm in $(virsh list --name --all); do
  virsh dumpxml "$vm" > "$BACKUP_DIR/${vm}-${DATE}.xml"
  echo "  Saved: ${vm}-${DATE}.xml"
done

# Pi-hole
echo "Backing up Pi-hole..."
podman exec pihole tar czf - /etc/pihole /etc/dnsmasq.d 2>/dev/null > "$BACKUP_DIR/pihole-${DATE}.tar.gz"
echo "  Saved: pihole-${DATE}.tar.gz"

# Unbound
echo "Backing up Unbound..."
podman cp unbound:/opt/unbound/etc/unbound /tmp/unbound-backup 2>/dev/null
tar czf "$BACKUP_DIR/unbound-${DATE}.tar.gz" -C /tmp unbound-backup 2>/dev/null
rm -rf /tmp/unbound-backup
echo "  Saved: unbound-${DATE}.tar.gz"

# Tailscale
echo "Backing up Tailscale state..."
sudo tar czf "$BACKUP_DIR/tailscale-${DATE}.tar.gz" /var/lib/tailscale 2>/dev/null
echo "  Saved: tailscale-${DATE}.tar.gz"

# AI-OS repo
echo "Backing up AI-OS configuration..."
tar czf "$BACKUP_DIR/ai-os-${DATE}.tar.gz" -C /home/just-d3v/Wayazi ai-os 2>/dev/null
echo "  Saved: ai-os-${DATE}.tar.gz"

# Rotation: keep last 3 backups
echo "Rotating old backups..."
ls -t "$BACKUP_DIR"/*.tar.gz 2>/dev/null | tail -n +4 | xargs -r rm -f
ls -t "$BACKUP_DIR"/*.xml 2>/dev/null | tail -n +4 | xargs -r rm -f

echo "=== Backup Complete ==="
```

## Restore Procedures

### Restore VM

```bash
cp /backup/my-vm-20240518.qcow2 /var/lib/libvirt/images/my-vm.qcow2
chown $USER:libvirt /var/lib/libvirt/images/my-vm.qcow2
virsh define /backup/my-vm.xml
virsh start my-vm
```

### Restore Pi-hole

```bash
# Start the container first (podman exec requires a running container)
podman start pihole
podman exec pihole tar xzf - -C / < /backup/pihole-config-20240518.tar.gz
podman restart pihole
```

### Restore Unbound

```bash
podman stop unbound
podman cp /backup/unbound-etc-20240518/. unbound:/opt/unbound/etc/unbound/
podman start unbound
```

### Restore Snapshot

```bash
virsh snapshot-list my-vm
virsh snapshot-revert my-vm --snapshotname backup-20240518
```

## Backup Verification

```bash
qemu-img check /backup/my-vm.qcow2
```

## Automated Backups

### Systemd Timer

**`/etc/systemd/system/aios-backup.service`:**

```ini
[Unit]
Description=AI-OS Backup
After=network.target

[Service]
Type=oneshot
ExecStart=/usr/local/bin/aios-backup.sh /backup
User=just-d3v
```

**`/etc/systemd/system/aios-backup.timer`:**

```ini
[Unit]
Description=Weekly AI-OS Backup

[Timer]
OnCalendar=weekly
Persistent=true

[Install]
WantedBy=timers.target
```

Enable:

```bash
sudo systemctl enable --now aios-backup.timer
```

## Backup Best Practices

1. **3-2-1 Rule**: 3 copies, 2 different media, 1 offsite
2. **Compress backups**: Use `qemu-img convert -c` for compression
3. **Test restores**: Verify backups monthly
4. **Automate**: Use systemd timers
5. **Include containers**: Back up Pi-hole and Unbound configs
6. **Rotate**: Keep last 2-3 backups only (limited disk space)
7. **External storage**: Move old backups to USB or cloud when possible

## Next Steps

Proceed to [09-troubleshooting.md](09-troubleshooting.md) for common issues.
