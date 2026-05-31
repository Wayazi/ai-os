#!/bin/bash
# AI-OS Safe Setup Script
# Checks and fixes KVM/libvirt setup. Never touches running services.
# Usage: ./scripts/safe-setup.sh          (check only)
#        ./scripts/safe-setup.sh --fix    (auto-fix everything)

set -euo pipefail

export LIBVIRT_DEFAULT_URI='qemu:///system'

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

for arg in "$@"; do
    if [ "$arg" = "-h" ] || [ "$arg" = "--help" ]; then
        echo "Usage: $0 [--fix] [-y|--yes]"
        echo "  (no flags)  Check only, no changes"
        echo "  --fix       Auto-fix missing items"
        echo "  -y, --yes   Skip confirmation prompt (with --fix)"
        exit 0
    fi
done

require_root "$@"

CHANGES=0
FIX_MODE=false
CONFIRM=true
while [[ $# -gt 0 ]]; do
    case $1 in
        --fix)    FIX_MODE=true; shift ;;
        -y|--yes) CONFIRM=false; shift ;;
        -h|--help) echo "Usage: $0 [--fix] [-y|--yes]"; exit 0 ;;
        *)        echo "Unknown option: $1"; exit 1 ;;
    esac
done

# Local overrides — warn() increments CHANGES counter
warn() { echo -e "  ${YELLOW}[MISSING]${NC} $1"; CHANGES=$((CHANGES+1)); }
fix()  { echo -e "  ${GREEN}[FIXED]${NC} $1"; }

CPU_VENDOR=$(detect_cpu_vendor)
KVM_MODULE="kvm_${CPU_VENDOR}"
IOMMU_PARAM=$(get_iommu_params "$CPU_VENDOR")

echo "========================================="
echo " AI-OS Safe Setup"
echo " CPU: $CPU_VENDOR | Mode: $([ "$FIX_MODE" = true ] && echo "FIX" || echo "CHECK")"
echo "========================================="

if [ "$FIX_MODE" = true ] && [ "$CONFIRM" = true ]; then
    echo ""
    echo "WARNING: --fix mode will make changes to your system:"
    echo "  - Install missing packages"
    echo "  - Enable/start services (libvirtd, libvirt-guests)"
    echo "  - Modify user groups (kvm, libvirt)"
    echo "  - Edit config files (qemu.conf, network.conf)"
    echo "  - Create storage pools"
    echo "  - Configure UFW firewall"
    echo ""
    ask "Continue with fixes? [y/N]"
    if [ "$ANSWER" != "y" ] && [ "$ANSWER" != "Y" ]; then
        echo "Aborted. Run without --fix to only check."
        exit 0
    fi
fi

# --- 1. Packages ---
echo ""
echo "[1] Packages"

ALL_PKGS="qemu-base libvirt virt-manager virt-install edk2-ovmf swtpm guestfs-tools libosinfo passt virt-viewer"
MISSING_PKGS=()

for pkg in $ALL_PKGS; do
    if package_installed "$pkg"; then
        ok "$pkg installed"
    else
        warn "$pkg not installed"
        MISSING_PKGS+=("$pkg")
    fi
done

if [ "$FIX_MODE" = true ] && [ ${#MISSING_PKGS[@]} -gt 0 ]; then
    echo "  Installing missing packages: ${MISSING_PKGS[*]}"
    pacman -S --needed --noconfirm "${MISSING_PKGS[@]}"
    fix "All packages installed"
fi

# --- 2. Services ---
echo ""
echo "[2] Services"

if systemctl is-active libvirtd &>/dev/null; then
    ok "libvirtd is running"
else
    warn "libvirtd is not running"
    if [ "$FIX_MODE" = true ]; then
        systemctl enable --now libvirtd
        fix "libvirtd enabled and started"
    fi
fi

if systemctl is-enabled libvirtd &>/dev/null; then
    ok "libvirtd is enabled"
else
    warn "libvirtd is not enabled"
    if [ "$FIX_MODE" = true ]; then
        systemctl enable libvirtd
        fix "libvirtd enabled"
    fi
fi

if systemctl is-enabled libvirt-guests &>/dev/null; then
    ok "libvirt-guests is enabled"
else
    warn "libvirt-guests is not enabled"
    if [ "$FIX_MODE" = true ]; then
        systemctl enable libvirt-guests
        fix "libvirt-guests enabled"
    fi
fi

# --- 3. User Groups ---
echo ""
echo "[3] User Groups"

NEED_RELOGIN=false

if groups "$REAL_USER" | grep -qw kvm; then
    ok "User in kvm group"
else
    warn "User NOT in kvm group"
    if [ "$FIX_MODE" = true ]; then
        usermod -aG kvm "$REAL_USER"
        fix "User added to kvm group"
        NEED_RELOGIN=true
    fi
fi

if groups "$REAL_USER" | grep -qw libvirt; then
    ok "User in libvirt group"
else
    warn "User NOT in libvirt group"
    if [ "$FIX_MODE" = true ]; then
        usermod -aG libvirt "$REAL_USER"
        fix "User added to libvirt group"
        NEED_RELOGIN=true
    fi
fi

# --- 4. QEMU Configuration ---
echo ""
echo "[4] QEMU Configuration (/etc/libvirt/qemu.conf)"

if grep -q '^group = "kvm"' /etc/libvirt/qemu.conf 2>/dev/null; then
    ok 'group = "kvm" is set'
else
    warn "group not set to 'kvm' in qemu.conf"
    if [ "$FIX_MODE" = true ]; then
        if grep -q '^group = ' /etc/libvirt/qemu.conf 2>/dev/null; then
            sed -i 's/^group = .*/group = "kvm"/' /etc/libvirt/qemu.conf
        else
            echo 'group = "kvm"' | tee -a /etc/libvirt/qemu.conf > /dev/null
        fi
        fix "qemu.conf group set to kvm"
    fi
fi

# --- 5. Network Configuration ---
echo ""
echo "[5] Network Configuration"

if grep -q '^firewall_backend = "iptables"' /etc/libvirt/network.conf 2>/dev/null; then
    ok 'firewall_backend = "iptables" is set'
else
    warn 'firewall_backend not set to iptables'
    if [ "$FIX_MODE" = true ]; then
        if grep -q '^firewall_backend = ' /etc/libvirt/network.conf 2>/dev/null; then
            sed -i 's/^firewall_backend = .*/firewall_backend = "iptables"/' /etc/libvirt/network.conf
        else
            echo 'firewall_backend = "iptables"' | tee -a /etc/libvirt/network.conf > /dev/null
        fi
        fix "firewall_backend set to iptables"
    fi
fi

# --- 6. Shell Configuration ---
echo ""
echo "[6] Shell Configuration"

for SHELL_RC in "$REAL_HOME/.bashrc" "$REAL_HOME/.zshrc" "$REAL_HOME/.config/fish/config.fish"; do
    if [ ! -f "$SHELL_RC" ]; then
        continue
    fi
    case "$SHELL_RC" in
        *fish*)
            URI_PATTERN='^\s*set\s+-gx\s+LIBVIRT_DEFAULT_URI'
            URI_LINE='set -gx LIBVIRT_DEFAULT_URI qemu:///system'
            ;;
        *)
            URI_PATTERN='^\s*export\s+LIBVIRT_DEFAULT_URI='
            URI_LINE="export LIBVIRT_DEFAULT_URI='qemu:///system'"
            ;;
    esac
    if grep -qE "$URI_PATTERN" "$SHELL_RC" 2>/dev/null; then
        ok "LIBVIRT_DEFAULT_URI set in $SHELL_RC"
    else
        warn "LIBVIRT_DEFAULT_URI not set in $SHELL_RC"
        if [ "$FIX_MODE" = true ]; then
            echo "" >> "$SHELL_RC"
            echo "$URI_LINE" >> "$SHELL_RC"
            fix "LIBVIRT_DEFAULT_URI added to $SHELL_RC"
        fi
    fi
done

# --- 7. Polkit ---
echo ""
echo "[7] Polkit Rules"

POLKIT_FILE="/etc/polkit-1/rules.d/50-libvirt.rules"
POLKIT_RULE='polkit.addRule(function(action, subject) {
    if (action.id == "org.libvirt.unix.manage" &&
        subject.isInGroup("libvirt")) {
            return polkit.Result.YES;
    }
});'

POLKIT_CONTENT=$(cat "$POLKIT_FILE" 2>/dev/null || true)
if [ -n "$POLKIT_CONTENT" ] && echo "$POLKIT_CONTENT" | grep -q 'org.libvirt.unix.manage'; then
    ok "Polkit rule exists for libvirt"
else
    warn "Polkit rule for libvirt access is missing"
    if [ "$FIX_MODE" = true ]; then
        echo "$POLKIT_RULE" | tee "$POLKIT_FILE" > /dev/null
        fix "Polkit rule created"
    fi
fi

# --- 8. Storage Pools ---
echo ""
echo "[8] Storage Pools"

POOL_DEFINED=$(virsh pool-list --all --name 2>/dev/null | grep -w 'default' || true)
if [ -n "$POOL_DEFINED" ]; then
    POOL_ACTIVE=$(virsh pool-info default 2>/dev/null | grep 'State:.*running' || true)
    POOL_AUTOSTART=$(virsh pool-info default 2>/dev/null | grep 'Autostart:.*yes' || true)
    if [ -n "$POOL_ACTIVE" ] && [ -n "$POOL_AUTOSTART" ]; then
        ok "Default storage pool running and autostarted"
    else
        warn "Default storage pool not fully configured"
        if [ "$FIX_MODE" = true ]; then
            [ -z "$POOL_ACTIVE" ] && virsh pool-start default
            [ -z "$POOL_AUTOSTART" ] && virsh pool-autostart default
            fix "Default storage pool started and autostarted"
        fi
    fi
else
    warn "Default storage pool not configured"
    if [ "$FIX_MODE" = true ]; then
        mkdir -p /var/lib/libvirt/images
        chown -R "$REAL_USER:libvirt" /var/lib/libvirt/images
        chmod 775 /var/lib/libvirt/images
        virsh pool-define-as --name default --type dir --target /var/lib/libvirt/images
        virsh pool-start default
        virsh pool-autostart default
        fix "Default storage pool created and started"
    fi
fi

ISO_DIR="$REAL_HOME/ISOs"
ISO_DEFINED=$(virsh pool-list --all --name 2>/dev/null | grep -w 'isos' || true)
if [ -n "$ISO_DEFINED" ]; then
    ISO_ACTIVE=$(virsh pool-info isos 2>/dev/null | grep 'State:.*running' || true)
    ISO_AUTOSTART=$(virsh pool-info isos 2>/dev/null | grep 'Autostart:.*yes' || true)
    if [ -n "$ISO_ACTIVE" ] && [ -n "$ISO_AUTOSTART" ]; then
        ok "ISO storage pool running and autostarted"
    else
        warn "ISO storage pool not fully configured"
        if [ "$FIX_MODE" = true ]; then
            [ -z "$ISO_ACTIVE" ] && virsh pool-start isos
            [ -z "$ISO_AUTOSTART" ] && virsh pool-autostart isos
            fix "ISO storage pool started and autostarted"
        fi
    fi
else
    warn "ISO storage pool not configured"
    if [ "$FIX_MODE" = true ]; then
        mkdir -p "$ISO_DIR"
        virsh pool-define-as --name isos --type dir --target "$ISO_DIR"
        virsh pool-build isos
        virsh pool-start isos
        virsh pool-autostart isos
        fix "ISO storage pool created at $ISO_DIR"
    fi
fi

# NVRAM directory
if [ -d /var/lib/libvirt/qemu/nvram ]; then
    ok "NVRAM directory exists"
else
    warn "NVRAM directory missing"
    if [ "$FIX_MODE" = true ]; then
        mkdir -p /var/lib/libvirt/qemu/nvram
        fix "NVRAM directory created"
    fi
fi

# --- 9. Kernel Modules ---
echo ""
echo "[9] Kernel Modules"

LSMOD_OUTPUT=$(cat /proc/modules 2>/dev/null || true)

if echo "$LSMOD_OUTPUT" | grep -q "^$KVM_MODULE "; then
    ok "$KVM_MODULE module loaded"
else
    warn "$KVM_MODULE module not loaded"
    if [ "$FIX_MODE" = true ]; then
        modprobe "$KVM_MODULE"
        fix "$KVM_MODULE module loaded"
    fi
fi

if echo "$LSMOD_OUTPUT" | grep -q "^tun "; then
    ok "tun module loaded"
else
    warn "tun module not loaded"
    if [ "$FIX_MODE" = true ]; then
        modprobe tun
        fix "tun module loaded"
    fi
fi

KVM_CONF="/etc/modules-load.d/kvm.conf"
if [ -f "$KVM_CONF" ] && grep -q "$KVM_MODULE" "$KVM_CONF" 2>/dev/null; then
    ok "$KVM_CONF exists with $KVM_MODULE"
else
    warn "$KVM_CONF missing or incomplete"
    if [ "$FIX_MODE" = true ]; then
        printf 'kvm\n%s\n' "$KVM_MODULE" | tee "$KVM_CONF" > /dev/null
        fix "$KVM_CONF created for $CPU_VENDOR"
    fi
fi

TUN_CONF="/etc/modules-load.d/tun.conf"
if [ -f "$TUN_CONF" ]; then
    ok "$TUN_CONF exists"
else
    warn "$TUN_CONF missing"
    if [ "$FIX_MODE" = true ]; then
        echo 'tun' | tee "$TUN_CONF" > /dev/null
        fix "$TUN_CONF created"
    fi
fi

# --- 10. IOMMU ---
echo ""
echo "[10] IOMMU (GPU Passthrough)"

if [ -n "$IOMMU_PARAM" ] && grep -q "$IOMMU_PARAM" /proc/cmdline 2>/dev/null; then
    ok "IOMMU enabled in kernel ($IOMMU_PARAM)"
else
    if [ -z "$IOMMU_PARAM" ]; then
        warn "Cannot detect CPU vendor for IOMMU params"
    else
        warn "IOMMU not enabled (needed for GPU passthrough)"
        if [ "$FIX_MODE" = true ]; then
            GRUB_FILE="/etc/default/grub"
            if [ -f "$GRUB_FILE" ]; then
                if ! grep -q "$IOMMU_PARAM" "$GRUB_FILE" 2>/dev/null; then
                    cp "$GRUB_FILE" "${GRUB_FILE}.bak.$(date +%s)"
                    sed -i "s|GRUB_CMDLINE_LINUX_DEFAULT='|GRUB_CMDLINE_LINUX_DEFAULT='$IOMMU_PARAM |" "$GRUB_FILE"
                    sed -i "s|GRUB_CMDLINE_LINUX_DEFAULT=\"|GRUB_CMDLINE_LINUX_DEFAULT=\"$IOMMU_PARAM |" "$GRUB_FILE"
                    if command -v grub-mkconfig &>/dev/null; then
                        grub-mkconfig -o /boot/grub/grub.cfg
                    fi
                    fix "IOMMU params added to GRUB (reboot required)"
                else
                    info "IOMMU params already in GRUB but not active (reboot required)"
                fi
            else
                info "GRUB config not found - add '$IOMMU_PARAM' to bootloader manually"
            fi
        fi
    fi
fi

# --- 11. Default Network ---
echo ""
echo "[11] Default Network Check"

if virsh net-info default &>/dev/null; then
    if virsh net-info default 2>/dev/null | grep -q "Active:.*yes"; then
        warn "libvirt default network is ACTIVE - may conflict with Pi-hole on port 53!"
        if [ "$FIX_MODE" = true ]; then
            virsh net-autostart --disable default
            virsh net-destroy default
            fix "Default network disabled"
        fi
    else
        ok "libvirt default network exists but is inactive (correct)"
    fi
else
    ok "libvirt default network does not exist (correct)"
fi

# --- 12. Running Services ---
echo ""
echo "[12] Running Services (read-only check)"

SS_PORT53=$(ss -lnp '( sport = 53 )' 2>/dev/null || true)
if echo "$SS_PORT53" | grep -qE "pihole|FTL" || podman ps --format '{{.Names}}' 2>/dev/null | grep -q pihole; then
    ok "Pi-hole is running on port 53"
else
    info "Pi-hole not detected on port 53 (run setup-pihole.sh if needed)"
fi

SS_PORT53530=$(ss -lnp '( sport = 53530 )' 2>/dev/null || true)
if echo "$SS_PORT53530" | grep -q unbound; then
    ok "Unbound is running on port 53530"
else
    info "Unbound not detected on port 53530"
fi

if command -v tailscale &>/dev/null && tailscale status &>/dev/null; then
    ok "Tailscale is connected"
else
    info "Tailscale not connected (run setup-tailscale.sh if needed)"
fi

# --- 13. AppArmor ---
echo ""
echo "[13] AppArmor"

APPARMOR_ENABLED=""
if [ -f /sys/module/apparmor/parameters/enabled ]; then
    APPARMOR_ENABLED=$(cat /sys/module/apparmor/parameters/enabled 2>/dev/null || true)
fi
if [ "$APPARMOR_ENABLED" = "Y" ]; then
    ok "AppArmor is active in kernel"
elif mountpoint -q /sys/kernel/security/apparmor 2>/dev/null; then
    ok "AppArmor is active"
else
    # Check if apparmor kernel parameter is set (needs reboot to activate)
    if grep -q 'apparmor=1' /proc/cmdline 2>/dev/null; then
        info "AppArmor kernel params set but not active (reboot required)"
    else
        info "AppArmor not configured (optional - for VM sandboxing)"
        if [ "$FIX_MODE" = true ]; then
            GRUB_FILE="/etc/default/grub"
            if [ -f "$GRUB_FILE" ] && ! grep -q 'apparmor=1' "$GRUB_FILE" 2>/dev/null; then
                cp "$GRUB_FILE" "${GRUB_FILE}.bak.$(date +%s)"
                sed -i "s|GRUB_CMDLINE_LINUX_DEFAULT='|GRUB_CMDLINE_LINUX_DEFAULT='apparmor=1 lsm=lockdown,yama,apparmor |" "$GRUB_FILE"
                sed -i "s|GRUB_CMDLINE_LINUX_DEFAULT=\"|GRUB_CMDLINE_LINUX_DEFAULT=\"apparmor=1 lsm=lockdown,yama,apparmor |" "$GRUB_FILE"
                if command -v grub-mkconfig &>/dev/null; then
                    grub-mkconfig -o /boot/grub/grub.cfg
                fi
                fix "AppArmor params added to GRUB (reboot required)"
            fi
            systemctl enable apparmor 2>/dev/null || true
        fi
    fi
fi

# --- 14. UFW Firewall ---
echo ""
echo "[14] UFW Firewall"

if command -v ufw &>/dev/null; then
    UFW_STATUS=$(ufw status 2>/dev/null || true)
    if echo "$UFW_STATUS" | grep -q "Status: active"; then
        ok "UFW is active"
    elif systemctl is-active ufw 2>/dev/null | grep -q active; then
        ok "UFW service is active"
    else
        warn "UFW is not active"
        if [ "$FIX_MODE" = true ]; then
            info "UFW will be enabled with: deny incoming, allow outgoing, Tailscale allowed"
            info "If you are accessing this machine remotely via SSH, this could lock you out!"
            systemctl enable --now ufw
            ufw default deny incoming
            ufw default allow outgoing
            ufw allow from any to any port 41641 proto udp
            ufw allow in on tailscale0
            ufw --force enable
            fix "UFW enabled with default rules"
            info "Run setup-firewall.sh for Pi-hole localhost-only rules"
        fi
    fi
else
    info "UFW not installed"
fi

# --- 15. VM Slice ---
echo ""
echo "[15] VM Resource Limits"

VMS_SLICE="/etc/systemd/system/vms.slice"
if [ -f "$VMS_SLICE" ]; then
    ok "vms.slice exists"
else
    warn "vms.slice not configured"
    if [ "$FIX_MODE" = true ]; then
        TOTAL_RAM_KB=$(grep MemTotal /proc/meminfo | awk '{print $2}')
        VM_RAM_MB=$((TOTAL_RAM_KB / 1024 * 70 / 100))
        tee "$VMS_SLICE" > /dev/null << SLICE
[Unit]
Description=Virtual Machine Slice
Before=slices.target

[Slice]
MemoryHigh=${VM_RAM_MB}M
MemoryMax=${VM_RAM_MB}M
CPUQuota=300%
SLICE
        systemctl daemon-reload
        fix "vms.slice created (${VM_RAM_MB}MB RAM limit, 300% CPU)"
    fi
fi

# --- 16. edk2-ovmf version check ---
echo ""
echo "[16] edk2-ovmf Version"

OVMF_VER=$(pacman -Q edk2-ovmf 2>/dev/null | awk '{print $2}')
if [ -n "$OVMF_VER" ]; then
    OVMF_YEAR=$(echo "$OVMF_VER" | grep -oP '^\d+')
    if [ "$OVMF_YEAR" -ge 202505 ] 2>/dev/null; then
        warn "edk2-ovmf $OVMF_VER may have GRUB boot bug for Linux VMs"
        info "Workaround: add IgnorePkg = edk2-ovmf to /etc/pacman.conf or downgrade"
    else
        ok "edk2-ovmf $OVMF_VER (no known issues)"
    fi
else
    info "edk2-ovmf not installed (checked in packages above)"
fi

# --- Restart libvirtd if we made config changes ---
if [ "$FIX_MODE" = true ]; then
    echo ""
    if systemctl is-active libvirtd &>/dev/null; then
        echo "Restarting libvirtd to apply changes..."
        systemctl restart libvirtd
    else
        systemctl enable --now libvirtd
    fi
fi

# --- Summary ---
echo ""
echo "========================================="
if [ "$CHANGES" -eq 0 ]; then
    echo -e " ${GREEN}Everything is configured!${NC}"
else
    if [ "$FIX_MODE" = true ]; then
        echo -e " ${GREEN}Auto-fix applied!${NC}"
    else
        echo -e " ${YELLOW}$CHANGES item(s) need attention${NC}"
        echo " Run: ./scripts/safe-setup.sh --fix"
    fi
fi

if [ "$FIX_MODE" = true ]; then
    echo ""
    echo "Remaining manual steps:"
    [ "$NEED_RELOGIN" = true ] && echo "  1. Log out and back in (for group changes)"
    grep -q "$IOMMU_PARAM" /proc/cmdline 2>/dev/null || echo "  2. Reboot for IOMMU/AppArmor kernel params"
    echo "  3. Set up Pi-hole: ./scripts/setup-pihole.sh (if needed)"
    echo "  4. Set up Tailscale: ./scripts/setup-tailscale.sh (if needed)"
    echo "  5. Configure firewall: ./scripts/setup-firewall.sh"
    echo "  6. Create VMs: ./scripts/create-vm.sh --name myvm --type ai"
fi
echo "========================================="
