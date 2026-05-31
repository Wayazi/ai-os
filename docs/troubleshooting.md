# Troubleshooting

Common problems and their solutions.

## VM Issues

### VM won't start

```bash
# Check if libvirtd is running
systemctl status libvirtd

# If not running:
sudo systemctl start libvirtd

# Check VM details
virsh dominfo <vm-name>

# View VM logs
sudo journalctl -u libvirtd -n 50
```

### "permission denied" on /dev/kvm

```bash
# Check current permissions
ls -la /dev/kvm

# Add yourself to the kvm group
sudo usermod -aG kvm $USER
newgrp kvm

# Verify qemu.conf has the right group
grep group /etc/libvirt/qemu.conf
# Should show: group = "kvm"
```

> This can happen after libvirt package updates reset the permissions.

### VM is stuck / unresponsive

```bash
# Force power off (like pulling the plug)
virsh destroy <vm-name>

# Start it again
virsh start <vm-name>
```

### Can't connect to VM via virt-manager

```bash
# Make sure VNC is on localhost
virsh dumpxml <vm-name> | grep -A2 graphics

# Should show <listen type='address'/>

# Ensure you're on the local desktop (VNC doesn't work over remote SSH)
```

## Networking Issues

### VM can't reach the internet

```bash
# Inside the VM, test by IP (bypasses DNS)
ping -c 3 8.8.8.8

# Test DNS resolution
nslookup github.com

# If IP works but DNS doesn't: Pi-hole or Unbound is down
# On the host:
podman ps
# Both pihole and unbound should be running

# If both are running, test each:
nslookup github.com 127.0.0.1          # Pi-hole
nslookup github.com 127.0.0.1 -port=53530  # Unbound
```

### Pi-hole won't start

```bash
# Check logs
podman logs pihole --tail 50

# Common issue: port 53 already in use
ss -tulpn | grep :53

# If systemd-resolved is using port 53:
sudo systemctl stop systemd-resolved
sudo systemctl disable systemd-resolved

# Restart Pi-hole
cd /srv/podman/pihole-unbound
podman-compose up -d
```

### Slow internet in VM

SLIRP networking is inherently slow (~2 MB/s). This is normal. Options:

- Download large files on the host and transfer via Tailscale SCP
- Be patient — AI model downloads take 10-20 minutes
- This can't be fixed without changing the network architecture

## Tailscale Issues

### Tailscale won't authenticate

```bash
# If Pi-hole intercepts the Tailscale cert:
curl -k https://login.tailscale.com/api/v2/status

# Try re-authenticating:
sudo tailscale up --ssh
```

### Can't SSH into VM

```bash
# Inside the VM, verify Tailscale is running:
sudo tailscale status

# Verify SSH is enabled:
sudo tailscale up --ssh

# Check the VM's firewall:
sudo ufw status
# Should allow 22 on tailscale0
```

### VM not appearing in Tailscale

```bash
# Inside the VM:
tailscale status
tailscale up  # Re-authenticate if needed
```

## Backup Issues

### Not enough disk space for backup

```bash
# Check available space
df -h ~/ai-os/backups

# Use a different backup location
./scripts/backup-vm.sh <vm> /mnt/external-drive/backups

# Remove old backups
ls -lt backups/<vm>/*.qcow2
rm backups/<vm>/old-backup.qcow2
```

### Backup was interrupted

The cleanup trap should handle this automatically. If it didn't:

```bash
# Check for leftover snapshots
virsh snapshot-list <vm>

# Pivot back if needed
virsh blockcommit <vm> vda --active --pivot

# Delete leftover snapshot metadata
virsh snapshot-delete <vm> backup-YYYYMMDD-HHMMSS --metadata
```

## Setup Issues

### safe-setup.sh crashes with "unbound variable"

Make sure you're using the latest version. Earlier versions had a bug with `$1`.

### GRUB config corrupted

If `safe-setup.sh --fix` corrupted your GRUB config:

```bash
# A backup was made before the change
ls /etc/default/grub.bak.*

# Restore it
sudo cp /etc/default/grub.bak.<timestamp> /etc/default/grub
sudo grub-mkconfig -o /boot/grub/grub.cfg
sudo reboot
```

### libvirt default network conflicts with Pi-hole

```bash
# Disable the default network
sudo virsh net-autostart --disable default
sudo virsh net-destroy default

# Verify it's off
virsh net-list --all
```

### UFW locked me out

If you're accessing the machine remotely:

1. Get physical access to the computer
2. Log in
3. `sudo ufw disable`
4. Add Tailscale rules: `sudo ufw allow in on tailscale0`
5. `sudo ufw enable`

## OpenClaw Issues

### OpenClaw container won't start

```bash
# Check container status
docker ps -a

# View logs
cd /opt/openclaw
docker compose logs openclaw

# Common causes:
# 1. Permission errors on mounted volumes
sudo chown -R 1000:1000 /opt/openclaw

# 2. Port already in use
ss -tulpn | grep 18789

# 3. Docker daemon not running
sudo systemctl start docker
```

### Dashboard shows "unauthorized" or "forbidden"

The dashboard token is required for access.

```bash
# Generate a new token URL
cd /opt/openclaw
docker compose exec openclaw openclaw dashboard --no-open

# Open the full URL (with token parameter) in your browser
```

### Dashboard not accessible via Tailscale

**If using Tailscale sidecar:**

```bash
# Check Tailscale container status
cd /opt/openclaw
docker compose exec tailscale tailscale status

# Should show openclaw-gateway (or your hostname) as connected
# Access via: https://openclaw.tailXXXXX.ts.net/chat
```

**If using host Tailscale:**

```bash
# Check the bind address in docker-compose.yml
cat /opt/openclaw/docker-compose.yml | grep 18789

# If bound to 127.0.0.1, change to your Tailscale IP:
# ports:
#   - "100.64.1.2:18789:18789"

# Restart after changing
cd /opt/openclaw
docker compose down && docker compose up -d
```

### Browser shows "device identity" error

OpenClaw requires HTTPS for secure browser context.

**Solution 1: Use Tailscale sidecar (recommended)**

```bash
sudo ./scripts/setup-openclaw.sh --provider zai --tailscale-sidecar --ts-authkey tskey-auth-xxx
```

Access via `https://openclaw.tailXXXXX.ts.net/chat`

**Solution 2: Use Tailscale Serve on host**

```bash
tailscale serve --bg --https 443 http://127.0.0.1:18789
```

Access via `https://your-hostname.tailXXXXX.ts.net/chat`

**Solution 3: SSH tunnel (temporary)**

```bash
ssh -L 18789:127.0.0.1:18789 user@tailscale-ip
# Open http://localhost:18789/chat in browser
```

### API key errors

```bash
# Verify the .env file exists and has correct key
cat /opt/openclaw/.env

# Check the key is valid format:
# OpenRouter: starts with sk-or-
# Anthropic: starts with sk-ant-
# OpenAI: starts with sk-

# Test the key manually (OpenRouter example)
curl -H "Authorization: Bearer YOUR_KEY" \
  https://openrouter.ai/api/v1/models
```

### Telegram bot doesn't respond

```bash
# Check Telegram channel is configured
cd /opt/openclaw
docker compose exec openclaw openclaw channels list

# Check logs for Telegram errors
docker compose logs openclaw 2>&1 | grep -i telegram

# Common issues:
# 1. Invalid bot token - recreate in @BotFather
# 2. Bot not started - send /start to the bot
# 3. User not in allowedUsers list

# Re-add the Telegram channel
docker compose exec openclaw openclaw channels add telegram --token "YOUR_TOKEN"
docker compose restart
```

### "Unknown model" error

```bash
# List available models
docker compose exec openclaw openclaw models list

# Set a valid model
docker compose exec openclaw openclaw models set zai/glm-5

# Restart to apply
docker compose restart
```

### Container runs out of memory

```bash
# Check container memory usage
docker stats openclaw

# Increase memory limit in docker-compose.yml:
# deploy:
#   resources:
#     limits:
#       memory: 2G

# Or for Ollama with local models, use a smaller model:
ollama pull llama3.2:1b
docker compose exec openclaw openclaw models set llama3.2:1b
```

### Permission errors in container

```bash
# OpenClaw runs as uid 1000 inside container
# Fix ownership of mounted volumes:
sudo chown -R 1000:1000 /opt/openclaw/state
sudo chown -R 1000:1000 /opt/openclaw/workspace

# Verify .env permissions
ls -la /opt/openclaw/.env
# Should be -rw------- (600) owned by 1000
```

### OpenClaw uses wrong model

```bash
# Check current model
docker compose exec openclaw openclaw models get

# Set the correct model
docker compose exec openclaw openclaw models set zai/glm-5

# Restart gateway to apply
docker compose restart
```

## Getting Help

If you can't find a solution here:

1. Check the [Architecture Overview](explanation/architecture-overview.md) to understand how things connect
2. Check the [CLI Commands Reference](reference/cli-commands.md) for the right commands
3. Search [GitHub Issues](https://github.com/Wayazi/ai-os/issues)
4. Open a new issue with the output of:
   - `virt-host-validate qemu`
   - `virsh list --all`
   - `podman ps`
   - `tailscale status`
