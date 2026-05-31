#!/bin/bash
# setup-openclaw.sh - Deploy OpenClaw AI agent on an AI-OS VM
#
# This script installs OpenClaw using Docker (no npm required).
# OpenClaw is a self-hosted AI agent that connects to messaging platforms
# like Telegram, Discord, WhatsApp, and more.
#
# Usage: sudo ./setup-openclaw.sh [options]
#
# Options:
#   --dir <path>           Installation directory (default: /opt/openclaw)
#   --provider <name>      LLM provider: anthropic, openai, openrouter, ollama, zhipu, zai
#   --api-key <key>        API key (prompted interactively if not provided)
#   --model <model-id>     Model ID (provider-specific, see docs)
#   --tailscale-ip <ip>    Bind dashboard to Tailscale IP for remote access
#   --tailscale-sidecar    Use Tailscale sidecar for isolated networking (recommended)
#   --ts-authkey <key>     Tailscale auth key for sidecar mode
#   --hostname <name>      Hostname for Tailscale sidecar (default: openclaw)
#   --use-ollama           Configure for local Ollama (sets provider to ollama)
#   --force                Reinstall even if already installed
#   -h, --help             Show this help message
#
# Examples:
#   sudo ./setup-openclaw.sh --provider openrouter --model "zai/glm-5"
#   sudo ./setup-openclaw.sh --provider zai --tailscale-sidecar --ts-authkey tskey-auth-xxx
#   sudo ./setup-openclaw.sh --use-ollama
#   sudo ./setup-openclaw.sh --provider anthropic --tailscale-ip 100.64.1.2

set -euo pipefail

# ============================================
# HELP (works without sudo)
# ============================================

show_help() {
    cat << 'EOF'
setup-openclaw.sh - Deploy OpenClaw AI agent on an AI-OS VM

USAGE:
    sudo ./setup-openclaw.sh [options]

OPTIONS:
    --dir <path>           Installation directory (default: /opt/openclaw)
    --provider <name>      LLM provider: anthropic, openai, openrouter, ollama, zhipu, zai
    --api-key <key>        API key (prompted interactively if not provided)
    --model <model-id>     Model ID (provider-specific)
    --tailscale-ip <ip>    Bind dashboard to Tailscale IP for remote access
    --tailscale-sidecar    Use Tailscale sidecar for isolated networking (recommended)
    --ts-authkey <key>     Tailscale auth key for sidecar mode
    --hostname <name>      Hostname for Tailscale sidecar (default: openclaw)
    --use-ollama           Configure for local Ollama (sets provider to ollama)
    --force                Reinstall even if already installed
    -h, --help             Show this help message

PROVIDERS:
    anthropic    Claude models (requires ANTHROPIC_API_KEY)
    openai       GPT models (requires OPENAI_API_KEY)
    openrouter   Access to many models including GLM, Kimi, DeepSeek
    ollama       Local models via Ollama (no API key needed)
    zhipu        GLM models directly from Zhipu AI (requires ZHIPU_API_KEY)
    zai          Z.AI GLM models with credits (requires ZAI_API_KEY)

EXAMPLES:
    # Install with Z.AI using Tailscale sidecar (recommended for remote access)
    sudo ./setup-openclaw.sh --provider zai --tailscale-sidecar --ts-authkey tskey-auth-xxx

    # Install with OpenRouter
    sudo ./setup-openclaw.sh --provider openrouter --model "zai/glm-5"

    # Install with local Ollama
    sudo ./setup-openclaw.sh --use-ollama

    # Install with Anthropic Claude and Tailscale IP binding
    sudo ./setup-openclaw.sh --provider anthropic --model "claude-sonnet-4-20250514" --tailscale-ip 100.64.1.2

REQUIREMENTS:
    - Docker and Docker Compose installed
    - At least 2GB RAM available
    - At least 10GB disk space
    - API key from chosen provider (except Ollama)
    - Tailscale auth key (if using --tailscale-sidecar)

SECURITY NOTES:
    - OpenClaw has full system access within its container
    - API keys are stored in .env file with mode 600
    - Dashboard binds to localhost by default (use Tailscale for remote access)
    - Container runs as non-root user (uid 1000)
    - Tailscale sidecar provides isolated networking with automatic HTTPS

For more information: https://docs.openclaw.ai/
EOF
}

# Check for --help before requiring root
for arg in "$@"; do
    case "$arg" in
        -h|--help)
            show_help
            exit 0
            ;;
    esac
done

# ============================================
# SOURCE LIBRARY AND REQUIRE ROOT
# ============================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_root "$@"

# ============================================
# CONSTANTS AND DEFAULTS
# ============================================

readonly OPENCLAW_DIR_DEFAULT="/opt/openclaw"
readonly OPENCLAW_IMAGE="ghcr.io/openclaw/openclaw:latest"
readonly DASHBOARD_PORT=18789
readonly MIN_RAM_GB=2
readonly MIN_DISK_GB=10

# ============================================
# VARIABLES
# ============================================

OPENCLAW_DIR="$OPENCLAW_DIR_DEFAULT"
PROVIDER=""
API_KEY=""
MODEL=""
TAILSCALE_IP=""
TAILSCALE_SIDECAR=false
TS_AUTHKEY=""
TS_HOSTNAME="openclaw"
USE_OLLAMA=false
FORCE=false

# ============================================
# PARSE ARGUMENTS
# ============================================

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dir)
            OPENCLAW_DIR="$2"
            shift 2
            ;;
        --provider)
            PROVIDER="$2"
            shift 2
            ;;
        --api-key)
            API_KEY="$2"
            warn "API key passed on command line may be visible in /proc. Consider using interactive prompt instead."
            shift 2
            ;;
        --model)
            MODEL="$2"
            shift 2
            ;;
        --tailscale-ip)
            TAILSCALE_IP="$2"
            shift 2
            ;;
        --tailscale-sidecar)
            TAILSCALE_SIDECAR=true
            shift
            ;;
        --ts-authkey)
            TS_AUTHKEY="$2"
            shift 2
            ;;
        --hostname)
            TS_HOSTNAME="$2"
            shift 2
            ;;
        --use-ollama)
            USE_OLLAMA=true
            PROVIDER="ollama"
            shift
            ;;
        --force)
            FORCE=true
            shift
            ;;
        *)
            err "Unknown option: $1"
            echo "Run with --help for usage information"
            exit 1
            ;;
    esac
done

# ============================================
# VALIDATION FUNCTIONS
# ============================================

validate_provider() {
    local valid_providers=("anthropic" "openai" "openrouter" "ollama" "zhipu" "zai")
    for p in "${valid_providers[@]}"; do
        if [[ "$PROVIDER" == "$p" ]]; then
            return 0
        fi
    done
    err "Invalid provider: $PROVIDER"
    echo "Valid providers: ${valid_providers[*]}"
    exit 1
}

validate_installation_dir() {
    # Must be an absolute path
    if [[ "$OPENCLAW_DIR" != /* ]]; then
        err "Installation directory must be an absolute path"
        exit 1
    fi

    # Check for path traversal using common.sh function
    if ! validate_path "$OPENCLAW_DIR"; then
        exit 1
    fi

    # Check if already exists
    if [[ -d "$OPENCLAW_DIR" ]] && [[ "$FORCE" != true ]]; then
        err "OpenClaw already installed at $OPENCLAW_DIR"
        echo "Use --force to reinstall"
        exit 1
    fi
}

validate_tailscale_ip() {
    if [[ -z "$TAILSCALE_IP" ]]; then
        return 0
    fi

    # Validate IP address format (IPv4 only)
    if [[ ! "$TAILSCALE_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        err "Invalid IP address format: $TAILSCALE_IP"
        echo "Expected format: 100.64.1.2"
        exit 1
    fi

    # Validate each octet is 0-255
    local IFS='.'
    read -ra octets <<< "$TAILSCALE_IP"
    for octet in "${octets[@]}"; do
        if [[ $octet -lt 0 || $octet -gt 255 ]]; then
            err "Invalid IP address: $TAILSCALE_IP"
            echo "Each octet must be 0-255"
            exit 1
        fi
    done

    # Warn if binding to 0.0.0.0
    if [[ "$TAILSCALE_IP" == "0.0.0.0" ]]; then
        warn "Binding to 0.0.0.0 exposes dashboard to ALL network interfaces"
        warn "This is NOT recommended. Use a specific Tailscale IP instead."
    fi
}

validate_tailscale_sidecar() {
    if [[ "$TAILSCALE_SIDECAR" != true ]]; then
        return 0
    fi

    # Check for conflicting options
    if [[ -n "$TAILSCALE_IP" ]]; then
        err "Cannot use both --tailscale-ip and --tailscale-sidecar"
        echo "Use --tailscale-sidecar for isolated networking (recommended)"
        echo "Use --tailscale-ip for direct binding to existing Tailscale IP"
        exit 1
    fi

    # Check for auth key
    if [[ -z "$TS_AUTHKEY" ]]; then
        err "Tailscale auth key required for sidecar mode"
        echo "Generate one at: https://login.tailscale.com/admin/settings/keys"
        echo "Usage: --ts-authkey tskey-auth-xxxxx"
        exit 1
    fi

    # Validate hostname
    if [[ ! "$TS_HOSTNAME" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?$ ]]; then
        err "Invalid hostname: $TS_HOSTNAME"
        echo "Hostname must be lowercase alphanumeric with optional hyphens"
        exit 1
    fi

    ok "Tailscale sidecar will create node: ${TS_HOSTNAME}.tailnet.ts.net"
}

validate_system_requirements() {
    info "Checking system requirements..."

    # Check Docker
    if ! command -v docker &> /dev/null; then
        err "Docker is not installed"
        echo "Install Docker: curl -fsSL https://get.docker.com | sh"
        exit 1
    fi
    ok "Docker is installed"

    # Check Docker Compose
    if ! docker compose version &> /dev/null; then
        err "Docker Compose is not available"
        echo "Install Docker Compose plugin"
        exit 1
    fi
    ok "Docker Compose is available"

    # Check Docker daemon
    if ! docker info &> /dev/null; then
        err "Docker daemon is not running"
        echo "Start Docker: systemctl start docker"
        exit 1
    fi
    ok "Docker daemon is running"

    # Check RAM (approximate)
    local total_ram_kb
    total_ram_kb=$(grep MemTotal /proc/meminfo | awk '{print $2}')
    local total_ram_gb=$((total_ram_kb / 1024 / 1024))
    if [[ $total_ram_gb -lt $MIN_RAM_GB ]]; then
        warn "System has only ${total_ram_gb}GB RAM (recommended: ${MIN_RAM_GB}GB+)"
    else
        ok "System has ${total_ram_gb}GB RAM"
    fi

    # Check disk space (use actual installation directory or its parent)
    local check_dir="$OPENCLAW_DIR"
    if [[ ! -d "$check_dir" ]]; then
        check_dir=$(dirname "$check_dir")
    fi
    local available_kb
    available_kb=$(df -k "$check_dir" 2>/dev/null | awk 'NR==2 {print $4}' || echo "0")
    local available_gb=$((available_kb / 1024 / 1024))
    if [[ $available_gb -lt $MIN_DISK_GB ]]; then
        warn "Only ${available_gb}GB disk space available (recommended: ${MIN_DISK_GB}GB+)"
    else
        ok "${available_gb}GB disk space available"
    fi
}

# ============================================
# INTERACTIVE PROMPTS
# ============================================

prompt_provider() {
    if [[ -n "$PROVIDER" ]]; then
        return
    fi

    echo ""
    echo "Select your LLM provider:"
    echo "  1) Z.AI         - GLM models with credits (recommended for Tailscale sidecar)"
    echo "  2) OpenRouter   - Access to GLM, Kimi, DeepSeek, Claude, GPT"
    echo "  3) Anthropic    - Claude models"
    echo "  4) OpenAI       - GPT models"
    echo "  5) Ollama       - Local models (no API key needed)"
    echo "  6) Zhipu        - GLM models directly from Zhipu AI"
    echo ""

    local choice
    while true; do
        ask "Enter choice [1-6]" "1"
        case "$ANSWER" in
            1) PROVIDER="zai"; break ;;
            2) PROVIDER="openrouter"; break ;;
            3) PROVIDER="anthropic"; break ;;
            4) PROVIDER="openai"; break ;;
            5) PROVIDER="ollama"; break ;;
            6) PROVIDER="zhipu"; break ;;
            *) warn "Invalid choice. Enter 1-6." ;;
        esac
    done
}

prompt_api_key() {
    # Ollama doesn't need an API key
    if [[ "$PROVIDER" == "ollama" ]]; then
        return
    fi

    # If API key was provided via argument, use it
    if [[ -n "$API_KEY" ]]; then
        return
    fi

    local provider_name
    case "$PROVIDER" in
        anthropic) provider_name="Anthropic" ;;
        openai) provider_name="OpenAI" ;;
        openrouter) provider_name="OpenRouter" ;;
        zhipu) provider_name="Zhipu AI" ;;
        zai) provider_name="Z.AI" ;;
    esac

    echo ""
    echo "Enter your ${provider_name} API key."
    echo "The key will be stored securely in ${OPENCLAW_DIR}/.env"
    echo ""

    ask_secret "API key"
    API_KEY="$ANSWER"

    if [[ -z "$API_KEY" ]]; then
        err "API key is required for ${provider_name}"
        exit 1
    fi
}

prompt_model() {
    if [[ -n "$MODEL" ]]; then
        return
    fi

    local default_model
    case "$PROVIDER" in
        zai)
            echo ""
            echo "Select a Z.AI GLM model:"
            echo "  1) GLM-5.1      - Latest flagship (recommended)"
            echo "  2) GLM-5        - Previous generation"
            echo "  3) GLM-4.7      - With vision support"
            echo "  4) GLM-4.5-Air  - Lightweight, fast"
            echo "  5) Custom model - Enter model ID manually"
            echo ""
            ask "Enter choice [1-5]" "1"
            case "$ANSWER" in
                1) MODEL="zai/glm-5.1" ;;
                2) MODEL="zai/glm-5" ;;
                3) MODEL="zai/glm-4.7" ;;
                4) MODEL="zai/glm-4.5-air" ;;
                5)
                    ask "Enter model ID (e.g., zai/glm-5.1)"
                    MODEL="$ANSWER"
                    ;;
            esac
            ;;
        openrouter)
            echo ""
            echo "Select a model for OpenRouter:"
            echo "  1) GLM-5         - Zhipu's latest flagship (recommended for cost)"
            echo "  2) GLM-4.7       - Zhipu's model with vision support"
            echo "  3) Kimi K2.5     - Moonshot's multimodal model"
            echo "  4) Claude Sonnet - Via OpenRouter"
            echo "  5) Custom model  - Enter model ID manually"
            echo ""
            ask "Enter choice [1-5]" "1"
            case "$ANSWER" in
                1) MODEL="zai/glm-5" ;;
                2) MODEL="zai/glm-4.7" ;;
                3) MODEL="moonshotai/kimi-k2.5" ;;
                4) MODEL="anthropic/claude-sonnet-4" ;;
                5)
                    ask "Enter model ID (e.g., zai/glm-5)"
                    MODEL="$ANSWER"
                    ;;
            esac
            ;;
        anthropic)
            default_model="claude-sonnet-4-20250514"
            ask "Model ID" "$default_model"
            MODEL="$ANSWER"
            ;;
        openai)
            default_model="gpt-4.1"
            ask "Model ID" "$default_model"
            MODEL="$ANSWER"
            ;;
        ollama)
            default_model="llama3.2"
            ask "Ollama model (must be pulled in Ollama)" "$default_model"
            MODEL="$ANSWER"
            ;;
        zhipu)
            default_model="glm-5"
            ask "Model ID" "$default_model"
            MODEL="$ANSWER"
            ;;
    esac
}

# ============================================
# INSTALLATION FUNCTIONS
# ============================================

create_directory_structure() {
    info "Creating directory structure..."

    if [[ -d "$OPENCLAW_DIR" ]] && [[ "$FORCE" == true ]]; then
        warn "Removing existing installation at $OPENCLAW_DIR"
        rm -rf "$OPENCLAW_DIR"
    fi

    mkdir -p "$OPENCLAW_DIR"
    mkdir -p "$OPENCLAW_DIR/state"
    mkdir -p "$OPENCLAW_DIR/workspace"

    # Set ownership to uid 1000 (container user)
    chown -R 1000:1000 "$OPENCLAW_DIR"

    ok "Created $OPENCLAW_DIR"
}

create_env_file() {
    info "Creating environment file..."

    local env_file="$OPENCLAW_DIR/.env"

    # Use umask 077 for secure file creation
    (
        umask 077

        # Write header
        echo "# OpenClaw Environment Variables" > "$env_file"
        echo "# Generated by setup-openclaw.sh on $(date)" >> "$env_file"
        echo "" >> "$env_file"

        # Write provider-specific API key
        case "$PROVIDER" in
            anthropic)
                echo "ANTHROPIC_API_KEY=$API_KEY" >> "$env_file"
                ;;
            openai)
                echo "OPENAI_API_KEY=$API_KEY" >> "$env_file"
                ;;
            openrouter)
                echo "OPENROUTER_API_KEY=$API_KEY" >> "$env_file"
                ;;
            zhipu)
                echo "ZHIPU_API_KEY=$API_KEY" >> "$env_file"
                ;;
            zai)
                echo "ZAI_API_KEY=$API_KEY" >> "$env_file"
                ;;
        esac

        # Add Tailscale auth key for sidecar mode
        if [[ "$TAILSCALE_SIDECAR" == true ]] && [[ -n "$TS_AUTHKEY" ]]; then
            echo "TS_AUTHKEY=$TS_AUTHKEY" >> "$env_file"
        fi

        # Add timezone
        echo "OPENCLAW_TZ=$(cat /etc/timezone 2>/dev/null || echo 'UTC')" >> "$env_file"
    )

    # Set ownership
    chown 1000:1000 "$env_file"

    ok "Created .env file with secure permissions"
}

create_docker_compose() {
    info "Creating Docker Compose configuration..."

    local compose_file="$OPENCLAW_DIR/docker-compose.yml"

    if [[ "$TAILSCALE_SIDECAR" == true ]]; then
        # Create Tailscale sidecar compose
        cat > "$compose_file" << EOF
# OpenClaw Docker Compose Configuration with Tailscale Sidecar
# Generated by setup-openclaw.sh
#
# This configuration gives OpenClaw its own Tailscale identity
# Access via: https://${TS_HOSTNAME}.<your-tailnet>.ts.net/?token=YOUR_TOKEN

services:
  tailscale:
    image: tailscale/tailscale:stable
    container_name: openclaw-ts
    hostname: ${TS_HOSTNAME}
    restart: unless-stopped
    environment:
      - TS_AUTHKEY=\${TS_AUTHKEY}
      - TS_STATE_DIR=/var/lib/tailscale
      - TS_SERVE_CONFIG=/config/serve.json
    volumes:
      - ts-state:/var/lib/tailscale
      - ./serve.json:/config/serve.json
      - /dev/net/tun:/dev/net/tun
    cap_add:
      - net_admin
      - net_raw
    healthcheck:
      test: ["CMD", "tailscale", "status"]
      interval: 30s
      timeout: 10s
      retries: 3

  openclaw:
    image: ${OPENCLAW_IMAGE}
    container_name: openclaw
    restart: unless-stopped
    network_mode: service:tailscale
    depends_on:
      tailscale:
        condition: service_healthy
    volumes:
      - ./state:/home/node/.openclaw
      - ./workspace:/home/node/workspace
    env_file:
      - .env
    environment:
      - NODE_ENV=production
    user: "1000:1000"
    shm_size: "1gb"
    healthcheck:
      test: ["CMD", "node", "-e", "require('http').get('http://localhost:18789/health', (r) => process.exit(r.statusCode === 200 ? 0 : 1))"]
      interval: 30s
      timeout: 10s
      retries: 3
      start_period: 60s

volumes:
  ts-state:
EOF

        # Create serve.json for Tailscale HTTPS
        create_serve_config

        ok "Created docker-compose.yml with Tailscale sidecar"
        info "OpenClaw will be accessible at: https://${TS_HOSTNAME}.<tailnet>.ts.net"

    else
        # Create standard compose (no sidecar)
        local bind_address="127.0.0.1"
        if [[ -n "$TAILSCALE_IP" ]]; then
            bind_address="$TAILSCALE_IP"
            info "Dashboard will bind to Tailscale IP: $TAILSCALE_IP"
        fi

        cat > "$compose_file" << EOF
# OpenClaw Docker Compose Configuration
# Generated by setup-openclaw.sh

services:
  openclaw:
    image: ${OPENCLAW_IMAGE}
    container_name: openclaw
    restart: unless-stopped
    ports:
      - "${bind_address}:${DASHBOARD_PORT}:18789"
    volumes:
      - ./state:/home/node/.openclaw
      - ./workspace:/home/node/workspace
    env_file:
      - .env
    environment:
      - NODE_ENV=production
    user: "1000:1000"
    shm_size: "1gb"
    healthcheck:
      test: ["CMD", "node", "-e", "require('http').get('http://localhost:18789/health', (r) => process.exit(r.statusCode === 200 ? 0 : 1))"]
      interval: 30s
      timeout: 10s
      retries: 3
      start_period: 60s
EOF

        ok "Created docker-compose.yml"
    fi
}

create_serve_config() {
    info "Creating Tailscale serve configuration..."

    local serve_file="$OPENCLAW_DIR/serve.json"

    cat > "$serve_file" << 'EOF'
{
  "TCP": {
    "443": {
      "HTTPS": true
    }
  },
  "Web": {
    "${TS_CERT_DOMAIN}:443": {
      "Handlers": {
        "/": {
          "Proxy": "http://127.0.0.1:18789"
        }
      }
    }
  }
}
EOF

    ok "Created serve.json for HTTPS"
}

create_ollama_config() {
    if [[ "$PROVIDER" != "ollama" ]]; then
        return
    fi

    info "Configuring for local Ollama..."

    # Check if Ollama is running
    if ! curl -s http://127.0.0.1:11434/api/tags &> /dev/null; then
        warn "Ollama not detected at 127.0.0.1:11434"
        warn "Make sure Ollama is installed and running on this VM"
    fi

    # Add Ollama configuration to .env
    cat >> "$OPENCLAW_DIR/.env" << EOF

# Ollama Configuration
OLLAMA_HOST=127.0.0.1:11434
EOF

    ok "Configured Ollama connection"
}

create_openclaw_config() {
    info "Creating OpenClaw configuration..."

    local config_file="$OPENCLAW_DIR/state/openclaw.json"
    local model_id="${MODEL#zai/}"  # Remove zai/ prefix for model ID

    # Build provider config
    local provider_config=""
    case "$PROVIDER" in
        zai)
            provider_config=$(cat << EOF
      "zai": {
        "baseUrl": "https://api.z.ai/api/paas/v4",
        "apiKey": "$API_KEY",
        "models": [
          {
            "id": "${model_id}",
            "name": "${model_id}",
            "reasoning": true,
            "input": ["text"],
            "contextWindow": 204800,
            "maxTokens": 131072
          }
        ]
      }
EOF
)
            ;;
        openrouter)
            provider_config=$(cat << EOF
      "openrouter": {
        "apiKey": "$API_KEY"
      }
EOF
)
            ;;
        anthropic)
            provider_config=$(cat << EOF
      "anthropic": {
        "apiKey": "$API_KEY"
      }
EOF
)
            ;;
        openai)
            provider_config=$(cat << EOF
      "openai": {
        "apiKey": "$API_KEY"
      }
EOF
)
            ;;
        zhipu)
            provider_config=$(cat << EOF
      "zhipu": {
        "apiKey": "$API_KEY"
      }
EOF
)
            ;;
        ollama)
            provider_config=$(cat << EOF
      "ollama": {}
EOF
)
            ;;
    esac

    cat > "$config_file" << EOF
{
  "gateway": {
    "mode": "local",
    "bind": "loopback",
    "auth": {
      "mode": "token",
      "token": "openclaw-$(date +%Y%m%d)",
      "allowTailscale": true
    }
  },
  "models": {
    "providers": {
$provider_config
    }
  },
  "agents": {
    "defaults": {
      "model": {
        "primary": "$MODEL"
      },
      "models": {
        "$MODEL": {}
      }
    }
  }
}
EOF

    chown 1000:1000 "$config_file"
    ok "Created OpenClaw configuration"
}

pull_image() {
    info "Pulling OpenClaw Docker image..."
    docker pull "$OPENCLAW_IMAGE"
    ok "Image pulled successfully"
}

start_containers() {
    info "Starting OpenClaw container..."

    cd "$OPENCLAW_DIR"
    docker compose up -d

    # Wait for container to be healthy
    info "Waiting for OpenClaw to start..."
    local max_attempts=30
    local attempt=0
    while [[ $attempt -lt $max_attempts ]]; do
        if docker compose exec -T openclaw node -e "require('http').get('http://localhost:18789/health', (r) => process.exit(r.statusCode === 200 ? 0 : 1))" 2>/dev/null; then
            ok "OpenClaw is running"
            return
        fi
        ((attempt++))
        sleep 2
    done

    warn "OpenClaw may still be starting. Check logs: docker compose logs openclaw"
}

remove_auth_key() {
    # Remove TS_AUTHKEY from .env after successful registration
    if [[ "$TAILSCALE_SIDECAR" == true ]]; then
        info "Removing Tailscale auth key from .env (no longer needed after registration)..."
        sed -i '/^TS_AUTHKEY=/d' "$OPENCLAW_DIR/.env"
        ok "Auth key removed for security"
    fi
}

get_dashboard_token() {
    info "Getting dashboard access token..."

    cd "$OPENCLAW_DIR"
    local token_output
    token_output=$(docker compose exec -T openclaw openclaw dashboard --no-open 2>&1) || true

    # Extract token URL
    local token_url
    token_url=$(echo "$token_output" | grep -oE 'token=[^ ]+' | head -1) || true

    if [[ -n "$token_url" ]]; then
        echo ""
        ok "Dashboard access URL:"
        local base_url
        if [[ -n "$TAILSCALE_IP" ]]; then
            base_url="http://${TAILSCALE_IP}:${DASHBOARD_PORT}"
        else
            base_url="http://127.0.0.1:${DASHBOARD_PORT}"
        fi
        echo "  ${base_url}/?${token_url}"
    fi
}

print_summary() {
    echo ""
    echo "============================================"
    echo " OpenClaw Installation Complete!"
    echo "============================================"
    echo ""
    echo "Installation directory: $OPENCLAW_DIR"
    echo "LLM Provider:           $PROVIDER"
    echo "Model:                  $MODEL"
    echo "Dashboard port:         $DASHBOARD_PORT"
    echo ""

    if [[ "$TAILSCALE_SIDECAR" == true ]]; then
        echo "Network Mode:           Tailscale Sidecar"
        echo "Tailscale Hostname:     ${TS_HOSTNAME}"
        echo ""
        echo "Access URLs:"
        echo "  From any tailnet device:"
        echo "    https://${TS_HOSTNAME}.<your-tailnet>.ts.net/?token=YOUR_TOKEN"
        echo ""
        echo "  To get the full URL:"
        echo "    cd $OPENCLAW_DIR && docker compose exec tailscale tailscale status"
        echo ""
        echo "  First-time browser access requires device pairing."
        echo "  Run: docker compose exec openclaw openclaw devices list"
    elif [[ -n "$TAILSCALE_IP" ]]; then
        echo "Network Mode:           Tailscale IP Binding"
        echo "Tailscale IP:           $TAILSCALE_IP"
        echo ""
        echo "Access:"
        echo "  Local:    http://127.0.0.1:${DASHBOARD_PORT}"
        echo "  Remote:   http://${TAILSCALE_IP}:${DASHBOARD_PORT} (via Tailscale)"
    else
        echo "Network Mode:           Localhost Only"
        echo ""
        echo "Access:"
        echo "  Local:    http://127.0.0.1:${DASHBOARD_PORT}"
        echo "  Remote:   Use SSH tunnel or Tailscale serve"
    fi

    echo ""
    echo "Commands:"
    if [[ "$TAILSCALE_SIDECAR" == true ]]; then
        echo "  View logs:    cd $OPENCLAW_DIR && docker compose logs -f"
        echo "  Tailscale:    docker compose exec tailscale tailscale status"
        echo "  Stop:         cd $OPENCLAW_DIR && docker compose down"
        echo "  Restart:      cd $OPENCLAW_DIR && docker compose restart"
        echo "  Update:       cd $OPENCLAW_DIR && docker compose pull && docker compose up -d"
    else
        echo "  View logs:    cd $OPENCLAW_DIR && docker compose logs -f openclaw"
        echo "  Stop:         cd $OPENCLAW_DIR && docker compose down"
        echo "  Restart:      cd $OPENCLAW_DIR && docker compose restart"
        echo "  Update:       cd $OPENCLAW_DIR && docker compose pull && docker compose up -d"
    fi
    echo ""
    echo "Next steps:"
    echo "  1. Get dashboard token: cd $OPENCLAW_DIR && docker compose exec openclaw openclaw dashboard --no-open"
    echo "  2. Configure Telegram:  See docs/how-to/setup-openclaw.md"
    echo "  3. Set model:           docker compose exec openclaw openclaw models set ${MODEL}"
    if [[ "$TAILSCALE_SIDECAR" == true ]]; then
        echo "  4. Approve devices:     docker compose exec openclaw openclaw devices list"
    fi
    echo ""
    if [[ "$PROVIDER" == "ollama" ]]; then
        echo "Ollama setup:"
        echo "  Make sure Ollama is running: ollama serve"
        echo "  Pull your model:              ollama pull ${MODEL}"
        echo ""
    fi
    echo "Documentation: https://docs.openclaw.ai/"
    echo ""
}

# ============================================
# MAIN
# ============================================

main() {
    echo ""
    echo "============================================"
    echo " OpenClaw Setup for AI-OS"
    echo "============================================"
    echo ""

    # Validate system requirements
    validate_system_requirements

    # Prompt for configuration
    prompt_provider
    validate_provider
    validate_tailscale_ip
    validate_tailscale_sidecar

    prompt_api_key
    prompt_model

    # Validate installation directory
    validate_installation_dir

    # Confirm installation
    echo ""
    echo "Configuration:"
    echo "  Install directory: $OPENCLAW_DIR"
    echo "  LLM Provider:      $PROVIDER"
    echo "  Model:             $MODEL"
    if [[ "$TAILSCALE_SIDECAR" == true ]]; then
        echo "  Network:           Tailscale Sidecar (${TS_HOSTNAME})"
    elif [[ -n "$TAILSCALE_IP" ]]; then
        echo "  Network:           Tailscale IP ($TAILSCALE_IP)"
    else
        echo "  Network:           Localhost only"
    fi
    echo ""

    ask "Proceed with installation?" "y"
    if [[ "$ANSWER" != "y" && "$ANSWER" != "Y" ]]; then
        info "Installation cancelled"
        exit 0
    fi

    # Run installation
    create_directory_structure
    create_env_file
    create_docker_compose
    create_ollama_config
    create_openclaw_config
    pull_image
    start_containers

    # Clean up auth key after successful registration
    remove_auth_key

    # Get dashboard token
    get_dashboard_token

    # Print summary
    print_summary
}

main "$@"
