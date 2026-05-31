#!/bin/bash
# AI-OS VM Backup Script
# Usage: ./backup-vm.sh <vm-name> [backup-dir]

set -euo pipefail

export LIBVIRT_DEFAULT_URI='qemu:///system'

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

for arg in "$@"; do
    if [ "$arg" = "-h" ] || [ "$arg" = "--help" ]; then
        echo "Usage: $0 <vm-name> [backup-dir] [-k N]"
        echo "  vm-name     Name of the VM to backup"
        echo "  backup-dir  Directory for backups (default: ./backups)"
        echo "  -k N        Keep only N most recent backups (default: 7)"
        exit 0
    fi
done

require_root "$@"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VM_NAME=""
BACKUP_DIR="${SCRIPT_DIR}/../backups"
DATE=$(date +%Y%m%d-%H%M%S)
KEEP_COUNT=7
SNAP_NAME=""
SNAP_FILE=""
CLEANUP_NEEDED=false

usage() {
    echo "AI-OS VM Backup Script"
    echo ""
    echo "Usage: $0 <vm-name> [backup-dir]"
    echo ""
    echo "Arguments:"
    echo "  vm-name     Name of the VM to backup"
    echo "  backup-dir  Directory to store backups (default: ./backups/)"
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

if ! validate_vm_name "$VM_NAME"; then
    exit 1
fi

if ! echo "$KEEP_COUNT" | grep -qE '^[0-9]+$' || [ "$KEEP_COUNT" -lt 1 ]; then
    echo "Error: --keep must be a positive integer"
    exit 1
fi

cleanup() {
    if [ "$CLEANUP_NEEDED" = true ] && [ -n "$VM_NAME" ]; then
        echo ""
        echo "[cleanup] Interrupted — attempting to restore VM state..."
        if virsh domstate "$VM_NAME" &>/dev/null; then
            DISK_TARGET=$(virsh domblklist "$VM_NAME" 2>/dev/null | grep -E "vda|hda|sda" | head -1 | awk '{print $1}')
            if [ -n "$DISK_TARGET" ]; then
                virsh blockcommit "$VM_NAME" "$DISK_TARGET" --active --pivot 2>/dev/null || true
            fi
        fi
        if [ -n "$SNAP_FILE" ] && [ -f "$SNAP_FILE" ]; then
            rm -f "$SNAP_FILE"
        fi
        if [ -n "$SNAP_NAME" ]; then
            virsh snapshot-delete "$VM_NAME" --snapshotname "$SNAP_NAME" --metadata 2>/dev/null || true
        fi
        echo "[cleanup] Done. VM should be in a consistent state."
    fi
}
trap cleanup EXIT

# Check if VM exists
if ! virsh dominfo "$VM_NAME" &>/dev/null; then
    echo "Error: VM '$VM_NAME' not found"
    virsh list --all
    exit 1
fi

# Create backup directory
BACKUP_PATH="$BACKUP_DIR/$VM_NAME"
mkdir -p "$BACKUP_PATH"

if [ ! -w "$BACKUP_PATH" ]; then
    echo "Error: Backup directory '$BACKUP_PATH' is not writable"
    exit 1
fi

echo "=== AI-OS VM Backup ==="
echo "VM: $VM_NAME"
echo "Backup directory: $BACKUP_PATH"
echo "Keeping last $KEEP_COUNT backups"
echo ""

# Check disk space
DISK_PATH=$(virsh domblklist "$VM_NAME" 2>/dev/null | grep -E "vda|hda|sda" | head -1 | awk '{print $2}')
if [ -n "$DISK_PATH" ] && [ -f "$DISK_PATH" ]; then
    DISK_SIZE=$(du -sb "$DISK_PATH" 2>/dev/null | cut -f1)
    AVAIL_SPACE=$(df -B1 --output=avail "$BACKUP_PATH" | tail -1 | tr -d ' ')
    if [ -n "$DISK_SIZE" ] && [ -n "$AVAIL_SPACE" ]; then
        NEEDED=$((DISK_SIZE + DISK_SIZE / 10))
        if [ "$NEEDED" -gt "$AVAIL_SPACE" ]; then
            echo "Error: Not enough disk space. Need ~$((NEEDED / 1024 / 1024))MB, have $((AVAIL_SPACE / 1024 / 1024))MB"
            exit 1
        fi
        echo "Disk size: $((DISK_SIZE / 1024 / 1024))MB | Available: $((AVAIL_SPACE / 1024 / 1024))MB"
    fi
fi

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
    SNAP_FILE="$(get_pool_path)/${VM_NAME}-snap-${DATE}.qcow2"
    SNAP_NAME="backup-${DATE}"

    echo "Creating external snapshot..."
    CLEANUP_NEEDED=true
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
        qemu-img convert -O qcow2 -c "$DISK_PATH" "$BACKUP_FILE"
    fi

    # Pivot back (merge overlay into original)
    echo "Merging snapshot back..."
    virsh blockcommit "$VM_NAME" "$DISK_TARGET" --active --pivot
    CLEANUP_NEEDED=false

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
        qemu-img convert -O qcow2 -c "$DISK_PATH" "$BACKUP_FILE"
    fi
fi

# Backup VM configuration
echo "Backing up VM configuration..."
virsh dumpxml "$VM_NAME" > "${BACKUP_PATH}/${VM_NAME}-${DATE}.xml"

# Create manifest
MANIFEST_FILE="${BACKUP_PATH}/manifest.txt"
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
Use: ./scripts/restore-vm.sh --backup-dir ${BACKUP_PATH} --name $VM_NAME


---
Integrity: $(qemu-img check "$BACKUP_FILE" 2>&1 | tail -1 || echo "check failed")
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
