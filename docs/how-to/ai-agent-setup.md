# How to Set Up AI Coding Agents for AI-OS

This guide shows you how to configure AI coding tools to work effectively on the AI-OS project. Each tool reads project context differently — this guide makes sure every tool understands the architecture, security rules, and code style of AI-OS before it touches a single file.

## Prerequisites

Before you start, make sure you have:

- The AI-OS repository cloned to your machine
- At least one AI coding tool installed (see individual sections below)
- A basic understanding of the project structure (read `AGENTS.md` in the project root)

## How AI Context Files Work

AI coding tools need context to make good decisions. Without it, an AI agent might disable your firewall, expose SSH ports, or write scripts that break your Pi-hole setup. AI-OS uses a layered context system:

| File | Purpose | Who reads it |
|------|---------|--------------|
| `AGENTS.md` | Project context, architecture, constraints, security rules | Most AI tools |
| `CLAUDE.md` | Claude Code specific instructions | Claude Code |
| `.claude/rules/` | Path-scoped rules for specific directories | Claude Code |
| `.cursor/rules/` | Path-scoped rules for specific directories | Cursor |
| `.github/copilot-instructions.md` | Copilot workspace instructions | GitHub Copilot |
| `.aider.conf.yml` | Aider configuration | Aider |

The `AGENTS.md` file is the single source of truth. Other context files either import it or duplicate its key rules. When you update `AGENTS.md`, make sure the tool-specific files stay in sync.

---

## 1. Claude Code

Claude Code is Anthropic's CLI coding agent. It reads `CLAUDE.md` from the project root, which in turn imports `AGENTS.md` using the `@AGENTS.md` directive.

### Setup

1. Install Claude Code:

   ```bash
   npm install -g @anthropic-ai/claude-code
   ```

2. Navigate to the AI-OS project directory:

   ```bash
   cd /path/to/ai-os
   ```

3. Verify the context files are in place:

   ```bash
   ls -l AGENTS.md CLAUDE.md .claude/rules/
   ```

   You should see `AGENTS.md`, `CLAUDE.md`, and at least `shell-scripts.md` and `vm-templates.md` in `.claude/rules/`.

4. Launch Claude Code:

   ```bash
   claude
   ```

### What it reads

- **`CLAUDE.md`** — primary instructions (imports `AGENTS.md` via `@AGENTS.md`)
- **`.claude/rules/`** — path-scoped rules applied automatically when editing files in `scripts/` or `vm-templates/`
- **`.claude/memory/`** — auto-saved session context (gitignored, machine-specific)

### Example prompt

```
Use plan mode. Review scripts/safe-setup.sh and identify any places where it
might modify the live system without user confirmation. Suggest fixes that make
each destructive action require an explicit --fix flag.
```

### Configuration tips

- **Always use plan mode** for changes to `scripts/`. These scripts affect your live system — you want to review changes before they are applied. Start your prompt with "Use plan mode" or type `plan` in the Claude Code REPL.
- After every shell script edit, ask Claude Code to run `bash -n scripts/<file>.sh` and `shellcheck scripts/<file>.sh`.
- After every XML template edit, ask it to run `xmllint --noout vm-templates/<file>.xml`.
- Never tell Claude Code to run `safe-setup.sh --fix`, `setup-pihole.sh`, or any other script that modifies the live system unless you explicitly want those changes applied.

---

## 2. OpenCode

OpenCode is an open-source CLI coding agent. It reads project context from the conversation and from files you point it at.

### Setup

1. Install OpenCode following the instructions at the [OpenCode repository](https://github.com/opencode-ai/opencode).

2. Navigate to the AI-OS project directory:

   ```bash
   cd /path/to/ai-os
   ```

3. Launch OpenCode:

   ```bash
   opencode
   ```

### What it reads

- **`AGENTS.md`** — OpenCode reads this automatically if present in the project root
- Any files you reference in your prompt or that OpenCode discovers through project exploration

### Example prompt

```
Read AGENTS.md first. Then review scripts/create-vm.sh and add a --dry-run flag
that prints what the script would do without actually creating the VM. Make sure
the flag is documented in the usage output.
```

### Configuration tips

- Start every session by asking OpenCode to "Read AGENTS.md first." This ensures it has the project context before making changes.
- OpenCode may not have path-scoped rules like Claude Code, so include relevant constraints in your prompt. For example: "When editing scripts/, follow the shell script rules in AGENTS.md — use `set -euo pipefail`, quote all variables, and validate all input."
- If OpenCode has a system prompt or instruction file feature, copy the key security rules from `AGENTS.md` into it.

---

## 3. Cursor

Cursor is an AI-powered IDE based on VS Code. It reads rules from `.cursor/rules/` and can also reference `AGENTS.md`.

### Setup

1. Install Cursor from [cursor.com](https://cursor.com).

2. Open the AI-OS project in Cursor:

   ```
   File → Open Folder → /path/to/ai-os
   ```

3. Create the Cursor rules directory and rule files:

   ```bash
   mkdir -p .cursor/rules
   ```

4. Create `.cursor/rules/shell-scripts.mdc` with the following content:

   ```markdown
   ---
   description: Rules for editing shell scripts in scripts/
   globs: scripts/*.sh
   ---
   # Shell Script Rules

   - Every script must have `set -euo pipefail` near the top
   - Use `require_root` from `scripts/lib/common.sh` — never hardcode `sudo` or `pkexec`
   - Quote all variable expansions: `"$VAR"` not `$VAR`
   - Validate all user input before using it (especially VM names)
   - Check for existing config before adding — scripts must be idempotent
   - Never touch Pi-hole, Unbound, or Tailscale configs without explicit user approval
   - If modifying GRUB config, always back up the original first
   - Passwords and secrets must use `umask 077` or `env_file` — never embed in YAML
   - Run `shellcheck scripts/<file>.sh` before committing — zero warnings required
   ```

5. Create `.cursor/rules/vm-templates.mdc` with the following content:

   ```markdown
   ---
   description: Rules for editing VM XML templates in vm-templates/
   globs: vm-templates/*.xml
   ---
   # VM Template Rules

   - All templates must use UEFI firmware (OVMF) — no legacy BIOS
   - Use VirtIO for disk, network, and video
   - Include `<channel type='unix'>` for qemu-guest-agent
   - Restrict VNC to localhost
   - Include `<rng model='virtio'>` device for entropy
   - Never use SPICE — this project uses qemu-base
   - Validate with `xmllint --noout` before committing
   ```

6. Create `.cursor/rules/project-context.mdc` with the following content:

   ```markdown
   ---
   description: Project-wide context for AI-OS
   globs:
   ---

   Read AGENTS.md in the project root for the full project context, architecture
   constraints, security rules, and known gotchas. Key points:

   - Total RAM is ~12 GB — keep VM allocation under 8 GB
   - SLIRP networking only (Pi-hole occupies port 53)
   - Tailscale-only access — no SSH ports exposed
   - CachyOS/Arch Linux — use pacman, systemctl
   - Never commit secrets, passwords, or auth keys
   - Follow Conventional Commits for commit messages
   ```

### What it reads

- **`.cursor/rules/*.mdc`** — path-scoped rules (applied based on `globs` patterns)
- **`AGENTS.md`** — when referenced in the project-context rule
- Cursor also indexes your entire project for code search and context

### Example prompt

In the Cursor chat (Ctrl+L or Cmd+L):

```
I need to add a new VM template called "gpu-vm" with 4 GB RAM, 2 vCPUs, and
60 GB disk. Base it on the existing ai-vm.xml template. Read AGENTS.md for
the architecture constraints first, and follow the VM template rules.
```

### Configuration tips

- Cursor rules use `.mdc` format with YAML frontmatter for `description` and `globs`. The `globs` field determines when the rule is activated.
- Keep rules concise — Cursor has context limits. Reference `AGENTS.md` rather than duplicating its entire contents in rules.
- Use Cursor's "Composer" mode (Ctrl+I) for multi-file edits — it respects your rules automatically.
- After AI edits, use the built-in terminal to run validation commands (`bash -n`, `shellcheck`, `xmllint`).

---

## 4. GitHub Copilot

GitHub Copilot is an AI pair programmer that runs inside VS Code (and other editors). It reads workspace instructions from `.github/copilot-instructions.md`.

### Setup

1. Install VS Code and the GitHub Copilot extension.

2. Open the AI-OS project in VS Code:

   ```
   File → Open Folder → /path/to/ai-os
   ```

3. Create the Copilot instructions file:

   ```bash
   mkdir -p .github
   ```

4. Create `.github/copilot-instructions.md` with the following content:

   ```markdown
   # AI-OS Copilot Instructions

   ## Project Overview

   AI-OS is a QEMU/KVM virtualization setup for AI workloads on CachyOS/Arch Linux.
   Read AGENTS.md in the project root for the full project context.

   ## Architecture Constraints

   - Total RAM: ~12 GB — keep VM allocation under 8 GB
   - CPU-only ML — no viable GPU passthrough on this hardware
   - SLIRP networking only — Pi-hole occupies port 53
   - Tailscale-only access — no SSH ports exposed
   - CachyOS/Arch Linux — use `pacman` for packages, `systemctl` for services

   ## Code Style

   ### Shell Scripts (scripts/)
   - `set -euo pipefail` at the top of every script
   - Use `require_root` from `scripts/lib/common.sh`
   - Quote all variable expansions: `"$VAR"` not `$VAR`
   - Validate all user input
   - Check for existing config before adding (idempotent)
   - Zero shellcheck warnings required

   ### VM Templates (vm-templates/)
   - UEFI firmware (OVMF) — no legacy BIOS
   - VirtIO for disk/network/video
   - Include qemu-guest-agent channel
   - VNC restricted to localhost
   - Include RNG device for entropy

   ## Security Rules

   - Never commit secrets, passwords, Tailscale auth keys, or API tokens
   - Never expose SSH ports
   - Never modify Pi-hole or Unbound configs without understanding the DNS chain
   - Never disable UFW or Pi-hole in scripts without explicit warning
   - Always back up GRUB config before modifying it
   - Use `umask 077` when writing files containing passwords

   ## Validation

   After editing shell scripts: `bash -n scripts/<file>.sh && shellcheck scripts/<file>.sh`
   After editing XML templates: `xmllint --noout vm-templates/<file>.xml`

   ## Commit Conventions

   Follow Conventional Commits: feat:, fix:, docs:, refactor:, chore:
   ```

5. Enable Copilot instructions in VS Code settings:

   ```json
   {
     "github.copilot.chat.codeGeneration.instructions": [
       { "file": ".github/copilot-instructions.md" }
     ]
   }
   ```

### What it reads

- **`.github/copilot-instructions.md`** — workspace-level instructions for Copilot Chat and code generation
- **`AGENTS.md`** — when referenced from the instructions file or included in the chat context
- Copilot also reads open files and relevant code context automatically

### Example prompt

In GitHub Copilot Chat (Ctrl+Shift+P → "GitHub Copilot: Open Chat"):

```
@workspace I need to add a --memory flag to scripts/create-vm.sh that lets the
user specify RAM in GB. It should default to the template value if not provided.
Follow the shell script style in AGENTS.md and make sure variable quoting is
consistent with the rest of the script.
```

### Configuration tips

- Use `@workspace` in Copilot Chat to give it access to the entire project context.
- The `.github/copilot-instructions.md` file is automatically loaded for Copilot Chat and inline suggestions. Keep it under a few hundred lines for best results.
- Copilot's inline suggestions are context-aware — it picks up patterns from open files. Open a well-written script like `safe-setup.sh` before editing a new one, and Copilot will mirror its style.
- Run `shellcheck` manually after edits — Copilot does not run linters automatically.

---

## 5. OpenAI Codex

OpenAI Codex is a CLI coding agent from OpenAI. It reads `AGENTS.md` natively from the project root.

### Setup

1. Install Codex following the instructions at the [OpenAI Codex repository](https://github.com/openai/codex).

2. Navigate to the AI-OS project directory:

   ```bash
   cd /path/to/ai-os
   ```

3. Verify `AGENTS.md` is in the project root:

   ```bash
   head -5 AGENTS.md
   ```

   You should see the AI-OS project header.

4. Launch Codex:

   ```bash
   codex
   ```

### What it reads

- **`AGENTS.md`** — Codex reads this natively as its primary context file
- Codex also reads `codex.md` if present in the project root (optional supplement)

### Example prompt

```
Review the firewall rules in scripts/setup-firewall.sh. Check that Pi-hole is
restricted to localhost only and that Tailscale ports are allowed. If any rule
is too permissive, suggest a fix that follows the security rules in AGENTS.md.
```

### Configuration tips

- Codex reads `AGENTS.md` automatically — no extra configuration needed for basic context.
- If you want to add Codex-specific instructions (like "never run scripts that modify the live system"), create a `codex.md` file in the project root with those instructions.
- Use Codex in "suggest" or "auto-edit" mode for safe changes, and "full-auto" only for documentation or non-destructive tasks.
- After Codex makes changes to shell scripts, always validate: `bash -n scripts/<file>.sh && shellcheck scripts/<file>.sh`.

---

## 6. Aider

Aider is an open-source CLI coding agent that pairs with many LLM providers. It reads `AGENTS.md` via its configuration file.

### Setup

1. Install Aider:

   ```bash
   pip install aider-install
   ```

2. Navigate to the AI-OS project directory:

   ```bash
   cd /path/to/ai-os
   ```

3. Create `.aider.conf.yml` in the project root:

   ```yaml
   # Aider configuration for AI-OS

   # Read project context
   read: AGENTS.md

   # Files Aider can edit (add more as needed)
   # By default, only edit files you explicitly add with /add

   # LLM to use (uncomment one)
   # model: anthropic/claude-sonnet-4-20250514
   # model: openai/gpt-4o
   # model: openrouter/anthropic/claude-sonnet-4-20250514

   # Git settings
   auto-commits: false
   dirty-commits: false

   # Map tokens for better context (helps with large files)
   map-tokens: 2048
   ```

4. Create `.aiderignore` to prevent Aider from touching sensitive files:

   ```
   .env
   credentials*
   *.key
   *.pem
   backups/
   docs-private/
   *.pihole_secret
   ```

5. Launch Aider:

   ```bash
   aider
   ```

### What it reads

- **`AGENTS.md`** — loaded via the `read:` directive in `.aider.conf.yml`
- **`.aider.conf.yml`** — configuration and model settings
- **`.aiderignore`** — files Aider must never touch

### Example prompt

```
Add a --keep flag to scripts/backup-vm.sh that lets the user specify how many
backups to keep. Old backups should be deleted after a new one is created.
Follow the shell script rules from AGENTS.md — use set -euo pipefail, quote
all variables, and make the script idempotent.
```

### Configuration tips

- Set `auto-commits: false` so Aider does not commit changes without your review. AI-OS follows Conventional Commits, and you want to control the commit message format.
- Use `aider --model <provider>/<model>` to switch models. Aider supports OpenAI, Anthropic, OpenRouter, and many others.
- Add files explicitly with `/add scripts/safe-setup.sh` rather than letting Aider discover everything. This keeps the context focused and reduces token usage.
- Aider has a "architect" mode that plans before coding. Use it for complex changes: `aider --architect`.
- Run `shellcheck` and `xmllint` in a separate terminal after Aider makes changes.

---

## 7. Google Jules

Google Jules is an asynchronous AI coding agent that works on GitHub issues and pull requests. It reads `AGENTS.md` natively.

### Setup

1. Ensure your AI-OS repository is on GitHub.

2. Go to [jules.google](https://jules.google) and connect your GitHub account.

3. Grant Jules access to the AI-OS repository.

4. Create a GitHub issue describing the task you want Jules to work on.

5. Assign Jules to the issue using the GitHub UI or the `gh` CLI:

   ```bash
   gh issue edit 42 --add-assignee @jules
   ```

   Or, if Jules supports direct assignment:

   ```bash
   gh api repos/<owner>/ai-os/issues/42/assignees \
     --method POST \
     --field assignees[]="jules"
   ```

### What it reads

- **`AGENTS.md`** — Jules reads this natively as the project context file
- **GitHub issue description** — the task description drives Jules' work
- **Repository files** — Jules explores the repo structure to understand the codebase

### Example GitHub issue

```markdown
## Task: Add --dry-run flag to create-vm.sh

Add a `--dry-run` flag to `scripts/create-vm.sh` that prints what the script
would do (VM name, type, RAM, vCPUs, disk size) without actually creating the VM.

Requirements:
- Flag should be `--dry-run` (boolean, no argument needed)
- When set, print the configuration and exit 0
- Do NOT call `virt-install` or create any disk images in dry-run mode
- Follow the shell script rules in AGENTS.md
- Update the usage/help output to document the new flag
```

### Configuration tips

- Write detailed GitHub issues. Jules works asynchronously — the more context you give it, the better the result. Include file paths, expected behavior, and references to `AGENTS.md`.
- Jules creates a branch and pull request. Review the PR carefully before merging, especially for security-sensitive changes.
- Since Jules reads `AGENTS.md`, make sure it is committed and up to date before assigning issues.
- Jules is best for well-scoped tasks (single feature, single bug fix). Avoid assigning vague or multi-part issues.

---

## What to Ask the AI Agent to Do

Here are specific prompts you can use with any of the tools above. Copy and adapt them as needed.

### Create a new VM template

```
Create a new VM template called "heavy-vm" in vm-templates/ with 4 GB RAM,
4 vCPUs, and 60 GB disk. Base it on the existing ai-vm.xml template. Follow
the VM template rules in AGENTS.md — use UEFI, VirtIO, guest-agent channel,
VNC restricted to localhost, and RNG device. Validate with xmllint when done.
```

### Add a feature to a script

```
Add a --type flag to scripts/backup-vm.sh that lets the user choose between
"full" and "incremental" backup modes. Full is the current behavior. Incremental
should only copy changes since the last backup. Follow the shell script style
in AGENTS.md. Make sure the flag is documented in the usage output.
```

### Fix a bug

```
In scripts/create-vm.sh, if the user provides a VM name with spaces or special
characters, the script creates a VM with a broken name. Add input validation
that rejects any name that is not alphanumeric with dashes. Follow the input
validation rules in AGENTS.md.
```

### Write documentation

```
Write a how-to guide at docs/how-to/custom-vm-template.md that explains how
to create a custom VM template based on the existing ones. Include steps for:
1. Copying an existing template, 2. Modifying RAM/CPU/disk, 3. Adding new
devices, 4. Validating the XML, 5. Using the template with create-vm.sh.
Follow the Diátaxis how-to style from AGENTS.md.
```

### Refactor code

```
The functions detect_sudo, print_header, and confirm_action are duplicated
across multiple scripts in scripts/. Move them to scripts/lib/common.sh and
source that file in each script. Make sure every script still works
independently. Follow the shell script rules in AGENTS.md.
```

### Update security rules

```
Review scripts/setup-firewall.sh and verify that:
1. Pi-hole port 53 is only accessible from localhost
2. Tailscale UDP port 41641 is allowed
3. Tailscale TCP port 443 is allowed (for HTTPS exit node)
4. All other incoming traffic is denied by default
If any rule is missing or too permissive, add a fix. Follow the security
rules in AGENTS.md and include a comment explaining each rule.
```

---

## What NOT to Let the AI Agent Do

AI agents are powerful but do not understand the consequences of running commands on your live system. Set boundaries before you start.

### Never let the AI agent run destructive scripts

These scripts modify your live system. The AI agent should edit them, not run them:

| Script | What it does | Why it is dangerous |
|--------|-------------|-------------------|
| `safe-setup.sh --fix` | Modifies KVM/libvirt config | Changes live system configuration |
| `setup-pihole.sh` | Deploys Pi-hole + Unbound | Overwrites DNS settings |
| `setup-tailscale.sh` | Installs/configures Tailscale | Modifies network config |
| `setup-firewall.sh` | Configures UFW rules | Could lock you out |
| `create-vm.sh` | Creates actual VMs | Consumes RAM and disk |
| `backup-vm.sh` | Creates backups | Consumes disk space |

If you need the agent to test a script, use `--dry-run` flags or `bash -n` syntax checking instead.

### Never let the AI agent commit secrets

The AI agent might accidentally include passwords, API keys, or Tailscale auth keys in its changes. Always review the diff before committing. Check for:

- Hardcoded passwords in shell scripts
- Tailscale auth keys in any file
- `.env` files or `credentials*` files being added
- Private keys (`.key`, `.pem`) being added
- Pi-hole web password in compose files (should use `env_file`)

### Never let the AI agent disable security

AI agents sometimes take shortcuts that weaken security:

- **Do not** let it remove `set -euo pipefail` from scripts
- **Do not** let it change VNC from localhost to `0.0.0.0`
- **Do not** let it add `--no-verify` to any git command
- **Do not** let it open SSH ports in firewall rules
- **Do not** let it disable UFW or Pi-hole "for testing"
- **Do not** let it use legacy BIOS instead of UEFI in VM templates

### Never let the AI agent modify running services

If Pi-hole, Unbound, or Tailscale are already running on your system, the AI agent must not:

- Restart or reconfigure Pi-hole or Unbound
- Change Tailscale settings
- Modify `/etc/libvirt/qemu.conf` without backing it up first
- Edit GRUB configuration without creating a backup first
- Change UFW rules without understanding the current rule set

### Never let the AI agent force-push

AI agents that have git access might try to force-push to fix commit issues. Never allow `--force`, `--hard`, or `--no-verify` flags on git commands.

---

## Tool Comparison

| Feature | Claude Code | OpenCode | Cursor | GitHub Copilot | OpenAI Codex | Aider | Google Jules |
|---------|------------|----------|--------|----------------|--------------|-------|-------------|
| **Type** | CLI | CLI | IDE | VS Code extension | CLI | CLI | Web/GitHub |
| **Context file** | `CLAUDE.md` → `AGENTS.md` | `AGENTS.md` | `.cursor/rules/*.mdc` + `AGENTS.md` | `.github/copilot-instructions.md` + `AGENTS.md` | `AGENTS.md` | `.aider.conf.yml` → `AGENTS.md` | `AGENTS.md` |
| **Path-scoped rules** | Yes (`.claude/rules/`) | No | Yes (`.cursor/rules/*.mdc`) | No | No | No | No |
| **Plan mode** | Yes | Yes | Yes (Composer) | No | Yes (suggest mode) | Yes (architect mode) | Implicit (creates PR) |
| **Auto-commit** | Configurable | Configurable | No | No | Configurable | Configurable (recommend off) | No (creates PR) |
| **Shell access** | Yes | Yes | Yes (terminal) | No | Yes | Yes | Yes |
| **Multi-file edits** | Yes | Yes | Yes | Limited | Yes | Yes | Yes |
| **LLM provider** | Anthropic only | Multiple | Multiple | OpenAI/Anthropic | OpenAI only | Multiple | Google only |
| **Works offline** | No | Depends on provider | No | No | No | Depends on provider | No |
| **Best for** | Complex refactoring with strict rules | Open-source flexibility | Visual editing with context | Inline suggestions while coding | Automated fixes | Terminal-native workflow | Async task delegation |

### Choosing the right tool

- **Just getting started?** Use **Claude Code** — it has the best path-scoped rules and plan mode for this project.
- **Prefer an IDE?** Use **Cursor** — set up the `.cursor/rules/` files and you get context-aware AI inside a full editor.
- **Want inline suggestions?** Use **GitHub Copilot** — it suggests code as you type, with the instructions file keeping it on track.
- **Need a free/open-source option?** Use **OpenCode** or **Aider** — both work with multiple LLM providers.
- **Want to delegate tasks asynchronously?** Use **Google Jules** — write a good GitHub issue and let it work.
- **Already using OpenAI models?** Use **OpenAI Codex** — it reads `AGENTS.md` natively, no extra config needed.

You can use multiple tools together. For example: use Cursor for day-to-day editing, Claude Code for complex refactoring, and Google Jules for async bug fixes.

---

## Keeping Context Files in Sync

When you update `AGENTS.md`, make sure the tool-specific files reflect the changes. Here is a checklist:

1. Update `AGENTS.md` with the new information.
2. If you added a new security rule, update `.github/copilot-instructions.md`.
3. If you added a new code style rule for `scripts/` or `vm-templates/`, update `.claude/rules/` and `.cursor/rules/`.
4. If you added a new script or changed script behavior, update the "Scripts" table in `AGENTS.md`.
5. If you changed architecture constraints, update all context files that reference them.
6. Run a quick test: ask your AI tool "What are the security rules for this project?" and verify it gives the correct answer.

---

## Troubleshooting

### The AI agent is not following the rules

- Make sure the context file exists and is not empty: `cat AGENTS.md | head -20`
- For Claude Code, check that `CLAUDE.md` includes `@AGENTS.md`
- For Cursor, check that `.cursor/rules/*.mdc` files have valid `globs` patterns
- For Copilot, check that `.github/copilot-instructions.md` is committed to the repo
- Try starting your prompt with "Read AGENTS.md first" or "Follow the rules in AGENTS.md"

### The AI agent is modifying the live system

- Stop it immediately (Ctrl+C in CLI tools)
- Check what it changed: `git diff`
- Revert if needed: `git checkout -- .`
- Add explicit instructions to your prompt: "Do not run any scripts that modify the live system"

### The AI agent is generating code with wrong style

- Point it to an existing well-written file: "Follow the style of scripts/safe-setup.sh"
- Include the relevant rules in your prompt
- Run `shellcheck` and fix the warnings yourself, then tell the agent to learn from the fixes

### The AI agent is trying to commit secrets

- Revert the commit: `git reset HEAD~1`
- Make sure `.gitignore` includes the relevant patterns
- Review the diff before every commit: `git diff --staged`

---

## Summary

You now have everything you need to set up any of the seven AI coding tools for the AI-OS project. The key principles are:

1. **`AGENTS.md` is the source of truth** — every tool reads it (directly or indirectly)
2. **Never run destructive scripts** — validate with `bash -n` and `shellcheck` instead
3. **Review before committing** — check for secrets, security issues, and style violations
4. **Keep context files in sync** — when `AGENTS.md` changes, update tool-specific files too
5. **Use plan mode** — always review AI changes before they are applied to your live system

Pick a tool, set it up using the steps above, and start with one of the example prompts. You will be up and running in minutes.
