# Configure Tailscale

**Goal**: Install and configure Tailscale on your host and VMs for secure remote access.

## What Tailscale Does

Tailscale creates a private network (a "tailnet") between all your devices. Each device gets a unique IP address (like `100.x.x.x`) that works from anywhere — even across different networks.

In AI-OS, Tailscale replaces SSH for VM access. You don't expose any SSH ports — everything goes through Tailscale's encrypted tunnel.

## Set Up on the Host

```bash
./scripts/setup-tailscale.sh
```

The script will:

1. Install Tailscale (via pacman on CachyOS)
2. Authenticate with your Tailscale account (opens a browser)
3. Enable Tailscale SSH (so you can SSH into devices on your tailnet)
4. Optionally set this machine as an exit node
5. Set the Tailscale operator to your user (so you can run `tailscale` without sudo)

## Verify Host Setup

```bash
tailscale status
```

You should see your computer listed as "online" with a Tailscale IP address.

## Install in a VM

Inside the VM, add the Tailscale apt repository (GPG-verified):

```bash
# Add the signing key
curl -fsSL https://pkgs.tailscale.com/stable/ubuntu/noble.noarmor.gpg | sudo tee /usr/share/keyrings/tailscale-archive-keyring.gpg >/dev/null

# Add the repository
curl -fsSL https://pkgs.tailscale.com/stable/ubuntu/noble.tailscale-keyring.list | sudo tee /etc/apt/sources.list.d/tailscale.list >/dev/null

# Install
sudo apt-get update
sudo apt-get install -y tailscale

# Connect and enable SSH
sudo tailscale up --ssh
```

Follow the link to authenticate.

## Verify VM Access

From your main computer:

```bash
ssh <vm-username>@<vm-tailscale-ip>
```

You should connect without entering a password (Tailscale SSH handles authentication).

## Common Tasks

### Find a VM's Tailscale IP

```bash
# On the host:
tailscale status

# Or check the admin console:
# https://login.tailscale.com/admin/machines
```

### Set a VM as an Exit Node

An exit node lets you route all your internet traffic through that VM.

On the VM:

```bash
sudo tailscale up --exit-node
```

On your host (to use the VM as an exit node):

```bash
tailscale up --exit-node=<vm-tailscale-ip>
```

### Create an Auth Key (for Automation)

1. Go to [login.tailscale.com/admin/settings/keys](https://login.tailscale.com/admin/settings/keys)
2. Click **Generate auth key**
3. Check **Ephemeral** for one-time use (recommended for cloud-init)
4. Copy the key (starts with `tskey-auth-`)

> **Security**: Auth keys can add unauthorized devices to your network. Use ephemeral keys whenever possible. Never commit auth keys to git.

### Remove a Stale Device

```bash
tailscale logout  # On the device
# Then remove from admin console: https://login.tailscale.com/admin/machines
```

## Tailscale ACLs (Access Control Lists)

ACLs control which devices can talk to each other on your tailnet.

```bash
# View current ACLs
tailscale acl get

# Edit ACLs (requires API key)
# https://login.tailscale.com/admin/acls
```

> **Important**: The default ACL allows all devices to talk to all other devices. For better security, restrict access using tags and specific rules. See [Security Model](../reference/security-model.md) for recommendations.

## Troubleshooting

### Tailscale won't authenticate

If Pi-hole is intercepting Tailscale's DNS:

```bash
curl -k https://login.tailscale.com/api/v2/status
```

The `-k` flag bypasses SSL certificate issues caused by Pi-hole's DNS interception.

### SSH connection refused

```bash
# Inside the VM, verify Tailscale SSH is enabled:
sudo tailscale up --ssh

# Check if SSH is running:
sudo systemctl status sshd
```

### VM not showing in Tailscale

Make sure the VM is running and has internet access. Tailscale needs to reach the coordination server.
