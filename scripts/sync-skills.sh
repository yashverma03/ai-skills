#!/bin/bash

set -euo pipefail
trap 'echo "ERROR | line=$LINENO | exit_code=$? | command=\"$BASH_COMMAND\"" >&2' ERR
source "/home/yash/yash-files/code-personal/scripts/log-timestamp/log-timestamp.sh"

REPO_DIR="/home/yash/yash-files/code-personal/ai-skills/ai-skills"
SOURCE_DIR="$HOME/.claude/commands"
TARGET_DIR="$REPO_DIR/skills"
LIST_FILE="$REPO_DIR/scripts/skills.txt"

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

git add -A

# Build a Conventional Commits message from the changed file names (no AI).
CHANGED="$(git diff --cached --name-only | xargs -n1 basename | sed 's/\.md$//' | paste -sd, - | sed 's/,/, /g')"
MESSAGE="chore(skills): sync $CHANGED"
if [ "${#MESSAGE}" -gt 72 ]; then
  COUNT="$(git diff --cached --name-only | wc -l)"
  MESSAGE="chore(skills): sync $COUNT files"
fi

# Log what is being committed: each changed file with lines added/removed.
echo "Changed files:"
git diff --cached --numstat | awk '{ printf "  %-45s +%s -%s\n", $3, $1, $2 }'
echo "Commit message: $MESSAGE"

git commit -m "$MESSAGE"
git push
