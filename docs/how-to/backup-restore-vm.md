# Backup and Restore VMs

**Goal**: Protect your VM data by creating backups you can restore if something goes wrong.

## Backup a VM

```bash
./scripts/backup-vm.sh <vm-name>
```

Example:

```bash
./scripts/backup-vm.sh ai-vm
```

### What Happens During Backup

**If the VM is running** (live backup):

1. Creates an external snapshot (freezes the disk)
2. Copies the disk to the backup directory
3. Merges the snapshot back (resumes writes)
4. Cleans up the snapshot

**If the VM is stopped** (offline backup):

1. Directly copies the disk image

Both methods also save the VM configuration (XML).

### Backup Location

By default, backups go to `<project-root>/backups/<vm-name>/`. Each backup includes:

```
backups/ai-vm/
├── ai-vm-20260519-143022.qcow2    # Disk image (compressed)
├── ai-vm-20260519-143022.xml      # VM configuration
└── manifest.txt                    # Backup details
```

### Custom Backup Directory

```bash
./scripts/backup-vm.sh ai-vm /mnt/external-drive/backups
```

### Keep Only N Backups

```bash
./scripts/backup-vm.sh -k 14 ai-vm
```

This keeps the 14 most recent backups and deletes older ones. Default is 7.

### Safety Features

- **Disk space check**: The script checks available space before starting
- **Interrupt cleanup**: If you press Ctrl+C during a live backup, the script automatically pivots back and cleans up the snapshot
- **Integrity check**: After backup, `qemu-img check` verifies the image

## Restore a VM

```bash
./scripts/restore-vm.sh --name <vm-name> --backup-dir <backup-dir>
```

Example:

```bash
./scripts/restore-vm.sh --name ai-vm --backup-dir backups/ai-vm
```

The script will:

1. List available backups and ask which one to restore
2. Create a new VM from the backup disk and configuration
3. Fix disk paths in the XML to match the current system
4. Set correct file ownership

## Quick Reference

| Command | What It Does |
|---------|-------------|
| `./scripts/backup-vm.sh ai-vm` | Backup with defaults |
| `./scripts/backup-vm.sh -k 14 ai-vm` | Keep 14 backups |
| `./scripts/backup-vm.sh ai-vm /mnt/backup` | Backup to external drive |
| `./scripts/restore-vm.sh --name ai-vm --backup-dir backups/ai-vm` | Restore a VM |

## Tips

- Back up before major changes (OS updates, new software)
- Store backups on a separate drive if possible
- The first backup is full; subsequent backups are also full (no incremental)
- A 50 GB VM compresses to roughly 10-15 GB
- Live backups are safe but slightly inconsistent — stop the VM for perfect consistency

## Troubleshooting

### Not enough disk space

The script checks before starting and will tell you how much space is needed. Free up space or use a different backup directory.

### Backup interrupted

If a live backup is interrupted (power loss, Ctrl+C), the script's cleanup trap should restore the VM to a consistent state. If it doesn't, run:

```bash
# Check for leftover snapshots
virsh snapshot-list <vm-name>

# If a backup snapshot exists, pivot back
virsh blockcommit <vm-name> vda --active --pivot
```
