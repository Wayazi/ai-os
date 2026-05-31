# Create a Development VM

**Goal**: Set up a VM for software development with your preferred tools.

## Choose a VM Type

| Type | RAM | vCPUs | Disk | Best For |
|------|-----|-------|------|----------|
| dev | 2 GB | 2 | 30 GB | General development |
| server | 2 GB | 2 | 40 GB | Web servers, databases |
| test | 1 GB | 1 | 20 GB | Quick experiments |

> **Important**: Your host has ~12 GB RAM total. Keep all running VMs under 8 GB combined. If you already have an AI VM running (3 GB), you have about 5 GB left for other VMs.

## Create the VM

```bash
./scripts/create-vm.sh --name dev-vm --type dev
```

Optional overrides:

```bash
./scripts/create-vm.sh --name dev-vm --type dev --memory 4096 --vcpus 4 --disk-size 60
```

## Attach the OS Installer

```bash
virsh attach-disk dev-vm ~/ISOs/ubuntu-24.04-server.iso hda --type cdrom --mode readonly
```

## Install the OS

```bash
virsh start dev-vm
virt-manager
```

Follow the Ubuntu installer in the virt-manager window.

## Install the Guest Agent

Inside the VM:

```bash
sudo apt install qemu-guest-agent
sudo systemctl enable --now qemu-guest-agent
```

## Install Development Tools

Inside the VM:

```bash
# Essential build tools
sudo apt install -y build-essential git curl wget

# Your preferred language:
# Python
sudo apt install -y python3 python3-pip python3-venv

# Node.js (via NodeSource)
curl -fsSL https://deb.nodesource.com/setup_22.x -o /tmp/nodesource-setup.sh
sudo -E bash /tmp/nodesource-setup.sh
rm /tmp/nodesource-setup.sh
sudo apt install -y nodejs

# Go (via official tarball)
wget https://go.dev/dl/go1.24.0.linux-amd64.tar.gz
sudo tar -C /usr/local -xzf go1.24.0.linux-amd64.tar.gz
echo 'export PATH=$PATH:/usr/local/go/bin' >> ~/.bashrc
```

## Install Tailscale

```bash
# Add Tailscale apt repository (GPG-verified)
curl -fsSL https://pkgs.tailscale.com/stable/ubuntu/noble.noarmor.gpg | sudo tee /usr/share/keyrings/tailscale-archive-keyring.gpg >/dev/null
curl -fsSL https://pkgs.tailscale.com/stable/ubuntu/noble.tailscale-keyring.list | sudo tee /etc/apt/sources.list.d/tailscale.list >/dev/null
sudo apt-get update
sudo apt-get install -y tailscale
sudo tailscale up --ssh
```

## Verify

From your main computer:

```bash
# Check VM is running
virsh list --all

# SSH via Tailscale
ssh <username>@<vm-tailscale-ip>
```

## Clean Up

When you're done with a test VM:

```bash
virsh shutdown dev-vm
virsh undefine dev-vm --remove-all-storage
```

> **Warning**: `--remove-all-storage` permanently deletes the VM and its disk. There's no undo.
