# CLI Commands Quick Reference

All commands you need to manage AI-OS VMs.

## VM Lifecycle

| Command | What It Does |
|---------|-------------|
| `virsh list --all` | List all VMs (running and stopped) |
| `virsh start <vm>` | Start a VM |
| `virsh shutdown <vm>` | Graceful shutdown |
| `virsh destroy <vm>` | Force power off (like pulling the plug) |
| `virsh reboot <vm>` | Reboot a VM |
| `virsh dominfo <vm>` | VM details (state, RAM, CPU) |
| `virsh domstate <vm>` | Show if running or stopped |

## VM Creation and Deletion

| Command | What It Does |
|---------|-------------|
| `./scripts/create-vm.sh --name X --type Y` | Create a VM |
| `virsh undefine <vm>` | Remove VM definition |
| `virsh undefine <vm> --remove-all-storage` | Remove VM and delete disk |
| `virsh define template.xml` | Define VM from XML file |

## Snapshots

| Command | What It Does |
|---------|-------------|
| `virsh snapshot-list <vm>` | List snapshots |
| `virsh snapshot-create-as <vm> <name> --disk-only --atomic` | Create disk snapshot |
| `virsh snapshot-revert <vm> <name>` | Revert to snapshot |
| `virsh snapshot-delete <vm> <name>` | Delete snapshot |

## Disks and Storage

| Command | What It Does |
|---------|-------------|
| `virsh domblklist <vm>` | List VM's disks |
| `virsh pool-list --all` | List storage pools |
| `virsh pool-info <pool>` | Pool details |
| `virsh vol-list <pool>` | List volumes in pool |
| `qemu-img info <file.qcow2>` | Disk image info |
| `qemu-img check <file.qcow2>` | Verify disk integrity |

## Networking

| Command | What It Does |
|---------|-------------|
| `virsh net-list --all` | List virtual networks |
| `virsh net-info default` | Network details |
| `virsh net-destroy default` | Stop a network |
| `virsh net-autostart --disable default` | Disable auto-start |

## Tailscale

| Command | What It Does |
|---------|-------------|
| `tailscale status` | Show all connected devices |
| `tailscale up --ssh` | Connect and enable SSH |
| `tailscale up --exit-node=<ip>` | Use a device as exit node |
| `tailscale ip` | Show this device's Tailscale IP |
| `tailscale logout` | Disconnect from tailnet |

## Pi-hole and Unbound

| Command | What It Does |
|---------|-------------|
| `podman ps` | List running containers |
| `podman logs pihole --tail 50` | View Pi-hole logs |
| `podman logs unbound --tail 50` | View Unbound logs |
| `podman exec pihole pihole -a -p` | Change Pi-hole password |
| `nslookup github.com 127.0.0.1` | Test Pi-hole DNS |
| `nslookup github.com 127.0.0.1 -port=53530` | Test Unbound DNS |

## Windows VM

| Command | What It Does |
|---------|-------------|
| `sudo ./scripts/setup-windows.sh` | Deploy Windows VM |
| `sudo ./scripts/setup-windows.sh --version 10l` | Deploy Windows 10 LTSC |
| `podman ps` | Check if Windows container running |
| `podman logs -f windows` | Follow Windows VM logs |
| `podman-compose -f /srv/podman/windows/podman-compose.yml down` | Stop Windows VM |
| `podman-compose -f /srv/podman/windows/podman-compose.yml up -d` | Start Windows VM |
| `podman restart windows` | Restart Windows VM |
| `sudo ./scripts/setup-windows.sh --force` | Reinstall Windows VM |

## Firewall (UFW)

| Command | What It Does |
|---------|-------------|
| `sudo ufw status verbose` | Show all rules |
| `sudo ufw enable` | Enable firewall |
| `sudo ufw disable` | Disable firewall |
| `sudo ufw allow <port>/<proto>` | Allow a port |
| `sudo ufw deny <port>/<proto>` | Deny a port |
| `sudo ufw status numbered` | List rules with numbers |
| `sudo ufw delete <number>` | Delete a rule by number |

## Host Setup

| Command | What It Does |
|---------|-------------|
| `./scripts/safe-setup.sh` | Check KVM/libvirt setup (read-only) |
| `./scripts/safe-setup.sh --fix` | Check and fix everything |
| `virt-host-validate qemu` | Validate KVM support |
| `lscpu | grep Virtualization` | Check CPU virtualization support |
| `ls -la /dev/kvm` | Check KVM device permissions |
| `systemctl status libvirtd` | Check libvirt service |

## Backup and Restore

| Command | What It Does |
|---------|-------------|
| `./scripts/backup-vm.sh <vm>` | Backup a VM |
| `./scripts/backup-vm.sh -k 14 <vm>` | Keep 14 backups |
| `./scripts/backup-vm.sh <vm> /mnt/backup` | Backup to specific dir |
| `./scripts/restore-vm.sh --name X --backup-dir Y` | Restore a VM |
