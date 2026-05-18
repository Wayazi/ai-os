#!/bin/bash
# QEMU/KVM Setup Script for CachyOS/Arch Linux
# Run with: ./setup-kvm.sh

set -e

echo "=== QEMU/KVM Setup Script ==="

echo ""
echo "Checking hardware virtualization..."
if grep -E "vmx|svm" /proc/cpuinfo > /dev/null; then
    echo "  Virtualization supported"
else
    echo "  No hardware virtualization found!"
    exit 1
fi

if [ -e /dev/kvm ]; then
    echo "  /dev/kvm exists"
else
    echo "  /dev/kvm not found!"
    exit 1
fi

echo ""
echo "Installing packages..."
sudo pacman -S --needed qemu-full libvirt virt-manager virt-install virt-viewer edk2-ovmf swtpm guestfs-tools libosinfo

echo ""
echo "Enabling libvirtd service..."
sudo systemctl enable --now libvirtd

echo ""
echo "Enabling libvirt-guests service (auto-shutdown VMs on host shutdown)..."
sudo systemctl enable libvirt-guests

echo ""
echo "Adding user to kvm and libvirt groups..."
sudo usermod -aG kvm,libvirt "$USER"
echo "Note: You may need to log out and back in for group changes to take effect."

echo ""
echo "Fixing KVM group permission in qemu.conf..."
if grep -q '^group = ' /etc/libvirt/qemu.conf; then
    sudo sed -i 's/^group = .*/group = "kvm"/' /etc/libvirt/qemu.conf
else
    echo 'group = "kvm"' | sudo tee -a /etc/libvirt/qemu.conf
fi

echo ""
echo "Configuring firewall backend..."
if ! grep -q 'firewall_backend' /etc/libvirt/network.conf; then
    echo 'firewall_backend = "iptables"' | sudo tee -a /etc/libvirt/network.conf
else
    echo "  Already configured"
fi

echo ""
echo "Setting default libvirt URI..."
SHELL_RC="$HOME/.bashrc"
if [ -n "$ZSH_VERSION" ]; then
    SHELL_RC="$HOME/.zshrc"
fi
if ! grep -q 'LIBVIRT_DEFAULT_URI' "$SHELL_RC" 2>/dev/null; then
    echo "" >> "$SHELL_RC"
    echo "export LIBVIRT_DEFAULT_URI='qemu:///system'" >> "$SHELL_RC"
    echo "  Added to $SHELL_RC"
else
    echo "  Already configured"
fi

echo ""
echo "Configuring polkit rules for password-less access..."
POLKIT_FILE="/etc/polkit-1/rules.d/50-libvirt.rules"
if [ ! -f "$POLKIT_FILE" ]; then
    sudo tee "$POLKIT_FILE" > /dev/null << 'POLKIT'
polkit.addRule(function(action, subject) {
    if (action.id == "org.libvirt.unix.manage" &&
        subject.isInGroup("libvirt")) {
            return polkit.Result.YES;
    }
});
POLKIT
    echo "  Created $POLKIT_FILE"
else
    echo "  Already exists"
fi

echo ""
echo "Configuring storage pool..."
if ! virsh pool-info default &>/dev/null; then
    sudo mkdir -p /var/lib/libvirt/images
    sudo chown -R "$USER:libvirt" /var/lib/libvirt/images
    sudo chmod 775 /var/lib/libvirt/images
    sudo virsh pool-define-as --name default --type dir --target /var/lib/libvirt/images
    sudo virsh pool-start default
    sudo virsh pool-autostart default
    echo "  Default pool created"
else
    echo "  Default pool already exists"
fi

echo ""
echo "Verifying installation..."
if virsh version > /dev/null 2>&1; then
    echo "  libvirt connection working"
else
    echo "  libvirt connection failed"
    echo "  Try: newgrp kvm"
fi

echo ""
echo "Running host validation..."
virt-host-validate qemu || true

echo ""
echo "=== Setup Complete ==="
echo ""
echo "Important next steps:"
echo "  1. LOG OUT AND LOG BACK IN (or run 'newgrp kvm')"
echo "  2. Do NOT enable libvirt default network (conflicts with Pi-hole on port 53)"
echo "  3. Create VMs: ./scripts/create-vm.sh --name myvm --type dev"
echo "  4. Install Tailscale inside VMs for secure access"
echo ""
echo "Note: IOMMU is not yet enabled. For GPU passthrough, add:"
echo "  intel_iommu=on iommu=pt"
echo "to GRUB_CMDLINE_LINUX_DEFAULT in /etc/default/grub, then:"
echo "  sudo grub-mkconfig -o /boot/grub/grub.cfg && sudo reboot"
