#!/bin/bash
# AI-OS Setup Script for Arch Linux
# DEPRECATED: Use safe-setup.sh --fix instead. This script will be removed in a future release.
# SAFE: Only installs/configures what's NOT already present
# Run with: ./setup-kvm.sh

set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "This script requires root. Re-running with sudo..."
    exec sudo "$0" "$@"
fi

if [ "${1:-}" != "--force" ]; then
    echo "WARNING: This script is DEPRECATED. Use safe-setup.sh --fix instead."
    echo "To run anyway: $0 --force"
    exit 1
fi

echo "========================================"
echo "  AI-OS Setup Script (DEPRECATED)"
echo "  (Safe mode - skips existing setup)"
echo "========================================"
echo ""

# ========================================
# CHECK 1: Hardware virtualization
# ========================================
echo "[1/8] Checking hardware virtualization..."
if grep -E "vmx|svm" /proc/cpuinfo > /dev/null; then
    echo "  ✓ Virtualization supported"
else
    echo "  ✗ No hardware virtualization found!"
    echo "    Enable VT-x/AMD-V in BIOS"
    exit 1
fi

if [ -e /dev/kvm ]; then
    echo "  ✓ /dev/kvm exists"
else
    echo "  ✗ /dev/kvm not found!"
    exit 1
fi

# ========================================
# CHECK 2: User groups
# ========================================
echo ""
echo "[2/8] Checking user groups..."
if groups | grep -q '\bkvm\b' && groups | grep -q '\blibvirt\b'; then
    echo "  ✓ Already in kvm and libvirt groups"
else
    echo "  Adding user to kvm and libvirt groups..."
    sudo usermod -aG kvm,libvirt "$USER"
    echo "  ✓ Groups added (log out and back in to apply)"
fi

# ========================================
# CHECK 3: Packages
# ========================================
echo ""
echo "[3/8] Checking packages..."
PACKAGES="qemu-base libvirt virt-manager virt-install virt-viewer edk2-ovmf swtpm guestfs-tools libosinfo"
MISSING_PKGS=""

for pkg in $PACKAGES; do
    if ! pacman -Qi "$pkg" &>/dev/null; then
        MISSING_PKGS="$MISSING_PKGS $pkg"
    fi
done

if [ -z "$MISSING_PKGS" ]; then
    echo "  ✓ All packages already installed"
else
    echo "  Missing packages:$MISSING_PKGS"
    read -p "  Install now? [y/N] " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        sudo pacman -S --needed $PACKAGES
        echo "  ✓ Packages installed"
    fi
fi

# ========================================
# CHECK 4: libvirtd service
# ========================================
echo ""
echo "[4/8] Checking libvirtd service..."
if systemctl is-active libvirtd &>/dev/null; then
    echo "  ✓ libvirtd already running"
else
    echo "  Enabling libvirtd..."
    sudo systemctl enable --now libvirtd
    echo "  ✓ libvirtd started"
fi

# ========================================
# CHECK 5: libvirt-guests service
# ========================================
echo ""
echo "[5/8] Checking libvirt-guests service..."
if systemctl is-enabled libvirt-guests &>/dev/null; then
    echo "  ✓ libvirt-guests already enabled"
else
    echo "  Enabling libvirt-guests (auto-shutdown VMs on host shutdown)..."
    sudo systemctl enable libvirt-guests
    echo "  ✓ libvirt-guests enabled"
fi

# ========================================
# CHECK 6: qemu.conf group setting
# ========================================
echo ""
echo "[6/8] Checking qemu.conf..."
QEMU_CONF="/etc/libvirt/qemu.conf"
if [ -f "$QEMU_CONF" ] && grep -q '^group = "kvm"' "$QEMU_CONF"; then
    echo "  ✓ group = \"kvm\" already set"
else
    echo "  Setting group = \"kvm\" in qemu.conf..."
    if [ -f "$QEMU_CONF" ] && grep -q '^group = ' "$QEMU_CONF"; then
        sudo sed -i 's/^group = .*/group = "kvm"/' "$QEMU_CONF"
    else
        echo 'group = "kvm"' | sudo tee -a "$QEMU_CONF" >/dev/null
    fi
    echo "  ✓ Fixed (restart libvirtd to apply)"
fi

# ========================================
# CHECK 7: Storage pool
# ========================================
echo ""
echo "[7/8] Checking storage pool..."
if virsh pool-info default &>/dev/null; then
    echo "  ✓ Storage pool 'default' already exists"
else
    echo "  Creating storage pool..."
    sudo mkdir -p /var/lib/libvirt/images
    sudo chown -R "$USER:libvirt" /var/lib/libvirt/images
    sudo chmod 775 /var/lib/libvirt/images
    sudo virsh pool-define-as --name default --type dir --target /var/lib/libvirt/images
    sudo virsh pool-start default
    sudo virsh pool-autostart default
    echo "  ✓ Storage pool created"
fi

# ========================================
# CHECK 8: firewall_backend
# ========================================
echo ""
echo "[8/8] Checking firewall_backend..."
NETWORK_CONF="/etc/libvirt/network.conf"
if grep -q '^firewall_backend = "iptables"' "$NETWORK_CONF" 2>/dev/null; then
    echo "  ✓ firewall_backend = \"iptables\" already set"
else
    echo "  Setting firewall_backend = \"iptables\"..."
    sudo sed -i 's/^firewall_backend = "nftables"/# firewall_backend = "nftables"/' "$NETWORK_CONF" 2>/dev/null || true
    echo 'firewall_backend = "iptables"' | sudo tee -a "$NETWORK_CONF" >/dev/null
    echo "  ✓ Fixed (restart libvirtd to apply)"
fi

# ========================================
# VERIFY
# ========================================
echo ""
echo "========================================"
echo "  Verification"
echo "========================================"
echo ""

if virsh version &>/dev/null; then
    echo "  ✓ libvirt connection working"
    virsh version
else
    echo "  ✗ libvirt connection failed"
    echo "    Run: newgrp kvm"
fi

echo ""
virt-host-validate qemu 2>/dev/null || true

echo ""
echo "========================================"
echo "  Setup Complete"
echo "========================================"
echo ""
echo "IMPORTANT:"
echo "  - Do NOT run 'virsh net-start default' (conflicts with Pi-hole)"
echo "  - Use SLIRP networking: --network user"
echo "  - Install Tailscale in VMs for remote access"
echo ""
echo "Create VMs with:"
echo "  ./scripts/create-vm.sh --name myvm --type dev"
