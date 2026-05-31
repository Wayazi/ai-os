# Your First AI Virtual Machine

**What you'll learn**: How to create a VM specifically designed for running AI models, with Ollama pre-installed.

**Why it matters**: AI models like Llama and Mistral can run on your own computer — no cloud services needed. An AI-optimized VM gives them dedicated resources so they don't slow down your main system.

**Time needed**: About 1 hour (most of it is downloading and installing)

---

## Before You Start

You should have already completed [Getting Started](01-getting-started.md). Specifically:

- [ ] `safe-setup.sh` shows all `[OK]`
- [ ] You have Ubuntu Server 24.04 ISO in `~/ISOs/`
- [ ] You know how to create a basic VM

## What Makes an "AI VM" Different?

An AI VM has more resources than a regular VM:

| Resource | Regular (dev) | AI | Why |
|----------|---------------|-----|-----|
| RAM | 2 GB | 3 GB | AI models need memory to load |
| CPU cores | 2 | 3 | Inference (generating text) uses CPU |
| Disk space | 30 GB | 50 GB | Models are large (1-5 GB each) |

## Step 1: Generate a Cloud-Init ISO (Automated Setup)

Cloud-init is like an auto-installer — it configures your VM automatically so you don't have to do everything manually.

First, you need a Tailscale auth key. Get one at [login.tailscale.com/admin/settings/keys](https://login.tailscale.com/admin/settings/keys):

1. Click **Generate auth key**
2. Check **Ephemeral** (the key works once, then expires)
3. Click **Generate key**
4. Copy the key (starts with `tskey-auth-`)

Now generate the cloud-init ISO:

```bash
./scripts/generate-cloud-init.sh \
  --hostname ai-vm \
  --username ai-user \
  --tailscale-key YOUR_KEY_HERE \
  --output ~/ISOs/ai-vm-seed.iso
```

Replace `YOUR_KEY_HERE` with the key you just copied.

> **Security note**: The Tailscale auth key is stored in the cloud-init ISO. Don't share this ISO file with anyone. Ephemeral keys expire after one use, which limits the risk.

✅ **Checkpoint**: You should see `Cloud-init ISO ready!` and a file at `~/ISOs/ai-vm-seed.iso`.

## Step 2: Create the AI VM

```bash
./scripts/create-vm.sh --name ai-vm --type ai
```

This creates a VM with 3 GB RAM, 3 CPU cores, and 50 GB disk.

✅ **Checkpoint**: `virsh list --all` should show `ai-vm`.

## Step 3: Attach the ISOs

Your VM needs two ISOs: the Ubuntu installer and the cloud-init seed.

```bash
# Attach Ubuntu installer as the main CD
virsh attach-disk ai-vm ~/ISOs/ubuntu-24.04-server.iso hda --type cdrom --mode readonly

# Attach cloud-init seed as a second CD
virsh attach-disk ai-vm ~/ISOs/ai-vm-seed.iso hdb --type cdrom --mode readonly
```

✅ **Checkpoint**: `virsh domblklist ai-vm` should show both CD devices.

## Step 4: Start the VM and Install Ubuntu

```bash
virsh start ai-vm
virt-manager
```

In virt-manager:
1. Double-click `ai-vm`
2. Follow the Ubuntu Server installer
3. When it asks for your name, use `ai-user` (matches the cloud-init config)
4. Complete the installation and reboot

> **Tip**: Cloud-init may automatically configure some settings. If Ubuntu asks about network or user setup, it's OK to fill it in manually — cloud-init will set up Tailscale and Ollama on first boot.

## Step 5: Wait for Automated Setup

After Ubuntu installs and the VM reboots, cloud-init will automatically:

1. Install qemu-guest-agent (for VM communication)
2. Install Tailscale via official apt repository (GPG-verified)
3. Connect to your Tailscale network
4. Install Ollama (the AI model runner)
5. Set up the UFW firewall (blocks everything except Tailscale)

This takes about 10-15 minutes. Be patient — Ollama downloads can be slow through SLIRP networking (~2 MB/s).

✅ **Checkpoint**: Inside the VM, type:
```bash
tailscale status    # Should show "online"
ollama --version    # Should show a version number
```

## Step 6: Connect from Your Main Computer

Once Tailscale is running, you can access the VM from anywhere:

```bash
# From your main computer:
ssh ai-user@<vm-tailscale-ip>
```

Find the VM's Tailscale IP by running `tailscale status` inside the VM, or check your [Tailscale admin console](https://login.tailscale.com/admin/machines).

✅ **Checkpoint**: You should be able to SSH into the VM without entering a password (Tailscale handles authentication).

## Step 7: Run Your First AI Model

Inside the VM (via SSH or virt-manager):

```bash
# Download and run a small AI model (about 1 GB download)
ollama run llama3.2

# Ask it something
>>> What is virtualization?
```

The first time you run a model, Ollama downloads it automatically. After that, it loads instantly.

> **Note**: AI models run on CPU only. Responses will be slower than cloud AI services — expect 5-15 tokens per second. This is normal for CPU inference.

✅ **Checkpoint**: You should see the AI model responding to your questions!

## Step 8: Create a Baseline Snapshot

Save the current state of your VM so you can restore it later:

```bash
# From your main computer:
virsh snapshot-create-as ai-vm baseline --disk-only --atomic
```

✅ **Checkpoint**: `virsh snapshot-list ai-vm` should show `baseline`.

## What You've Accomplished

You now have:
- An AI-optimized virtual machine with 3 GB RAM and 3 CPU cores
- Ollama installed and running
- Secure access via Tailscale SSH
- A baseline snapshot you can restore to if things break

## Popular Models to Try

| Model | Size | Best For | Command |
|-------|------|----------|---------|
| Llama 3.2 | ~1 GB | General chat | `ollama run llama3.2` |
| Mistral | ~2.5 GB | Code & reasoning | `ollama run mistral` |
| CodeLlama | ~1.5 GB | Writing code | `ollama run codellama` |
| Phi-3 Mini | ~1 GB | Fast lightweight tasks | `ollama run phi3` |

## Where to Go Next

- [Harden Your VM](../how-to/harden-vm.md) — lock down your VM after installation (recommended)
- [Understand the networking](03-understanding-networking.md) — how your VM connects to the internet
- [Backup and restore](../how-to/backup-restore-vm.md) — protect your VM data
- [Security model](../explanation/security-layers.md) — how AI-OS keeps things safe
