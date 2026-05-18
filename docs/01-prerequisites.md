# AI-OS Prerequisites

Hardware and software requirements before setting up QEMU/KVM virtualization.

## Your Hardware Profile

This guide is tailored for the following system:

| Component | Details |
|-----------|---------|
| CPU | Intel Core i7-8550U (4 cores / 8 threads) |
| RAM | 12 GB DDR4 |
| GPU (iGPU) | Intel UHD Graphics 620 |
| GPU (dGPU) | AMD Radeon R7 M260/M265 Mobile |
| Storage | 233 GB NVMe SSD |
| OS | CachyOS Linux (Arch-based) |
| Bootloader | GRUB |

> **Note**: With 12 GB RAM and a 233 GB SSD, VM resource allocation must be conservative.
> Expect 1-2 VMs running simultaneously with 2-4 GB RAM each.

## Hardware Requirements

### CPU Virtualization Support

Your CPU must support hardware virtualization:

- **Intel**: VT-x (Virtualization Technology)
- **AMD**: AMD-V (AMD Virtualization)

**Check your CPU supports virtualization:**

```bash
lscpu | grep Virtualization
```

On the i7-8550U, you should see `Virtualization: VT-x`.

Alternative check:

```bash
grep -E "vmx|svm" /proc/cpuinfo
```

- `vmx` = Intel VT-x (your system)
- `svm` = AMD-V

If nothing is displayed, enable virtualization in BIOS/UEFI. On most laptops, this is under:
- **Intel**: Security > Virtualization > Intel Virtualization Technology = Enabled
- Also enable VT-d if available (needed for GPU passthrough)

### IOMMU Support (Required for GPU Passthrough)

For GPU passthrough, your CPU and motherboard must support IOMMU:

- **Intel**: VT-d (Virtualization Technology for Directed I/O)
- **AMD**: AMD-Vi (AMD I/O Virtualization)

**Current status on this system**: IOMMU is **NOT enabled**. The kernel parameters
`intel_iommu=on iommu=pt` are missing from `/proc/cmdline`. This must be added
to GRUB before GPU passthrough can work. See [06-gpu-passthrough.md](06-gpu-passthrough.md).

**Check IOMMU support:**

```bash
sudo dmesg | grep -i iommu
```

If enabled, you should see `DMAR: IOMMU enabled` or similar.

Check if IOMMU groups exist:

```bash
ls /sys/kernel/iommu_groups/ | wc -l
```

Non-zero output means IOMMU is active.

### RAM Requirements

With 12 GB total RAM, allocate conservatively:

| VM Type | Recommended RAM | Notes |
|---------|-----------------|-------|
| Test | 1 GB | Disposable testing |
| Dev | 2 GB | Development environment |
| Server | 2 GB | Web servers, databases |
| AI/ML (CPU-only) | 3-4 GB | LLM inference on CPU |

**Memory budget** (12 GB total):

```
Host OS + desktop:        ~4 GB
Pi-hole + Unbound:       ~0.2 GB
Tailscale:               ~0.05 GB
Available for VMs:        ~7-8 GB
Overhead per VM:          ~0.5 GB
```

> **Rule of thumb**: Keep at least 4 GB free for the host. One 4 GB VM or two 2 GB VMs
> is the realistic maximum.

### Storage Requirements

With a 233 GB NVMe SSD, space is limited:

| Component | Estimated Size |
|-----------|---------------|
| Host system | 30-50 GB |
| Swap + zram | 12 GB swap file |
| VM disk images | 20-50 GB each |
| Pi-hole data | < 1 GB |
| Free space needed | 20+ GB |

**Recommendations**:
- Use qcow2 with thin provisioning (disks only consume used space)
- Monitor disk usage regularly (`df -h`)
- Limit to 1-2 VMs stored at a time
- Use the backup system to archive unused VMs

### GPU Considerations

**Intel UHD 620 (iGPU)**:
- Primary display GPU for the host
- Kaby Lake generation — technically supports GVT-g (deprecated, not recommended)
- Best left for host display use

**AMD Radeon R7 M260 Mobile (dGPU)**:
- Mobile GPU with known passthrough difficulties
- May lack UEFI GOP ROM (required for OVMF passthrough)
- Likely shares IOMMU groups with other devices on laptop
- AMD reset bug applies (Polaris architecture)
- **GPU passthrough on this hardware is experimental at best**

> **Recommendation**: For AI/ML workloads on this system, plan for **CPU-only inference**
> inside VMs. GPU passthrough should be considered advanced/experimental.
> See [06-gpu-passthrough.md](06-gpu-passthrough.md) and [11-ai-ml-workloads.md](11-ai-ml-workloads.md).

## BIOS/UEFI Settings

Enable these settings in your BIOS/UEFI:

### Required Settings

| Setting | Intel | AMD |
|---------|-------|-----|
| Virtualization | VT-x = Enabled | SVM = Enabled |
| IOMMU | VT-d = Enabled | IOMMU = Enabled |
| Above 4G Decoding | Enabled | Enabled |

### Optional (for GPU Passthrough)

| Setting | Value | Notes |
|---------|-------|-------|
| Resizable BAR | Auto or Disabled | Disable if passthrough is unstable |
| ACS (Access Control Services) | Enabled | Helps IOMMU group isolation |
| PCIe ASPM | Disabled | Can cause GPU passthrough issues |

## Software Requirements

### Operating System

- CachyOS (current system)
- Arch Linux
- Any Arch-based distribution

### Kernel

Standard CachyOS/Arch kernel supports KVM. Verify:

```bash
lsmod | grep kvm
```

Expected output on this system:

```
kvm_intel             540672  0
kvm                  1593344  1 kvm_intel
irqbypass              16384  1 kvm
```

### Existing Services

This system already runs several services that affect VM setup:

| Service | Status | Impact on VMs |
|---------|--------|---------------|
| Pi-hole (Podman) | Running on `0.0.0.0:53` | Conflicts with libvirt dnsmasq on port 53 |
| Unbound (Podman) | Running on `127.0.0.1:53530` | Pi-hole upstream; no conflict |
| Tailscale | Running, exit node advertised | VMs can join tailnet |
| Docker | Installed | No conflict with KVM |

**Critical**: Because Pi-hole binds to `0.0.0.0:53`, do NOT enable libvirt's default
NAT network (which starts its own dnsmasq). Use SLIRP networking instead.
See [03-networking.md](03-networking.md).

### TUN Module (Required for Tailscale in VMs)

Tailscale requires the `tun` kernel module inside VMs:

```bash
lsmod | grep tun
```

If not loaded:

```bash
sudo modprobe tun
```

For persistence, create `/etc/modules-load.d/tun.conf`:

```
tun
```

### User Permissions

You'll need:
- sudo/root access for initial setup
- Membership in `kvm` and `libvirt` groups

**Current status on this system**: User `just-d3v` is already in `kvm`, `libvirt`,
`docker`, and `wheel` groups. This is correct.

Verify:

```bash
groups $(whoami)
```

## Pre-Installation Checklist

Run this script to verify all prerequisites:

```bash
#!/bin/bash
echo "=== AI-OS Prerequisites Check ==="

echo -e "\n[1] CPU Virtualization Support"
if grep -E "vmx" /proc/cpuinfo > /dev/null; then
    echo "  PASS: Intel VT-x detected"
elif grep -E "svm" /proc/cpuinfo > /dev/null; then
    echo "  PASS: AMD SVM detected"
else
    echo "  FAIL: No hardware virtualization - enable in BIOS"
fi

echo -e "\n[2] IOMMU Support (GPU Passthrough)"
if [ -d /sys/kernel/iommu_groups ]; then
    groups=$(ls /sys/kernel/iommu_groups/ | wc -l)
    if [ "$groups" -gt 0 ]; then
        echo "  PASS: IOMMU enabled ($groups groups)"
    else
        echo "  FAIL: IOMMU groups empty - add intel_iommu=on iommu=pt to kernel params"
    fi
else
    echo "  FAIL: IOMMU not available - add intel_iommu=on iommu=pt to kernel params"
fi

echo -e "\n[3] KVM Kernel Module"
if lsmod | grep -q kvm_intel; then
    echo "  PASS: kvm_intel loaded"
elif lsmod | grep -q kvm_amd; then
    echo "  PASS: kvm_amd loaded"
else
    echo "  FAIL: KVM module not loaded"
fi

echo -e "\n[4] /dev/kvm Device"
if [ -e /dev/kvm ]; then
    echo "  PASS: /dev/kvm exists"
    ls -la /dev/kvm
else
    echo "  FAIL: /dev/kvm not found"
fi

echo -e "\n[5] TUN Module (Tailscale)"
if lsmod | grep -q tun; then
    echo "  PASS: tun module loaded"
else
    echo "  WARN: tun module not loaded - needed for Tailscale in VMs"
    echo "        Fix: sudo modprobe tun"
fi

echo -e "\n[6] System Memory"
total_mem=$(free -g | awk '/^Mem:/{print $2}')
echo "  Total RAM: ${total_mem}GB"
if [ "$total_mem" -ge 16 ]; then
    echo "  PASS: Sufficient for multiple VMs"
elif [ "$total_mem" -ge 8 ]; then
    echo "  WARN: Limited - max 1-2 VMs with 2-4 GB each"
else
    echo "  FAIL: Insufficient RAM"
fi

echo -e "\n[7] Available Storage"
df -h /home 2>/dev/null || df -h /
echo "  Ensure sufficient space for VM images"

echo -e "\n[8] Port 53 Check (Pi-hole Conflict)"
if ss -lnp '( sport = 53 )' 2>/dev/null | grep -q pihole; then
    echo "  WARN: Pi-hole is using port 53 - DO NOT enable libvirt default network"
    echo "        Use SLIRP networking instead (see 03-networking.md)"
elif ss -lnp '( sport = 53 )' 2>/dev/null | grep -q dnsmasq; then
    echo "  WARN: dnsmasq is using port 53 - may conflict with Pi-hole"
else
    echo "  PASS: Port 53 is free"
fi

echo -e "\n[9] Existing Podman Containers"
if command -v podman &>/dev/null; then
    echo "  Running containers:"
    podman ps --format "    {{.Names}} ({{.Status}})"
fi

echo -e "\n[10] Tailscale Status"
if command -v tailscale &>/dev/null; then
    ts_status=$(tailscale status 2>/dev/null | head -1)
    if [ -n "$ts_status" ]; then
        echo "  PASS: $ts_status"
    else
        echo "  WARN: Tailscale installed but not connected"
    fi
else
    echo "  WARN: Tailscale not installed on host"
fi

echo -e "\n=== Check Complete ==="
```

Save as `check-prerequisites.sh` and run:

```bash
chmod +x check-prerequisites.sh
./check-prerequisites.sh
```

## Next Steps

Once all prerequisites are met, proceed to [02-installation.md](02-installation.md).
