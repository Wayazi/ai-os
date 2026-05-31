# Rules for Shell Scripts

When editing files in `scripts/`:

- Every script must have `set -euo pipefail` near the top
- Source `scripts/lib/common.sh` and use `require_root "$@"` for privilege escalation — never hardcode `sudo` or `pkexec`
- Quote all variable expansions: `"$VAR"` not `$VAR`
- Validate all user input before using it (especially VM names)
- Check for existing config before adding — scripts must be idempotent
- Never touch Pi-hole, Unbound, or Tailscale — they may already be running
- If modifying GRUB config, always back up the original first
- Passwords and secrets must use `umask 077` or `env_file` — never embed in YAML
- Deprecated scripts (`setup-kvm.sh`, `check-and-fix.sh`) must require `--force` flag
- Run `shellcheck scripts/<file>.sh` before committing — zero warnings required
