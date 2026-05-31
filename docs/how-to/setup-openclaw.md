# Set Up OpenClaw

**Goal**: Deploy OpenClaw on your AI-OS VM with Docker, configure your preferred LLM provider, and connect to Telegram.

**Why it matters**: OpenClaw is a powerful AI agent with system access. This guide covers secure installation, multiple provider configurations, and best practices.

**Time needed**: 15-30 minutes depending on setup

---

## Prerequisites

- An AI-OS VM (ai-vm or server-vm) with Tailscale access
- Docker and Docker Compose installed
- An API key from your chosen provider (except for Ollama)
- A Tailscale auth key (if using Tailscale sidecar mode)
- A Telegram account (optional, for messaging integration)

---

## Installation Methods

### Method 1: Tailscale Sidecar (Recommended for Remote Access)

The Tailscale sidecar gives OpenClaw its own Tailscale identity with automatic HTTPS. This is the cleanest approach for remote access.

```bash
sudo ./scripts/setup-openclaw.sh \
  --provider zai \
  --tailscale-sidecar \
  --ts-authkey tskey-auth-xxxxx
```

**Benefits:**
- OpenClaw gets its own Tailscale hostname (e.g., `openclaw.tailXXXXX.ts.net`)
- Automatic HTTPS with TLS certificates
- No conflicts with host's Tailscale or DNS
- Accessible from any device on your tailnet

**Options for Tailscale sidecar:**

| Flag | Description | Example |
|------|-------------|---------|
| `--tailscale-sidecar` | Enable Tailscale sidecar mode | `--tailscale-sidecar` |
| `--ts-authkey <key>` | Tailscale auth key | `--ts-authkey tskey-auth-xxx` |
| `--hostname <name>` | Hostname for Tailscale (default: openclaw) | `--hostname my-openclaw` |

**Get a Tailscale auth key:**
1. Go to [login.tailscale.com/admin/settings/keys](https://login.tailscale.com/admin/settings/keys)
2. Create a reusable key (not ephemeral)
3. Copy the key (starts with `tskey-auth-`)

---

### Method 2: Using the Setup Script (Standard)

The AI-OS setup script handles everything:

```bash
sudo ./scripts/setup-openclaw.sh
```

The script will prompt for:
- **Provider**: Choose from Z.AI, OpenRouter, Anthropic, OpenAI, Ollama, or Zhipu
- **API Key**: Enter securely (not displayed)
- **Model**: Select from defaults or enter custom

**Options:**

| Flag | Description | Example |
|------|-------------|---------|
| `--dir <path>` | Installation directory | `--dir /opt/openclaw` |
| `--provider <name>` | LLM provider | `--provider zai` |
| `--api-key <key>` | API key (non-interactive) | `--api-key sk-...` |
| `--model <id>` | Model ID | `--model zai/glm-5.1` |
| `--tailscale-ip <ip>` | Bind to Tailscale IP | `--tailscale-ip 100.64.1.2` |
| `--tailscale-sidecar` | Use Tailscale sidecar | `--tailscale-sidecar` |
| `--ts-authkey <key>` | Tailscale auth key | `--ts-authkey tskey-auth-xxx` |
| `--hostname <name>` | Tailscale hostname | `--hostname openclaw` |
| `--use-ollama` | Use local Ollama | `--use-ollama` |
| `--force` | Reinstall if exists | `--force` |

**Examples:**

```bash
# Z.AI with Tailscale sidecar (recommended)
sudo ./scripts/setup-openclaw.sh --provider zai --tailscale-sidecar --ts-authkey tskey-auth-xxx

# OpenRouter with GLM-5
sudo ./scripts/setup-openclaw.sh --provider openrouter --model "zai/glm-5"

# Anthropic Claude
sudo ./scripts/setup-openclaw.sh --provider anthropic --model "claude-sonnet-4-20250514"

# Local Ollama
sudo ./scripts/setup-openclaw.sh --use-ollama --model "llama3.2"

# With Tailscale IP binding (HTTP only)
sudo ./scripts/setup-openclaw.sh --provider openrouter --tailscale-ip 100.64.1.2
```

---

### Method 3: Manual Docker Installation

If you prefer full control:

**1. Create the directory:**

```bash
sudo mkdir -p /opt/openclaw/{state,workspace}
sudo chown -R 1000:1000 /opt/openclaw
```

**2. Create the environment file:**

```bash
sudo tee /opt/openclaw/.env > /dev/null << 'EOF'
# Z.AI API key
ZAI_API_KEY=your-api-key-here
OPENCLAW_TZ=UTC
EOF

sudo chmod 600 /opt/openclaw/.env
sudo chown 1000:1000 /opt/openclaw/.env
```

**3. Create docker-compose.yml:**

```bash
sudo tee /opt/openclaw/docker-compose.yml > /dev/null << 'EOF'
services:
  openclaw:
    image: ghcr.io/openclaw/openclaw:latest
    container_name: openclaw
    restart: unless-stopped
    ports:
      - "127.0.0.1:18789:18789"
    volumes:
      - ./state:/home/node/.openclaw
      - ./workspace:/home/node/workspace
    env_file:
      - .env
    environment:
      - NODE_ENV=production
    user: "1000:1000"
    shm_size: "1gb"
EOF
```

**4. Create OpenClaw configuration:**

```bash
sudo tee /opt/openclaw/state/openclaw.json > /dev/null << 'EOF'
{
  "gateway": {
    "mode": "local",
    "bind": "loopback",
    "auth": {
      "mode": "token",
      "token": "your-secure-token-here"
    }
  },
  "models": {
    "providers": {
      "zai": {
        "baseUrl": "https://api.z.ai/api/paas/v4",
        "apiKey": "your-api-key-here"
      }
    }
  },
  "agents": {
    "defaults": {
      "model": {
        "primary": "zai/glm-5.1"
      }
    }
  }
}
EOF

sudo chown -R 1000:1000 /opt/openclaw/state
```

**5. Start OpenClaw:**

```bash
cd /opt/openclaw
docker compose up -d
docker compose exec openclaw openclaw dashboard --no-open
```

---

## LLM Provider Configuration

### Z.AI (Recommended for GLM Models)

Z.AI provides GLM models with credits-based pricing. This is the recommended provider for OpenClaw.

**Get API key:** [z.ai](https://z.ai/)

**Setup:**

```bash
sudo ./scripts/setup-openclaw.sh \
  --provider zai \
  --model "zai/glm-5.1"
```

**Important:** Z.AI credits API requires the `baseUrl` configuration:

```json
{
  "models": {
    "providers": {
      "zai": {
        "baseUrl": "https://api.z.ai/api/paas/v4",
        "apiKey": "your-api-key"
      }
    }
  }
}
```

**Available models:**

| Model ID | Description |
|----------|-------------|
| `zai/glm-5.1` | Latest flagship (recommended) |
| `zai/glm-5` | Previous generation |
| `zai/glm-5-turbo` | Fast variant |
| `zai/glm-4.7` | With vision support |
| `zai/glm-4.5-air` | Lightweight, fast |

---

### OpenRouter

OpenRouter gives access to many models with a single API key.

**Get API key:** [openrouter.ai/keys](https://openrouter.ai/keys)

**Setup:**

```bash
sudo ./scripts/setup-openclaw.sh \
  --provider openrouter \
  --model "zai/glm-5"
```

**Environment variables:**

```bash
OPENROUTER_API_KEY=sk-or-v1-your-key
```

**Popular models:**

| Model ID | Description | Input/Output Cost (per 1M) |
|----------|-------------|---------------------------|
| `zai/glm-5` | GLM-5 flagship | $0.15 / $0.60 |
| `zai/glm-4.7` | GLM with vision | $0.40 / $1.50 |
| `moonshotai/kimi-k2.5` | Kimi multimodal | $0.60 / $2.50 |
| `anthropic/claude-sonnet-4` | Claude via OpenRouter | $3.00 / $15.00 |

---

### Anthropic Claude

**Get API key:** [console.anthropic.com](https://console.anthropic.com/)

**Setup:**

```bash
sudo ./scripts/setup-openclaw.sh \
  --provider anthropic \
  --model "claude-sonnet-4-20250514"
```

**Models:**

| Model ID | Best For |
|----------|----------|
| `claude-sonnet-4-20250514` | General use, balanced |
| `claude-opus-4-1-20250414` | Complex tasks |
| `claude-haiku-4-5-20241022` | Fast, cheap |

---

### OpenAI GPT

**Get API key:** [platform.openai.com/api-keys](https://platform.openai.com/api-keys)

**Setup:**

```bash
sudo ./scripts/setup-openclaw.sh \
  --provider openai \
  --model "gpt-4.1"
```

---

### Zhipu GLM (Direct)

**Get API key:** [open.bigmodel.cn](https://open.bigmodel.cn/)

**Setup:**

```bash
sudo ./scripts/setup-openclaw.sh \
  --provider zhipu \
  --model "glm-5"
```

---

### Ollama (Local Models)

No API key required. Models run entirely on your VM.

**Prerequisites:**

1. Install Ollama on the VM:
   ```bash
   curl -fsSL https://ollama.com/install.sh | sh
   ollama serve
   ```

2. Pull a model:
   ```bash
   ollama pull llama3.2
   ```

**Setup:**

```bash
sudo ./scripts/setup-openclaw.sh \
  --use-ollama \
  --model "llama3.2"
```

**Recommended models for AI-OS (3GB RAM VM):**

| Model | RAM Needed | Quality |
|-------|------------|---------|
| `llama3.2:1b` | ~1 GB | Basic |
| `llama3.2:3b` | ~2 GB | Good |
| `llama3.2` | ~4 GB | Best (may be tight) |

---

## Device Pairing

When you first access OpenClaw from a new browser, you'll need to approve the device:

```
Device pairing required
This browser needs one-time approval from the Gateway host
```

**Approve a device:**

```bash
# List pending requests
cd /opt/openclaw
docker compose exec openclaw openclaw devices list

# Approve a device
docker compose exec openclaw openclaw devices approve <request-id>
```

---

## Telegram Integration

### Create a Telegram Bot

1. Open Telegram and search for **@BotFather**
2. Send `/newbot`
3. Follow the prompts to name your bot
4. Copy the **bot token** (looks like `123456789:ABCdefGHI...`)

### Configure OpenClaw for Telegram

**Option 1: Via Dashboard**

1. Open the dashboard: `docker compose exec openclaw openclaw dashboard --no-open`
2. Navigate to Channels or Settings
3. Add Telegram channel with your bot token

**Option 2: Via CLI**

```bash
cd /opt/openclaw
docker compose exec openclaw openclaw channels add telegram --token "YOUR_BOT_TOKEN"
```

**Option 3: Manual Configuration**

Add to `/opt/openclaw/state/openclaw.json`:

```json
{
  "channels": {
    "telegram": {
      "bots": [
        {
          "token": "YOUR_BOT_TOKEN"
        }
      ]
    }
  }
}
```

Then restart: `docker compose restart`

### Test Your Bot

1. Find your bot in Telegram (search for the username you chose)
2. Send `/start`
3. Send a message: "Hello, what can you help me with?"

---

## Tailscale Remote Access

OpenClaw needs HTTPS for secure browser access. There are three approaches:

### Option 1: Tailscale Sidecar (Recommended)

The sidecar gives OpenClaw its own Tailscale identity with automatic HTTPS.

```bash
sudo ./scripts/setup-openclaw.sh \
  --provider zai \
  --tailscale-sidecar \
  --ts-authkey tskey-auth-xxxxx
```

**What you get:**
- Own Tailscale hostname: `https://openclaw.tailXXXXX.ts.net`
- Own Tailscale IP: `100.x.x.x`
- Automatic HTTPS with TLS certificates
- No conflicts with host's DNS or Tailscale

**Access from any tailnet device:**
```
https://openclaw.tailXXXXX.ts.net/?token=your-token
```

**Architecture:**

```
Docker Compose
├── tailscale (sidecar)
│   ├── Own Tailscale identity
│   ├── HTTPS on port 443
│   └── Proxies to localhost:18789
└── openclaw
    └── Shares network with tailscale
```

---

### Option 2: Tailscale Serve HTTPS

If you already have Tailscale on your VM, use Tailscale Serve to proxy HTTPS.

**1. Ensure Docker binds to localhost only:**

Edit `/opt/openclaw/docker-compose.yml`:

```yaml
ports:
  - "127.0.0.1:18789:18789"  # NOT the Tailscale IP
```

**2. Configure Tailscale Serve on the VM:**

```bash
# Enable HTTPS proxy
tailscale serve --bg --https 443 http://127.0.0.1:18789
```

**3. Configure OpenClaw for HTTPS:**

Edit `/opt/openclaw/state/openclaw.json`:

```json
{
  "gateway": {
    "mode": "local",
    "bind": "auto",
    "auth": {
      "mode": "token",
      "token": "your-secure-token"
    },
    "controlUi": {
      "allowedOrigins": [
        "https://your-hostname.tailXXXXX.ts.net"
      ]
    }
  }
}
```

**4. Access via HTTPS:**

```
https://your-hostname.tailXXXXX.ts.net/?token=your-token
```

---

### Option 3: Bind to Tailscale IP (HTTP Only)

```bash
# Get your VM's Tailscale IP
tailscale ip -4

# Install with Tailscale binding
sudo ./scripts/setup-openclaw.sh --provider openrouter --tailscale-ip 100.64.1.2
```

This exposes HTTP on your Tailscale IP. **Not recommended** - browsers require HTTPS for secure contexts.

---

### Option 4: SSH Tunnel (Temporary)

```bash
# From your laptop
ssh -L 18789:127.0.0.1:18789 user@tailscale-ip

# Open browser to http://localhost:18789
```

This works for testing but the tunnel closes when you close the terminal.

---

## Updating OpenClaw

OpenClaw updates frequently. Keep your instance current:

```bash
cd /opt/openclaw

# Pull latest image
docker compose pull

# Restart with new image
docker compose up -d

# Verify version
docker compose exec openclaw openclaw --version
```

---

## Backing Up OpenClaw

OpenClaw stores everything in two directories:

| Directory | Contents |
|-----------|----------|
| `state/` | Configuration, memories, sessions |
| `workspace/` | Files, skills, agent data |

**Backup script:**

```bash
#!/bin/bash
BACKUP_DIR="/backup/openclaw-$(date +%Y%m%d)"
mkdir -p "$BACKUP_DIR"
cp -r /opt/openclaw/state "$BACKUP_DIR/"
cp -r /opt/openclaw/workspace "$BACKUP_DIR/"
cp /opt/openclaw/.env "$BACKUP_DIR/"
echo "Backup created at $BACKUP_DIR"
```

**Restore:**

```bash
# Stop OpenClaw
cd /opt/openclaw && docker compose down

# Restore data
cp -r /backup/openclaw-20260528/* /opt/openclaw/

# Start OpenClaw
docker compose up -d
```

---

## Security Considerations

OpenClaw has **full system access** within its container. Take these precautions:

1. **Never expose the dashboard publicly** — use Tailscale only
2. **Use a strong dashboard token** — it's your password
3. **Review skills before enabling** — each skill grants new capabilities
4. **Monitor logs** — check what OpenClaw is doing
5. **Limit file access** — only mount necessary directories

**Enable action gates (requires confirmation for dangerous actions):**

```json
{
  "actionGates": {
    "enabled": true,
    "requireConfirmation": ["shell", "file:write", "file:delete"]
  }
}
```

---

## Common Tasks

### Change the Model

```bash
cd /opt/openclaw
docker compose exec openclaw openclaw models set zai/glm-4.7
docker compose restart
```

### View Logs

```bash
cd /opt/openclaw
docker compose logs -f openclaw
```

### Restart OpenClaw

```bash
cd /opt/openclaw
docker compose restart
```

### Stop OpenClaw

```bash
cd /opt/openclaw
docker compose down
```

### Get a New Dashboard Token

```bash
cd /opt/openclaw
docker compose exec openclaw openclaw dashboard --no-open
```

---

## Troubleshooting

See [troubleshooting.md](../troubleshooting.md#openclaw) for common issues and solutions.
