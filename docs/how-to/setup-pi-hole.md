# Set Up Pi-hole + Unbound

**Goal**: Deploy Pi-hole (ad blocker) and Unbound (DNS resolver) as Podman containers on your host.

## Before You Start

- [ ] CachyOS/Arch Linux is running
- [ ] Podman is installed: `pacman -S podman podman-compose`
- [ ] Port 53 is not in use: `ss -tulpn | grep :53`

> **If port 53 is already in use**, something else is acting as a DNS server. You'll need to stop it before Pi-hole can start.

## Run the Setup Script

```bash
./scripts/setup-pihole.sh
```

The script will walk you through:

1. **Timezone** — detected automatically, confirm or change
2. **Pi-hole password** — you must provide one (it won't default or show it in plaintext)
3. **Directories** — creates `/srv/podman/pihole-unbound/` with subdirectories
4. **Unbound config** — writes `unbound.conf` with secure defaults
5. **Compose file** — writes `podman-compose.yml` (password referenced via `env_file`, not embedded)
6. **Containers** — starts Pi-hole and Unbound
7. **DNS test** — verifies the setup works
8. **Firewall rules** — if UFW is active, adds Pi-hole rules
9. **System DNS** — optionally sets your host to use Pi-hole

## What Gets Created

```
/srv/podman/pihole-unbound/
├── podman-compose.yml     # Container definitions
├── .pihole_secret         # Password file (permissions: 600, root-owned)
├── etc-pihole/            # Pi-hole data (persisted)
├── etc-dnsmasq.d/         # DNS config (persisted)
└── unbound/
    └── config/
        └── unbound.conf   # Unbound DNS resolver config
```

## Verify

```bash
# Containers should be running
podman ps

# Pi-hole should respond
nslookup github.com 127.0.0.1

# Unbound should respond on port 53530
nslookup github.com 127.0.0.1 -port=53530
```

## Access the Pi-hole Dashboard

Open your browser and go to:

```
http://127.0.0.1/admin
```

Log in with the password you set during setup.

## Common Tasks

### Change the Pi-hole Password

```bash
podman exec pihole pihole -a -p
```

### View Pi-hole Logs

```bash
podman logs pihole --tail 50
```

### Restart the Containers

```bash
cd /srv/podman/pihole-unbound
podman-compose restart
```

### Update Pi-hole

```bash
cd /srv/podman/pihole-unbound
podman-compose pull
podman-compose up -d
```

> **Note**: The compose file uses pinned versions (`pihole:5.18.2`, `unbound:1.19.0`). Update these in `podman-compose.yml` when new versions are released.

## Troubleshooting

### Port 53 already in use

```bash
# Find what's using it
ss -tulpn | grep :53

# If it's systemd-resolved:
sudo systemctl stop systemd-resolved
sudo systemctl disable systemd-resolved
```

### Pi-hole won't start

```bash
podman logs pihole
```

Check for permission errors on the data directories.

### DNS not working from VMs

Make sure Pi-hole is listening on `0.0.0.0:53` (the `FTLCONF_dns_listeningMode: "ALL"` setting). This is needed for SLIRP networking to forward DNS queries.
