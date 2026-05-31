# Harden Your VM

**Goal**: Secure your VM after installation by setting up a firewall, removing unnecessary services, and limiting sudo access.

**Why it matters**: A fresh Ubuntu VM comes with services you don't need (cloud tools, phone-home scripts, hardware managers) that increase the attack surface. This guide walks you through locking it down.

**Time needed**: 10 minutes

---

## Step 1: Set Up the Firewall

Block all incoming connections except through Tailscale:

```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow in on tailscale0
sudo ufw allow in on tailscale0 to any port 22 proto tcp
sudo ufw --force enable
```

**Why**: Without a firewall, any program inside the VM can accept connections from the network. UFW's "deny incoming" policy means nothing gets in unless you explicitly allow it. Only Tailscale traffic is allowed — all other incoming connections are dropped.

Verify:

```bash
sudo ufw status verbose
```

You should see:
```
Status: active
Default: deny (incoming), allow (outgoing)

Anywhere on tailscale0     ALLOW IN    Anywhere
22/tcp on tailscale0       ALLOW IN    Anywhere
```

---

## Step 2: Remove Cloud and Unnecessary Services

Ubuntu Server installs several services designed for cloud providers and desktop hardware. A VM doesn't need these.

### Remove Snap and Cloud Tools

```bash
sudo apt remove -y snapd lxd
sudo apt autoremove -y
```

| What | Why Remove | Risk If Left |
|------|-----------|--------------|
| **snapd** | Snap package manager — talks to Canonical's snap store | Auto-updates from external server, increases attack surface |
| **LXD** | Container manager installed via snap — not needed | Talks to Canonical servers, unused daemon running |

### Disable Unnecessary Services

```bash
sudo systemctl disable --now multipathd.service
sudo systemctl disable --now udisks2.service
sudo systemctl disable --now upower.service
sudo systemctl disable --now ModemManager.service
sudo systemctl disable --now fwupd.service
sudo systemctl disable --now packagekit.service
```

| What | Why Disable | What It Does |
|------|------------|--------------|
| **multipathd** | Multi-path storage — only needed with SAN/NAS hardware | Manages redundant storage paths (useless in a VM) |
| **udisks2** | Desktop disk mounting — not needed in a server VM | Auto-mounts USB drives (no USB in VM) |
| **upower** | Power management — laptops only | Monitors battery level (VMs don't have batteries) |
| **ModemManager** | Mobile broadband — not needed | Manages 3G/4G modems (no modem in VM) |
| **fwupd** | Firmware updates — hardware-specific | Updates BIOS/firmware (VM has virtual hardware) |
| **packagekit** | Background package manager | Redundant with apt, runs unnecessary background checks |

### Remove Phone-Home Packages

```bash
sudo apt remove -y landscape-common
sudo apt autoremove -y
```

| What | Why Remove | What It Phones Home |
|------|-----------|-------------------|
| **landscape-common** | Canonical Landscape sysinfo | Sends system info to Canonical servers |

### Disable Phone-Home MOTD Scripts

Ubuntu runs scripts every time you log in that fetch data from the internet:

```bash
sudo chmod -x /etc/update-motd.d/50-motd-news
sudo chmod -x /etc/update-motd.d/85-fwupd
sudo chmod -x /etc/update-motd.d/91-contract-ua-esm-status
```

| Script | What It Does | Why Disable |
|--------|-------------|-------------|
| **50-motd-news** | Fetches Ubuntu news from the internet | Unnecessary network call, potential info leak |
| **85-fwupd** | Checks for firmware updates | No real firmware in a VM |
| **91-contract-ua-esm-status** | Checks Ubuntu Advantage/ESM subscription | Calls Canonical servers, not needed |

---

## Step 3: Verify Ollama Is Localhost-Only

If you installed Ollama, make sure it's not exposed to the network:

```bash
ss -tlnp | grep 11434
```

You should see:
```
127.0.0.1:11434    ...    users:(("ollama",...))
```

The `127.0.0.1` means Ollama only accepts connections from inside the VM — not from the network. If you see `0.0.0.0:11434`, Ollama is exposed and you need to set:

```bash
sudo systemctl edit ollama.service
```

Add:
```ini
[Service]
Environment="OLLAMA_HOST=127.0.0.1"
```

Then: `sudo systemctl restart ollama`

---

## Step 4: Verify AppArmor Is Active

AppArmor restricts what programs can do — if a process is compromised, AppArmor limits the damage. Ubuntu 24.04 enables it by default.

```bash
# Check kernel module
cat /sys/module/apparmor/parameters/enabled
# Should show: Y

# Check service
systemctl status apparmor --no-pager
# Should show: active (exited)

# List enforced profiles (needs sudo)
sudo aa-status
```

**Why**: AppArmor profiles constrain programs to only access the files and capabilities they need. For example, if a vulnerability in a web server allows arbitrary file reads, AppArmor can block access to everything except the web server's own files. Without AppArmor, a compromised process has full access to whatever the user can access.

If AppArmor shows `N` or is not installed:

```bash
sudo apt install -y apparmor
sudo systemctl enable --now apparmor
```

---

## Step 5: Set Up Limited Sudo Access for AI Agents

When you work with AI agents (like Claude Code, OpenCode, Cursor, etc.) on your VM, they need sudo access to manage services and install packages. But giving an AI agent full passwordless sudo is dangerous — a wrong command could delete your data or break your system.

This step creates a limited sudo rule that lets AI agents run only the commands they need, without a password prompt:

```bash
sudo bash -c 'cat > /etc/sudoers.d/<username>-agent << EOF
<username> ALL=(ALL) NOPASSWD: /usr/bin/systemctl *
<username> ALL=(ALL) NOPASSWD: /usr/bin/apt *
EOF
chmod 440 /etc/sudoers.d/<username>-agent && sudo visudo -c'
```

Replace `<username>` with your VM username (e.g., `ai-os`).

**Why this is done**: AI agents connected over SSH can't type a password when sudo asks for one. Without a sudoers rule, the agent simply can't manage your VM — it'll hit "a password is required" and fail. But giving it full NOPASSWD access means the agent (or a bad prompt) could run `sudo rm -rf /` or `sudo bash` without any barrier. The limited rule solves both problems: the agent can do its job, and it's blocked from destructive actions.

| What the agent needs to do | Command | Limited sudoers |
|---------------------------|---------|-----------------|
| Restart a service | `sudo systemctl restart ollama` | ✅ Works |
| Install a package | `sudo apt install curl` | ✅ Works |
| Check the firewall | `sudo ufw status` | 🔒 Needs password |
| Open a root shell | `sudo bash` | 🔒 Needs password |
| Delete everything | `sudo rm -rf /` | 🔒 Needs password |

### Adding Commands Temporarily

When you or your AI agent need to use UFW or other tools, add them temporarily — then remove when done:

```bash
# Add ufw temporarily (so the agent can manage the firewall)
sudo bash -c 'echo "ai-os ALL=(ALL) NOPASSWD: /usr/sbin/ufw *" >> /etc/sudoers.d/ai-os-agent'

# Do your UFW work...

# Remove it when done (so the agent can't touch the firewall anymore)
sudo sed -i '/ufw/d' /etc/sudoers.d/ai-os-agent
```

This "open when needed, close when done" pattern keeps your VM locked down between sessions.

---

## Step 6: Final Verification

Run through this checklist:

```bash
# Firewall is active
sudo ufw status

# No unnecessary services running
systemctl list-units --type=service --state=running --no-pager

# Ollama is localhost-only
ss -tlnp | grep 11434

# No snap or cloud tools
which snap lxd slcli 2>/dev/null

# Phone-home MOTD scripts are disabled
ls -la /etc/update-motd.d/50-motd-news /etc/update-motd.d/85-fwupd /etc/update-motd.d/91-contract-ua-esm-status
# Should show -rw-r--r-- (no x = not executable)

# AppArmor is active
cat /sys/module/apparmor/parameters/enabled
# Should show: Y

# Limited sudoers in place
sudo -n bash -c 'echo root' 2>&1
# Should say "a password is required"
```

### Expected Running Services

After hardening, only these should be running:

| Service | Purpose | Keep? |
|---------|---------|-------|
| cron | Scheduled tasks | Yes |
| dbus | System message bus | Yes |
| getty@tty1 | Console login | Yes |
| qemu-guest-agent | Host-VM communication | Yes |
| rsyslog | System logging | Yes |
| systemd-journald | Journal logging | Yes |
| systemd-logind | User sessions | Yes |
| systemd-networkd | Networking | Yes |
| systemd-resolved | DNS resolution | Yes |
| systemd-timesyncd | Time sync | Yes |
| systemd-udevd | Device management | Yes |
| tailscaled | Tailscale VPN | Yes |
| unattended-upgrades | Auto security patches | Yes |
| ollama | AI model server | If installed |

---

## Security Summary

After completing this guide, your VM has:

| Protection | How |
|-----------|-----|
| No incoming connections | UFW deny incoming |
| Access only via Tailscale | UFW allows tailscale0 only |
| No cloud tools phoning home | snapd, LXD, landscape removed |
| No phone-home login messages | MOTD scripts disabled |
| No unnecessary services | multipathd, udisks2, upower, etc. disabled |
| Ollama not exposed | Bound to 127.0.0.1 only |
| Limited root access | Sudoers only allows systemctl + apt |
| No SSH server | Tailscale SSH handles remote access |
| Process sandboxing | AppArmor active with enforced profiles |
