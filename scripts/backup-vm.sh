#!/bin/bash
# AI-OS VM Backup Script
# Usage: ./backup-vm.sh <vm-name> [backup-dir]

set -e

VM_NAME=""
BACKUP_DIR="${HOME}/backup/vms"
DATE=$(date +%Y%m%d-%H%M%S)
KEEP_COUNT=7

usage() {
    echo "AI-OS VM Backup Script"
    echo ""
    echo "Usage: $0 <vm-name> [backup-dir]"
    echo ""
    echo "Arguments:"
    echo "  vm-name     Name of the VM to backup"
    echo "  backup-dir  Directory to store backups (default: ~/backup/vms)"
    echo ""
    echo "Options:"
    echo "  -h, --help  Show this help message"
    echo "  -k, --keep  Number of backups to keep (default: 7)"
    echo ""
    echo "Examples:"
    echo "  $0 dev-server"
    echo "  $0 ai-vm /mnt/backup/vms"
    echo "  $0 -k 14 dev-server"
    exit 0
}

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            usage
            ;;
        -k|--keep)
            KEEP_COUNT="$2"
            shift 2
            ;;
        *)
            if [ -z "$VM_NAME" ]; then
                VM_NAME="$1"
            else
                BACKUP_DIR="$1"
            fi
            shift
            ;;
    esac
done

if [ -z "$VM_NAME" ]; then
    echo "Error: VM name is required"
    usage
fi

# Check if VM exists
if ! virsh dominfo "$VM_NAME" &>/dev/null; then
    echo "Error: VM '$VM_NAME' not found"
    virsh list --all
    exit 1
fi

# Create backup directory
BACKUP_PATH="$BACKUP_DIR/$VM_NAME"
mkdir -p "$BACKUP_PATH"

echo "=== AI-OS VM Backup ==="
echo "VM: $VM_NAME"
echo "Backup directory: $BACKUP_PATH"
echo "Keeping last $KEEP_COUNT backups"
echo ""

# Check if VM is running
VM_STATE=$(virsh domstate "$VM_NAME")

if [ "$VM_STATE" = "running" ]; then
    echo "VM is running, creating live backup..."

    # Check for qemu-guest-agent
    if virsh qemu-agent-command "$VM_NAME" '{"execute":"guest-ping"}' &>/dev/null; then
        echo "QEMU guest agent detected, using quiesce mode..."
        QUIESCE="--quiesce"
    else
        echo "No guest agent, proceeding without quiesce..."
        QUIESCE=""
    fi

    # Get disk info
    DISK_INFO=$(virsh domblklist "$VM_NAME" | grep -E "vda|hda|sda" | head -1)
    DISK_TARGET=$(echo "$DISK_INFO" | awk '{print $1}')
    DISK_PATH=$(echo "$DISK_INFO" | awk '{print $2}')

    if [ -z "$DISK_PATH" ]; then
        echo "Error: No disk found for VM"
        exit 1
    fi

    echo "Disk: $DISK_PATH"
    echo "Target: $DISK_TARGET"

    # Create external snapshot
    SNAP_FILE="/var/lib/libvirt/images/${VM_NAME}-snap-${DATE}.qcow2"
    SNAP_NAME="backup-${DATE}"

    echo "Creating external snapshot..."
    virsh snapshot-create-as \
        --domain "$VM_NAME" \
        --name "$SNAP_NAME" \
        --disk-only \
        --diskspec "$DISK_TARGET",snapshot=external,file="$SNAP_FILE" \
        --atomic \
        $QUIESCE

    # Backup original disk (now frozen)
    BACKUP_FILE="${BACKUP_PATH}/${VM_NAME}-${DATE}.qcow2"
    echo "Copying disk to $BACKUP_FILE..."

    if command -v rsync &>/dev/null; then
        rsync -avhW --progress "$DISK_PATH" "$BACKUP_FILE"
    else
        cp -v "$DISK_PATH" "$BACKUP_FILE"
    fi

    # Pivot back (merge overlay into original)
    echo "Merging snapshot back..."
    virsh blockcommit "$VM_NAME" "$DISK_TARGET" --active --pivot

    # Cleanup
    echo "Cleaning up..."
    rm -f "$SNAP_FILE"
    virsh snapshot-delete "$VM_NAME" --snapshotname "$SNAP_NAME" --metadata

else
    echo "VM is stopped, creating offline backup..."

    # Get disk info
    DISK_INFO=$(virsh domblklist "$VM_NAME" | grep -E "vda|hda|sda" | head -1)
    DISK_PATH=$(echo "$DISK_INFO" | awk '{print $2}')

    if [ -z "$DISK_PATH" ]; then
        echo "Error: No disk found for VM"
        exit 1
    fi

    echo "Disk: $DISK_PATH"

    # Copy disk
    BACKUP_FILE="${BACKUP_PATH}/${VM_NAME}-${DATE}.qcow2"
    echo "Copying disk to $BACKUP_FILE..."

    if command -v rsync &>/dev/null; then
        rsync -avhW --progress "$DISK_PATH" "$BACKUP_FILE"
    else
        cp -v "$DISK_PATH" "$BACKUP_FILE"
    fi
fi

# Backup VM configuration
echo "Backing up VM configuration..."
virsh dumpxml "$VM_NAME" > "${BACKUP_PATH}/${VM_NAME}-${DATE}.xml"

# Create manifest
MANIFEST_FILE="${BACKUP_PATH}/manifest-${DATE}.txt"
cat > "$MANIFEST_FILE" << EOF
=== AI-OS VM Backup Manifest ===
VM Name: $VM_NAME
Date: $(date)
Hostname: $(hostname)
State at backup: $VM_STATE

Files:
  Disk: ${VM_NAME}-${DATE}.qcow2
  Config: ${VM_NAME}-${DATE}.xml

Backup Size: $(du -h "$BACKUP_FILE" | cut -f1)
Original Disk: $DISK_PATH

---
To restore:
1. virsh define ${VM_NAME}-${DATE}.xml
2. Copy ${VM_NAME}-${DATE}.qcow2 to disk location
3. virsh start $VM_NAME
EOF

echo ""
echo "=== Backup Complete ==="
echo "Files created:"
echo "  - $BACKUP_FILE"
echo "  - ${BACKUP_PATH}/${VM_NAME}-${DATE}.xml"
echo "  - $MANIFEST_FILE"
echo ""

# Rotate old backups
echo "Rotating old backups (keeping last $KEEP_COUNT)..."
BACKUP_COUNT=$(ls -1 "${BACKUP_PATH}"/*.qcow2 2>/dev/null | wc -l)

if [ "$BACKUP_COUNT" -gt "$KEEP_COUNT" ]; then
    # Delete oldest backups
    ls -t "${BACKUP_PATH}"/*.qcow2 | tail -n +$((KEEP_COUNT + 1)) | while read -r old_backup; do
        echo "Removing old backup: $old_backup"
        rm -f "$old_backup"
        # Remove corresponding XML and manifest using the same base name
        base_name=$(basename "$old_backup" .qcow2)
        rm -f "${BACKUP_PATH}/${base_name}.xml"
        rm -f "${BACKUP_PATH}/manifest-${base_name#*-}.txt"
    done
fi

# List current backups
echo ""
echo "Current backups for $VM_NAME:"
ls -lht "${BACKUP_PATH}"/*.qcow2 2>/dev/null | head -"$KEEP_COUNT"

echo ""
echo "Done!"
