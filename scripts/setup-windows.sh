#!/bin/bash
# AI-OS Windows VM Setup Script
# Deploys a Windows VM using dockur/windows in Podman
# Uses QEMU/KVM inside a container for fully unattended Windows installation

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

WINDOWS_VERSION="${WINDOWS_VERSION:-11}"
RAM_SIZE="${RAM_SIZE:-4G}"
CPU_CORES="${CPU_CORES:-2}"
DISK_SIZE="${DISK_SIZE:-26G}"
WIN_USERNAME="${WIN_USERNAME:-Docker}"
WIN_PASSWORD="${WIN_PASSWORD:-}"
WIN_KEY="${WIN_KEY:-}"
WINDOWS_DIR="/srv/podman/windows"
COMPOSE_FILE="$WINDOWS_DIR/podman-compose.yml"
SECRET_FILE="$WINDOWS_DIR/.windows_secret"

for arg in "$@"; do
    case "$arg" in
        -h|--help)
            echo "Usage: $0 [OPTIONS]"
            echo "  Deploy a Windows VM using dockur/windows in Podman"
            echo ""
            echo "Options:"
            echo "  --version VERSION   Windows version (default: 11)"
            echo "                      11=Win11 Pro, 10=Win10 Pro, 10l=Win10 LTSC,"
            echo "                      2022=Server 2022, xp=XP Pro, etc."
            echo "  --ram SIZE          RAM allocation (default: 4G)"
            echo "  --cpus N            CPU cores (default: 2)"
            echo "  --disk SIZE         Disk size (default: 26G)"
            echo "  --username NAME     Windows username (default: Docker)"
            echo "  --key KEY           Windows product key (evaluation key by default)"
            echo "  --force             Reinstall even if container exists"
            echo ""
            echo "Environment variables:"
            echo "  WINDOWS_VERSION     Same as --version"
            echo "  RAM_SIZE            Same as --ram"
            echo "  CPU_CORES           Same as --cpus"
            echo "  DISK_SIZE           Same as --disk"
            echo "  WIN_USERNAME        Same as --username"
            echo "  WIN_PASSWORD        Windows login password (prompted if not set)"
            echo "  WIN_KEY             Windows product key"
            echo ""
            echo "  WARNING: Env vars are visible in /proc — prefer interactive prompts"
            echo "  for passwords and product keys."
            echo ""
            echo "Access:"
            echo "  Web viewer (setup): http://127.0.0.1:8006"
            echo "  RDP (after install): 127.0.0.1:3389"
            echo ""
            echo "Examples:"
            echo "  $0                              # Windows 11 Pro, 4G RAM"
            echo "  $0 --version 10l --ram 3G       # Windows 10 LTSC, 3G RAM"
            echo "  $0 --version 2022 --disk 128G   # Windows Server 2022, 128G disk"
            exit 0
            ;;
    esac
done

require_root "$@"

FORCE=false
while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)
            [ $# -lt 2 ] && { err "--version requires a value"; exit 1; }
            WINDOWS_VERSION="$2"; shift 2 ;;
        --ram)
            [ $# -lt 2 ] && { err "--ram requires a value"; exit 1; }
            RAM_SIZE="$2"; shift 2 ;;
        --cpus)
            [ $# -lt 2 ] && { err "--cpus requires a value"; exit 1; }
            CPU_CORES="$2"; shift 2 ;;
        --disk)
            [ $# -lt 2 ] && { err "--disk requires a value"; exit 1; }
            DISK_SIZE="$2"; shift 2 ;;
        --username)
            [ $# -lt 2 ] && { err "--username requires a value"; exit 1; }
            WIN_USERNAME="$2"; shift 2 ;;
        --key)
            [ $# -lt 2 ] && { err "--key requires a value"; exit 1; }
            WIN_KEY="$2"; shift 2 ;;
        --force)
            FORCE=true; shift ;;
        *)
            err "Unknown option: $1"; exit 1 ;;
    esac
done

if ! validate_username "$WIN_USERNAME"; then
    exit 1
fi

if [[ ! "$RAM_SIZE" =~ ^[0-9]+[GgMm]$ ]]; then
    err "Invalid RAM size: '$RAM_SIZE' (expected format: 4G, 512M)"
    exit 1
fi

if ! validate_numeric "$CPU_CORES" "CPU cores"; then
    exit 1
fi

if [[ ! "$DISK_SIZE" =~ ^[0-9]+[GgMm]$ ]]; then
    err "Invalid disk size: '$DISK_SIZE' (expected format: 26G, 512M)"
    exit 1
fi

size_to_mb() {
    local size="$1"
    local num="${size%[GgMm]}"
    local unit="${size##*[0-9]}"
    case "$unit" in
        [Gg]) echo $((num * 1024)) ;;
        [Mm]) echo "$num" ;;
        *)    echo "$num" ;;
    esac
}

if [ -n "$WIN_PASSWORD" ]; then
    warn "WIN_PASSWORD set via env var — visible in /proc to all users"
    warn "Prefer the interactive prompt for better security"
fi

echo "========================================="
echo " AI-OS Windows VM Setup"
echo "========================================="

echo ""
echo "[1] Checking prerequisites..."

if [ ! -e /dev/kvm ]; then
    err "/dev/kvm not found. KVM is required for usable performance."
    err "Enable virtualization in BIOS and load kvm module."
    exit 1
fi
ok "/dev/kvm available"

if [ ! -e /dev/net/tun ]; then
    err "/dev/net/tun not found. Required for Windows VM networking."
    err "Load tun module: sudo modprobe tun"
    exit 1
fi
ok "/dev/net/tun available"

if ! command -v podman &>/dev/null; then
    info "Podman not found"
    ask "Install podman now? [y/N]"
    if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
        pacman -S --needed --noconfirm podman
        ok "podman installed"
    else
        err "Podman is required. Install with: pacman -S podman"
        exit 1
    fi
else
    ok "podman installed"
fi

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
else
    ok "podman-compose installed"
fi

AVAILABLE_RAM_KB=$(grep MemAvailable /proc/meminfo | awk '{print $2}')
AVAILABLE_RAM_MB=$((AVAILABLE_RAM_KB / 1024))
RAM_MB=$(size_to_mb "$RAM_SIZE")
if [ "$AVAILABLE_RAM_MB" -lt "$((RAM_MB + 1024))" ]; then
    warn "Only $((AVAILABLE_RAM_MB / 1024))GB RAM available, $((RAM_MB / 1024))GB requested"
    warn "Consider shutting down other VMs: virsh shutdown ai-vm"
    ask "Continue anyway? [y/N]"
    if [ "$ANSWER" != "y" ] && [ "$ANSWER" != "Y" ]; then
        exit 0
    fi
else
    ok "$((AVAILABLE_RAM_MB / 1024))GB RAM available ($((RAM_MB / 1024))GB requested)"
fi

AVAILABLE_DISK_KB=$(df /srv | tail -1 | awk '{print $4}')
AVAILABLE_DISK_GB=$((AVAILABLE_DISK_KB / 1024 / 1024))
DISK_MB=$(size_to_mb "$DISK_SIZE")
DISK_GB=$((DISK_MB / 1024))
if [ "$AVAILABLE_DISK_GB" -lt "$((DISK_GB + 16))" ]; then
    err "Only ${AVAILABLE_DISK_GB}GB disk free, ${DISK_GB}GB + ~16GB ISO/overhead needed"
    exit 1
fi
ok "${AVAILABLE_DISK_GB}GB disk free"

if command -v virsh &>/dev/null; then
    RUNNING_VMS=$(virsh list --name-only 2>/dev/null | grep -c . || true)
    if [ "$RUNNING_VMS" -gt 0 ]; then
        warn "VMs currently running: $(virsh list --name-only 2>/dev/null | tr '\n' ' ')"
        warn "Total VM RAM may exceed host capacity with Windows added"
    fi
fi

# --- Configuration ---
echo ""
echo "[2] Configuration"

if [ -z "$WIN_PASSWORD" ]; then
    ask_secret "Set Windows login password (blank for no password):"
    WIN_PASSWORD="$ANSWER"
fi
if [ -z "$WIN_PASSWORD" ]; then
    warn "No password set — Windows will have NO login password"
    warn "Anyone with RDP access can log in without authentication"
    ask "Continue with blank password? [y/N]"
    if [ "$ANSWER" != "y" ] && [ "$ANSWER" != "Y" ]; then
        ask_secret "Set Windows login password:"
        WIN_PASSWORD="$ANSWER"
    fi
fi

echo "  Version:  Windows $WINDOWS_VERSION"
echo "  RAM:      $RAM_SIZE"
echo "  CPUs:     $CPU_CORES"
echo "  Disk:     $DISK_SIZE"
echo "  Username: $WIN_USERNAME"
echo "  Password: $( [ -n "$WIN_PASSWORD" ] && echo '(set)' || echo '(blank)' )"
echo "  Key:      $( [ -n "$WIN_KEY" ] && echo '(set)' || echo '(evaluation)' )"

# --- Create directories ---
echo ""
echo "[3] Setting up directories..."

mkdir -p "$WINDOWS_DIR"/{storage,shared}
ok "Directories created at $WINDOWS_DIR"

# --- Create secret file ---
echo ""
echo "[3.5] Creating password secret file..."

(umask 077
 printf '%s\n' "PASSWORD=$WIN_PASSWORD" > "$SECRET_FILE"
 if [ -n "$WIN_KEY" ]; then
     printf '%s\n' "KEY=$WIN_KEY" >> "$SECRET_FILE"
 fi)
chown root:root "$SECRET_FILE" 2>/dev/null || true
ok "Password stored in $SECRET_FILE (permissions: 600)"

# --- Create compose file ---
echo ""
echo "[4] Creating podman-compose.yml..."

if [ -f "$COMPOSE_FILE" ] && [ "$FORCE" = false ]; then
    warn "podman-compose.yml already exists (not overwriting)"
    warn "Your --version/--ram/--cpus/--disk flags are IGNORED for existing compose"
    warn "Use --force to regenerate the compose file"
else
    (umask 077; tee "$COMPOSE_FILE" > /dev/null << COMPOSE
services:
  windows:
    image: docker.io/dockurr/windows:latest
    container_name: windows
    networks:
      - windows-net
    ports:
      - "127.0.0.1:8006:8006"
      - "127.0.0.1:3389:3389/tcp"
      - "127.0.0.1:3389:3389/udp"
    env_file:
      - .windows_secret
    environment:
      VERSION: "$WINDOWS_VERSION"
      RAM_SIZE: "$RAM_SIZE"
      CPU_CORES: "$CPU_CORES"
      DISK_SIZE: "$DISK_SIZE"
      USERNAME: "$WIN_USERNAME"
      LANGUAGE: "en"
      KEYBOARD: "en-US"
    devices:
      - /dev/kvm
      - /dev/net/tun
    cap_add:
      - NET_ADMIN
    volumes:
      - $WINDOWS_DIR/storage:/storage
      - $WINDOWS_DIR/shared:/shared
    restart: unless-stopped
    stop_grace_period: 2m

networks:
  windows-net:
    driver: bridge
    internal: false
    enable_ipv6: false
    ipam:
      driver: default
COMPOSE
    )
    ok "podman-compose.yml created"
fi

# --- Deploy ---
echo ""
echo "[5] Deploying Windows VM..."

if podman ps --format '{{.Names}}' | grep -q '^windows$'; then
    ok "Windows container already running"
elif podman ps -a --format '{{.Names}}' | grep -q '^windows$' && [ "$FORCE" = false ]; then
    info "Windows container exists but is stopped"
    ask "Start existing container? [Y/n]"
    if [ "$ANSWER" != "n" ] && [ "$ANSWER" != "N" ]; then
        podman start windows
        ok "Windows container started"
    fi
else
    if [ "$FORCE" = true ] && podman ps -a --format '{{.Names}}' | grep -q '^windows$'; then
        warn "Removing existing Windows container (--force)"
        warn "Disk image is preserved — Windows will resume, not reinstall"
        ask "Delete disk image for a clean install? [y/N]"
        if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
            podman rm -f windows 2>/dev/null || true
            rm -rf "$WINDOWS_DIR/storage"
            mkdir -p "$WINDOWS_DIR/storage"
            ok "Disk image deleted — will perform clean install"
        else
            podman rm -f windows 2>/dev/null || true
        fi
    fi

    # Check if image exists locally
    IMAGE="docker.io/dockurr/windows:latest"
    if ! podman image inspect "$IMAGE" &>/dev/null; then
        info "Windows VM image not found locally"
        echo ""
        echo "  The dockurr/windows image is ~1.5 GB."
        echo "  On first run, it will also download the Windows ISO (~8 GB)."
        echo "  Total download: ~9.5 GB"
        echo ""
        ask "Download the Windows VM image now? [y/N]"
        if [ "$ANSWER" != "y" ] && [ "$ANSWER" != "Y" ]; then
            info "Aborted. Download manually with: podman pull $IMAGE"
            exit 0
        fi
        echo "  Pulling $IMAGE..."
    else
        echo "  Starting Windows container..."
        echo "  First run will download the Windows ISO (~8GB)."
        echo "  Installation takes 15-30 minutes depending on disk speed."
    fi
    podman-compose -f "$COMPOSE_FILE" up -d
    ok "Container started"
fi

# --- Verify ---
echo ""
echo "[6] Checking status..."

sleep 5

if podman ps --format '{{.Names}}' | grep -q '^windows$'; then
    ok "Windows container is running"
else
    err "Windows container not running. Check: podman logs windows"
    exit 1
fi

# --- Summary ---
echo ""
echo "========================================="
echo -e " ${GREEN}Windows VM deployed!${NC}"
echo ""
echo " Web viewer (for setup): http://127.0.0.1:8006"
echo " RDP (after install):    127.0.0.1:3389"
echo " Username: $WIN_USERNAME"
echo " Password: $( [ -n "$WIN_PASSWORD" ] && echo '(set)' || echo '(blank)' )"
echo ""
echo " Status:   podman logs -f windows"
echo " Stop:     podman-compose -f $COMPOSE_FILE down"
echo " Restart:  podman-compose -f $COMPOSE_FILE up -d"
echo ""
echo " IMPORTANT:"
echo "   - First boot downloads the ISO and installs Windows (~20 min)"
echo "   - Use the web viewer to monitor installation progress"
echo "   - After Windows is installed, install Tailscale inside for"
echo "     remote RDP access over your tailnet"
echo "   - Shared folder: $WINDOWS_DIR/shared (appears as 'Shared' on desktop)"
echo "========================================="
