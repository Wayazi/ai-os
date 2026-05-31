# Contributing to AI-OS

Thank you for your interest in contributing! This project aims to be a safe,
reproducible QEMU/KVM setup that anyone can clone and run.

## Quick Start

1. Fork the repository
2. Create a feature branch: `git checkout -b feat/my-feature`
3. Make your changes
4. Run validation (see below)
5. Submit a pull request

## Validation Checklist

Before submitting a PR, verify:

- [ ] All shell scripts pass syntax check: `bash -n scripts/<your-script>.sh`
- [ ] All shell scripts pass shellcheck: `shellcheck scripts/<your-script>.sh`
- [ ] XML templates are valid: `xmllint --noout vm-templates/<your-template>.xml`
- [ ] No secrets, passwords, or auth keys in your changes
- [ ] Documentation updated if you changed script behavior
- [ ] `CHANGELOG.md` updated under `[Unreleased]`

## Code Style

### Shell Scripts
- Use `#!/bin/bash` shebang
- Always include `set -euo pipefail`
- Use `require_root` from `scripts/lib/common.sh` for privilege escalation — never hardcode `sudo` or `pkexec`
- Quote all variable expansions: `"$VAR"` not `$VAR`
- Validate all user input before using it
- Check for existing config before adding (no duplicates)
- Never touch Pi-hole, Unbound, or Tailscale — they may already be running

### VM XML Templates
- Use UEFI firmware (OVMF) — no legacy BIOS
- Use VirtIO devices for disk and network
- Include `<channel>` for qemu-guest-agent
- Restrict VNC to localhost: `<listen type='address' address='127.0.0.1'/>`
- Use `<model type='virtio'/>` for video

### Documentation
- Follow the Diátaxis framework (tutorials, how-to, reference, explanation)
- Write for non-coders: friendly tone, no jargon without definition
- Use "you" not "we"
- Add checkpoints: "You should see..."
- Code examples: State what you're doing → Show the code → Explain the result

## Commit Messages

Follow [Conventional Commits](https://www.conventionalcommits.org/):

```
feat: add GPU passthrough script
fix: correct awk command in setup-pihole.sh
docs: rewrite installation guide for non-coders
refactor: consolidate detect_sudo into common.sh
chore: update .gitignore for new directory structure
```

## Security

- **Never commit** secrets, passwords, Tailscale auth keys, or API tokens
- **Never expose** SSH ports — all VM access is via Tailscale
- **Never disable** Pi-hole or UFW without explicit warning
- If a script modifies GRUB, always back up the original first
- Use `umask 077` when writing files containing passwords

## Reporting Issues

When reporting bugs, include:

1. Your OS and version (e.g., CachyOS 2026.05)
2. Output of `virt-host-validate qemu`
3. The exact command you ran
4. The full error output
5. Output of `virsh list --all`
