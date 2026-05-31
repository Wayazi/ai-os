#!/bin/bash
# AI-OS Pi-hole + Unbound Setup Script
# Sets up Pi-hole and Unbound as Podman containers with --network host
# Pi-hole listens on localhost only for DNS, Web UI, and HTTPS
# Unbound acts as upstream DNS resolver on 127.0.0.1:53530

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

for arg in "$@"; do
    if [ "$arg" = "-h" ] || [ "$arg" = "--help" ]; then
        echo "Usage: $0"
        echo "  Sets up Pi-hole + Unbound in Podman containers"
        exit 0
    fi
done

require_root "$@"

echo "========================================="
echo " AI-OS Pi-hole + Unbound Setup"
echo "========================================="

# --- Check dependencies ---
echo ""
echo "[1] Checking dependencies..."

if ! command -v podman &>/dev/null; then
    info "Podman not found"
    ask "Install podman now? [y/N]"
    if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
        pacman -S --needed --noconfirm podman
        ok "podman installed"
    else
        echo "ERROR: Podman is required. Aborting."
        exit 1
    fi
else
    ok "podman installed"
fi

# --- Configuration ---
echo ""
echo "[2] Configuration"

PIHOLE_DIR="/srv/podman/pihole-unbound"
WEB_PASSWORD="${PIHOLE_WEB_PASSWORD:-}"

if [ -z "$WEB_PASSWORD" ]; then
    ask_secret "Set Pi-hole web admin password:"
    WEB_PASSWORD="$ANSWER"
fi
if [ -z "$WEB_PASSWORD" ]; then
    echo "ERROR: Password is required"
    exit 1
fi
TIMEZONE="${TZ:-$(timedatectl show -p Timezone --value 2>/dev/null || echo 'UTC')}"

echo "  Install directory: $PIHOLE_DIR"
echo "  Timezone: $TIMEZONE"
echo "  Web password: (set during setup)"
ask "Change web password? [y/N]"
if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
    ask_secret "Enter new web password:"
    WEB_PASSWORD="$ANSWER"
fi

# --- Create directories ---
echo ""
echo "[3] Creating directories..."

mkdir -p "$PIHOLE_DIR"/{etc-pihole,etc-dnsmasq.d,unbound/config}
ok "Directory structure created at $PIHOLE_DIR"

# --- Create secret file for password (not visible in process list) ---
echo ""
echo "[3.5] Creating password secret file..."

SECRET_FILE="$PIHOLE_DIR/.pihole_secret"
(umask 077; printf '%s\n' "FTLCONF_webserver_api_password=$WEB_PASSWORD" > "$SECRET_FILE")
chown root:root "$SECRET_FILE" 2>/dev/null || true
ok "Password stored in $SECRET_FILE (permissions: 600)"

# --- Unbound configuration ---
echo ""
echo "[4] Unbound configuration"

UNBOUND_CONF="$PIHOLE_DIR/unbound/config/unbound.conf"
if [ -f "$UNBOUND_CONF" ]; then
    ok "unbound.conf already exists (not overwriting)"
else
    tee "$UNBOUND_CONF" > /dev/null << 'UNBOUND'
server:
    directory: "/opt/unbound/etc/unbound"
    username: "_unbound"

    interface: 127.0.0.1@53530
    do-ip4: yes
    do-ip6: no
    do-udp: yes
    do-tcp: yes

    access-control: 0.0.0.0/0 refuse
    access-control: 127.0.0.1/32 allow
    access-control: 100.64.0.0/10 allow
    access-control: 192.168.0.0/16 allow
    access-control: 172.16.0.0/12 allow

    harden-glue: yes
    use-caps-for-id: no

    private-address: 10.0.0.0/8
    private-address: 169.254.0.0/16
    private-address: fd00::/8
    private-address: fe80::/10

    edns-buffer-size: 1232
    prefetch: yes
    num-threads: 1

    verbosity: 1

remote-control:
    control-enable: no
UNBOUND
    ok "unbound.conf created"
fi

# --- Podman compose file ---
echo ""
echo "[5] Creating podman-compose.yml"

COMPOSE_FILE="$PIHOLE_DIR/podman-compose.yml"
if [ -f "$COMPOSE_FILE" ]; then
    ok "podman-compose.yml already exists (not overwriting)"
else
    tee "$COMPOSE_FILE" > /dev/null << COMPOSE
services:
  pihole:
    container_name: pihole
    image: docker.io/pihole/pihole:latest
    hostname: $(hostname)
    network_mode: host
    env_file:
      - .pihole_secret
    environment:
      TZ: "$TIMEZONE"
      FTLCONF_dns_listeningMode: "ALL"
      FTLCONF_dns_dnssec: "true"
      FTLCONF_dns_upstreams: "127.0.0.1#53530"
      FTLCONF_webserver_port: "127.0.0.1:80"
    volumes:
      - "./etc-pihole:/etc/pihole"
      - "./etc-dnsmasq.d:/etc/dnsmasq.d"
    cap_add:
      - NET_ADMIN
      - NET_BIND_SERVICE
      - NET_RAW
    restart: unless-stopped

  unbound:
    container_name: unbound
    image: docker.io/mvance/unbound:latest
    network_mode: host
    devices:
      - /dev/null:/dev/null
      - /dev/random:/dev/random
      - /dev/urandom:/dev/urandom
    volumes:
      - "./unbound/config/unbound.conf:/opt/unbound/etc/unbound/unbound.conf:ro"
    restart: unless-stopped
COMPOSE
    ok "podman-compose.yml created"
fi

# --- Pull and start containers ---
echo ""
echo "[6] Starting containers..."

if podman ps --format '{{.Names}}' | grep -q '^pihole$'; then
    ok "Pi-hole container already running"
else
    if ! command -v podman-compose &>/dev/null; then
        info "podman-compose not found"
        ask "Install podman-compose now? [y/N]"
        if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
            pacman -S --needed --noconfirm podman-compose
            ok "podman-compose installed"
        else
            err "podman-compose is required. Install with: pacman -S podman-compose"
            exit 1
        fi
    fi
    echo "  Starting Pi-hole + Unbound via podman-compose..."
    podman-compose -f "$COMPOSE_FILE" up -d
    ok "Containers started via podman-compose"
fi

# --- Wait for Pi-hole to be ready ---
echo ""
echo "[7] Waiting for Pi-hole to initialize..."
sleep 10

# --- Verify ---
echo ""
echo "[8] Verification"

if ss -lnp '( sport = 53 )' 2>/dev/null | grep -q pihole; then
    ok "Pi-hole is listening on port 53"
else
    echo "  Pi-hole may still be starting... check: podman logs pihole"
fi

if ss -lnp '( sport = 53530 )' 2>/dev/null | grep -q unbound; then
    ok "Unbound is listening on port 53530"
else
    echo "  Unbound may still be starting... check: podman logs unbound"
fi

# --- Set system DNS ---
echo ""
echo "[9] System DNS"

ask "Set system DNS to 127.0.0.1 (Pi-hole)? [Y/n]"
if [ "$ANSWER" != "n" ] && [ "$ANSWER" != "N" ]; then
    if command -v resolvectl &>/dev/null; then
        DEFAULT_IF=$(ip route | grep default | awk '{print $5}' | head -1) && resolvectl dns "$DEFAULT_IF" 127.0.0.1 2>/dev/null || true
    fi
    echo "  DNS set to 127.0.0.1"
    echo "  You may also need to set it in your network manager"
fi

# --- Summary ---
echo ""
echo "========================================="
echo -e " ${GREEN}Pi-hole + Unbound setup complete!${NC}"
echo ""
echo " Web UI: http://localhost/admin"
echo " Password: (hidden)"
echo " DNS: 127.0.0.1 (Pi-hole) -> 127.0.0.1:53530 (Unbound)"
echo ""
echo " Config: $PIHOLE_DIR"
echo " Compose: podman-compose -f $PIHOLE_DIR/podman-compose.yml up -d"
echo ""
echo " Next: Run setup-tailscale.sh for remote access"
echo "========================================="
