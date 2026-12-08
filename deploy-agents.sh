#!/bin/bash
# deploy-agents.sh - Give Codex and Cursor agent the same setup as Claude Code
# Usage: ./deploy-agents.sh
#
# Safe to re-run. It merges into existing agent configs instead of replacing
# them, and backs up every file it changes:
#   1. Hook scripts  -> ~/.codex/hooks/shell-kit/, ~/.cursor/hooks/shell-kit/
#   2. Hook config   -> merged into ~/.codex/hooks.json and ~/.cursor/hooks.json
#                       (session + tool-call logs, dangerous-command guard)
#   3. Permissions   -> Read() deny rules merged into ~/.cursor/cli-config.json
#   4. Analyzer      -> cursor-session-analyzer in ~/.local/bin
#   5. Instructions  -> ~/.codex/AGENTS.md and ~/AGENTS.md symlinked to
#                       ~/.claude/CLAUDE.md, so every agent reads one file
#   6. Git ignore    -> .codex-logs/ and .cursor-logs/ added to the global ignore
#
# Codex runs a new hook only after you trust it: open codex and review the
# hooks it lists as untrusted.

set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
HOOK_SOURCE="$SCRIPT_DIR/.agents/hooks"
MARKER="/hooks/shell-kit/"

command -v jq >/dev/null 2>&1 || { echo -e "${RED}jq is required${NC}"; exit 1; }

backup() { # backup <file> <backup-root>
  [[ -e "$1" ]] || return 0
  mkdir -p "$2"
  cp -P "$1" "$2/"
}

install_hook_scripts() { # install_hook_scripts <agent-home>
  mkdir -p "$1/hooks/shell-kit"
  cp "$HOOK_SOURCE/"*.sh "$1/hooks/shell-kit/"
  chmod +x "$1/hooks/shell-kit/"*.sh
  echo -e "  ${GREEN}Installed:${NC} $1/hooks/shell-kit/"
}

# Writes <file> = merge of its current content and <jq-program>, after
# removing hooks from an earlier run (their command contains $MARKER).
merge_json() { # merge_json <file> <jq-program> [jq args...]
  local file="$1" program="$2"
  shift 2
  local current="{}"
  if [[ -s "$file" ]]; then
    current="$(cat "$file")"
    printf '%s' "$current" | jq empty 2>/dev/null ||
      { echo -e "  ${RED}Skipped:${NC} $file is not valid JSON"; return 0; }
  fi
  local merged
  merged="$(printf '%s' "$current" | jq --arg marker "$MARKER" "$@" "$program")"
  printf '%s\n' "$merged" > "$file.tmp"
  mv "$file.tmp" "$file"
  echo -e "  ${GREEN}Merged:${NC} $file"
}

# ---------------------------------------------------------------------------
# Codex
# ---------------------------------------------------------------------------

deploy_codex() {
  local codex_home="$HOME/.codex"
  [[ -d "$codex_home" ]] || { echo -e "${YELLOW}Codex not found, skipping${NC}"; return 0; }
  echo -e "${YELLOW}Codex${NC}"
  local backup_dir="$HOME/.codex-backup/$TIMESTAMP"
  backup "$codex_home/hooks.json" "$backup_dir"
  backup "$codex_home/AGENTS.md" "$backup_dir"

  install_hook_scripts "$codex_home"
  local hook_dir="$codex_home/hooks/shell-kit"

  # Remove earlier shell-kit hooks, then append ours after any existing hook
  # groups so their trust entries (keyed by position) stay valid.
  merge_json "$codex_home/hooks.json" '
    def ours: {hooks: [{type: "command", command: $log, timeout: 10}]};
    def guard: {hooks: [{type: "command", command: $guard, timeout: 10}]};
    .hooks //= {}
    | .hooks |= with_entries(.value |= map(select((.hooks // []) | all(.command | contains($marker) | not))))
    | reduce ("SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest",
              "PreCompact", "SubagentStart", "SubagentStop", "Stop", "SessionEnd") as $event
        (.; .hooks[$event] += [ours])
    | .hooks.PreToolUse += [guard]
    | .hooks |= with_entries(select(.value | length > 0))' \
    --arg log "bash \"$hook_dir/log-agent-event.sh\" codex" \
    --arg guard "bash \"$hook_dir/guard-agent-command.sh\" codex"

  link_instructions "$codex_home/AGENTS.md"
  echo ""
}

# ---------------------------------------------------------------------------
# Cursor agent
# ---------------------------------------------------------------------------

deploy_cursor() {
  local cursor_home="$HOME/.cursor"
  [[ -d "$cursor_home" ]] || { echo -e "${YELLOW}Cursor not found, skipping${NC}"; return 0; }
  echo -e "${YELLOW}Cursor agent${NC}"
  local backup_dir="$HOME/.cursor-backup/$TIMESTAMP"
  backup "$cursor_home/hooks.json" "$backup_dir"
  backup "$cursor_home/cli-config.json" "$backup_dir"

  install_hook_scripts "$cursor_home"
  local hook_dir="$cursor_home/hooks/shell-kit"

  # preToolUse already covers shell, read and write calls, so the
  # beforeShellExecution / beforeReadFile / afterFileEdit events are not logged.
  merge_json "$cursor_home/hooks.json" '
    def ours: {command: $log};
    def guard: {command: $guard};
    .version //= 1
    | .hooks //= {}
    | .hooks |= with_entries(.value |= map(select(.command | contains($marker) | not)))
    | reduce ("sessionStart", "beforeSubmitPrompt", "preToolUse", "postToolUse", "subagentStart",
              "subagentStop", "preCompact", "stop", "sessionEnd") as $event
        (.; .hooks[$event] += [ours])
    | .hooks.beforeShellExecution += [guard]
    | .hooks |= with_entries(select(.value | length > 0))' \
    --arg log "bash \"$hook_dir/log-agent-event.sh\" cursor" \
    --arg guard "bash \"$hook_dir/guard-agent-command.sh\" cursor"

  # Same Read() deny rules as .claude/settings.json. The rm -rf rules are
  # enforced by the guard hook: Cursor's Shell() rules match whole commands
  # by name, so Shell(rm) would block every rm.
  if [[ -f "$cursor_home/cli-config.json" ]]; then
    merge_json "$cursor_home/cli-config.json" '
      .permissions //= {}
      | .permissions.deny = ((.permissions.deny // []) + $rules | unique)' \
      --argjson rules '["Read(~/.ssh/**)", "Read(~/.aws/**)", "Read(~/.do-*)"]'
  fi

  # Session analyzer
  mkdir -p "$cursor_home/tools" "$HOME/.local/bin"
  cp -r "$SCRIPT_DIR/.cursor/tools/session-analyzer" "$cursor_home/tools/"
  chmod +x "$cursor_home/tools/session-analyzer/"*
  ln -sf "$cursor_home/tools/session-analyzer/analyze.sh" "$HOME/.local/bin/cursor-session-analyzer"
  echo -e "  ${GREEN}Symlinked:${NC} cursor-session-analyzer -> ~/.local/bin/"

  # Cursor agent has no global rules file, but it reads AGENTS.md from every
  # parent folder of the project, so ~/AGENTS.md covers projects under ~.
  link_instructions "$HOME/AGENTS.md"
  echo ""
}

# ---------------------------------------------------------------------------
# Shared
# ---------------------------------------------------------------------------

# Point <file> at ~/.claude/CLAUDE.md, unless it already holds its own text.
link_instructions() { # link_instructions <file>
  local target="$HOME/.claude/CLAUDE.md" file="$1"
  [[ -f "$target" ]] || { echo -e "  ${YELLOW}Skipped:${NC} $target missing"; return 0; }
  if [[ -e "$file" && ! -L "$file" && -s "$file" ]]; then
    echo -e "  ${YELLOW}Skipped:${NC} $file has its own content; merge it into $target first"
    return 0
  fi
  ln -sfn "$target" "$file"
  echo -e "  ${GREEN}Linked:${NC} $file -> ~/.claude/CLAUDE.md"
}

ignore_logs_globally() {
  local ignore_file
  ignore_file="$(git config --global core.excludesfile || true)"
  ignore_file="${ignore_file/#\~/$HOME}"
  if [[ -z "$ignore_file" ]]; then
    ignore_file="${XDG_CONFIG_HOME:-$HOME/.config}/git/ignore"
    mkdir -p "$(dirname "$ignore_file")"
  fi
  touch "$ignore_file"
  local pattern
  for pattern in .claude-logs/ .codex-logs/ .cursor-logs/; do
    grep -qxF "$pattern" "$ignore_file" || echo "$pattern" >> "$ignore_file"
  done
  echo -e "${GREEN}Git ignores agent logs:${NC} $ignore_file"
}

deploy_codex
deploy_cursor
ignore_logs_globally

echo ""
echo -e "${GREEN}=== Agent setup complete ===${NC}"
echo "Backups: ~/.codex-backup/$TIMESTAMP, ~/.cursor-backup/$TIMESTAMP"
echo "Codex: open codex once and trust the new shell-kit hooks."
