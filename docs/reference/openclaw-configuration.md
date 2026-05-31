# OpenClaw Configuration Reference

Quick reference for OpenClaw configuration, file locations, and common settings.

---

## File Locations

| Path | Description |
|------|-------------|
| `/opt/openclaw/` | Default installation directory |
| `/opt/openclaw/.env` | Environment variables (API keys) |
| `/opt/openclaw/docker-compose.yml` | Docker Compose configuration |
| `/opt/openclaw/state/` | OpenClaw state directory (mounted as `~/.openclaw` in container) |
| `/opt/openclaw/state/openclaw.json` | Main configuration file |
| `/opt/openclaw/workspace/` | Agent workspace (files, skills, memories) |
| `/opt/openclaw/workspace/AGENTS.md` | Agent instructions |
| `/opt/openclaw/workspace/SOUL.md` | Agent personality |
| `/opt/openclaw/workspace/skills/` | Installed skills |

---

## Environment Variables

### API Keys

| Variable | Provider | Example |
|----------|----------|---------|
| `ANTHROPIC_API_KEY` | Anthropic | `sk-ant-api03-...` |
| `OPENAI_API_KEY` | OpenAI | `sk-proj-...` |
| `OPENROUTER_API_KEY` | OpenRouter | `sk-or-v1-...` |
| `ZHIPU_API_KEY` | Zhipu AI | `your-zhipu-key` |

### General Settings

| Variable | Description | Default |
|----------|-------------|---------|
| `OPENCLAW_TZ` | Timezone | `UTC` |
| `OLLAMA_HOST` | Ollama endpoint | `127.0.0.1:11434` |
| `NODE_ENV` | Environment | `production` |

---

## Ports

| Port | Service | Access |
|------|---------|--------|
| `18789` | Web Dashboard | localhost or Tailscale only |

---

## Docker Compose Reference

### Minimal Configuration

```yaml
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
    user: "1000:1000"
    shm_size: "1gb"
```

### With Tailscale Binding

```yaml
ports:
  - "100.64.1.2:18789:18789"  # Replace with your Tailscale IP
```

### With Tailscale Sidecar (Recommended)

Gives OpenClaw its own Tailscale identity and HTTPS:

```yaml
services:
  tailscale:
    image: tailscale/tailscale:stable
    hostname: openclaw-gateway
    container_name: openclaw-ts
    environment:
      - TS_AUTHKEY=${TS_AUTHKEY}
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
    image: ghcr.io/openclaw/openclaw:latest
    container_name: openclaw
    network_mode: service:tailscale
    depends_on:
      tailscale:
        condition: service_healthy
    volumes:
      - ./state:/home/node/.openclaw
      - ./workspace:/home/node/workspace
    env_file:
      - .env
    user: "1000:1000"
    shm_size: "1gb"

volumes:
  ts-state:
```

**serve.json** (required for sidecar):

```json
{
  "TCP": { "443": { "HTTPS": true } },
  "Web": {
    "${TS_CERT_DOMAIN}:443": {
      "Handlers": { "/": { "Proxy": "http://127.0.0.1:18789" } }
    }
  }
}
```

Access: `https://openclaw-gateway.tailXXXXX.ts.net/chat`

### With Ollama Access

```yaml
extra_hosts:
  - "host.docker.internal:host-gateway"
environment:
  - OLLAMA_HOST=host.docker.internal:11434
```

### With Resource Limits

```yaml
deploy:
  resources:
    limits:
      memory: 2G
      cpus: "2"
```

---

## Configuration File Structure

Main config: `/opt/openclaw/state/openclaw.json`

### Basic Structure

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
        "http://localhost:18789",
        "http://127.0.0.1:18789",
        "https://your-hostname.tailXXXXX.ts.net"
      ],
      "allowInsecureAuth": true
    }
  },
  "agents": {
    "defaults": {
      "model": { "primary": "zai/glm-5.1" }
    }
  }
}
```

> **Important for Docker:** Use `"bind": "auto"` (not `"loopback"`). Docker port forwarding arrives on the container's network interface, not localhost. See [Tailscale Remote Access](../how-to/setup-openclaw.md#tailscale-remote-access) for details.

### Full Configuration Example

```json
{
  "agent": {
    "model": "zai/glm-5",
    "systemPrompt": "You are a helpful assistant."
  },
  "channels": {
    "telegram": {
      "bots": [
        {
          "token": "123456789:ABCdefGHI...",
          "allowedUsers": ["+15555550123"],
          "allowedGroups": ["-1001234567890"]
        }
      ],
      "requireMention": true
    }
  },
  "actionGates": {
    "enabled": true,
    "requireConfirmation": ["shell", "file:write", "file:delete"]
  },
  "models": {
    "providers": {
      "openrouter": {
        "apiKey": "${OPENROUTER_API_KEY}"
      }
    }
  }
}
```

---

## Model IDs

### OpenRouter Models

| Model ID | Description | Context |
|----------|-------------|---------|
| `zai/glm-5` | GLM-5 (latest) | 128K |
| `zai/glm-4.7` | GLM-4.7 with vision | 128K |
| `moonshotai/kimi-k2.5` | Kimi multimodal | 1M |
| `anthropic/claude-sonnet-4` | Claude Sonnet | 200K |
| `anthropic/claude-opus-4` | Claude Opus | 200K |
| `openai/gpt-4.1` | GPT-4.1 | 1M |
| `deepseek/deepseek-chat` | DeepSeek | 64K |
| `openrouter/auto` | Auto-select cheapest | Varies |

### Anthropic Models

| Model ID | Context |
|----------|---------|
| `claude-sonnet-4-20250514` | 200K |
| `claude-opus-4-1-20250414` | 200K |
| `claude-haiku-4-5-20241022` | 200K |

### OpenAI Models

| Model ID | Context |
|----------|---------|
| `gpt-4.1` | 1M |
| `gpt-4.1-mini` | 1M |
| `gpt-4.1-nano` | 1M |
| `o3` | 200K |
| `o4-mini` | 200K |

### Z.AI GLM Models (Recommended for Cost)

**Get API key:** [z.ai](https://z.ai/) (subscribe to Coding Plan)

| Model ID | Context | Description |
|----------|---------|-------------|
| `zai/glm-5.1` | 200K | Latest flagship (recommended) |
| `zai/glm-5-turbo` | 200K | Faster, lighter |
| `zai/glm-4.7` | 128K | Previous gen with vision |

**Configuration for Z.AI:**

```json
{
  "gateway": {
    "mode": "local",
    "bind": "auto"
  },
  "models": {
    "providers": {
      "zai": {
        "apiKey": "your-zai-api-key",
        "models": [
          {
            "id": "glm-5.1",
            "name": "GLM-5.1",
            "reasoning": true,
            "input": ["text"],
            "contextWindow": 204800,
            "maxTokens": 131072
          }
        ]
      }
    }
  },
  "agents": {
    "defaults": {
      "model": {
        "primary": "zai/glm-5.1"
      },
      "models": {
        "zai/glm-5.1": {}
      }
    }
  }
}
```

**Environment variables:**

```bash
ZHIPU_API_KEY=your-zai-api-key
OPENCLAW_GATEWAY_TOKEN=your-secure-token
```

### Ollama Models

| Model ID | RAM Needed |
|----------|------------|
| `llama3.2:1b` | ~1 GB |
| `llama3.2:3b` | ~2 GB |
| `llama3.2` | ~4 GB |
| `gemma3:1b` | ~1 GB |
| `phi4` | ~2 GB |

---

## CLI Commands

Run inside container: `docker compose exec openclaw openclaw <command>`

### Dashboard

```bash
openclaw dashboard              # Open dashboard in browser
openclaw dashboard --no-open    # Print dashboard URL with token
```

### Models

```bash
openclaw models list            # List available models
openclaw models set <model-id>  # Set default model
openclaw models get             # Show current model
```

### Channels

```bash
openclaw channels list                    # List configured channels
openclaw channels add telegram --token "..."  # Add Telegram bot
openclaw channels remove telegram         # Remove channel
```

### Gateway

```bash
openclaw gateway status    # Check gateway status
openclaw gateway restart   # Restart gateway
openclaw gateway logs      # View gateway logs
```

### Onboarding

```bash
openclaw onboard                    # Run onboarding wizard
openclaw onboard --install-daemon   # Install as system service
```

### Diagnostics

```bash
openclaw doctor           # Run diagnostic checks
openclaw --version        # Show version
```

---

## Telegram Bot Setup

### Create Bot

1. Open Telegram, search **@BotFather**
2. Send `/newbot`
3. Name your bot
4. Choose a username (ends in `bot`)
5. Copy the token

### Token Format

```
123456789:ABCdefGHIjklMNOpqrsTUVwxyz
```

### Configuration

```json
{
  "channels": {
    "telegram": {
      "bots": [
        {
          "token": "YOUR_TOKEN_HERE",
          "allowedUsers": ["+15555550123"],
          "allowedGroups": ["-1001234567890"],
          "requireMention": true
        }
      ]
    }
  }
}
```

### Access Control

| Setting | Description |
|---------|-------------|
| `allowedUsers` | Phone numbers or user IDs that can message the bot |
| `allowedGroups` | Group chat IDs where bot responds |
| `requireMention` | Bot only responds when @mentioned in groups |

---

## Skills

Skills give OpenClaw additional capabilities.

### Location

```
/opt/openclaw/workspace/skills/<skill-name>/SKILL.md
```

### Available Skills

Browse at [clawhub.ai/skills](https://clawhub.ai/skills)

### Install a Skill

```bash
docker compose exec openclaw openclaw skills install <skill-name>
```

### Common Skills

| Skill | Capability |
|-------|------------|
| `shell` | Execute shell commands |
| `web` | Browse the web |
| `memory` | Persistent memory |
| `github` | GitHub integration |
| `calendar` | Calendar management |

---

## Troubleshooting

### Check Logs

```bash
cd /opt/openclaw
docker compose logs -f openclaw
```

### Check Container Status

```bash
docker ps
docker stats openclaw
```

### Restart Container

```bash
cd /opt/openclaw
docker compose restart
```

### Reset Configuration

```bash
# Backup first
cp /opt/openclaw/state/openclaw.json /opt/openclaw/state/openclaw.json.bak

# Reset to default
docker compose exec openclaw openclaw onboard
```

---

## Resource Requirements

| Resource | Minimum | Recommended |
|----------|---------|-------------|
| RAM | 1 GB | 2 GB |
| CPU | 1 core | 2 cores |
| Disk | 5 GB | 10 GB |

### With Ollama (Local Models)

| Model Size | RAM Needed |
|------------|------------|
| 1B parameters | 2 GB total |
| 3B parameters | 3 GB total |
| 7B parameters | 6 GB total |

> **Note**: On ai-vm (3 GB RAM), use 1B-3B parameter models for Ollama.

---

## Security Checklist

- [ ] Dashboard bound to localhost or Tailscale IP only
- [ ] `.env` file has mode 600
- [ ] Dashboard token kept secret
- [ ] API keys not committed to git
- [ ] Only necessary directories mounted
- [ ] Action gates enabled for dangerous operations
- [ ] Telegram bot access restricted to known users
