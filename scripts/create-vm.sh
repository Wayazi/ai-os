#!/bin/bash
# VM Creation Script
# Usage: ./create-vm.sh --name vm-name --type [dev|ai|server|test] [options]

set -euo pipefail

export LIBVIRT_DEFAULT_URI='qemu:///system'

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

for arg in "$@"; do
    if [ "$arg" = "-h" ] || [ "$arg" = "--help" ]; then
        echo "Usage: $0 --name <vm-name> --type [dev|ai|server|test] [options]"
        echo ""
        echo "VM Types:"
        echo "  dev    - 2GB RAM, 2 vCPUs, 30GB disk (default)"
        echo "  ai     - 3GB RAM, 3 vCPUs, 50GB disk"
        echo "  server - 2GB RAM, 2 vCPUs, 40GB disk"
        echo "  test   - 1GB RAM, 1 vCPU, 20GB disk"
        echo ""
        echo "Options:"
        echo "  --iso <path>         ISO file for OS installation"
        echo "  --os-variant <os>    OS variant for virt-install (default: ubuntu24.04)"
        echo "  --cloud-init <iso>   Cloud-init seed ISO to attach"
        echo "  --memory <MB>        Override type default memory"
        echo "  --vcpus <N>          Override type default vCPUs"
        echo "  --disk-size <GB>     Override type default disk size"
        echo "  -h, --help           Show this help"
        exit 0
    fi
done

require_root "$@"

NAME=""
TYPE="dev"
DISK_SIZE=""
MEMORY=""
VCPUS=""
ISO=""
OS_VARIANT="ubuntu24.04"
CLOUD_INIT=""
VM_DIR=$(get_pool_path)

usage() {
    echo "Usage: $0 --name <vm-name> --type <dev|ai|server|test> [options]"
    echo ""
    echo "VM Types:"
    echo "  dev    - 2GB RAM, 2 vCPUs, 30GB disk (default)"
    echo "  ai     - 3GB RAM, 3 vCPUs, 50GB disk"
    echo "  server - 2GB RAM, 2 vCPUs, 40GB disk"
    echo "  test   - 1GB RAM, 1 vCPU, 20GB disk"
    echo ""
    echo "Options:"
    echo "  --iso <path>         ISO file for OS installation"
    echo "  --os-variant <os>    OS variant for virt-install (default: ubuntu24.04)"
    echo "  --cloud-init <iso>   Cloud-init seed ISO to attach"
    echo "  --memory <MB>        Override type default memory"
    echo "  --vcpus <N>          Override type default vCPUs"
    echo "  --disk-size <GB>     Override type default disk size"
    echo "  -h, --help           Show this help"
    exit 1
}

while [[ $# -gt 0 ]]; do
    case $1 in
        --name)       NAME="$2"; shift 2 ;;
        --type)       TYPE="$2"; shift 2 ;;
        --iso)        ISO="$2"; shift 2 ;;
        --os-variant) OS_VARIANT="$2"; shift 2 ;;
        --cloud-init) CLOUD_INIT="$2"; shift 2 ;;
        --memory)     MEMORY="$2"; shift 2 ;;
        --vcpus)      VCPUS="$2"; shift 2 ;;
        --disk-size)  DISK_SIZE="$2"; shift 2 ;;
        -h|--help)    usage ;;
        *)            echo "Unknown option: $1"; usage ;;
    esac
done

if [ -z "$NAME" ]; then
    echo "Error: --name is required"
    usage
fi

if ! validate_vm_name "$NAME"; then
    exit 1
fi

if [ -n "$MEMORY" ] && ! validate_numeric "$MEMORY" "Memory (MB)"; then
    exit 1
fi

if [ -n "$VCPUS" ] && ! validate_numeric "$VCPUS" "vCPUs"; then
    exit 1
fi

if [ -n "$DISK_SIZE" ] && ! validate_numeric "$DISK_SIZE" "Disk size (GB)"; then
    exit 1
fi

# Set defaults based on type (can be overridden by flags)
case $TYPE in
    dev)    [ -z "$DISK_SIZE" ] && DISK_SIZE="30"; [ -z "$MEMORY" ] && MEMORY="2048"; [ -z "$VCPUS" ] && VCPUS="2" ;;
    ai)     [ -z "$DISK_SIZE" ] && DISK_SIZE="50"; [ -z "$MEMORY" ] && MEMORY="3072"; [ -z "$VCPUS" ] && VCPUS="3" ;;
    server) [ -z "$DISK_SIZE" ] && DISK_SIZE="40"; [ -z "$MEMORY" ] && MEMORY="2048"; [ -z "$VCPUS" ] && VCPUS="2" ;;
    test)   [ -z "$DISK_SIZE" ] && DISK_SIZE="20"; [ -z "$MEMORY" ] && MEMORY="1024"; [ -z "$VCPUS" ] && VCPUS="1" ;;
    *)      echo "Unknown type: $TYPE"; usage ;;
esac

DISK_FILE="$VM_DIR/${NAME}.qcow2"

echo "Creating VM: $NAME"
echo "  Type: $TYPE"
echo "  Memory: ${MEMORY}MB"
echo "  vCPUs: $VCPUS"
echo "  Disk: ${DISK_SIZE}GB"
echo "  OS: $OS_VARIANT"
echo "  Location: $VM_DIR"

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

if virsh dominfo "$NAME" &>/dev/null; then
    echo ""
    echo "Error: VM '$NAME' already exists"
    exit 1
fi

if [ -f "$DISK_FILE" ]; then
    echo ""
    echo "Error: Disk file already exists: $DISK_FILE"
    exit 1
fi

TOTAL_VM_RAM_KB=0
while IFS= read -r line; do
    ram=$(echo "$line" | awk '{print $2}')
    TOTAL_VM_RAM_KB=$((TOTAL_VM_RAM_KB + ram))
done < <(virsh domstats --balloon 2>/dev/null | grep balloon.current || true)

TOTAL_VM_RAM_MB=$((TOTAL_VM_RAM_KB / 1024))
MAX_VM_RAM_MB=8192
NEW_VM_RAM_MB=$MEMORY

if [ $((TOTAL_VM_RAM_MB + NEW_VM_RAM_MB)) -gt $MAX_VM_RAM_MB ]; then
    echo ""
    echo "WARNING: Total VM RAM would be $((TOTAL_VM_RAM_MB + NEW_VM_RAM_MB))MB (limit: ${MAX_VM_RAM_MB}MB)"
    echo "  Existing VMs: ${TOTAL_VM_RAM_MB}MB + New '${NAME}': ${NEW_VM_RAM_MB}MB"
    echo "  This host has ~12GB RAM. Running VMs over 8GB may cause OOM."
    read -rp "  Continue anyway? [y/N] " CONFIRM
    if [ "$CONFIRM" != "y" ] && [ "$CONFIRM" != "Y" ]; then
        echo "Aborted."
        exit 0
    fi
fi

# Create disk image
echo ""
echo "Creating disk image..."
if ! qemu-img create -f qcow2 "$DISK_FILE" "${DISK_SIZE}G"; then
    echo "Error: Failed to create disk image"
    exit 1
fi

# Build virt-install command
CMD=(
    virt-install
    --name "$NAME"
    --memory "$MEMORY"
    --vcpus "$VCPUS"
    --disk "path=$DISK_FILE,format=qcow2,bus=virtio,cache=none,io=native,discard=unmap"
    --os-variant "$OS_VARIANT"
    --network user
    --graphics vnc,listen=127.0.0.1
    --boot uefi
    --qemu-commandline="-machine q35"
)

if [ -n "$ISO" ]; then
    if [ ! -f "$ISO" ]; then
        echo "Error: ISO file not found: $ISO"
        rm -f "$DISK_FILE"
        exit 1
    fi
    CMD+=(--cdrom "$ISO")
else
    CMD+=(--import)
fi

if [ -n "$CLOUD_INIT" ]; then
    if [ ! -f "$CLOUD_INIT" ]; then
        echo "Error: Cloud-init ISO not found: $CLOUD_INIT"
        rm -f "$DISK_FILE"
        exit 1
    fi
    CMD+=(--disk "path=$CLOUD_INIT,device=cdrom,perms=ro")
fi

echo ""
echo "Starting VM creation..."
echo ""

if ! "${CMD[@]}"; then
    echo ""
    echo "Error: VM creation failed. Cleaning up..."
    rm -f "$DISK_FILE"
    virsh undefine "$NAME" --nvram 2>/dev/null || true
    exit 1
fi

echo ""
echo "VM '$NAME' created successfully!"
echo ""
echo "Next steps:"
echo "  1. Install OS (if using ISO)"
echo "  2. Install qemu-guest-agent: sudo apt install qemu-guest-agent"
echo "  3. Install Tailscale: sudo apt install tailscale  (or: sudo pacman -S tailscale)"
echo "  4. Connect via: ssh user@<vm-tailscale-ip>"
echo ""
echo "Or use cloud-init for automation:"
echo "  ./scripts/generate-cloud-init.sh --hostname $NAME"
