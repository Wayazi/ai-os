# AI-OS Installation

Step-by-step guide to install QEMU/KVM on CachyOS/Arch Linux.

> **If KVM/libvirt is already installed and working, skip this doc.**
> This is for fresh setups only. Do NOT re-run these commands on a working system.

## Install Packages

Install the virtualization stack:

```bash
sudo pacman -S --needed \
    qemu-full \
    libvirt \
    virt-manager \
    virt-install \
    virt-viewer \
    edk2-ovmf \
    swtpm \
    guestfs-tools \
    libosinfo
```

### Package Descriptions

| Package | Purpose |
|---------|---------|
| qemu-full | Complete QEMU emulator with KVM support (includes qemu-img) |
| libvirt | Virtualization API and daemon |
| virt-manager | GUI for managing VMs |
| virt-install | CLI tool for creating VMs |
| virt-viewer | SPICE/VNC viewer for VMs |
| edk2-ovmf | UEFI firmware for VMs |
| swtpm | Software TPM for VMs (required for Windows 11) |
| guestfs-tools | Tools for VM disk images |
| libosinfo | OS detection database |

### What NOT to Install

| Package | Why Skip |
|---------|----------|
| dnsmasq | Conflicts with Pi-hole-FTL (already provides dnsmasq on port 53) |
| bridge-utils | Not needed — we use SLIRP networking, not bridges |

> **Important**: Pi-hole-FTL replaces the standalone `dnsmasq` package. If you install
> `dnsmasq` separately, it will conflict with Pi-hole. The `dnsmasq` functionality is
> already provided by Pi-hole-FTL running in the Podman container.

### Known Issue: edk2-ovmf 202505+

Versions of `edk2-ovmf` 202505-1 and newer may cause GRUB-based Linux distributions
(Ubuntu, Debian, Fedora, Rocky) to fail to boot in UEFI VMs with a page fault.

**Workarounds**:

1. Downgrade to `edk2-ovmf` 202411-1 and add to `IgnorePkg` in `/etc/pacman.conf`
2. Install `edk2-ovmf-fedora` from AUR and use its firmware path instead
3. Track the issue: [archlinux/packaging/packages/edk2#9](https://gitlab.archlinux.org/archlinux/packaging/packages/edk2/-/issues/9)

## Enable Services

Enable and start the libvirtd service:

```bash
sudo systemctl enable --now libvirtd
```

Verify it's running:

```bash
systemctl status libvirtd
```

Enable guest auto-shutdown on host shutdown:

```bash
sudo systemctl enable libvirt-guests.service
```

This service automatically suspends/shuts down running VMs when the host shuts down,
and resumes/starts them when the host boots.

## Configure User Permissions

Your user should already be in the required groups. Verify:

```bash
groups $(whoami)
```

Should include `kvm` and `libvirt`. If not:

```bash
sudo usermod -aG kvm,libvirt $USER
```

**Important**: Log out and back in (or reboot) for group changes to take effect.

Alternative — use `newgrp` for immediate effect in current shell:

```bash
newgrp kvm
newgrp libvirt
```

## Configure libvirt

### Session vs System Mode

| Feature | `qemu:///system` | `qemu:///session` |
|---------|-------------------|-------------------|
| VM auto-start on boot | Yes | No |
| Proper networking | Yes | Limited (usermode only) |
| Run as | Root (unless configured) | Local user |
| Default storage | `/var/lib/libvirt/images/` | `~/.local/share/libvirt/images/` |
| Permission issues | More complex | Fewer (user owns everything) |

For AI-OS, we use **system mode** for better networking and auto-start support.

### Configure QEMU Group (Critical Fix)

Systemd 234+ assigns a dynamic ID for the `kvm` group. This causes "Permission denied"
errors when QEMU tries to access `/dev/kvm`. Fix this:

Edit `/etc/libvirt/qemu.conf`:

```bash
sudo nano /etc/libvirt/qemu.conf
```

Find and set:

```ini
group = "kvm"
```

This replaces any numeric group value (like `group = "78"`) with the symbolic `kvm` group,
which resolves correctly regardless of dynamic ID assignment.

### Configure Firewall Backend

Prevent conflicts between libvirt's network firewall rules and Pi-hole:

```bash
echo 'firewall_backend = "iptables"' | sudo tee -a /etc/libvirt/network.conf
```

This forces libvirt to use iptables instead of nftables, avoiding potential conflicts
with Pi-hole's dnsmasq and the host's firewall configuration.

### Set Default URI

Add to your shell config (`~/.bashrc` or `~/.zshrc`):

```bash
export LIBVIRT_DEFAULT_URI='qemu:///system'
```

Apply immediately:

```bash
source ~/.bashrc
```

### Polkit Rules (Password-less Access)

For non-root VM management without password prompts, create
`/etc/polkit-1/rules.d/50-libvirt.rules`:

```javascript
polkit.addRule(function(action, subject) {
    if (action.id == "org.libvirt.unix.manage" &&
        subject.isInGroup("libvirt")) {
            return polkit.Result.YES;
    }
});
```

## Configure Storage Pool

Create default storage pool for VM images:

```bash
sudo mkdir -p /var/lib/libvirt/images

sudo chown -R $USER:libvirt /var/lib/libvirt/images
sudo chmod 775 /var/lib/libvirt/images

sudo virsh pool-define-as --name default --type dir --target /var/lib/libvirt/images
sudo virsh pool-start default
sudo virsh pool-autostart default
```

Verify:

```bash
virsh pool-list --all
```

### Create ISO Storage Pool

For OS installation ISOs:

```bash
mkdir -p ~/ISOs

sudo virsh pool-define-as --name isos --type dir --target ~/ISOs
sudo virsh pool-build isos
sudo virsh pool-start isos
sudo virsh pool-autostart isos
```

## Verify Installation

Run the host validation tool:

```bash
virt-host-validate qemu
```

Expected output:

```
QEMU: Checking for hardware virtualization                          : PASS
QEMU: Checking if device /dev/kvm exists                            : PASS
QEMU: Checking if device /dev/kvm is accessible                    : PASS
QEMU: Checking if device /dev/vhost-net exists                     : PASS
QEMU: Checking if device /dev/net/tun exists                       : PASS
QEMU: Checking for cgroup 'memory' controller support              : PASS
QEMU: Checking for device assignment IOMMU support                  : WARN
```

The IOMMU WARN is expected if you haven't added `intel_iommu=on` to kernel parameters
yet. This only matters for GPU passthrough — see [06-gpu-passthrough.md](06-gpu-passthrough.md).

## Test Connection

Test that libvirt is working:

```bash
virsh version
```

Expected output (your versions may differ):

```
Compiled against library: libvirt 12.3.0
Using library: libvirt 12.3.0
Using API: QEMU 12.3.0
Running hypervisor: QEMU 11.0.0
```

List available VMs (should be empty):

```bash
virsh list --all
```

## Default Network (Skip This)

**Do NOT enable libvirt's default NAT network.** It starts a dnsmasq instance on
port 53 that conflicts with Pi-hole.

```bash
# DO NOT RUN THESE:
# sudo virsh net-start default
# sudo virsh net-autostart default
```

If you accidentally enabled it:

```bash
sudo virsh net-autostart --disable default
sudo virsh net-destroy default
```

AI-OS uses SLIRP networking instead — see [03-networking.md](03-networking.md).

## Verification Checklist

- [ ] libvirtd service running
- [ ] User in kvm and libvirt groups
- [ ] `/etc/libvirt/qemu.conf` has `group = "kvm"`
- [ ] `/etc/libvirt/network.conf` has `firewall_backend = "iptables"`
- [ ] virt-host-validate passes (IOMMU WARN is OK for now)
- [ ] virsh version shows correct versions
- [ ] Storage pool configured and autostarted
- [ ] Default network is NOT started (to avoid Pi-hole conflict)
- [ ] libvirt-guests service enabled

## Troubleshooting

### "permission denied" on /dev/kvm

```bash
ls -la /dev/kvm
sudo usermod -aG kvm $USER
newgrp kvm
```

Also verify `/etc/libvirt/qemu.conf` has `group = "kvm"`.

### libvirtd won't start

```bash
sudo journalctl -u libvirtd -n 50
sudo libvirtd -d
```

### "Unable to connect to libvirt"

```bash
echo $LIBVIRT_DEFAULT_URI
virsh -c qemu:///system version
```

### libgfapi error message

```
Failed to open module: libgfapi.so.0: cannot open shared object file
```

This is harmless — it's an optional dependency for GlusterFS support. Ignore it.

## Next Steps

Proceed to [03-networking.md](03-networking.md) to configure VM networking with
SLIRP, Pi-hole, Unbound, and Tailscale.
