#!/bin/bash
# AI-OS Common Library
set -euo pipefail
# Shared functions for all AI-OS scripts
# Source from scripts: source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Output functions
ok()   { echo -e "  ${GREEN}[OK]${NC} $1"; }
warn() { echo -e "  ${YELLOW}[WARN]${NC} $1"; }
err()  { echo -e "  ${RED}[ERROR]${NC} $1"; }
info() { echo -e "  ${BLUE}[INFO]${NC} $1"; }
ask()  { echo -ne "  ${YELLOW}$1${NC} "; read -r ANSWER; }
ask_secret()  { echo -ne "  ${YELLOW}$1${NC} "; read -rs ANSWER; echo ""; }

# Require root — auto-elevate with sudo if not root
require_root() {
    if [ "$(id -u)" -ne 0 ]; then
        echo "This script requires root. Re-running with sudo..."
        exec sudo "$0" "$@"
    fi
    REAL_USER="${SUDO_USER:-$(whoami)}"
    REAL_HOME=$(getent passwd "$REAL_USER" | cut -d: -f6)
    if [ -z "$REAL_HOME" ]; then
        echo "ERROR: Cannot determine home directory for $REAL_USER"
        exit 1
    fi
}

# Validate VM name (alphanumeric, underscore, hyphen only)
validate_vm_name() {
    local name="$1"
    if [[ ! "$name" =~ ^[a-zA-Z0-9_-]+$ ]]; then
        err "Invalid VM name: '$name'"
        info "Use only alphanumeric characters, underscores, and hyphens"
        return 1
    fi
    return 0
}

# Validate hostname (RFC 952 + modern extensions)
validate_hostname() {
    local name="$1"
    if [[ ! "$name" =~ ^[a-zA-Z0-9]([a-zA-Z0-9_-]{0,61}[a-zA-Z0-9])?$ ]]; then
        err "Invalid hostname: '$name'"
        info "Use alphanumeric, dashes, underscores (1-63 chars, no leading/trailing dash)"
        return 1
    fi
    return 0
}

# Validate username (alphanumeric, underscore, hyphen)
validate_username() {
    local name="$1"
    if [[ ! "$name" =~ ^[a-zA-Z0-9_-]+$ ]]; then
        err "Invalid username: '$name'"
        info "Use alphanumeric, underscores, and hyphens"
        return 1
    fi
    return 0
}

# Validate numeric value
validate_numeric() {
    local value="$1"
    local name="${2:-value}"
    if [[ ! "$value" =~ ^[0-9]+$ ]]; then
        err "$name must be a positive number"
        return 1
    fi
    return 0
}

# Validate path (no traversal sequences)
validate_path() {
    local path="$1"
    case "$path" in
        ..|../*|*/../*|*/..)
            err "Path traversal detected: '$path'"
            return 1
            ;;
    esac
    return 0
}

# Wait for service to be active
wait_for_service() {
    local service="$1"
    local max_attempts="${2:-30}"
    local attempt=1

    while [ $attempt -le $max_attempts ]; do
        if systemctl is-active "$service" &>/dev/null; then
            return 0
        fi
        sleep 1
        attempt=$((attempt + 1))
    done
    return 1
}

# Check if command exists
require_command() {
    local cmd="$1"
    if ! command -v "$cmd" &>/dev/null; then
        err "Required command not found: $cmd"
        return 1
    fi
    return 0
}

# Check if package is installed (Arch Linux)
package_installed() {
    local pkg="$1"
    pacman -Qi "$pkg" &>/dev/null
}

# Get CPU vendor for KVM module
detect_cpu_vendor() {
    if grep -q 'vmx' /proc/cpuinfo 2>/dev/null; then
        echo "intel"
    elif grep -q 'svm' /proc/cpuinfo 2>/dev/null; then
        echo "amd"
    else
        echo "unknown"
    fi
}

# Get IOMMU parameters for CPU vendor
get_iommu_params() {
    local vendor="$1"
    case "$vendor" in
        intel) echo "intel_iommu=on iommu=pt" ;;
        amd)   echo "amd_iommu=on iommu=pt" ;;
        *)     echo "" ;;
    esac
}

# Get libvirt default pool path
get_pool_path() {
    local pool="${1:-default}"
    virsh pool-dumpxml "$pool" 2>/dev/null | grep -oP "target path='\K[^']+" || echo "/var/lib/libvirt/images"
}
