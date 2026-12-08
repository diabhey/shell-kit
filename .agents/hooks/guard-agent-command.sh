#!/bin/bash
# Blocks dangerous shell commands for coding agents other than Claude Code.
# Mirrors the deny list in .claude/settings.json:
#   - reading ~/.ssh, ~/.aws, ~/.do-*
#   - rm -rf / and rm -rf ~
#
# Usage (from the agent's hook config):  guard-agent-command.sh <agent>
#   codex:  PreToolUse hook. Blocks with exit code 2 and a reason on stderr.
#   cursor: beforeShellExecution hook. Blocks with {"permission":"deny"}.
#
# Anything it cannot parse is allowed: the agents' own approval flow still
# applies, and a broken guard must not stop all work.

AGENT="${1:-codex}"
input=$(cat)

allow() {
  [ "$AGENT" = "cursor" ] && echo '{"permission":"allow"}'
  exit 0
}

deny() {
  if [ "$AGENT" = "cursor" ]; then
    jq -n --arg reason "$1" \
      '{permission: "deny", user_message: ("shell-kit guard: " + $reason), agent_message: ("Blocked by shell-kit guard: " + $reason + ". Do not retry or work around this.")}'
    exit 0
  fi
  echo "Blocked by shell-kit guard: $1. Do not retry or work around this." >&2
  exit 2
}

command -v jq >/dev/null 2>&1 || allow

# Codex: tool_input.command (string or argv array). Cursor: top-level command.
# Codex apply_patch carries the patch in tool_input too, so check all of it.
TEXT=$(printf '%s' "$input" | jq -r '
  [.command, .tool_input.command, .tool_input.patch, .tool_input.input, .tool_input.file_path, .tool_input.path]
  | map(select(. != null) | if type == "array" then join(" ") else tostring end)
  | join("\n")' 2>/dev/null)
[ -z "$TEXT" ] && allow

HOME_RE=$(printf '%s' "$HOME" | sed 's/[][\.*^$/]/\\&/g')
HOME_PREFIX="(~|\\\$HOME|\\\$\\{HOME\\}|$HOME_RE)"

if printf '%s' "$TEXT" | grep -Eq "$HOME_PREFIX/(\\.ssh|\\.aws)(/|[[:space:]]|\$|[\"';|&)])"; then
  deny "access to ~/.ssh or ~/.aws is not allowed"
fi
if printf '%s' "$TEXT" | grep -Eq "$HOME_PREFIX/\\.do-"; then
  deny "access to ~/.do-* credentials is not allowed"
fi
if printf '%s' "$TEXT" | grep -Eq "(^|[;&|[:space:]])rm[[:space:]]+(-[a-zA-Z]*[rR][a-zA-Z]*[fF][a-zA-Z]*|-[a-zA-Z]*[fF][a-zA-Z]*[rR][a-zA-Z]*|-[rR][[:space:]]+-[fF]|-[fF][[:space:]]+-[rR])[[:space:]]+(/|$HOME_PREFIX)/?([[:space:]]|\$|[;&|])"; then
  deny "rm -rf on / or the home directory is not allowed"
fi

allow
