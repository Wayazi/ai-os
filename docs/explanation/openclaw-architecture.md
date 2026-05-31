# OpenClaw Architecture

A deep dive into how OpenClaw works, why it uses Docker, and how it fits into the AI-OS ecosystem.

---

## What OpenClaw Is

OpenClaw is a **self-hosted AI agent** — not just a chatbot. The difference matters:

| Chatbot | AI Agent |
|---------|----------|
| Responds to messages | Responds AND acts |
| Text in, text out | Can run commands, read/write files, call APIs |
| Stateless conversations | Persistent memory |
| Limited to chat | Connects to your tools and services |

When you message OpenClaw on Telegram, it can:

- Execute shell commands on your server
- Read and write files
- Browse the web
- Call APIs
- Remember previous conversations

This makes it powerful — and means you need to think carefully about security.

---

## Core Components

OpenClaw has three main parts:

### 1. Gateway

The Gateway is the heart of OpenClaw. It:

- Manages connections to messaging platforms (Telegram, Discord, etc.)
- Routes incoming messages to the appropriate agent
- Handles authentication and sessions
- Coordinates tools and skills

Think of it as a switchboard operator — it receives messages, figures out where they should go, and ensures responses get back to the right place.

### 2. CLI (Command Line Interface)

The CLI is your control panel. Use it to:

- Configure the gateway
- Add/remove channels
- Set models
- View logs
- Run diagnostics

Most commands are run inside the Docker container:

```bash
docker compose exec openclaw openclaw <command>
```

### 3. Dashboard

The Dashboard is a web interface at port 18789. It provides:

- Direct chat with your agent (no Telegram needed)
- Configuration panels
- Channel management
- Session history

Access it via Tailscale for secure remote access.

---

## How Messages Flow

When you send a message to OpenClaw on Telegram:

```
You (Telegram app)
    ↓ Message: "What's the weather?"
Telegram servers
    ↓ Webhook/polling
OpenClaw Gateway (in container)
    ↓ Route to agent
Agent (with model)
    ↓ Process and respond
OpenClaw Gateway
    ↓ Send response
Telegram servers
    ↓
You (Telegram app)
    ↑ "I don't have weather access, but I can..."
```

If the agent needs to run a command or read a file:

```
Agent
    → Skill (shell, file, web)
        → Container filesystem
        → Host filesystem (via mounted volumes)
    ← Result
Agent
    → Response
```

---

## Why Docker for AI-OS

AI-OS uses Docker for OpenClaw for several reasons:

### 1. No Node.js Installation Required

OpenClaw normally requires Node.js 22.14+. With Docker:

- No Node.js installation on your VM
- No npm global packages
- No version conflicts
- The container has everything it needs

### 2. Process Isolation

OpenClaw has **full system access** — it can run any shell command. Docker limits this:

- Container has its own filesystem
- Only mounted volumes are accessible
- Network access can be controlled
- Resource limits (RAM, CPU) can be enforced

If OpenClaw goes rogue, the damage is contained.

### 3. Predictable Updates

```bash
docker compose pull && docker compose up -d
```

Updates are atomic. Configuration and data survive because they're in mounted volumes.

### 4. Portability

Move OpenClaw to a different VM:

```bash
# On old VM
tar czf openclaw-backup.tar.gz /opt/openclaw

# On new VM
tar xzf openclaw-backup.tar.gz -C /
docker compose up -d
```

---

## Security Model

### What OpenClaw Can Access

Inside the container, OpenClaw can access:

| What | How It's Limited |
|------|------------------|
| Filesystem | Only mounted volumes (`./state`, `./workspace`) |
| Network | Can reach the internet, localhost services |
| Shell commands | Can run any command inside container |
| Host | Limited to mounted directories |

### What It Cannot Access

- Other Docker containers (unless on same network)
- Host's root filesystem
- Host's network interfaces directly
- Other users' files

### The Dashboard Token

The dashboard requires a token for authentication:

```
http://localhost:18789/?token=abc123def456...
```

This token is:

- Generated automatically
- Shown once during onboarding
- Regeneratable via `openclaw dashboard --no-open`

**Treat it like a password.** Anyone with the token can access your agent.

### Action Gates

Action gates add a confirmation step for dangerous operations:

```json
{
  "actionGates": {
    "enabled": true,
    "requireConfirmation": ["shell", "file:write", "file:delete"]
  }
}
```

With this enabled, OpenClaw asks for your approval before:

- Running shell commands
- Writing files
- Deleting files

---

## Integration with AI-OS

### Network Flow

```
Your laptop (Tailscale client)
    → Tailscale encrypted tunnel
        → VM Tailscale daemon
            → OpenClaw Dashboard (port 18789)
                → OpenClaw Gateway
                    → LLM API or local Ollama
```

### VM Placement

OpenClaw runs well on an **ai-vm** (3GB RAM, 3 vCPUs):

| Use Case | RAM Usage |
|----------|-----------|
| OpenClaw + cloud API | ~500 MB |
| OpenClaw + Ollama (1B model) | ~1.5 GB |
| OpenClaw + Ollama (3B model) | ~2.5 GB |

With 3GB RAM, you have room for OpenClaw plus a small local model, or plenty of headroom with cloud APIs.

### Shared with Ollama

If you run Ollama on the same VM:

```yaml
# docker-compose.yml addition for Ollama access
extra_hosts:
  - "host.docker.internal:host-gateway"
environment:
  - OLLAMA_HOST=host.docker.internal:11434
```

This lets OpenClaw reach Ollama running on the host (outside the container).

---

## Comparison with Other AI Agents

| Feature | OpenClaw | n8n | Claude Code | Cursor |
|---------|----------|-----|-------------|--------|
| Self-hosted | Yes | Yes | No | No |
| Messaging channels | 20+ | Limited | CLI only | IDE only |
| Full system access | Yes | Yes | Yes | Yes |
| Persistent memory | Yes | No | Per-session | No |
| Multi-agent | Yes | No | No | No |
| Local models | Ollama | Limited | No | No |
| Cost | API only | Free | API only | API only |

**OpenClaw is best for:** 24/7 AI assistant accessible from messaging apps, with persistent memory and tool access.

**n8n is better for:** Workflow automation, connecting services, scheduled tasks.

**Claude Code is better for:** Development work, coding assistance in terminal.

---

## Resource Requirements

### Base Requirements

| Resource | Minimum | Recommended |
|----------|---------|-------------|
| RAM | 1 GB | 2 GB |
| CPU | 1 core | 2 cores |
| Disk | 5 GB | 10 GB |

### With Local Models (Ollama)

| Model Size | Parameters | RAM Needed |
|------------|------------|------------|
| Tiny | 1B | 2 GB total |
| Small | 3B | 3-4 GB total |
| Medium | 7B | 6-8 GB total |
| Large | 13B+ | 12+ GB total |

For ai-vm (3GB RAM), stick to 1B-3B models.

### Why the Disk Space?

OpenClaw stores:

- **Configuration**: A few MB
- **Session logs**: Grow over time (100MB-1GB typical)
- **Memories**: A few MB per user
- **Skills**: Varies (10-100MB each)
- **Docker image**: ~500MB

---

## Scaling Considerations

### Multiple Agents

OpenClaw supports multi-agent routing:

```json
{
  "agents": {
    "default": { "model": "zai/glm-5" },
    "coder": { "model": "anthropic/claude-sonnet-4" },
    "writer": { "model": "zai/glm-5" }
  },
  "routing": {
    "telegram": {
      "work-group": "coder",
      "personal": "default"
    }
  }
}
```

This lets you route different Telegram groups to different agents with different capabilities.

### High Availability

For 24/7 uptime:

1. Run OpenClaw on a VM that's always on
2. Use `restart: unless-stopped` in docker-compose
3. Monitor container health
4. Set up backups

---

## Key Takeaways

1. **OpenClaw is an agent, not just a chatbot** — it can act on your behalf
2. **Docker provides isolation** — limiting what OpenClaw can access
3. **Security matters** — dashboard tokens, API keys, and action gates
4. **Tailscale for access** — never expose the dashboard publicly
5. **Cloud APIs are easier** — local models need more RAM and setup
