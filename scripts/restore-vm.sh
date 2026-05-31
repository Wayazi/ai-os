#!/bin/bash
# AI-OS VM Restore Script
# Restores a VM from backup created by backup-vm.sh

set -euo pipefail

export LIBVIRT_DEFAULT_URI='qemu:///system'

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

for arg in "$@"; do
    if [ "$arg" = "-h" ] || [ "$arg" = "--help" ]; then
        echo "Usage: $0 --backup-dir <dir> --name <vm-name> [--force]"
        echo "  --backup-dir  Directory containing the VM backup"
        echo "  --name        VM name to restore as (required)"
        echo "  --force       Overwrite existing VM/disk without asking"
        exit 0
    fi
done

require_root "$@"

usage() {
    echo "Usage: $0 --backup-dir <dir> --name <vm-name> [--force]"
    echo ""
    echo "  --backup-dir  Path to backup directory (from backup-vm.sh)"
    echo "  --name        VM name to restore as"
    echo "  --force       Overwrite existing VM/disk without asking"
    echo ""
    echo "Example:"
    echo "  $0 --backup-dir ~/ai-os/backups/ai-vm-2026-05-19 --name ai-vm"
    exit 1
}

FORCE=false
BACKUP_DIR=""
VM_NAME=""

while [[ $# -gt 0 ]]; do
    case $1 in
        --backup-dir) BACKUP_DIR="$2"; shift 2 ;;
        --name)       VM_NAME="$2"; shift 2 ;;
        --force)      FORCE=true; shift ;;
        -h|--help)    usage ;;
        *)            echo "Unknown option: $1"; usage ;;
    esac
done

if [ -z "$BACKUP_DIR" ] || [ -z "$VM_NAME" ]; then
    usage
fi

if ! validate_vm_name "$VM_NAME"; then
    exit 1
fi

if [ ! -d "$BACKUP_DIR" ]; then
    err "Backup directory not found: $BACKUP_DIR"
    exit 1
fi

echo "========================================="
echo " AI-OS VM Restore"
echo " Backup: $BACKUP_DIR"
echo " VM Name: $VM_NAME"
echo "========================================="

# --- 1. Check for existing VM ---
echo ""
echo "[1] Checking for existing VM..."

if virsh dominfo "$VM_NAME" &>/dev/null; then
    if [ "$FORCE" = true ]; then
        echo "  Destroying existing VM..."
        virsh destroy "$VM_NAME" 2>/dev/null || true
        virsh undefine "$VM_NAME" --nvram 2>/dev/null || true
        ok "Existing VM removed"
    else
        err "VM '$VM_NAME' already exists. Use --force to overwrite."
        exit 1
    fi
fi

# --- 2. Read manifest ---
echo ""
echo "[2] Reading backup manifest..."

MANIFEST="$BACKUP_DIR/manifest.txt"
if [ ! -f "$MANIFEST" ]; then
    err "Manifest not found: $MANIFEST"
    exit 1
fi
ok "Manifest found"

# --- 3. Restore disk ---
echo ""
echo "[3] Restoring disk image..."

DISK_POOL=$(virsh pool-list --all --name 2>/dev/null | grep -w 'default' || true)
if [ -z "$DISK_POOL" ]; then
    err "Default storage pool not found"
    exit 1
fi

POOL_PATH=$(get_pool_path)
if [ -z "$POOL_PATH" ]; then
    err "Cannot determine pool path"
    exit 1
fi

BACKUP_DISK=$(ls "$BACKUP_DIR"/*.qcow2 2>/dev/null | head -1)
if [ -z "$BACKUP_DISK" ]; then
    BACKUP_DISK=$(ls "$BACKUP_DIR"/*.img 2>/dev/null | head -1)
fi

if [ -z "$BACKUP_DISK" ]; then
    err "No disk image found in backup"
    exit 1
fi

DISK_NAME=$(basename "$BACKUP_DISK")
TARGET_DISK="$POOL_PATH/$VM_NAME.qcow2"

if [ -f "$TARGET_DISK" ] && [ "$FORCE" = true ]; then
    rm -f "$TARGET_DISK"
fi

cp "$BACKUP_DISK" "$TARGET_DISK"
ok "Disk restored to $TARGET_DISK"

# Fix ownership
chown "$REAL_USER:libvirt" "$TARGET_DISK" 2>/dev/null || true
chmod 660 "$TARGET_DISK" 2>/dev/null || true

# --- 4. Restore VM definition ---
echo ""
echo "[4] Restoring VM definition..."

BACKUP_XML=$(ls "$BACKUP_DIR"/*.xml 2>/dev/null | head -1)
if [ -z "$BACKUP_XML" ]; then
    err "No VM XML found in backup"
    exit 1
fi

# Update disk path in XML to match new location
TEMP_XML=$(mktemp --suffix=-restore.xml)
trap 'rm -f "$TEMP_XML"' EXIT
sed "s|<source file='[^']*'|<source file='$TARGET_DISK'|g" "$BACKUP_XML" > "$TEMP_XML"
sed -i "s|<name>[^<]*</name>|<name>$VM_NAME</name>|g" "$TEMP_XML"

# Handle NVRAM path
OLD_NVRAM=$(grep -oP "nvram[^>]*>[^<]*" "$TEMP_XML" | grep -oP ">[^<]+" | tr -d '>' || true)
if [ -n "$OLD_NVRAM" ] && [ ! -f "$OLD_NVRAM" ]; then
    NVRAM_DIR="/var/lib/libvirt/qemu/nvram"
    NEW_NVRAM="$NVRAM_DIR/${VM_NAME}_VARS.fd"
    sed -i "s|$OLD_NVRAM|$NEW_NVRAM|g" "$TEMP_XML"
    # Copy NVRAM from backup if available
    BACKUP_NVRAM=$(ls "$BACKUP_DIR"/*_VARS* 2>/dev/null | head -1)
    if [ -n "$BACKUP_NVRAM" ]; then
        cp "$BACKUP_NVRAM" "$NEW_NVRAM" 2>/dev/null || true
        chown libvirt-qemu:kvm "$NEW_NVRAM" 2>/dev/null || true
    fi
fi

virsh define "$TEMP_XML"
ok "VM defined from backup XML"

# --- 5. Refresh pool ---
echo ""
echo "[5] Refreshing storage pool..."

virsh pool-refresh default 2>/dev/null || true
ok "Storage pool refreshed"

# --- 6. Verify ---
echo ""
echo "[6] Verification"

if virsh dominfo "$VM_NAME" &>/dev/null; then
    ok "VM '$VM_NAME' is defined"
    info "Start with: virsh start $VM_NAME"
else
    err "VM definition failed"
    exit 1
fi

# --- Summary ---
echo ""
echo "========================================="
echo -e " ${GREEN}VM restore complete!${NC}"
echo ""
echo " VM: $VM_NAME"
echo " Disk: $TARGET_DISK"
echo " Source: $BACKUP_DIR"
echo ""
echo " Start: virsh start $VM_NAME"
echo "========================================="
