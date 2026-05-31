# Set Up the Firewall

**Goal**: Configure UFW (Uncomplicated Firewall) to protect your host while allowing Tailscale access.

## Default Rules

AI-OS uses these firewall rules:

| Rule | Direction | Purpose |
|------|-----------|---------|
| Deny all incoming | Incoming | Block unauthorized connections |
| Allow all outgoing | Outgoing | Let your computer reach the internet |
| Allow 41641/udp | Incoming | Tailscale WireGuard traffic |
| Allow tailscale0 | Incoming | All traffic on the Tailscale interface |
| Allow 22 on tailscale0 | Incoming | SSH only via Tailscale |
| Pi-hole on localhost | Incoming | DNS only from 127.0.0.1 (not LAN) |

## Run the Setup Script

```bash
./scripts/setup-firewall.sh
```

The script will:

1. Enable UFW with deny-incoming/allow-outgoing defaults
2. Allow Tailscale traffic (port 41641/udp + tailscale0 interface)
3. Allow SSH on Tailscale only
4. Add Pi-hole localhost-only rules
5. Enable the firewall

> **Warning**: If you are connected to this computer via SSH (not Tailscale), enabling UFW could lock you out. The script allows SSH on the Tailscale interface, but not on regular network interfaces.

## Verify

```bash
sudo ufw status verbose
```

Expected output:

```
Status: active
Default: deny (incoming), allow (outgoing), disabled (routed)

To                         Action      From
--                         ------      ----
41641/udp                  ALLOW IN    Anywhere
Anywhere on tailscale0     ALLOW IN    Anywhere
22 on tailscale0           ALLOW IN    Anywhere
53 on 127.0.0.1            ALLOW IN    127.0.0.1
80 on 127.0.0.1            ALLOW IN    127.0.0.1
```

## Common Tasks

### Add a Custom Rule

```bash
# Allow a specific port
sudo ufw allow 8080/tcp

# Allow from a specific IP
sudo ufw allow from 192.168.1.100

# Allow only on Tailscale
sudo ufw allow 8080 on tailscale0
```

### Remove a Rule

```bash
# Find the rule number
sudo ufw status numbered

# Remove by number
sudo ufw delete 3
```

### Temporarily Disable the Firewall

```bash
sudo ufw disable
```

> **Warning**: This removes all firewall protection. Only do this temporarily for debugging.

### Re-enable the Firewall

```bash
sudo ufw enable
```

## Inside VMs

The cloud-init template also sets up UFW inside each VM:

```bash
ufw default deny incoming
ufw default allow outgoing
ufw allow in on tailscale0
ufw allow 22 on tailscale0
ufw --force enable
```

This ensures VMs only accept connections via Tailscale.

## Troubleshooting

### Locked out after enabling UFW

If you're locked out of SSH:

1. Access the computer physically (keyboard + monitor)
2. `sudo ufw disable`
3. Add the Tailscale rule: `sudo ufw allow in on tailscale0`
4. `sudo ufw enable`

### Pi-hole not working after UFW enable

```bash
# Check if Pi-hole rules exist
sudo ufw status | grep 53

# If missing, add:
sudo ufw allow from 127.0.0.1 to 127.0.0.1 port 53
```
