#!/bin/bash
# AI-OS Safe Setup Script
# Only installs/configures what's missing. Never touches running services.
# Run with: ./scripts/safe-setup.sh

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

CHANGES=0

ok()   { echo -e "  ${GREEN}[OK]${NC} $1"; }
warn() { echo -e "  ${YELLOW}[MISSING]${NC} $1"; CHANGES=$((CHANGES+1)); }
fix()  { echo -e "  ${GREEN}[FIXED]${NC} $1"; }

echo "========================================="
echo " AI-OS Safe Setup Check"
echo " Only installs/configures what's missing"
 echo "========================================="

# --- 1. Packages ---
echo ""
echo "[1] Packages"

if pacman -Q qemu-base &>/dev/null || pacman -Q qemu-full &>/dev/null; then
    ok "QEMU installed ($(pacman -Q qemu-base 2>/dev/null || pacman -Q qemu-full 2>/dev/null))"
else
    warn "QEMU not installed"
    echo "    Fix: sudo pacman -S qemu-full"
fi

if pacman -Q libvirt &>/dev/null; then
    ok "libvirt installed"
else
    warn "libvirt not installed"
    echo "    Fix: sudo pacman -S libvirt"
fi

if pacman -Q virt-manager &>/dev/null; then
    ok "virt-manager installed"
else
    warn "virt-manager not installed"
    echo "    Fix: sudo pacman -S virt-manager"
fi

if pacman -Q virt-install &>/dev/null; then
    ok "virt-install installed"
else
    warn "virt-install not installed"
    echo "    Fix: sudo pacman -S virt-install"
fi

if pacman -Q edk2-ovmf &>/dev/null; then
    ok "edk2-ovmf installed"
else
    warn "edk2-ovmf not installed"
    echo "    Fix: sudo pacman -S edk2-ovmf"
fi

for pkg in swtpm guestfs-tools libosinfo passt; do
    if pacman -Q "$pkg" &>/dev/null; then
        ok "$pkg installed"
    else
        warn "$pkg not installed"
        echo "    Fix: sudo pacman -S $pkg"
    fi
done

# --- 2. Services ---
echo ""
echo "[2] Services"

if systemctl is-active libvirtd &>/dev/null; then
    ok "libvirtd is running"
else
    warn "libvirtd is not running"
    echo "    Fix: sudo systemctl enable --now libvirtd"
fi

if systemctl is-enabled libvirtd &>/dev/null; then
    ok "libvirtd is enabled"
else
    warn "libvirtd is not enabled"
    echo "    Fix: sudo systemctl enable libvirtd"
fi

if systemctl is-enabled libvirt-guests &>/dev/null; then
    ok "libvirt-guests is enabled"
else
    warn "libvirt-guests is not enabled"
    echo "    Fix: sudo systemctl enable libvirt-guests"
fi

# --- 3. User Groups ---
echo ""
echo "[3] User Groups"

if groups "$(whoami)" | grep -qw kvm; then
    ok "User in kvm group"
else
    warn "User NOT in kvm group"
    echo "    Fix: sudo usermod -aG kvm $USER"
fi

if groups "$(whoami)" | grep -qw libvirt; then
    ok "User in libvirt group"
else
    warn "User NOT in libvirt group"
    echo "    Fix: sudo usermod -aG libvirt $USER"
fi

# --- 4. qemu.conf ---
echo ""
echo "[4] QEMU Configuration (/etc/libvirt/qemu.conf)"

if grep -q '^group = "kvm"' /etc/libvirt/qemu.conf 2>/dev/null; then
    ok 'group = "kvm" is set'
elif grep -q '^group = ' /etc/libvirt/qemu.conf 2>/dev/null; then
    warn "group is set but not to 'kvm'"
    echo "    Current: $(grep '^group = ' /etc/libvirt/qemu.conf)"
    echo "    Fix: sudo sed -i 's/^group = .*/group = \"kvm\"/' /etc/libvirt/qemu.conf"
else
    warn "group is not set (will use default numeric ID which may break)"
    echo "    Fix: echo 'group = \"kvm\"' | sudo tee -a /etc/libvirt/qemu.conf"
fi

# --- 5. Network Configuration ---
echo ""
echo "[5] Network Configuration"

if grep -q '^firewall_backend = "iptables"' /etc/libvirt/network.conf 2>/dev/null; then
    ok 'firewall_backend = "iptables" is set'
else
    warn 'firewall_backend is not set to iptables (may conflict with Pi-hole)'
    echo "    Fix: echo 'firewall_backend = \"iptables\"' | sudo tee -a /etc/libvirt/network.conf"
fi

# --- 6. Environment Variable ---
echo ""
echo "[6] Shell Configuration"

SHELL_RC=""
if [ -n "$ZSH_VERSION" ]; then
    SHELL_RC="$HOME/.zshrc"
else
    SHELL_RC="$HOME/.bashrc"
fi

if grep -q 'LIBVIRT_DEFAULT_URI' "$SHELL_RC" 2>/dev/null; then
    ok "LIBVIRT_DEFAULT_URI set in $SHELL_RC"
else
    warn "LIBVIRT_DEFAULT_URI not set in $SHELL_RC"
    echo "    Fix: echo \"export LIBVIRT_DEFAULT_URI='qemu:///system'\" >> $SHELL_RC"
fi

# --- 7. Polkit ---
echo ""
echo "[7] Polkit Rules"

if [ -f /etc/polkit-1/rules.d/50-libvirt.rules ]; then
    ok "Polkit rule exists"
else
    warn "Polkit rule for password-less libvirt access is missing"
    echo "    Fix: sudo tee /etc/polkit-1/rules.d/50-libvirt.rules << 'EOF'"
    echo 'polkit.addRule(function(action, subject) {'
    echo '    if (action.id == "org.libvirt.unix.manage" &&'
    echo '        subject.isInGroup("libvirt")) {'
    echo '            return polkit.Result.YES;'
    echo '    }'
    echo '});'
    echo "EOF"
fi

# --- 8. Storage Pool ---
echo ""
echo "[8] Storage Pool"

if virsh pool-info default &>/dev/null; then
    ok "Default storage pool exists"
else
    warn "Default storage pool not configured"
    echo "    Fix:"
    echo "      sudo mkdir -p /var/lib/libvirt/images"
    echo "      sudo chown -R \$USER:libvirt /var/lib/libvirt/images"
    echo "      sudo chmod 775 /var/lib/libvirt/images"
    echo "      sudo virsh pool-define-as --name default --type dir --target /var/lib/libvirt/images"
    echo "      sudo virsh pool-start default"
    echo "      sudo virsh pool-autostart default"
fi

# --- 9. Kernel Modules ---
echo ""
echo "[9] Kernel Modules"

if lsmod | grep -q kvm_intel; then
    ok "kvm_intel module loaded"
else
    warn "kvm_intel module not loaded"
    echo "    Fix: sudo modprobe kvm_intel"
fi

if lsmod | grep -q tun; then
    ok "tun module loaded (Tailscale needs this)"
else
    warn "tun module not loaded"
    echo "    Fix: sudo modprobe tun"
fi

if [ -f /etc/modules-load.d/kvm.conf ]; then
    ok "/etc/modules-load.d/kvm.conf exists"
else
    warn "/etc/modules-load.d/kvm.conf missing (kvm may not load on boot)"
    echo "    Fix: echo -e 'kvm\\nkvm_intel' | sudo tee /etc/modules-load.d/kvm.conf"
fi

if [ -f /etc/modules-load.d/tun.conf ]; then
    ok "/etc/modules-load.d/tun.conf exists"
else
    warn "/etc/modules-load.d/tun.conf missing (tun may not load on boot)"
    echo "    Fix: echo 'tun' | sudo tee /etc/modules-load.d/tun.conf"
fi

# --- 10. IOMMU ---
echo ""
echo "[10] IOMMU (GPU Passthrough)"

if grep -q 'intel_iommu=on' /proc/cmdline; then
    ok "IOMMU enabled in kernel parameters"
else
    warn "IOMMU NOT enabled (needed for GPU passthrough)"
    echo "    Fix: Add intel_iommu=on iommu=pt to GRUB_CMDLINE_LINUX_DEFAULT"
    echo "    in /etc/default/grub, then:"
    echo "      sudo grub-mkconfig -o /boot/grub/grub.cfg"
    echo "      sudo reboot"
fi

# --- 11. Default Network (should NOT be running) ---
echo ""
echo "[11] Default Network Check"

if virsh net-info default &>/dev/null; then
    if virsh net-info default 2>/dev/null | grep -q "Active:.*yes"; then
        warn "libvirt default network is ACTIVE — may conflict with Pi-hole on port 53!"
        echo "    Fix: sudo virsh net-autostart --disable default"
        echo "         sudo virsh net-destroy default"
    else
        ok "libvirt default network exists but is inactive (correct)"
    fi
else
    ok "libvirt default network does not exist (correct — avoids Pi-hole conflict)"
fi

# --- 12. Running Services (DO NOT TOUCH) ---
echo ""
echo "[12] Running Services (checking, NOT modifying)"

if ss -lnp '( sport = 53 )' 2>/dev/null | grep -q pihole; then
    ok "Pi-hole is running on port 53"
else
    warn "Pi-hole not detected on port 53"
fi

if ss -lnp '( sport = 53530 )' 2>/dev/null | grep -q unbound; then
    ok "Unbound is running on port 53530"
else
    warn "Unbound not detected on port 53530"
fi

if command -v tailscale &>/dev/null && tailscale status &>/dev/null; then
    ok "Tailscale is connected"
else
    warn "Tailscale not connected"
fi

# --- Summary ---
echo ""
echo "========================================="
if [ "$CHANGES" -eq 0 ]; then
    echo -e " ${GREEN}Everything is configured!${NC}"
else
    echo -e " ${YELLOW}$CHANGES item(s) need attention${NC}"
    echo " Run the 'Fix' commands above to resolve."
    echo ""
    echo " Or run: ./scripts/safe-setup.sh --fix"
fi
echo "========================================="

# --- Auto-fix mode ---
if [ "$1" = "--fix" ]; then
    echo ""
    echo "=== Running auto-fix ==="
    echo ""

    # Install missing packages
    MISSING_PKGS=""
    for pkg in swtpm guestfs-tools libosinfo passt; do
        if ! pacman -Q "$pkg" &>/dev/null; then
            MISSING_PKGS="$MISSING_PKGS $pkg"
        fi
    done
    if [ -n "$MISSING_PKGS" ]; then
        echo "Installing missing packages:$MISSING_PKGS"
        sudo pacman -S --needed $MISSING_PKGS
    fi

    # Enable libvirt-guests
    if ! systemctl is-enabled libvirt-guests &>/dev/null; then
        echo "Enabling libvirt-guests service..."
        sudo systemctl enable libvirt-guests
        fix "libvirt-guests enabled"
    fi

    # Fix qemu.conf group
    if ! grep -q '^group = "kvm"' /etc/libvirt/qemu.conf 2>/dev/null; then
        echo "Setting group = 'kvm' in qemu.conf..."
        if grep -q '^group = ' /etc/libvirt/qemu.conf 2>/dev/null; then
            sudo sed -i 's/^group = .*/group = "kvm"/' /etc/libvirt/qemu.conf
        else
            echo 'group = "kvm"' | sudo tee -a /etc/libvirt/qemu.conf > /dev/null
        fi
        fix "qemu.conf group set to kvm"
    fi

    # Fix firewall backend
    if ! grep -q '^firewall_backend = "iptables"' /etc/libvirt/network.conf 2>/dev/null; then
        echo "Setting firewall_backend = iptables..."
        echo 'firewall_backend = "iptables"' | sudo tee -a /etc/libvirt/network.conf > /dev/null
        fix "firewall_backend set to iptables"
    fi

    # Fix LIBVIRT_DEFAULT_URI
    SHELL_RC=""
    if [ -n "$ZSH_VERSION" ]; then
        SHELL_RC="$HOME/.zshrc"
    else
        SHELL_RC="$HOME/.bashrc"
    fi
    if ! grep -q 'LIBVIRT_DEFAULT_URI' "$SHELL_RC" 2>/dev/null; then
        echo "Adding LIBVIRT_DEFAULT_URI to $SHELL_RC..."
        echo "" >> "$SHELL_RC"
        echo "export LIBVIRT_DEFAULT_URI='qemu:///system'" >> "$SHELL_RC"
        fix "LIBVIRT_DEFAULT_URI added to $SHELL_RC"
    fi

    # Fix polkit
    if [ ! -f /etc/polkit-1/rules.d/50-libvirt.rules ]; then
        echo "Creating polkit rule..."
        sudo tee /etc/polkit-1/rules.d/50-libvirt.rules > /dev/null << 'POLKIT'
polkit.addRule(function(action, subject) {
    if (action.id == "org.libvirt.unix.manage" &&
        subject.isInGroup("libvirt")) {
            return polkit.Result.YES;
    }
});
POLKIT
        fix "Polkit rule created"
    fi

    # Fix storage pool
    if ! virsh pool-info default &>/dev/null; then
        echo "Creating default storage pool..."
        sudo mkdir -p /var/lib/libvirt/images
        sudo chown -R "$USER:libvirt" /var/lib/libvirt/images
        sudo chmod 775 /var/lib/libvirt/images
        sudo virsh pool-define-as --name default --type dir --target /var/lib/libvirt/images
        sudo virsh pool-start default
        sudo virsh pool-autostart default
        fix "Default storage pool created"
    fi

    # Fix modules-load.d
    if [ ! -f /etc/modules-load.d/kvm.conf ]; then
        echo "Creating /etc/modules-load.d/kvm.conf..."
        printf 'kvm\nkvm_intel\n' | sudo tee /etc/modules-load.d/kvm.conf > /dev/null
        fix "kvm modules-load config created"
    fi

    if [ ! -f /etc/modules-load.d/tun.conf ]; then
        echo "Creating /etc/modules-load.d/tun.conf..."
        echo 'tun' | sudo tee /etc/modules-load.d/tun.conf > /dev/null
        fix "tun modules-load config created"
    fi

    # Restart libvirtd to pick up config changes
    echo ""
    echo "Restarting libvirtd to apply config changes..."
    sudo systemctl restart libvirtd
    fix "libvirtd restarted"

    echo ""
    echo "=== Auto-fix complete ==="
    echo ""
    echo "Remaining manual steps:"
    echo "  1. Log out and back in (for group/shell changes)"
    echo "  2. For GPU passthrough: add intel_iommu=on iommu=pt to GRUB (requires reboot)"
    echo "  3. Create VMs: ./scripts/create-vm.sh --name myvm --type dev"
fi
