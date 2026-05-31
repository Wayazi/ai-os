# Run Ollama in a VM

**Goal**: Set up Ollama inside a VM to run AI models locally.

## What is Ollama?

Ollama is a tool that lets you run AI models (like Llama, Mistral, and others) on your own computer. Think of it as a local version of ChatGPT — your data never leaves your machine.

## Option 1: Automated (Cloud-Init)

The cloud-init template installs Ollama automatically. See [Your First AI VM](../tutorials/02-your-first-ai-vm.md) for the full guide.

## Option 2: Manual Install

Inside the VM:

```bash
# Download the install script
curl -fsSL https://ollama.com/install.sh -o /tmp/ollama-install.sh

# Review it if you want (optional)
less /tmp/ollama-install.sh

# Run it
sh /tmp/ollama-install.sh
rm /tmp/ollama-install.sh
```

> **Security note**: The install script is downloaded first, then executed — not piped directly. This lets you review the script before running it. If you prefer, you can install Ollama manually from [GitHub releases](https://github.com/ollama/ollama/releases).

## Option 3: Manual Binary Install (No Script)

If you don't want to use the install script:

```bash
# Download the tarball
curl -L https://github.com/ollama/ollama/releases/latest/download/ollama-linux-amd64.tgz -o /tmp/ollama.tgz

# Extract and install
sudo tar -C /usr/local -xzf /tmp/ollama.tgz
rm /tmp/ollama.tgz

# Create a systemd service
sudo tee /etc/systemd/system/ollama.service << 'EOF'
[Unit]
Description=Ollama Service
After=network.target

[Service]
ExecStart=/usr/local/bin/ollama serve
Restart=always
RestartSec=3

[Install]
WantedBy=default.target
EOF

sudo systemctl enable --now ollama
```

## Run a Model

```bash
# Download and run a model (first time downloads ~1 GB)
ollama run llama3.2

# Chat with it
>>> What is virtualization?

# List installed models
ollama list

# Remove a model to free disk space
ollama rm llama3.2
```

## Popular Models

| Model | Download Size | RAM Needed | Best For |
|-------|--------------|------------|----------|
| `llama3.2` | ~1 GB | ~2 GB | General chat, small tasks |
| `llama3.2:1b` | ~500 MB | ~1 GB | Quick answers, low RAM |
| `mistral` | ~2.5 GB | ~4 GB | Code and reasoning |
| `codellama` | ~1.5 GB | ~3 GB | Writing code |
| `phi3` | ~1 GB | ~2 GB | Fast lightweight tasks |
| `gemma2:2b` | ~1 GB | ~2 GB | Google's small model |

> **Note**: RAM needed includes the model size plus working memory. A 2 GB model needs about 3-4 GB total RAM. Your AI VM has 3 GB — stick to models under 2 GB.

## Use the API

Ollama exposes a local API you can use in your code:

```bash
# Generate a response
curl http://localhost:11434/api/generate -d '{
  "model": "llama3.2",
  "prompt": "What is QEMU?"
}'

# Chat with context
curl http://localhost:11434/api/chat -d '{
  "model": "llama3.2",
  "messages": [
    {"role": "user", "content": "Explain virtualization"}
  ]
}'
```

## Performance Expectations

On a CPU-only VM (no GPU):

- **Small models** (1B parameters): ~10-15 tokens/second
- **Medium models** (7B parameters): ~3-5 tokens/second
- **Large models** (13B+): too slow for practical use on 3 GB RAM

This is normal for CPU inference. For faster performance, you'd need GPU passthrough (not available on this hardware).

## Troubleshooting

### Ollama won't start

```bash
# Check if the service is running
sudo systemctl status ollama

# Check logs
sudo journalctl -u ollama -n 50

# If running as user service:
systemctl --user status ollama
```

### Out of memory when running a model

Use a smaller model or increase the VM's RAM:

```bash
# Stop the VM
virsh shutdown ai-vm

# Edit the VM configuration
virsh edit ai-vm

# Find <currentMemory unit='KiB'> and increase it
# Also increase <memory unit='KiB'> to match

# Start the VM
virsh start ai-vm
```

### Model download is very slow

SLIRP networking limits downloads to ~2 MB/s. A 2.5 GB model takes about 20 minutes. Consider downloading on the host and transferring via Tailscale SCP:

```bash
# On host:
ollama pull mistral  # Downloads at full speed

# Then push to VM:
# (Ollama doesn't support this natively — you need to copy the model files)
```
