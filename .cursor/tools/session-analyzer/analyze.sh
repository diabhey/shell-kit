#!/bin/bash
# Cursor Session Analyzer - CLI wrapper
#
# Usage:
#   cursor-session-analyzer --list              # List all sessions
#   cursor-session-analyzer --latest            # Analyze most recent session
#   cursor-session-analyzer --latest --digest   # Markdown digest for continuation
#   cursor-session-analyzer <session-id>        # Analyze specific session

# Resolve symlinks to find actual script location
SOURCE="${BASH_SOURCE[0]}"
while [ -L "$SOURCE" ]; do
  DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"
  SOURCE="$(readlink "$SOURCE")"
  [[ $SOURCE != /* ]] && SOURCE="$DIR/$SOURCE"
done
SCRIPT_DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"

exec python3 "$SCRIPT_DIR/parser.py" "$@"
