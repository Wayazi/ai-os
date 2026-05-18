# AI-OS VM Templates

Understanding and customizing VM templates in AI-OS.

## Template Overview

AI-OS uses libvirt XML templates to define VM configurations. Templates provide:

- Consistent VM configurations
- Pre-defined resource allocations
- Standardized device settings
- Reusable VM definitions

## Template Location

Templates are stored in `vm-templates/`:

```
ai-os/
└── vm-templates/
    └── dev-vm.xml
```

## Template Types (Tailored for 12 GB Host)

| Type | RAM | vCPUs | Disk | Use Case |
|------|-----|-------|------|----------|
| dev | 2 GB | 2 | 30 GB | Development environment |
| ai | 3 GB | 3 | 50 GB | AI/ML CPU-only workloads |
| server | 2 GB | 2 | 40 GB | Web servers, databases |
| test | 1 GB | 1 | 20 GB | Disposable testing |

> **Note**: These specs are conservative for the 12 GB host. Leave at least 4 GB
> for the host OS + Pi-hole + Tailscale. Only 1-2 VMs should run simultaneously.

## dev-vm.xml Template

```xml
<domain type='kvm'>
  <name>dev-vm</name>
  <memory unit='KiB'>2097152</memory>
  <currentMemory unit='KiB'>2097152</currentMemory>
  <vcpu placement='static'>2</vcpu>

  <os firmware='efi'>
    <type arch='x86_64' machine='pc-q35'>hvm</type>
    <boot dev='hd'/>
  </os>

  <features>
    <acpi/>
    <apic/>
  </features>

  <cpu mode='host-passthrough' check='none'/>

  <clock offset='utc'>
    <timer name='rtc' tickpolicy='catchup'/>
    <timer name='pit' tickpolicy='delay'/>
  </clock>

  <on_poweroff>destroy</on_poweroff>
  <on_reboot>restart</on_reboot>
  <on_crash>destroy</on_crash>

  <devices>
    <emulator>/usr/bin/qemu-system-x86_64</emulator>

    <disk type='file' device='disk'>
      <driver name='qemu' type='qcow2' cache='none' io='native' discard='unmap'/>
      <source file='/var/lib/libvirt/images/dev-vm.qcow2'/>
      <target dev='vda' bus='virtio'/>
    </disk>

    <interface type='user'>
      <model type='virtio'/>
    </interface>

    <console type='pty'>
      <target type='serial' port='0'/>
    </console>

    <graphics type='spice' autoport='yes'>
      <listen type='address'/>
    </graphics>

    <video>
      <model type='virtio'/>
    </video>

    <channel type='unix'>
      <target type='virtio' name='org.qemu.guest_agent.0'/>
    </channel>

    <rng model='virtio'>
      <backend model='random'>/dev/urandom</backend>
    </rng>
  </devices>
</domain>
```

### Key Improvements Over Original Template

| Change | Why |
|--------|-----|
| `firmware='efi'` in `<os>` | UEFI boot for modern OSes |
| `cache='none' io='native'` | Best disk I/O performance |
| `discard='unmap'` | Reclaims unused space on host |
| `<channel>` for guest agent | Enables qemu-guest-agent communication |
| `<rng>` device | Prevents entropy starvation in VM |

## ai-vm.xml Template (CPU-Only ML)

```xml
<domain type='kvm'>
  <name>ai-vm</name>
  <memory unit='KiB'>3145728</memory>
  <currentMemory unit='KiB'>3145728</currentMemory>
  <vcpu placement='static'>3</vcpu>

  <os firmware='efi'>
    <type arch='x86_64' machine='pc-q35'>hvm</type>
    <boot dev='hd'/>
  </os>

  <features>
    <acpi/>
    <apic/>
  </features>

  <cpu mode='host-passthrough' check='none'>
    <topology sockets='1' dies='1' cores='3' threads='1'/>
  </cpu>

  <clock offset='utc'>
    <timer name='rtc' tickpolicy='catchup'/>
    <timer name='pit' tickpolicy='delay'/>
  </clock>

  <on_poweroff>destroy</on_poweroff>
  <on_reboot>restart</on_reboot>
  <on_crash>destroy</on_crash>

  <devices>
    <emulator>/usr/bin/qemu-system-x86_64</emulator>

    <disk type='file' device='disk'>
      <driver name='qemu' type='qcow2' cache='none' io='native' discard='unmap'/>
      <source file='/var/lib/libvirt/images/ai-vm.qcow2'/>
      <target dev='vda' bus='virtio'/>
    </disk>

    <interface type='user'>
      <model type='virtio'/>
    </interface>

    <console type='pty'>
      <target type='serial' port='0'/>
    </console>

    <graphics type='spice' autoport='yes'>
      <listen type='address'/>
    </graphics>

    <video>
      <model type='virtio'/>
    </video>

    <channel type='unix'>
      <target type='virtio' name='org.qemu.guest_agent.0'/>
    </channel>

    <rng model='virtio'>
      <backend model='random'>/dev/urandom</backend>
    </rng>

    <!-- Disable balloon - prevents performance issues with ML workloads -->
    <memballoon model='none'/>
  </devices>
</domain>
```

### AI Template Notes

- **3 GB RAM**: Enough for small LLMs (7B Q4 quantized) with CPU inference
- **3 vCPUs**: Leaves 5 threads for host; avoids overcommit
- **`memballoon model='none'`**: Disables memory ballooning which can cause
  performance issues with ML workloads and GPU DMA failures when passthrough is used.
  Only use when memory is fixed.
- **CPU topology declared**: Helps the guest OS schedule threads correctly
- **No GPU passthrough**: The AMD R7 M260 Mobile is not suitable for passthrough
  on this laptop. See [06-gpu-passthrough.md](06-gpu-passthrough.md).

## server-vm.xml Template

```xml
<domain type='kvm'>
  <name>server-vm</name>
  <memory unit='KiB'>2097152</memory>
  <currentMemory unit='KiB'>2097152</currentMemory>
  <vcpu placement='static'>2</vcpu>

  <os firmware='efi'>
    <type arch='x86_64' machine='pc-q35'>hvm</type>
    <boot dev='hd'/>
  </os>

  <features>
    <acpi/>
    <apic/>
  </features>

  <cpu mode='host-passthrough' check='none'/>

  <clock offset='utc'>
    <timer name='rtc' tickpolicy='catchup'/>
    <timer name='pit' tickpolicy='delay'/>
  </clock>

  <on_poweroff>destroy</on_poweroff>
  <on_reboot>restart</on_reboot>
  <on_crash>destroy</on_crash>

  <devices>
    <emulator>/usr/bin/qemu-system-x86_64</emulator>

    <disk type='file' device='disk'>
      <driver name='qemu' type='qcow2' cache='none' io='native' discard='unmap'/>
      <source file='/var/lib/libvirt/images/server-vm.qcow2'/>
      <target dev='vda' bus='virtio'/>
    </disk>

    <interface type='user'>
      <model type='virtio'/>
    </interface>

    <console type='pty'>
      <target type='serial' port='0'/>
    </console>

    <video>
      <model type='qxl'/>
    </video>

    <channel type='unix'>
      <target type='virtio' name='org.qemu.guest_agent.0'/>
    </channel>

    <rng model='virtio'>
      <backend model='random'>/dev/urandom</backend>
    </rng>
  </devices>
</domain>
```

### Server Template Notes

- No SPICE graphics (headless server)
- QXL video for minimal overhead (no 3D needed)
- Access via Tailscale SSH or serial console

## UEFI Firmware Paths

The correct OVMF firmware paths on Arch/CachyOS:

| File | Path |
|------|------|
| Firmware code (read-only) | `/usr/share/edk2/x64/OVMF_CODE.4m.fd` |
| Variable store template | `/usr/share/edk2/x64/OVMF_VARS.4m.fd` |

When using `firmware='efi'` in `<os>`, libvirt automatically handles firmware
selection and NVRAM setup. No manual `<loader>` or `<nvram>` elements needed.

> **Known Issue**: `edk2-ovmf` 202505+ may cause GRUB-based Linux VMs to fail
> to boot. See [02-installation.md](02-installation.md) for workarounds.

If you need to specify manually (e.g., for Secure Boot with Fedora's keys):

```xml
<os>
  <type arch='x86_64' machine='pc-q35'>hvm</type>
  <loader readonly='yes' type='pflash'>/usr/share/edk2/x64/OVMF_CODE.4m.fd</loader>
  <nvram>/var/lib/libvirt/qemu/nvram/vm-name_VARS.fd</nvram>
  <boot dev='hd'/>
</os>
```

## Using Templates

### Create VM from Template

```bash
cp vm-templates/dev-vm.xml /tmp/my-vm.xml
nano /tmp/my-vm.xml

qemu-img create -f qcow2 /var/lib/libvirt/images/my-vm.qcow2 30G
virsh define /tmp/my-vm.xml
virsh start my-vm
```

### Create Template from Existing VM

```bash
virsh dumpxml existing-vm > vm-templates/my-template.xml
```

Edit the template and remove or change:
- `<name>` (use a placeholder)
- `<uuid>` (remove — will be auto-generated)
- `<mac address>` (remove — will be auto-generated)
- Disk source path (use placeholder)
- `<nvram>` path (remove — will be auto-generated)

## Performance Optimizations

### Disk Cache Modes

| Mode | Description | Use Case |
|------|-------------|----------|
| `none` | No host cache | Best for databases, AI/ML workloads |
| `writethrough` | Safe but slow | General use |
| `writeback` | Fast, risk of data loss | Development only |
| `unsafe` | Fastest, highest risk | Throwaway VMs |

```xml
<driver name='qemu' type='qcow2' cache='none' io='native'/>
```

### CPU Pinning

For CPU-intensive workloads (pin vCPUs to specific physical cores):

```xml
<vcpu placement='static'>3</vcpu>
<cputune>
  <vcpupin vcpu='0' cpuset='1'/>
  <vcpupin vcpu='1' cpuset='3'/>
  <vcpupin vcpu='2' cpuset='5'/>
  <emulatorpin cpuset='0,7'/>
</cputune>
```

On the i7-8550U (4 cores, 8 threads), pins 1,3,5 are on cores 1,2,3
(odd hyperthreads). Leave core 0 (pins 0,7) for the host.

### IO Threads

For disk-heavy workloads:

```xml
<iothreads>1</iothreads>

<disk type='file' device='disk'>
  <driver name='qemu' type='qcow2' cache='none' io='native' iothread='1'/>
  ...
</disk>
```

### VirtIO Devices

Always use VirtIO for best performance:

| Device | VirtIO Element | Performance Gain |
|--------|---------------|------------------|
| Disk | `bus='virtio'` | 2-3x faster I/O |
| Network | `model type='virtio'` | Lower latency, higher throughput |
| RNG | `<rng model='virtio'/>` | Prevents entropy starvation |
| Guest Agent | `<channel type='unix'>` | Host-guest communication |
| Balloon | `<memballoon model='virtio'/>` | Dynamic memory (or `none` for AI) |

### Memory Balloon Decision

| Workload | Setting | Why |
|----------|---------|-----|
| Dev / Server / Test | `model='virtio'` | Dynamic memory management is useful |
| AI/ML | `model='none'` | Balloon can cause GPU DMA failures and OOM during model loading |

## Best Practices

1. **Use q35 machine type**: Modern PCIe support
2. **Use UEFI firmware**: Required for modern OSes and GPU passthrough
3. **Enable VirtIO**: Best performance for disk, network, and RNG
4. **Use host-passthrough CPU**: Exposes all CPU features to guest
5. **Set cache='none'**: Best I/O performance for most workloads
6. **Disable balloon for AI**: Prevents performance issues
7. **Add RNG device**: Prevents entropy starvation
8. **Add guest agent channel**: Enables snapshots and graceful operations

## Next Steps

Proceed to [06-gpu-passthrough.md](06-gpu-passthrough.md) for GPU configuration.
