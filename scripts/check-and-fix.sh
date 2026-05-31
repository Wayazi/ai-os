#!/bin/bash
# AI-OS: Check and fix only what's missing
# DEPRECATED: Use safe-setup.sh --fix instead. This script will be removed in a future release.
# This script checks existing setup and only configures what's NOT already working
# Run with: ./check-and-fix.sh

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
echo "  AI-OS Pre-flight Check & Fix Script (DEPRECATED)"
echo "========================================"
echo ""

CHANGES_MADE=0

# ========================================
# CHECK 1: KVM module
# ========================================
echo "[1/7] Checking KVM module..."
if lsmod | grep -q kvm; then
    echo "  ✓ KVM module loaded"
else
    echo "  ✗ KVM module not loaded"
    echo "    Run: sudo modprobe kvm"
    CHANGES_MADE=1
fi

# ========================================
# CHECK 2: /dev/kvm permissions
# ========================================
echo ""
echo "[2/7] Checking /dev/kvm..."
if [ -e /dev/kvm ]; then
    if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
        echo "  ✓ /dev/kvm accessible"
    else
        echo "  ✗ /dev/kvm not accessible"
        echo "    Fix: sudo usermod -aG kvm $USER"
        echo "    Then: log out and back in"
        CHANGES_MADE=1
    fi
else
    echo "  ✗ /dev/kvm does not exist"
    echo "    Check BIOS for virtualization settings"
    CHANGES_MADE=1
fi

# ========================================
# CHECK 3: User groups
# ========================================
echo ""
echo "[3/7] Checking user groups..."
if groups | grep -q '\bkvm\b' && groups | grep -q '\blibvirt\b'; then
    echo "  ✓ User in kvm and libvirt groups"
else
    echo "  ✗ User not in required groups"
    echo "    Fix: sudo usermod -aG kvm,libvirt $USER"
    echo "    Then: log out and back in"
    CHANGES_MADE=1
fi

# ========================================
# CHECK 4: libvirtd service
# ========================================
echo ""
echo "[4/7] Checking libvirtd service..."
if systemctl is-active libvirtd &>/dev/null; then
    echo "  ✓ libvirtd running"
else
    echo "  ✗ libvirtd not running"
    echo "    Fix: sudo systemctl enable --now libvirtd"
    CHANGES_MADE=1
fi

# ========================================
# CHECK 5: /etc/libvirt/qemu.conf group setting
# ========================================
echo ""
echo "[5/7] Checking qemu.conf group setting..."
QEMU_CONF="/etc/libvirt/qemu.conf"
if [ -f "$QEMU_CONF" ] && grep -q '^group = "kvm"' "$QEMU_CONF"; then
    echo "  ✓ group = \"kvm\" is set"
else
    echo "  ⚠ group = \"kvm\" not set (may cause permission issues)"
    read -p "  Fix it now? [y/N] " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        if [ -f "$QEMU_CONF" ] && grep -q '^group = ' "$QEMU_CONF"; then
            sudo sed -i 's/^group = .*/group = "kvm"/' "$QEMU_CONF"
        else
            echo 'group = "kvm"' | sudo tee -a "$QEMU_CONF" >/dev/null
        fi
        echo "  ✓ Fixed: group = \"kvm\" added to qemu.conf"
        echo "  → Restart libvirtd: sudo systemctl restart libvirtd"
        CHANGES_MADE=1
    fi
fi

# ========================================
# CHECK 6: Storage pool
# ========================================
echo ""
echo "[6/7] Checking storage pool..."
if virsh pool-info default &>/dev/null; then
    echo "  ✓ Storage pool 'default' exists"
else
    echo "  ⚠ Storage pool 'default' not defined"
    read -p "  Create it now? [y/N] " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        sudo mkdir -p /var/lib/libvirt/images
        sudo chown -R "$USER:libvirt" /var/lib/libvirt/images
        sudo chmod 775 /var/lib/libvirt/images
        sudo virsh pool-define-as --name default --type dir --target /var/lib/libvirt/images
        sudo virsh pool-start default
        sudo virsh pool-autostart default
        echo "  ✓ Storage pool created"
        CHANGES_MADE=1
    fi
fi

# ========================================
# CHECK 7: firewall_backend (optional)
# ========================================
echo ""
echo "[7/7] Checking firewall_backend..."
NETWORK_CONF="/etc/libvirt/network.conf"
if grep -q '^firewall_backend = "iptables"' "$NETWORK_CONF" 2>/dev/null; then
    echo "  ✓ firewall_backend = \"iptables\""
else
    echo "  ⚠ firewall_backend not set to iptables (current: nftables)"
    echo "    This may cause conflicts with Pi-hole/ufw"
    read -p "  Fix it now? [y/N] " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        # Comment out existing nftables line if present
        sudo sed -i 's/^firewall_backend = "nftables"/# firewall_backend = "nftables"/' "$NETWORK_CONF" 2>/dev/null || true
        # Add iptables setting
        echo 'firewall_backend = "iptables"' | sudo tee -a "$NETWORK_CONF" >/dev/null
        echo "  ✓ Fixed: firewall_backend = \"iptables\""
        echo "  → Restart libvirtd: sudo systemctl restart libvirtd"
        CHANGES_MADE=1
    fi
fi

# ========================================
# CHECK 8: Pi-hole container (read-only)
# ========================================
echo ""
echo "[8/8] Checking Pi-hole container..."
if podman ps --format '{{.Names}}' | grep -q '^pihole$'; then
    PIHOLE_STATUS=$(podman ps --filter name=pihole --format '{{.Status}}')
    echo "  ✓ Pi-hole running ($PIHOLE_STATUS)"
else
    echo "  ⚠ Pi-hole not running"
    echo "    This is expected if you haven't set it up yet"
fi

# ========================================
# SUMMARY
# ========================================
echo ""
echo "========================================"
echo "  Summary"
echo "========================================"
echo ""

if [ "$CHANGES_MADE" -eq 0 ]; then
    echo "✓ All checks passed! Your AI-OS setup is ready."
else
    echo "⚠ Some items need attention. Review the output above."
    echo ""
    echo "If changes were made, run:"
    echo "  sudo systemctl restart libvirtd"
fi

echo ""
echo "Ready to create VMs:"
echo "  ./scripts/create-vm.sh --name myvm --type dev"
