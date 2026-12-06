# ai-skills

Claude Code skills (slash commands), kept in sync
automatically from my local machine.

## Structure

- `skills/`: markdown skill files copied from `~/.claude/commands`.
- `scripts/sync-skills.sh`: copies the skills listed in `scripts/skills.txt`
  into `skills/`, then commits and pushes if anything changed.
- `scripts/skills.txt`: the list of skills to sync, one name per line.

## Usage

Run manually:

```bash
./scripts/sync-skills.sh
```

Run daily via cron (`crontab -e`):

```cron
0 9 * * * /home/yash/yash-files/code-personal/ai-skills/ai-skills/scripts/sync-skills.sh
```

Output goes to stdout; redirect it in cron if you want a log.

## Using a skill

Copy any file from `skills/` into `~/.claude/commands/` (or a project's
`.claude/commands/`) and run it as `/<skill-name>` in Claude Code.
