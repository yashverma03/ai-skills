#!/bin/bash

set -euo pipefail
trap 'echo "ERROR | line=$LINENO | exit_code=$? | command=\"$BASH_COMMAND\"" >&2' ERR

REPO_DIR="/home/yash/yash-files/code-personal/ai-skills/ai-skills"
SOURCE_DIR="$HOME/.claude/commands"
TARGET_DIR="$REPO_DIR/skills"
LIST_FILE="$REPO_DIR/scripts/skills.txt"
CLAUDE_BIN="$HOME/.local/bin/claude"

cd "$REPO_DIR"

# Copy every listed skill (cp overwrites; git only sees real content changes).
while IFS= read -r line || [ -n "$line" ]; do
  name="$(echo "${line%%#*}" | xargs)"
  [ -z "$name" ] && continue
  cp "$SOURCE_DIR/$name.md" "$TARGET_DIR/$name.md"
done < "$LIST_FILE"

# Only commit/push when something is staged or changed.
if [ -z "$(git status --porcelain)" ]; then
  echo "No changes, nothing to commit."
  exit 0
fi

"$CLAUDE_BIN" -p "/git-commit" --allowedTools "Bash(git:*)"
