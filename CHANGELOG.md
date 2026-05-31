# Changelog

All notable changes to AI-OS are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-05-29

### Added

#### OpenClaw AI Agent Integration
- `scripts/setup-openclaw.sh` — Deploy OpenClaw via Docker with multiple provider support
- **Tailscale sidecar mode** (`--tailscale-sidecar`) — Gives OpenClaw its own Tailscale identity with automatic HTTPS
- **Provider support**: Z.AI, OpenRouter, Anthropic, OpenAI, Ollama, Zhipu
- **Z.AI credits API** — Configured with `baseUrl` for pay-as-you-go usage
- `docs/tutorials/04-setting-up-openclaw.md` — Beginner-friendly step-by-step guide
- `docs/how-to/setup-openclaw.md` — Comprehensive setup with all providers
- `docs/reference/openclaw-configuration.md` — Configuration reference
- `docs/explanation/openclaw-architecture.md` — Architecture deep-dive

#### Documentation Restructure (Diátaxis Framework)
- `docs/tutorials/` — 4 beginner-friendly step-by-step guides
  - 01-getting-started.md — From zero to first VM
  - 02-your-first-ai-vm.md — AI/ML workloads
  - 03-understanding-networking.md — Network concepts
  - 04-setting-up-openclaw.md — OpenClaw setup
- `docs/how-to/` — 10 task-oriented guides
- `docs/reference/` — 7 quick-lookup documents
- `docs/explanation/` — 5 architecture deep-dives
- `docs/troubleshooting.md` — Common issues and fixes

#### AI Agent Support
- `AGENTS.md` — Universal AI agent context (works with Claude Code, Cursor, Copilot, etc.)
- `CLAUDE.md` — Claude Code specific instructions
- `.claude/rules/` — Path-scoped rules for shell scripts and VM templates

#### Project Files
- `LICENSE` — MIT license
- `CONTRIBUTING.md` — Contribution guidelines
- `docs/how-to/ai-agent-setup.md` — Using AI tools with AI-OS

#### VM Templates
- `vm-templates/test-vm.xml` — Minimal VM for disposable testing
- `vm-templates/windows-compose.yml` — Windows VM via dockur/windows

#### Scripts
- `scripts/setup-windows.sh` — Deploy Windows VM via Podman
- `scripts/restore-vm.sh` — Restore VM from backup
- `scripts/generate-cloud-init.sh` — Generate cloud-init ISO
- `scripts/setup-firewall.sh` — Configure UFW rules
- `scripts/check-and-fix.sh` — DEPRECATED (use safe-setup.sh --fix)
- `scripts/lib/common.sh` — Shared shell functions with validation

### Changed

#### Security Improvements
- Pi-hole password uses `env_file` with `umask 077` (no plaintext in compose)
- Tailscale auth key removed from `.env` after OpenClaw registration
- All secrets use `env_file`, never embedded in YAML
- GRUB config backed up before modification
- UFW enable shows warning about remote SSH lockout

#### Script Improvements
- `backup-vm.sh` — Added trap/cleanup, disk space check, input validation
- `safe-setup.sh` — Handles both quote styles, idempotent shell RC edits
- `create-vm.sh` — Removed `curl | sh` recommendation
- Deprecated scripts require `--force` flag
- All scripts have `set -euo pipefail` and `require_root`

#### VM Templates
- `server-vm.xml` — VNC restricted to localhost, virtio video
- All templates — Consistent structure, qemu-guest-agent channel

#### Documentation
- README.md rewritten with friendly quickstart
- Tailscale install uses official apt repo (GPG-verified)
- Ollama install uses official script

### Fixed

- `setup-pihole.sh` — Broken awk command on line 250
- `setup-pihole.sh` — Secret file ownership issue
- `generate-cloud-init.sh` — Unquoted variable in trap
- `.gitignore` — Added `backups/`, `*.pihole_secret`, `docs-private/`, `node_modules/`
- OpenClaw Docker image — Changed to `ghcr.io/openclaw/openclaw:latest`

### Removed

- Old docs structure (`docs/01-prerequisites.md` through `docs/11-ai-ml-workloads.md`)
- Replaced with Diátaxis-organized structure

---

## [0.1.0] - 2026-05-27

### Added

- Initial release
- KVM/libvirt setup scripts
- VM templates (dev, ai, server)
- Pi-hole + Unbound deployment
- Tailscale integration
- VM backup/restore scripts
