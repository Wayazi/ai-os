# AI-OS GPU Passthrough

Configure GPU passthrough for AI/ML workloads in VMs.

## Hardware Reality Check

Before attempting GPU passthrough on this system, understand the limitations:

| GPU | Passthrough Feasibility |
|-----|------------------------|
| Intel UHD 620 (iGPU) | Not recommended — primary host display GPU |
| AMD Radeon R7 M260 Mobile (dGPU) | **Experimental / Likely Not Working** |

### AMD R7 M260 Mobile — Known Issues

1. **No UEFI GOP ROM**: Many mobile Radeon GPUs from this era lack a UEFI-capable
   Video BIOS. OVMF/UEFI VMs require the GPU to support UEFI GOP. Without it,
   the GPU won't initialize in a UEFI VM.

2. **AMD Reset Bug**: Polaris and older AMD GPUs fail to properly reset after VM
   shutdown. The GPU becomes unusable until the host reboots. The `vendor-reset`
   module may help but doesn't support all mobile variants.

3. **Shared IOMMU Groups on Laptops**: Laptops typically have poor IOMMU group
   isolation. The dGPU may share a group with the iGPU, PCIe root port, or other
   devices, making passthrough impossible without ACS override (which has security
   implications).

4. **Power Management Conflicts**: Mobile GPUs are tightly integrated with the
   laptop's power management. Binding to vfio-pci may cause the GPU to stay at
   low frequencies or fail to power on.

5. **Hybrid Graphics**: The Intel iGPU + AMD dGPU hybrid setup (similar to
   NVIDIA Optimus) requires careful handling to avoid conflicts.

> **Recommendation**: For AI/ML workloads on this system, use **CPU-only inference**
> inside VMs. GPU passthrough should only be attempted for learning purposes.
> See [11-ai-ml-workloads.md](11-ai-ml-workloads.md) for CPU-only ML options.

## Prerequisites

Before configuring GPU passthrough:

1. CPU with IOMMU support (VT-d for Intel — i7-8550U supports this)
2. Motherboard with IOMMU enabled in BIOS
3. A dedicated GPU for passthrough
4. Kernel with VFIO support
5. IOMMU enabled in kernel parameters

### Current IOMMU Status

IOMMU is **NOT enabled** on this system. The kernel parameters are missing.

Check current kernel parameters:

```bash
cat /proc/cmdline
```

There should be `intel_iommu=on` but it's not present. Proceed to Step 1.

## Step 1: Enable IOMMU in Kernel

### Edit GRUB Configuration

```bash
sudo nano /etc/default/grub
```

Add to `GRUB_CMDLINE_LINUX_DEFAULT`:

```
intel_iommu=on iommu=pt
```

For GPU passthrough, also add:

```
video=efifb:off video=vesafb:off
```

- `iommu=pt`: Pass-through mode — only devices used by VMs go through IOMMU,
  others use direct DMA for performance
- `video=efifb:off`: Prevents host from claiming the GPU framebuffer (required
  for passthrough to work)
- `video=vesafb:off`: Disables legacy VESA framebuffer

Full example:

```
GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet intel_iommu=on iommu=pt video=efifb:off video=vesafb:off"
```

### Update GRUB

```bash
sudo grub-mkconfig -o /boot/grub/grub.cfg
```

### Reboot

```bash
sudo reboot
```

### Verify IOMMU is Enabled

```bash
sudo dmesg | grep -e DMAR -e IOMMU
```

Should show:

```
DMAR: IOMMU enabled
```

## Step 2: Check IOMMU Groups

### List IOMMU Groups

```bash
#!/bin/bash
shopt -s nullglob
for g in $(find /sys/kernel/iommu_groups/* -maxdepth 0 -type d | sort -V); do
    echo "IOMMU Group ${g##*/}:"
    for d in $g/devices/*; do
        echo -e "\t$(lspci -nns ${d##*/})"
    done
done
```

### Verify GPU Isolation

**Good isolation**: The GPU is in its own group or with only its audio function:

```
IOMMU Group 13:
    01:00.0 VGA compatible controller [0300]: AMD [1002:6900]
    01:00.1 Audio device [0403]: AMD [1002:aab0]
```

**Bad isolation (common on laptops)**: The GPU shares a group with unrelated devices:

```
IOMMU Group 1:
    00:01.0 PCI bridge [0604]: Intel Corporation PCIe Root Port
    01:00.0 VGA compatible controller [0300]: AMD [1002:6900]
    01:00.1 Audio device [0403]: AMD [1002:aab0]
```

If the GPU shares a group with a PCI bridge or other unrelated device, passthrough
will fail. Options:

1. Enable ACS in BIOS (if available — rare on laptops)
2. Use ACS override kernel parameter (security risk):
   ```
   pcie_acs_override=downstream,multifunction
   ```
3. Move GPU to a different PCIe slot (not possible on laptops)

### Check Device Reset Support

```bash
for iommu_group in $(find /sys/kernel/iommu_groups/ -maxdepth 1 -mindepth 1 -type d); do
    echo "IOMMU group $(basename "$iommu_group")"
    for device in $(ls -1 "$iommu_group"/devices/); do
        if [[ -e "$iommu_group"/devices/"$device"/reset ]]; then
            echo -n "[RESET]"
        fi
        echo -n $'\t'
        lspci -nns "$device"
    done
done
```

Devices **without** `[RESET]` cannot be properly reset and will cause the VM to
hang on shutdown.

## Step 3: Configure VFIO Driver

### Find Your GPU IDs

```bash
lspci -nn | grep -iE "vga|3d|display"
```

On this system:

```
00:02.0 VGA compatible controller [0300]: Intel Corporation Kaby Lake-R GT2 [UHD Graphics 620] [8086:5917]
01:00.0 Display controller [0380]: AMD Corporation Topaz XT [Radeon R7 M260/M265...] [1002:6900]
```

Also check for the GPU's audio function:

```bash
lspci -nn | grep -i audio
```

### Create VFIO Configuration

**Method A: modprobe.d with softdep (Preferred)**

This method avoids bloating the initramfs and uses soft dependencies to load
vfio-pci before the native GPU driver:

```bash
sudo nano /etc/modprobe.d/vfio.conf
```

For the AMD dGPU only (leaving Intel iGPU for the host):

```
softdep amdgpu pre: vfio-pci
options vfio-pci ids=1002:6900,1002:aab0
```

> **Important**: Replace `1002:6900,1002:aab0` with the actual IDs from your
> `lspci -nn` output. The second ID is the GPU's audio function.

**Method B: initramfs (Stronger Guarantee)**

Edit `/etc/mkinitcpio.conf`:

```
MODULES=(vfio_pci vfio vfio_iommu_type1)
```

> **Note**: Since kernel 6.2, `vfio_virqfd` has been folded into the base `vfio`
> module — no longer needed separately.

Ensure `modconf` is in `HOOKS`:

```
HOOKS=(... modconf ...)
```

Regenerate initramfs:

```bash
sudo mkinitcpio -P
```

### Reboot and Verify

```bash
sudo reboot
```

After reboot:

```bash
lspci -nnk -d 1002:
```

Should show `vfio-pci` as the kernel driver for the AMD GPU.

### Identical GPUs (Not Applicable Here)

If host and guest GPUs have the same vendor:device ID, use the `driver_override`
script method instead of `vfio-pci.ids`. This is not needed on this system since
the iGPU and dGPU have different IDs.

## Step 4: Configure VM for GPU Passthrough

### Edit VM XML

```bash
virsh edit ai-vm
```

### Add GPU Device

```xml
<hostdev mode='subsystem' type='pci' managed='yes'>
  <driver name='vfio'/>
  <source>
    <address domain='0x0000' bus='0x01' slot='0x00' function='0x0'/>
  </source>
  <address type='pci' domain='0x0000' bus='0x06' slot='0x00' function='0x0' multifunction='on'/>
</hostdev>

<hostdev mode='subsystem' type='pci' managed='yes'>
  <driver name='vfio'/>
  <source>
    <address domain='0x0000' bus='0x01' slot='0x00' function='0x1'/>
  </source>
  <address type='pci' domain='0x0000' bus='0x06' slot='0x00' function='0x1'/>
</hostdev>
```

Replace `bus='0x01' slot='0x00'` with your GPU's actual PCI address from `lspci`.

### Configure for AMD GPU

AMD GPUs generally don't need KVM hiding. Add for compatibility:

```xml
<features>
  <acpi/>
  <apic/>
  <hyperv>
    <vendor_id state='on' value='randomid'/>
  </hyperv>
  <kvm>
    <hidden state='on'/>
  </kvm>
  <ioapic driver='kvm'/>
</features>
```

- `<ioapic driver='kvm'/>`: Fixes stuttering issues with AMD passthrough
- `<kvm><hidden state='on'/></kvm>`: Hides virtualization from guest (helps some drivers)

### Disable Video and Balloon

```xml
<video>
  <model type='none'/>
</video>

<memballoon model='none'/>
```

When passing through a GPU, disable the emulated video device and memory balloon.

## Step 5: AMD-Specific Considerations

### AMD Reset Bug

After shutting down a VM with an AMD GPU passed through, the GPU may not reset
properly. Starting the VM again fails with errors.

**Solution: vendor-reset module**

```bash
yay -S vendor-reset-dkms-git
```

Load early — create `/etc/modules-load.d/vendor-reset.conf`:

```
vendor-reset
```

Or add to initramfs in `/etc/mkinitcpio.conf`:

```
MODULES=(vendor-reset vfio_pci vfio vfio_iommu_type1)
```

Regenerate initramfs:

```bash
sudo mkinitcpio -P
```

**Supported devices**: Polaris 10/11/12, Vega 10/20, Navi 10/12/14

> **Note**: The R7 M260 (Topaz XT) may not be in the supported list. Check
> the [vendor-reset GitHub](https://github.com/gnif/vendor-reset) for your
> specific device ID.

### vBIOS (Video BIOS)

Check if the GPU ROM supports UEFI:

```bash
git clone https://github.com/awilliam/rom-parser
cd rom-parser && make

echo 1 > /sys/bus/pci/devices/0000:01:00.0/rom
cat /sys/bus/pci/devices/0000:01:00.0/rom > /tmp/gpu.rom
echo 0 > /sys/bus/pci/devices/0000:01:00.0/rom

./rom-parser /tmp/gpu.rom
```

Look for "type 3 (EFI)" in the output. If missing, the GPU ROM doesn't support
UEFI and won't work with OVMF.

**If no UEFI GOP ROM**: You can try loading a custom vBIOS in the VM:

```xml
<hostdev mode='subsystem' type='pci' managed='yes'>
  <rom file='/path/to/gpu/vbios.rom'/>
  ...
</hostdev>
```

Finding a compatible UEFI vBIOS for mobile GPUs is difficult. Check
[TechPowerUp VGA BIOS Collection](https://www.techpowerup.com/vgabios/)
for your specific model.

### KVM MSR Ignore

Prevents BSOD/crashes with AMD + NVIDIA combinations:

```bash
# /etc/modprobe.d/kvm.conf
options kvm ignore_msrs=1
options kvm report_ignored_msrs=0
```

## Step 6: NVIDIA-Specific Configuration (Future Reference)

If you upgrade to a system with an NVIDIA GPU:

### Hide KVM from NVIDIA Driver

NVIDIA consumer drivers (before v465) fail with Code 43 when detecting a VM:

```xml
<features>
  <hyperv>
    <relaxed state='on'/>
    <vapic state='on'/>
    <spinlocks state='on' retries='8191'/>
    <vendor_id state='on' value='randomid'/>
  </hyperv>
  <kvm>
    <hidden state='on'/>
  </kvm>
</features>
```

### Resizable BAR Issues

If ReBAR is enabled in BIOS and you get Code 43:

```bash
# /etc/udev/rules.d/01-nvidia.rules
ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{device}=="0xYYYY", ATTR{resource0_resize}="14"
```

### Install NVIDIA Drivers in VM (Ubuntu)

```bash
sudo apt update
sudo apt install nvidia-driver-535
sudo reboot
nvidia-smi
```

## Step 7: Install GPU Drivers in VM

### AMD ROCm (Ubuntu)

```bash
wget https://repo.radeon.com/amdgpu-install/latest/ubuntu/noble/amdgpu-install_6.3.60300-1_all.deb
sudo apt install ./amdgpu-install_6.3.60300-1_all.deb
sudo amdgpu-install --usecase=rocm
sudo usermod -a -G render,video $USER
sudo reboot
```

Verify:

```bash
rocminfo
```

## Looking Glass (Shared GPU Access)

Looking Glass captures the guest GPU framebuffer and displays it on the host
via shared memory. This is useful when the passed-through GPU has no monitor
connected.

### Host Installation

```bash
yay -S looking-glass
```

### VM Configuration

Add IVSHMEM device to VM XML:

```xml
<shmem name='looking-glass'>
  <model type='ivshmem-plain'/>
  <size unit='M'>32</size>
</shmem>
```

For 1080p resolution, 32 MiB is sufficient. For 4K, use 128 MiB.

### Set Permissions

Create `/etc/tmpfiles.d/10-looking-glass.conf`:

```
f  /dev/shm/looking-glass  0660  just-d3v  kvm  -  -
```

Apply:

```bash
sudo systemd-tmpfiles --create /etc/tmpfiles.d/10-looking-glass.conf
```

### Guest Installation

Download and install the Looking Glass host application inside the Windows/Linux
guest from https://looking-glass.io/downloads.

### Connect

```bash
looking-glass-client
```

## Single-GPU Passthrough

If you only have one GPU and want to use it for both host and VM:

### Hook Scripts

**`/etc/libvirt/hooks/qemu.d/ai-vm/prepare/begin/start.sh`:**

```bash
#!/bin/bash
virsh nodedev-detach pci_0000_01_00_0
virsh nodedev-detach pci_0000_01_00_1
```

**`/etc/libvirt/hooks/qemu.d/ai-vm/release/end/stop.sh`:**

```bash
#!/bin/bash
virsh nodedev-reattach pci_0000_01_00_0
virsh nodedev-reattach pci_0000_01_00_1
```

```bash
sudo chmod +x /etc/libvirt/hooks/qemu.d/ai-vm/prepare/begin/start.sh
sudo chmod +x /etc/libvirt/hooks/qemu.d/ai-vm/release/end/stop.sh
```

> **Warning**: On this system, the host uses the Intel iGPU for display. Detaching
> the AMD dGPU is safe since the host doesn't depend on it. However, the AMD dGPU
> must be properly bound to vfio-pci first.

## Verify GPU in VM

```bash
lspci | grep -iE "vga|amd|nvidia"
nvidia-smi
rocminfo
```

## Troubleshooting

### Error 43 (NVIDIA)

1. Ensure `<kvm><hidden state='on'/></kvm>` is in features
2. Add `<vendor_id state='on' value='randomid'/>` in hyperv
3. Use `host-passthrough` CPU mode

### No Display Output

1. Connect monitor to passed-through GPU
2. Check GPU is in correct IOMMU group
3. Verify VFIO driver is loaded
4. Check vBIOS UEFI support

### AMD GPU Won't Reset After VM Shutdown

1. Install `vendor-reset-dkms-git` from AUR
2. Load the module early (before vfio-pci)
3. If still failing, the only fix is a host reboot

### IOMMU Groups Shared

1. Enable ACS in BIOS (if available)
2. Move GPU to different PCIe slot (not possible on laptops)
3. ACS override kernel parameter (last resort, security implications):
   ```
   pcie_acs_override=downstream,multifunction
   ```

### Performance Issues

1. Use `cache='none'` and `io='native'` for disk
2. Pin vCPUs to physical cores
3. Use hugepages for memory
4. Disable memballoon (`model='none'`)

## Next Steps

Proceed to [07-security.md](07-security.md) for VM security hardening.
