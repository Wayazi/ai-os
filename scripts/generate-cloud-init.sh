#!/bin/bash
# AI-OS Cloud-Init Generator
# Generates cloud-init ISO for automated VM provisioning
# Pre-installs: qemu-guest-agent, Tailscale, curl, git

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

for arg in "$@"; do
    if [ "$arg" = "-h" ] || [ "$arg" = "--help" ]; then
        echo "Usage: $0 --hostname <name> [options]"
        echo "  --hostname <name>       VM hostname (default: ai-vm)"
        echo "  --username <username>   Default user (default: ai-os)"
        echo "  --ssh-key <pubkey>      SSH public key (default: ~/.ssh/id_ed25519.pub)"
        echo "  --tailscale-key <key>   Tailscale auth key"
        echo "  --output <path>         Output ISO path (default: ./seed-<hostname>.iso)"
        echo "  --cleanup               Delete temp cloud-init dir after ISO creation"
        exit 0
    fi
done

require_root "$@"

usage() {
    echo "Usage: $0 [options]"
    echo ""
    echo "  --hostname <name>      VM hostname (default: ai-vm)"
    echo "  --username <name>      VM username (default: ai-os)"
    echo "  --ssh-key <pubkey>     SSH public key (or ~/.ssh/id_ed25519.pub)"
    echo "  --tailscale-key <key>  Tailscale auth key (optional, for auto-join)"
    echo "  --output <path>        Output ISO path (default: ./seed-<hostname>.iso)"
    echo "  -h, --help             Show this help"
    exit 1
}

VM_HOSTNAME="ai-vm"
VM_USERNAME="ai-os"
SSH_KEY=""
TS_AUTHKEY=""
OUTPUT=""
CLEANUP=false

while [[ $# -gt 0 ]]; do
    case $1 in
        --hostname)      VM_HOSTNAME="$2"; shift 2 ;;
        --username)      VM_USERNAME="$2"; shift 2 ;;
        --ssh-key)       SSH_KEY="$2"; shift 2 ;;
        --tailscale-key) TS_AUTHKEY="$2"; shift 2 ;;
        --output)        OUTPUT="$2"; shift 2 ;;
        --cleanup)       CLEANUP=true; shift ;;
        -h|--help)       usage ;;
        *)               echo "Unknown option: $1"; usage ;;
    esac
done

if ! validate_hostname "$VM_HOSTNAME"; then
    exit 1
fi

if ! validate_username "$VM_USERNAME"; then
    exit 1
fi

if [ -z "$SSH_KEY" ]; then
    if [ -f "$REAL_HOME/.ssh/id_ed25519.pub" ]; then
        SSH_KEY=$(cat "$REAL_HOME/.ssh/id_ed25519.pub")
    elif [ -f "$REAL_HOME/.ssh/id_rsa.pub" ]; then
        SSH_KEY=$(cat "$REAL_HOME/.ssh/id_rsa.pub")
    else
        ask "No SSH key found. Enter your public key:"
        SSH_KEY="$ANSWER"
    fi
fi

if [ -z "$OUTPUT" ]; then
    OUTPUT="./seed-${VM_HOSTNAME}.iso"
fi

echo "========================================="
echo " AI-OS Cloud-Init Generator"
echo " Hostname: $VM_HOSTNAME"
echo " Username: $VM_USERNAME"
echo " Output: $OUTPUT"
echo "========================================="

# --- Check genisoimage ---
if ! command -v genisoimage &>/dev/null && ! command -v mkisofs &>/dev/null; then
    ask "cdrtools is needed for ISO generation. Install now? [y/N]"
    if [ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ]; then
        pacman -S --needed --noconfirm cdrtools
        ok "cdrtools installed"
    else
        err "cdrtools is required. Aborting."
        exit 1
    fi
fi

# --- Create temp directory ---
CLOUD_DIR=$(mktemp -d)
trap 'rm -rf "$CLOUD_DIR"' EXIT

# --- meta-data ---
echo ""
echo "[1] Generating meta-data..."

cat > "$CLOUD_DIR/meta-data" << META
instance-id: ${VM_HOSTNAME}-$(date +%s)
local-hostname: ${VM_HOSTNAME}
META
ok "meta-data created"

# --- user-data ---
echo ""
echo "[2] Generating user-data..."

TS_LOGIN=""
if [ -n "$TS_AUTHKEY" ]; then
    if [[ ! "$TS_AUTHKEY" =~ ^tskey-auth-[a-zA-Z0-9-]+$ ]]; then
        echo "Warning: Tailscale auth key format looks unusual"
        echo "Expected format: tskey-auth-xxxxxxxxxxxxx"
    fi
    TS_LOGIN="tailscale up --authkey=${TS_AUTHKEY} --ssh"
fi

cat > "$CLOUD_DIR/user-data" << USERDATA
#cloud-config
hostname: ${VM_HOSTNAME}
manage_etc_hosts: true

users:
  - name: ${VM_USERNAME}
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    lock_passwd: true
    ssh_authorized_keys:
      - ${SSH_KEY}

packages:
  - qemu-guest-agent
  - curl
  - git
  - wget
  - ca-certificates
  - gnupg

write_files:
  - path: /etc/systemd/system/ollama.service
    content: |
      [Unit]
      Description=Ollama Service
      After=network.target

      [Service]
      ExecStart=/usr/local/bin/ollama serve
      Restart=always
      RestartSec=3

      [Install]
      WantedBy=default.target
    owner: root:root
    permissions: '0644'

runcmd:
  - systemctl enable --now qemu-guest-agent
  - curl -fsSL https://pkgs.tailscale.com/stable/ubuntu/noble.noarmor.gpg -o /usr/share/keyrings/tailscale-archive-keyring.gpg
  - curl -fsSL https://pkgs.tailscale.com/stable/ubuntu/noble.tailscale-keyring.list -o /etc/apt/sources.list.d/tailscale.list
  - apt-get update
  - apt-get install -y tailscale
  - echo "Downloading Ollama install script..."
  - curl -fsSL https://ollama.com/install.sh -o /tmp/ollama-install.sh
  - sh /tmp/ollama-install.sh
  - rm -f /tmp/ollama-install.sh
  - systemctl enable --now ollama
  - ufw default deny incoming
  - ufw default allow outgoing
  - ufw allow in on tailscale0
  - ufw --force enable
USERDATA

if [ -n "$TS_LOGIN" ]; then
    sed -i "/- apt-get install -y tailscale/a\\  - ${TS_LOGIN}" "$CLOUD_DIR/user-data"
fi
ok "user-data created"

# --- Security note ---
echo ""
info "NOTE: Tailscale is installed via official apt repo (GPG-verified)."
info "      Ollama is installed via official install script (no repo available)."
info "      The script is downloaded to /tmp first, then executed — not piped."
info "      Review the script: https://ollama.com/install.sh"

# --- Generate ISO ---
echo ""
echo "[3] Generating cloud-init ISO..."

if command -v genisoimage &>/dev/null; then
    genisoimage -output "$OUTPUT" -volid cidata -joliet -rock "$CLOUD_DIR/meta-data" "$CLOUD_DIR/user-data"
elif command -v mkisofs &>/dev/null; then
    mkisofs -output "$OUTPUT" -volid cidata -joliet -rock "$CLOUD_DIR/meta-data" "$CLOUD_DIR/user-data"
fi

ok "ISO created at $OUTPUT"

if [ -n "$TS_AUTHKEY" ]; then
    echo ""
    warn "SECURITY: Tailscale auth key is stored in PLAINTEXT on this ISO."
    warn "Delete the ISO after VM provisioning: rm -f $OUTPUT"
    warn "Use ephemeral keys (tskey-auth-...ephemeral) to limit exposure."
fi

if [ "$CLEANUP" = true ]; then
    rm -rf "$CLOUD_DIR"
    ok "Temporary cloud-init directory cleaned up"
fi

# --- Usage ---
echo ""
echo "========================================="
echo -e " ${GREEN}Cloud-init ISO ready!${NC}"
echo ""
echo " Use with create-vm.sh:"
echo "   virt-install \\"
echo "     --name ${VM_HOSTNAME} \\"
echo "     --ram 3072 --vcpus 3 \\"
echo "     --disk size=50 \\"
echo "     --cdrom ~/ISOs/ubuntu-24.04-server.iso \\"
echo "     --disk path=${OUTPUT},device=cdrom \\"
echo "     --os-variant ubuntu24.04 \\"
echo "     --network user \\"
echo "     --graphics vnc"
echo ""
echo " Or attach to existing VM:"
echo "   virsh attach-disk ${VM_HOSTNAME} ${OUTPUT} hda --type cdrom --mode readonly"
echo "========================================="
