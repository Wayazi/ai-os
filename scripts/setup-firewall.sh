#!/bin/bash
# AI-OS Firewall Setup Script
# Configures UFW with Pi-hole localhost-only rules and Tailscale allow
# Usage: ./scripts/setup-firewall.sh          (check only)
#        ./scripts/setup-firewall.sh --apply  (apply changes)

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

APPLY_MODE=false
if [ "${1:-}" = "--apply" ]; then
    APPLY_MODE=true
fi

for arg in "$@"; do
    if [ "$arg" = "-h" ] || [ "$arg" = "--help" ]; then
        echo "Usage: $0 [--apply]"
        echo "  (no flags)  Check only, no changes"
        echo "  --apply     Apply firewall rules"
        exit 0
    fi
done

require_root "$@"

echo "========================================="
echo " AI-OS Firewall Setup (UFW)"
echo " Mode: $([ "$APPLY_MODE" = true ] && echo "APPLY" || echo "CHECK")"
echo "========================================="

# --- 1. Install UFW ---
echo ""
echo "[1] Installation"

if command -v ufw &>/dev/null; then
    ok "UFW installed"
else
    info "UFW not installed"
    if [ "$APPLY_MODE" = true ]; then
        ask "Install UFW now? [y/N]"
        if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
            pacman -S --needed --noconfirm ufw
            ok "UFW installed"
        else
            echo "  Skipping UFW installation"
        fi
    fi
fi

# --- 2. Enable UFW ---
echo ""
echo "[2] Enable UFW"

if ufw status 2>/dev/null | grep -q "Status: active"; then
    ok "UFW is active"
else
    info "UFW is not active"
    if [ "$APPLY_MODE" = true ]; then
        echo ""
        echo "  WARNING: Enabling UFW will:"
        echo "    - Block all incoming connections"
        echo "    - Allow only Tailscale and localhost"
        echo ""
        ask "Enable UFW now? [y/N]"
        if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
            systemctl enable --now ufw
            ufw default deny incoming
            ufw default allow outgoing
            ufw --force enable
            ok "UFW enabled"
        else
            echo "  Skipping UFW enable"
        fi
    fi
fi

# --- 3. Tailscale rules ---
echo ""
echo "[3] Tailscale Rules"

if ufw status 2>/dev/null | grep -q "tailscale0"; then
    ok "Tailscale interface rules exist"
else
    info "Tailscale interface rules missing"
    if [ "$APPLY_MODE" = true ]; then
        echo "  Note: This allows ALL traffic from Tailscale devices"
        ask "Add Tailscale rules? [y/N]"
        if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
            ufw allow in on tailscale0
            ok "Tailscale rules added"
        fi
    fi
fi

if ufw status 2>/dev/null | grep -q "41641"; then
    ok "Tailscale UDP port rule exists"
else
    info "Tailscale UDP port rule missing"
    if [ "$APPLY_MODE" = true ]; then
        ask "Add Tailscale UDP 41641 rule? [y/N]"
        if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
            ufw allow from any to any port 41641 proto udp
            ok "Tailscale UDP 41641 allowed"
        fi
    fi
fi

# --- 4. Pi-hole localhost-only rules ---
echo ""
echo "[4] Pi-hole Localhost-Only Rules"

PIHOLE_RULES_NEEDED=false

if ! ufw status 2>/dev/null | grep -q "53/tcp.*127.0.0.1"; then
    PIHOLE_RULES_NEEDED=true
fi
if ! ufw status 2>/dev/null | grep -q "53/udp.*127.0.0.1"; then
    PIHOLE_RULES_NEEDED=true
fi

if [ "$PIHOLE_RULES_NEEDED" = false ]; then
    ok "Pi-hole localhost-only rules exist"
else
    info "Pi-hole localhost-only rules missing"
    if [ "$APPLY_MODE" = true ]; then
        ask "Add Pi-hole localhost rules (DNS 53, Web 80, HTTPS 443 for future use)? [y/N]"
        if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
            ufw allow to 127.0.0.1 port 53 proto tcp
            ufw allow to 127.0.0.1 port 53 proto udp
            ufw allow to 127.0.0.1 port 80 proto tcp
            ufw allow to 127.0.0.1 port 443 proto tcp
            ok "Pi-hole localhost-only rules added"
        fi
    fi
fi

# --- 5. KDE Connect (optional) ---
echo ""
echo "[5] KDE Connect"

if ufw status 2>/dev/null | grep -q "1716.*DENY"; then
    ok "KDE Connect port 1716 already denied"
else
    info "KDE Connect port 1716 not blocked"
    if [ "$APPLY_MODE" = true ]; then
        ask "Block external KDE Connect access (port 1716)? [y/N]"
        if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
            ufw deny 1716
            ok "KDE Connect port 1716 denied"
        fi
    fi
fi

# --- 6. Status ---
echo ""
echo "[6] Current UFW Status"
ufw status numbered

# --- Summary ---
echo ""
echo "========================================="
if [ "$APPLY_MODE" = true ]; then
    echo -e " ${GREEN}Firewall setup complete!${NC}"
else
    echo " Check complete. Run with --apply to make changes."
fi
echo ""
echo " Pi-hole: localhost only (53, 80, 443*)"
echo " Tailscale: all traffic + SSH (22)"
echo " Default: deny incoming, allow outgoing"
echo ""
echo " Edit rules: sudo ufw delete <num> && sudo ufw <new-rule>"
echo "========================================="
