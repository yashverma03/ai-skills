# CLAUDE.md

Personal repo of Claude Code skills (slash commands) plus a sync script.

## Layout

- `skills/`: only markdown skill files, one per skill (`<name>.md`). No code.
- `scripts/sync-skills.sh`: copies the skills listed in `scripts/skills.txt` from `~/.claude/commands` into `skills/`, then, only if something changed, commits with an auto-generated message and pushes. Meant to run from cron by absolute path.
- `scripts/skills.txt`: skill names to sync, one per line, no `.md`, no comments.

## Rules

- `~/.claude/commands` is the source of truth. Edit skills there, not in `skills/`; the next sync overwrites them.
- Every name in `skills.txt` must exist in `~/.claude/commands`, otherwise the script fails.
- Do not sync skills containing secrets or private personal details.
