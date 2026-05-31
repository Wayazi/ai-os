# GPU Passthrough

**Goal**: Give a virtual machine direct access to a GPU for AI acceleration or gaming.

## Current Status: Not Available

GPU passthrough is **not viable** on the current hardware (Intel i7-8550U + AMD R7 M260 Mobile). Here's why:

- The AMD R7 M260 is a mobile dGPU with no official VFIO support
- The Intel UHD 620 iGPU is needed by the host for display output
- Laptop GPUs share power and thermal constraints with the CPU
- IOMMU groups on this hardware don't cleanly isolate the dGPU

This guide is kept for reference if you have different hardware.

## Requirements

- CPU with IOMMU support (Intel VT-d or AMD-Vi)
- Motherboard with IOMMU support in BIOS
- A dedicated GPU that the host doesn't need for display
- At least 16 GB RAM (more is better)
- Enough PCIe lanes for both GPUs

## Step 1: Verify IOMMU

```bash
# Check if IOMMU is enabled
dmesg | grep -e DMAR -e IOMMU

# Check IOMMU groups
for g in /sys/kernel/iommu_groups/*; do
    echo "IOMMU Group ${g##*/}:"
    for d in "$g"/devices/*; do
        echo -e "\t$(lspci -nn -s "${d##*/}")"
    done
done
```

Your GPU must be in its own IOMMU group (or a group with only its audio device) for passthrough to work.

## Step 2: Enable IOMMU in GRUB

This is already done by `safe-setup.sh --fix` if you have an Intel or AMD CPU.

Verify:

```bash
grep -E 'intel_iommu=on|amd_iommu=on' /proc/cmdline
```

## Step 3: Bind the GPU to VFIO

```bash
# Find your GPU's vendor/device ID
lspci -nn | grep -i vga

# Add VFIO driver to initrd
# Replace 10de:1b06 with your GPU's ID
echo "options vfio-pci ids=10de:1b06 disable_vga=1" | sudo tee /etc/modprobe.d/vfio.conf

# Rebuild initrd
sudo mkinitcpio -P

# Reboot
sudo reboot
```

## Step 4: Attach GPU to VM

Edit the VM's XML:

```bash
virsh edit <vm-name>
```

Add inside `<devices>`:

```xml
<hostdev mode='subsystem' type='pci' managed='yes'>
  <source>
    <address domain='0x0000' bus='0x01' slot='0x00' function='0x0'/>
  </source>
  <address type='pci' domain='0x0000' bus='0x06' slot='0x00' function='0x0'/>
</hostdev>
```

Replace the bus/slot/function with your GPU's PCI address.

## Step 5: Install GPU Drivers in the VM

Inside the VM, install the appropriate drivers:

```bash
# NVIDIA
sudo apt install nvidia-driver-535

# AMD
sudo apt install mesa-vulkan-drivers
```

## Alternatives for This Hardware

Since GPU passthrough isn't viable here, consider:

- **CPU-only inference**: Use Ollama with small models (1B-7B parameters)
- **Remote GPU**: Use cloud GPU services (RunPod, Lambda, etc.) via API
- **Different hardware**: Build a desktop with a dedicated NVIDIA GPU for passthrough

## More Resources

- [Arch Wiki: PCI passthrough via OVMF](https://wiki.archlinux.org/title/PCI_passthrough_via_OVMF)
- [Level1Techs VFIO guide](https://forum.level1techs.com/t/gpu-passthrough-guide/138498)
- [Heiko Sieger's guide](https://heiko-sieger.info/running-windows-10-on-linux-using-kvm-with-vga-passthrough/)
