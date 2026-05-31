# VM Inventory

## Active VMs

| Name | Type | IP | Tailscale IP | Status | Purpose |
|------|------|----|--------------| ------ | ------- |
| - | - | - | - | - | - |

## VM Templates

| Type | RAM | vCPUs | Disk | Use Case |
|------|-----|-------|------|----------|
| dev | 2GB | 2 | 30GB | Development environment |
| ai | 3GB | 3 | 50GB | AI/ML workloads |
| server | 2GB | 2 | 40GB | Web servers, databases |
| test | 1GB | 1 | 20GB | Disposable testing |

## Notes

- All VMs use user-mode networking (SLIRP) - no dnsmasq conflict with Pi-hole
- Install Tailscale inside each VM for secure remote access
- VMs can use host's Pi-hole for DNS (via SLIRP DNS proxy at 10.0.2.3)
