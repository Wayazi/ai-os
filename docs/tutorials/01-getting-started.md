# Getting Started with AI-OS

**What you'll learn**: How to set up a complete virtual machine system on your computer, from zero to your first working VM.

**Why it matters**: Virtual machines let you run entire operating systems inside your computer — safely isolated from your main system. AI-OS makes this easy with scripts that do the heavy lifting for you.

**Time needed**: About 30-45 minutes (most of it is waiting for installs)

---

## What You'll Need

Before you start, make sure you have:

- [ ] A computer running CachyOS or Arch Linux
- [ ] At least 12 GB of RAM (8 GB minimum, but things will be tight)
- [ ] At least 50 GB of free disk space
- [ ] An internet connection
- [ ] A terminal (that black window where you type commands)

> **Don't have CachyOS?** AI-OS is designed for CachyOS/Arch Linux. The commands in this guide use `pacman` (the package manager). If you're on Ubuntu or Fedora, the concepts are the same but the package names differ.

## Step 1: Download AI-OS

Open a terminal and type:

```bash
git clone https://github.com/Wayazi/ai-os.git
cd ai-os
```

**What this does**: Downloads the AI-OS project files to your computer and moves into that folder.

✅ **Checkpoint**: You should see files like `scripts/`, `docs/`, and `README.md` when you type `ls`.

## Step 2: Check Your Computer

Before installing anything, let's check if your computer can run virtual machines:

```bash
sudo ./scripts/safe-setup.sh
```

**What this does**: Scans your computer and reports what's ready and what's missing. It does NOT change anything — it only checks.

You'll see output like:

```
  [OK]       KVM kernel module loaded
  [OK]       libvirtd service running
  [MISSING]  UFW firewall not active
```

✅ **Checkpoint**: You should see a list of checks with `[OK]` or `[MISSING]` next to each one. If everything says `[OK]`, you can skip to Step 4.

## Step 3: Fix What's Missing

If Step 2 showed `[MISSING]` items, run:

```bash
./scripts/safe-setup.sh --fix
```

**What this does**: Installs the software you need and configures your system. This includes:

- QEMU (the program that runs virtual machines)
- libvirt (the manager that controls QEMU)
- virt-manager (a graphical app for managing VMs)
- Firewall rules to keep things secure

The script will ask for your password (via `sudo`) to make system changes.

> **Warning**: If you're accessing this computer remotely over SSH, enabling the firewall could lock you out. The script will warn you before this happens.

✅ **Checkpoint**: Run `./scripts/safe-setup.sh` again. Everything should now show `[OK]`.

## Step 4: Download an Operating System

You need an OS image to install in your virtual machine. Ubuntu Server 24.04 is recommended:

```bash
mkdir -p ~/ISOs
wget -O ~/ISOs/ubuntu-24.04-server.iso https://releases.ubuntu.com/noble/ubuntu-24.04.2-live-server-amd64.iso
```

**What this does**: Downloads the Ubuntu Server installer. This file is about 2 GB — it may take a few minutes.

> **Tip**: The download goes to `~/ISOs/` because that's where AI-OS looks for OS images by default.

✅ **Checkpoint**: Type `ls ~/ISOs/` — you should see `ubuntu-24.04-server.iso`.

## Step 5: Create Your First VM

Now for the fun part — creating a virtual machine:

```bash
./scripts/create-vm.sh --name my-first-vm --type dev
```

**What this does**: Creates a new VM called "my-first-vm" with:
- 2 GB of RAM
- 2 CPU cores
- 30 GB of disk space
- UEFI boot (modern startup method)

The script will ask you to confirm before proceeding.

✅ **Checkpoint**: Type `virsh list --all`. You should see `my-first-vm` in the list.

## Step 6: Install the Operating System

Start your VM with the Ubuntu installer attached:

```bash
virsh start my-first-vm
```

Then connect to it using virt-manager (the graphical app):

```bash
virt-manager
```

**What to do in virt-manager**:
1. Double-click `my-first-vm` in the list
2. A new window opens showing the Ubuntu installer
3. Follow the Ubuntu installation steps (it's like installing any program)
4. When it asks to reboot, the VM will shut down

> **Can't see virt-manager?** Make sure you're at your computer's desktop, not connected remotely. VNC (the display method) only works on your local screen for security.

✅ **Checkpoint**: After Ubuntu installs and reboots, you should see a login prompt in the virt-manager window.

## Step 7: Install the Guest Agent

The guest agent is a small program that helps your main computer and the VM communicate:

```bash
# Inside the VM (in the virt-manager window):
sudo apt install qemu-guest-agent
sudo systemctl enable --now qemu-guest-agent
```

✅ **Checkpoint**: On your main computer, type `virsh dominfo my-first-vm`. You should see the VM's state as "running".

## Step 8: Install Tailscale (Optional but Recommended)

Tailscale gives you secure access to your VM from anywhere:

```bash
# Inside the VM:
sudo apt install tailscale
sudo tailscale up --ssh
```

Follow the link it gives you to authenticate with your Tailscale account.

✅ **Checkpoint**: Type `tailscale status` inside the VM. You should see it connected.

## What You've Accomplished

You now have:
- A fully configured KVM/libvirt setup on your computer
- A working virtual machine running Ubuntu Server
- Secure remote access via Tailscale

## Where to Go Next

- [Harden Your VM](../how-to/harden-vm.md) — secure your VM after installation (highly recommended)
- [Run your first AI model](02-your-first-ai-vm.md) — set up an AI-focused VM with Ollama
- [Understand the networking](03-understanding-networking.md) — learn how DNS and networking work
- [Create a different VM type](../how-to/create-dev-vm.md) — dev, server, or test VMs
- [Run a Windows VM](../how-to/run-windows-vm.md) — Windows 11 in Podman for testing
