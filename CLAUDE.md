# CLAUDE.md — AI-OS

@AGENTS.md

## Claude Code Specific

When working on this project with Claude Code:

- Use **plan mode** for changes to `scripts/` — these affect the live system
- Always run `bash -n scripts/<file>.sh` after editing any shell script
- Always run `xmllint --noout vm-templates/<file>.xml` after editing any XML template
- Never run scripts that modify the live system (safe-setup.sh --fix, setup-pihole.sh, etc.) unless the user explicitly asks
- The `docs-private/` directory is gitignored — personal notes go there
- If you need to store context about this project, use the memory MCP server
