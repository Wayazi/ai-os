# Setting Up OpenClaw

**What you'll learn**: How to install OpenClaw, a self-hosted AI agent, on your AI-OS virtual machine.

**Why it matters**: OpenClaw connects to your favorite messaging apps (Telegram, Discord, WhatsApp) and can actually do things — run commands, manage files, browse the web. Unlike a chatbot, it's an AI coworker that lives on your server.

**Time needed**: About 15-20 minutes

---

## What is OpenClaw?

OpenClaw is a self-hosted AI assistant that:

- **Responds on your channels** — Telegram, Discord, WhatsApp, Slack, and 15+ more
- **Actually does things** — runs shell commands, manages files, makes API calls
- **Remembers everything** — persistent memory across conversations
- **Runs on your hardware** — your data stays on your server

Unlike cloud AI services, OpenClaw runs entirely on your VM. It has full system access, which makes it powerful — and means you should think carefully about security.

---

## What You'll Need

Before starting, make sure you have:

- [ ] An AI-OS virtual machine running (see [Getting Started](01-getting-started.md))
- [ ] At least 2 GB RAM available on the VM
- [ ] At least 10 GB disk space
- [ ] Docker installed on the VM
- [ ] An API key from one of these providers:
  - **OpenRouter** (recommended) — access to GLM, Claude, GPT, Kimi, and more
  - **Anthropic** — Claude models
  - **OpenAI** — GPT models
  - **Zhipu AI** — GLM models directly
- [ ] A Telegram account (for the messaging integration)

> **Don't have an API key?** OpenRouter is recommended because it gives access to many models with one key. Sign up at [openrouter.ai](https://openrouter.ai) — even $5 of credit lasts thousands of messages.

---

## Step 1: Install Docker on Your VM

If Docker isn't already installed on your VM, install it now:

```bash
# Update packages
sudo apt update

# Install Docker
curl -fsSL https://get.docker.com | sh

# Add your user to the docker group
sudo usermod -aG docker $USER

# Log out and back in for group changes to take effect
```

**What this does**: Docker lets OpenClaw run in an isolated container. This is important because OpenClaw has system-level access — the container limits what it can touch.

✅ **Checkpoint**: Run `docker --version`. You should see a version number like `Docker version 24.x.x`.

---

## Step 2: SSH Into Your VM

Connect to your VM using Tailscale:

```bash
# From your host machine
tailscale ssh <username>@<vm-name>
```

Or use the Tailscale IP:

```bash
ssh <username>@<tailscale-ip>
```

✅ **Checkpoint**: You should be at a terminal prompt inside your VM.

---

## Step 3: Run the Setup Script

AI-OS includes a setup script that handles the OpenClaw installation:

```bash
# Navigate to the AI-OS directory
cd /path/to/ai-os

# Run the setup script
sudo ./scripts/setup-openclaw.sh
```

The script will prompt you for:

1. **LLM Provider** — Choose OpenRouter (recommended), Anthropic, OpenAI, Ollama, or Zhipu
2. **API Key** — Paste your API key (it won't be displayed as you type)
3. **Model** — Select a model or enter a custom model ID

**What this does**: The script downloads the OpenClaw Docker image, creates a secure environment file for your API key, and starts the container.

> **Using GLM models?** When prompted for provider, choose OpenRouter, then select GLM-5 or GLM-4.7 from the model list. GLM models are significantly cheaper than Claude or GPT.

✅ **Checkpoint**: After the script finishes, run `docker ps`. You should see a container named `openclaw` running.

---

## Step 4: Access the Dashboard

OpenClaw runs a web dashboard for configuration and direct chat:

```bash
# Get the dashboard access URL
cd /opt/openclaw
docker compose exec openclaw openclaw dashboard --no-open
```

This outputs a URL with an authentication token, like:
```
http://127.0.0.1:18789/?token=abc123...
```

**To access remotely via Tailscale:**

1. Find your VM's Tailscale IP: `tailscale ip -4`
2. Open a browser on your laptop: `http://<tailscale-ip>:18789/?token=...`

> **Token security**: The token is your dashboard password. Don't share it. If you need a new token, run the dashboard command again.

✅ **Checkpoint**: You should see the OpenClaw dashboard in your browser with a chat interface.

---

## Step 5: Configure Telegram

To chat with OpenClaw through Telegram:

### Create a Telegram Bot

1. Open Telegram and search for **@BotFather**
2. Send `/newbot`
3. Give your bot a name (e.g., "My AI Assistant")
4. Give your bot a username (must end in `bot`, e.g., `my_ai_assistant_bot`)
5. BotFather will give you a **bot token** — copy it

### Connect OpenClaw to Telegram

1. In the OpenClaw dashboard, go to **Channels** or **Settings**
2. Find the Telegram section
3. Paste your bot token
4. Save the configuration

Alternatively, use the CLI:

```bash
cd /opt/openclaw
docker compose exec openclaw openclaw channels add telegram --token "YOUR_BOT_TOKEN"
```

### Start Chatting

1. Open Telegram
2. Search for your bot by username
3. Send it a message: "Hello!"

The bot should respond. If it doesn't, check the logs:

```bash
cd /opt/openclaw
docker compose logs -f openclaw
```

✅ **Checkpoint**: Your Telegram bot responds to messages.

---

## Step 6: Set Your Model

If you didn't set a model during setup, or want to change it:

```bash
cd /opt/openclaw

# List available models
docker compose exec openclaw openclaw models list

# Set your model
docker compose exec openclaw openclaw models set zai/glm-5
```

**Popular model choices:**

| Model | Provider | Best For | Cost |
|-------|----------|----------|------|
| `zai/glm-5` | OpenRouter | General use, Chinese-English | ~$0.15/1M tokens |
| `zai/glm-4.7` | OpenRouter | Vision tasks, multimodal | ~$0.40/1M tokens |
| `anthropic/claude-sonnet-4` | OpenRouter | Complex reasoning | ~$3/1M tokens |
| `llama3.2` | Ollama (local) | Privacy, no API costs | Free |

---

## What You've Accomplished

You now have:

- A self-hosted AI agent running on your VM
- Telegram integration for mobile access
- A web dashboard for direct interaction
- Secure Tailscale-only access

## Where to Go Next

- [OpenClaw setup guide](../how-to/setup-openclaw.md) — detailed configuration options
- [Connect to Ollama](../how-to/setup-openclaw.md#ollama-local-models) — use local models
- [OpenClaw configuration reference](../reference/openclaw-configuration.md) — all settings
- [Harden your VM](../how-to/harden-vm.md) — additional security for OpenClaw

---

## Troubleshooting

**Container won't start:**
```bash
cd /opt/openclaw
docker compose logs openclaw
```

**Dashboard shows "unauthorized":**
The token may have expired. Generate a new one:
```bash
docker compose exec openclaw openclaw dashboard --no-open
```

**Telegram bot doesn't respond:**
1. Check the bot token is correct
2. Make sure you've started a conversation with the bot (send `/start`)
3. Check logs: `docker compose logs openclaw | grep telegram`

**API errors:**
1. Check your API key is valid
2. Verify you have credits on your OpenRouter/Anthropic/OpenAI account
3. Try a different model
