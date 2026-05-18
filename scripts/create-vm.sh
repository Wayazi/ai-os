#!/bin/bash
# VM Creation Script
# Usage: ./create-vm.sh --name vm-name --type [dev|ai|server|test]

set -e

NAME=""
TYPE="dev"
DISK_SIZE="30"
MEMORY="2048"
VCPUS="2"
ISO=""
VM_DIR="/var/lib/libvirt/images"

usage() {
    echo "Usage: $0 --name <vm-name> --type <dev|ai|server|test> [--iso /path/to.iso]"
    echo ""
    echo "VM Types:"
    echo "  dev    - 2GB RAM, 2 vCPUs, 30GB disk (default)"
    echo "  ai     - 3GB RAM, 3 vCPUs, 50GB disk"
    echo "  server - 2GB RAM, 2 vCPUs, 40GB disk"
    echo "  test   - 1GB RAM, 1 vCPU, 20GB disk"
    exit 1
}

while [[ $# -gt 0 ]]; do
    case $1 in
        --name) NAME="$2"; shift 2 ;;
        --type) TYPE="$2"; shift 2 ;;
        --iso) ISO="$2"; shift 2 ;;
        *) usage ;;
    esac
done

if [ -z "$NAME" ]; then
    echo "Error: --name is required"
    usage
fi

# Validate VM name (prevent injection)
if [[ ! "$NAME" =~ ^[a-zA-Z0-9_-]+$ ]]; then
    echo "Error: VM name must contain only alphanumeric characters, underscores, and hyphens"
    exit 1
fi

# Set resources based on type
case $TYPE in
    dev) DISK_SIZE="30"; MEMORY="2048"; VCPUS="2" ;;
    ai) DISK_SIZE="50"; MEMORY="3072"; VCPUS="3" ;;
    server) DISK_SIZE="40"; MEMORY="2048"; VCPUS="2" ;;
    test) DISK_SIZE="20"; MEMORY="1024"; VCPUS="1" ;;
    *) echo "Unknown type: $TYPE"; usage ;;
esac

DISK_FILE="$VM_DIR/${NAME}.qcow2"

echo "Creating VM: $NAME"
echo "  Type: $TYPE"
echo "  Memory: ${MEMORY}MB"
echo "  vCPUs: $VCPUS"
echo "  Disk: ${DISK_SIZE}GB"
echo "  Location: $VM_DIR"

# Check disk directory exists and is writable
if [ ! -d "$VM_DIR" ]; then
    echo ""
    echo "Error: VM directory does not exist: $VM_DIR"
    echo "Run: sudo mkdir -p $VM_DIR && sudo chown \$USER:libvirt $VM_DIR"
    exit 1
fi

if [ ! -w "$VM_DIR" ]; then
    echo ""
    echo "Error: Cannot write to $VM_DIR"
    echo "Run: sudo chown -R \$USER:libvirt $VM_DIR"
    exit 1
fi

# Check if VM already exists
if virsh dominfo "$NAME" &>/dev/null; then
    echo ""
    echo "Error: VM '$NAME' already exists"
    echo "Use 'virsh start $NAME' to start it, or remove it first with:"
    echo "  virsh destroy $NAME; virsh undefine $NAME"
    exit 1
fi

# Check if disk file already exists
if [ -f "$DISK_FILE" ]; then
    echo ""
    echo "Error: Disk file already exists: $DISK_FILE"
    echo "Remove it first: rm $DISK_FILE"
    exit 1
fi

# Create disk image
echo ""
echo "Creating disk image..."
if ! qemu-img create -f qcow2 "$DISK_FILE" "${DISK_SIZE}G"; then
    echo "Error: Failed to create disk image"
    exit 1
fi

# Build virt-install command as array (safe from injection)
CMD=(
    virt-install
    --name "$NAME"
    --memory "$MEMORY"
    --vcpus "$VCPUS"
    --disk "path=$DISK_FILE,format=qcow2"
    --os-variant ubuntu24.04
    --network user
    --graphics spice
    --boot uefi
)

if [ -n "$ISO" ]; then
    # Validate ISO path
    if [ ! -f "$ISO" ]; then
        echo "Error: ISO file not found: $ISO"
        rm -f "$DISK_FILE"
        exit 1
    fi
    CMD+=(--cdrom "$ISO")
else
    CMD+=(--import)
fi

echo ""
echo "Starting VM creation..."
echo ""

# Execute command safely
"${CMD[@]}"

echo ""
echo "VM '$NAME' created successfully!"
echo ""
echo "To access the VM:"
echo "  1. Start the VM: virsh start $NAME"
echo "  2. Connect via console: virsh console $NAME"
echo "  3. Install Tailscale inside the VM for SSH access"
echo "  4. Connect via: ssh user@<vm-tailscale-ip>"
