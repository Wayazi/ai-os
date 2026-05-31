# Rules for VM Templates

When editing files in `vm-templates/`:

- All templates must use UEFI firmware (OVMF) — no legacy BIOS
- Use VirtIO devices for disk (`bus='virtio'`), network (`model type='virtio'`), and video (`model type='virtio'`)
- Include `<channel type='unix'>` for qemu-guest-agent
- Restrict VNC to localhost: `<graphics type='vnc'><listen type='address' address='127.0.0.1'/></graphics>`
- Include `<rng model='virtio'>` device for entropy
- Never use SPICE — this project uses `qemu-base` which doesn't include it
- Validate with `xmllint --noout` before committing
- All three templates (dev, ai, server) should have consistent structure
