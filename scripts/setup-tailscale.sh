#!/bin/bash
# AI-OS Tailscale Setup Script
# Installs and configures Tailscale for secure VM access

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

for arg in "$@"; do
    if [ "$arg" = "-h" ] || [ "$arg" = "--help" ]; then
        echo "Usage: $0"
        echo "  Installs and configures Tailscale for secure VM access"
        exit 0
    fi
done

require_root "$@"

echo "========================================="
echo " AI-OS Tailscale Setup"
echo "========================================="

# --- 1. Install Tailscale ---
echo ""
echo "[1] Installation"

if command -v tailscale &>/dev/null; then
    ok "Tailscale already installed ($(tailscale version 2>/dev/null | head -1))"
else
    info "Tailscale not installed"
    ask "Install Tailscale now? [y/N]"
    if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
        pacman -S --needed --noconfirm tailscale
        ok "Tailscale installed"
    else
        echo "  Skipping Tailscale installation"
        exit 0
    fi
fi

# --- 2. Enable service ---
echo ""
echo "[2] Service"

if systemctl is-active tailscaled &>/dev/null; then
    ok "tailscaled is running"
else
    warn "tailscaled is not running"
    systemctl enable --now tailscaled
    ok "tailscaled enabled and started"
fi

# --- 3. Authenticate ---
echo ""
echo "[3] Authentication"

if tailscale status &>/dev/null; then
    ok "Tailscale is connected"
    TS_IP=$(tailscale ip -4 2>/dev/null || echo "unknown")
    TS_HOST=$(tailscale status --self 2>/dev/null | awk '{print $2}' || echo "unknown")
    info "IP: $TS_IP | Hostname: $TS_HOST"
else
    warn "Tailscale is not authenticated"
    echo ""
    echo "  Starting Tailscale authentication..."
    echo "  A browser window will open. Log in to your Tailscale account."
    echo ""
    ask "Authenticate now? [Y/n]"
    if [ "$ANSWER" != "n" ] && [ "$ANSWER" != "N" ]; then
        tailscale up
        sleep 3
        if tailscale status &>/dev/null; then
            TS_IP=$(tailscale ip -4 2>/dev/null || echo "unknown")
            ok "Tailscale connected! IP: $TS_IP"
        else
            info "Authentication may still be in progress. Run 'tailscale status' to check."
        fi
    fi
fi

# --- 4. SSH ---
echo ""
echo "[4] Tailscale SSH"

if tailscale status --self 2>/dev/null | grep -q "SSH"; then
    ok "Tailscale SSH is enabled"
else
    warn "Tailscale SSH not enabled"
    ask "Enable Tailscale SSH on this machine? [Y/n]"
    if [ "$ANSWER" != "n" ] && [ "$ANSWER" != "N" ]; then
        tailscale set --ssh
        ok "Tailscale SSH enabled"
    fi
fi

# --- 5. Exit node ---
echo ""
echo "[5] Exit Node"

ask "Advertise this machine as a Tailscale exit node? [y/N]"
if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
    tailscale set --advertise-exit-node
    ok "Exit node advertised"
    info "Approve exit node in Tailscale admin console: https://login.tailscale.com/admin/machines"
fi

# --- 6. Operator ---
echo ""
echo "[6] User Operator"

if tailscale status &>/dev/null; then
    tailscale set --operator="$REAL_USER" 2>/dev/null || true
    ok "Tailscale operator set to $REAL_USER"
fi

# --- 7. Tags (info only) ---
echo ""
echo "[7] Device Tags"

info "Tag your devices in the Tailscale admin console for ACL control:"
info "  Host: --advertise-tags=tag:vm-kau,tag:exit-node"
info "  AI VM: --advertise-tags=tag:ai-os,tag:vm-kau"
info "  Admin: https://login.tailscale.com/admin/machines"

# --- Summary ---
echo ""
echo "========================================="
echo -e " ${GREEN}Tailscale setup complete!${NC}"
echo ""
TS_IP=$(tailscale ip -4 2>/dev/null || echo "N/A")
TS_HOST=$(tailscale status --self 2>/dev/null | awk '{print $2}' || echo "N/A")
echo " IP: $TS_IP"
echo " Hostname: $TS_HOST"
echo ""
echo " SSH from another device: ssh $REAL_USER@$TS_IP"
echo " Admin console: https://login.tailscale.com/admin"
echo ""
echo " Next: Run setup-firewall.sh to configure UFW"
echo "========================================="
