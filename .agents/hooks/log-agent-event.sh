#!/bin/bash
# Session + tool-call logger for coding agents other than Claude Code.
#
# Usage (from the agent's hook config):  log-agent-event.sh <agent>
#   <agent> is "codex" or "cursor"; it names the log folder.
#
# Writes one line per hook event to <project>/.<agent>-logs/<session>.log,
# in the same format as ~/.claude/hooks/log-tool-calls.sh:
#   [HH:MM:SS] EVENT: details
#
# Privacy: only selected fields are logged, never the raw payload (Cursor
# sends the account email with every event). Values that look like
# credentials are redacted before they reach the log.
#
# Never blocks the agent: always exits 0.

AGENT="${1:-agent}"
input=$(cat)

command -v jq >/dev/null 2>&1 || exit 0
printf '%s' "$input" | jq -e 'type == "object" and has("hook_event_name")' >/dev/null 2>&1 || exit 0

field() { printf '%s' "$input" | jq -r "$1 // empty" 2>/dev/null; }

# Codex sends cwd; Cursor runs hooks from ~/.cursor and sends workspace_roots.
# No pwd fallback: for Cursor that would be ~/.cursor, not the project.
PROJECT_DIR=$(field '.cwd | select(. != "")')
[ -z "$PROJECT_DIR" ] && PROJECT_DIR=$(field '.workspace_roots[0]')
[ -n "$PROJECT_DIR" ] && [ -d "$PROJECT_DIR" ] || exit 0

LOG_DIR="$PROJECT_DIR/.${AGENT}-logs"
mkdir -p "$LOG_DIR/.sessions" 2>/dev/null || exit 0

SESSION_ID=$(field '.session_id // .conversation_id')
SESSION_ID=$(printf '%s' "${SESSION_ID:-unknown}" | tr -cd 'A-Za-z0-9_-')

# One log file per session, named by its start time.
INDEX_FILE="$LOG_DIR/.sessions/$SESSION_ID"
if [ -f "$INDEX_FILE" ]; then
  LOG_NAME=$(cat "$INDEX_FILE")
else
  LOG_NAME="$(date +%Y%m%d_%H%M%S)-${SESSION_ID:0:8}.log"
  echo "$LOG_NAME" > "$INDEX_FILE"
  {
    echo "=============================================="
    echo "Agent:     $AGENT"
    echo "Session:   $SESSION_ID"
    echo "Started:   $(date)"
    echo "Directory: $PROJECT_DIR"
    echo "=============================================="
    echo ""
  } > "$LOG_DIR/$LOG_NAME"
fi
LOG_FILE="$LOG_DIR/$LOG_NAME"

# Single line, credentials masked, cut to $2 characters.
clean() {
  printf '%s' "$1" | tr '\n\r\t' '   ' |
    sed -E \
      -e 's/(([Aa]uthorization|[Bb]earer|[Tt]oken|[Ss]ecret|[Pp]assword|[Pp]asswd|[Aa][Pp][Ii][-_]?[Kk][Ee][Yy]|X-API-KEY)[":= ]+)[^ "'"'"']+/\1[redacted]/g' \
      -e 's/(sk|pk|rk|clsk|ghp|gho|ghs|github_pat|xox[abpr])[-_][A-Za-z0-9_-]{8,}/[redacted]/g' \
      -e 's/AKIA[0-9A-Z]{16}/[redacted]/g' |
    cut -c1-"$2"
}

TIME=$(date +%H:%M:%S)
EVENT=$(field '.hook_event_name')
TOOL=$(field '.tool_name')

# Most useful single argument of a tool call.
tool_detail() {
  local value
  value=$(field '.tool_input.command | if type == "array" then join(" ") else . end')
  [ -z "$value" ] && value=$(field '.command')
  [ -z "$value" ] && value=$(field '.tool_input.file_path // .tool_input.path // .file_path')
  [ -z "$value" ] && value=$(field '.tool_input.pattern // .tool_input.query // .tool_input.url')
  clean "$value" 100
}

# Lower-case the event name so Codex (PreToolUse) and Cursor (preToolUse) match.
case "$(printf '%s' "$EVENT" | tr '[:upper:]' '[:lower:]')" in
  sessionstart)
    LINE="SessionStart: $(field '.source // "startup"')" ;;
  sessionend)
    LINE="SessionEnd: $(field '.reason // .final_status // "ended"')" ;;
  pretooluse)
    DETAIL=$(tool_detail)
    LINE="${TOOL:-tool}${DETAIL:+: $DETAIL}" ;;
  posttooluse)
    FAILED=$(printf '%s' "$input" | jq -r '
      [.tool_response, .tool_output]
      | map(select(. != null) | (if type == "string" then (fromjson? // .) else . end))
      | any(type == "object" and (
          has("error") or has("Error")
          or ((.exitCode // .exit_code // 0) != 0)
          or (.success == false)))' 2>/dev/null)
    [ "$FAILED" = "true" ] && STATUS=error || STATUS=success
    LINE="PostToolUse(${TOOL:-tool}): $STATUS" ;;
  afterfileedit)
    LINE="Edit: $(clean "$(field '.file_path')" 200)" ;;
  userpromptsubmit|beforesubmitprompt)
    LINE="Prompt: \"$(clean "$(field '.prompt')" 80)\"" ;;
  permissionrequest)
    LINE="Permission: ${TOOL:-tool} $(tool_detail)" ;;
  precompact)
    LINE="PreCompact: $(field '.trigger // "unknown"')" ;;
  subagentstart)
    LINE="SubagentStart: $(clean "$(field '.subagent_type // .agent_type // .description')" 80)" ;;
  subagentstop)
    LINE="SubagentStop: finished" ;;
  stop)
    LINE="Stop: $(field '.status // .reason // "agent finished"')" ;;
  *)
    LINE="${EVENT:-event}" ;;
esac

echo "[$TIME] $LINE" >> "$LOG_FILE"
exit 0
