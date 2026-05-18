# AI-OS VM Creation

How to create and manage virtual machines in AI-OS.

## Recommended Guest OS: Ubuntu Server 24.04

Ubuntu Server 24.04 LTS is the recommended guest OS for AI-OS VMs because:

- Widest package availability for AI/ML (CUDA, ROCm, Docker, Ollama, vLLM)
- 5-year LTS support (until 2029)
- Cloud-init support for automated provisioning
- Excellent virtio driver support out of the box
- Largest community documentation for KVM guests

Download: https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img
ISO: https://releases.ubuntu.com/noble/ubuntu-24.04-live-server-amd64.iso

## Using the create-vm.sh Script

The fastest way to create VMs in AI-OS:

```bash
./scripts/create-vm.sh --name my-vm --type dev
```

### VM Types

| Type | RAM | vCPUs | Disk | Use Case |
|------|-----|-------|------|----------|
| dev | 2 GB | 2 | 30 GB | Development environment |
| ai | 3 GB | 3 | 50 GB | AI/ML workloads (CPU-only) |
| server | 2 GB | 2 | 40 GB | Web servers, databases |
| test | 1 GB | 1 | 20 GB | Disposable testing |

> **Note**: These specs are conservative for a 12 GB host system. You can increase
> RAM/vCPUs after creation — see VM Resource Modification below.

### Script Options

```bash
./scripts/create-vm.sh --name <vm-name> --type <type> [--iso /path/to.iso]
```

| Option | Description |
|--------|-------------|
| `--name` | VM name (required) |
| `--type` | VM type: dev, ai, server, test (default: dev) |
| `--iso` | ISO file for installation (optional, uses import if not specified) |

### Examples

```bash
./scripts/create-vm.sh --name dev-server --type dev

./scripts/create-vm.sh --name ai-ml --type ai --iso ~/ISOs/ubuntu-24.04-live-server-amd64.iso

./scripts/create-vm.sh --name test-vm --type test --iso ~/ISOs/archlinux-2024.05.01-x86_64.iso
```

## Manual VM Creation with virt-install

For more control, use `virt-install` directly.

### Ubuntu Server 24.04 (UEFI) - Recommended

```bash
virt-install \
  --name ubuntu-server \
  --memory 2048 \
  --vcpus 2 \
  --disk path=/var/lib/libvirt/images/ubuntu-server.qcow2,size=30,format=qcow2 \
  --os-variant ubuntu24.04 \
  --network user \
  --graphics spice \
  --boot uefi \
  --cdrom ~/ISOs/ubuntu-24.04-live-server-amd64.iso
```

Using UEFI (`--boot uefi`) is recommended for modern OSes. It enables Secure Boot
support and is required for GPU passthrough with OVMF.

> **Known Issue**: `edk2-ovmf` 202505+ may cause GRUB-based Linux VMs (Ubuntu,
> Debian, Fedora) to fail to boot with a page fault. See the workaround in
> [02-installation.md](02-installation.md).

### Import Existing Disk Image

```bash
virt-install \
  --name imported-vm \
  --memory 2048 \
  --vcpus 2 \
  --disk path=/path/to/existing.qcow2,format=qcow2 \
  --os-variant ubuntu24.04 \
  --network user \
  --graphics spice \
  --import
```

### Key virt-install Options

| Option | Description |
|--------|-------------|
| `--name` | VM name |
| `--memory` | RAM in MB |
| `--vcpus` | Number of virtual CPUs |
| `--disk` | Disk path and options |
| `--os-variant` | OS type for optimization |
| `--network user` | SLIRP networking |
| `--graphics spice` | SPICE display |
| `--cdrom` | ISO for installation |
| `--import` | Import existing disk (skip installation) |
| `--boot uefi` | Use UEFI firmware (recommended) |

### Finding OS Variants

```bash
osinfo-query os | grep -i ubuntu
osinfo-query os | grep -i arch
```

## Using virt-manager GUI

### Launching virt-manager

```bash
virt-manager
```

Or from desktop menu: Applications → System → Virtual Machine Manager

### Creating VM with GUI

1. Click "Create a new virtual machine"
2. Choose installation method (ISO or Import)
3. Select ISO or disk image
4. Configure CPU and memory
5. Configure disk size
6. Name the VM and select network:
   - Network selection: **Usermode** (for SLIRP)
7. Check "Customize configuration before install"
8. In Overview: set **Firmware** to **UEFI** (if available)
9. Click "Finish"

> **Note**: UEFI firmware option is only available in `qemu:///system` mode,
> not in session mode.

## Cloud-Init for Automated Provisioning

Cloud-init allows automated VM setup on first boot. This is the recommended
method for creating reproducible VMs.

### Creating a Cloud-Init Image

1. Download the Ubuntu cloud image:

```bash
cd ~/ISOs
wget https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img
qemu-img convert -O qcow2 noble-server-cloudimg-amd64.img ubuntu-24.04-cloud.qcow2
qemu-img resize ubuntu-24.04-cloud.qcow2 30G
```

2. Create cloud-init configuration:

**user-data.yaml:**

```yaml
#cloud-config
hostname: my-vm
manage_etc_hosts: true

users:
  - name: dev
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys:
      - ssh-ed25519 AAAAC3Nza... your-key-here

package_update: true
package_upgrade: true

packages:
  - qemu-guest-agent
  - curl
  - git
  - vim
  - htop
  - tmux

runcmd:
  - systemctl enable qemu-guest-agent
  - systemctl start qemu-guest-agent
  - curl -fsSL https://tailscale.com/install.sh | sh
```

> **Note**: Tailscale is installed but not authenticated. You must run
> `sudo tailscale up` manually after the VM boots, or provide an auth key.

**meta-data.yaml:**

```yaml
instance-id: my-vm
local-hostname: my-vm
```

3. Create the cloud-init ISO (on the host):

```bash
sudo pacman -S cdrtools
genisoimage -output seed.iso -volid cidata -joliet -rock user-data.yaml meta-data.yaml
```

4. Create VM with cloud-init:

```bash
virt-install \
  --name my-cloud-vm \
  --memory 2048 \
  --vcpus 2 \
  --disk path=/var/lib/libvirt/images/ubuntu-cloud.qcow2,format=qcow2 \
  --disk path=/path/to/seed.iso,device=cdrom \
  --os-variant ubuntu24.04 \
  --network user \
  --graphics spice \
  --boot uefi \
  --import
```

### Cloud-Init with Tailscale Auth Key

For fully automated provisioning (no manual Tailscale login):

```yaml
runcmd:
  - curl -fsSL https://tailscale.com/install.sh | sh
  - sudo tailscale up --authkey tskey-auth-xxxxx --ssh
```

Generate an auth key at: https://login.tailscale.com/admin/settings/keys

Use **reusable** keys for multiple VMs, or **ephemeral** keys for temporary VMs.

### Full Development VM Cloud-Init

```yaml
#cloud-config
hostname: dev-server

users:
  - name: dev
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    groups: [docker, sudo]
    ssh_authorized_keys:
      - ssh-ed25519 AAAAC3Nza...

package_update: true
package_upgrade: true

packages:
  - qemu-guest-agent
  - curl
  - git
  - vim
  - htop
  - tmux
  - docker.io
  - docker-compose-v2

write_files:
  - path: /etc/systemd/system/docker.service.d/override.conf
    content: |
      [Service]
      ExecStart=
      ExecStart=/usr/bin/dockerd -H fd://

runcmd:
  - systemctl enable qemu-guest-agent
  - systemctl start qemu-guest-agent
  - systemctl enable docker
  - systemctl start docker
  - usermod -aG docker dev
  - curl -fsSL https://tailscale.com/install.sh | sh
  - sudo tailscale up --authkey tskey-auth-REPLACE --ssh --advertise-tags=tag:vm

final_message: "Cloud-init complete! System up for $UPTIME seconds."
```

## Installing qemu-guest-agent

The guest agent enables host-to-VM communication for snapshots, graceful shutdowns,
and more.

### Ubuntu/Debian

```bash
sudo apt install qemu-guest-agent
sudo systemctl enable --now qemu-guest-agent
```

### Arch Linux

```bash
sudo pacman -S qemu-guest-agent
sudo systemctl enable --now qemu-guest-agent
```

### Verify from Host

```bash
virsh qemu-agent-command my-vm '{"execute":"guest-ping"}'
```

## VM Lifecycle Management

### Start VM

```bash
virsh start my-vm
```

### Graceful Shutdown

```bash
virsh shutdown my-vm
```

### Force Power Off

```bash
virsh destroy my-vm
```

### Reboot

```bash
virsh reboot my-vm
```

### Pause/Resume

```bash
virsh suspend my-vm
virsh resume my-vm
```

### Auto-start VM on Boot

```bash
virsh autostart my-vm
```

### Delete VM

```bash
virsh destroy my-vm
virsh undefine my-vm --nvram
rm /var/lib/libvirt/images/my-vm.qcow2
```

> **Note**: Use `--nvram` when undefining UEFI VMs to clean up the NVRAM file.

## Connecting to VMs

### SPICE/VNC via virt-viewer

```bash
virt-viewer my-vm
```

### Serial Console

```bash
virsh console my-vm
```

Press `Ctrl+]` to exit.

### SSH via Tailscale (Recommended)

```bash
ssh dev@100.100.122.xxx
ssh dev@my-vm.tail254b19.ts.net
```

### Tailscale SSH

If Tailscale SSH is enabled on the VM:

```bash
tailscale ssh dev@my-vm
```

## VM Resource Modification

### Change Memory

```bash
virsh shutdown my-vm
virsh setmem my-vm 4G --config
virsh start my-vm
```

### Change vCPUs

```bash
virsh shutdown my-vm
virsh setvcpus my-vm 4 --config
virsh start my-vm
```

### Resize Disk

```bash
qemu-img resize /var/lib/libvirt/images/my-vm.qcow2 50G
```

Inside the VM (Ubuntu with LVM):

```bash
sudo lvextend -l +100%FREE /dev/ubuntu-vg/ubuntu-lv
sudo resize2fs /dev/ubuntu-vg/ubuntu-lv
```

## Best Practices

1. **Use UEFI boot**: Required for modern OSes, Secure Boot, and GPU passthrough
2. **Use qcow2 format**: Enables snapshots and thin provisioning
3. **Use virtio devices**: Better performance for disk and network
4. **Install guest agent**: Enables snapshots and graceful operations
5. **Set appropriate OS variant**: Optimizes VM configuration
6. **Configure Tailscale early**: Install during cloud-init for immediate access
7. **Use Tailscale SSH**: Eliminates SSH key management
8. **Use cloud-init**: Reproducible, automated VM provisioning

## Next Steps

Proceed to [05-vm-templates.md](05-vm-templates.md) to understand VM template customization.
