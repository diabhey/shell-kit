# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

**shell-kit** - Modular zsh configuration + Claude Code settings for macOS and Linux (Ubuntu). Deploys both shell tools and Claude Code configuration.

## Deployment

```bash
./deploy.sh           # Interactive deployment with diff preview and backups
./deploy.sh --force   # Skip confirmations (still creates backups)
```

Creates timestamped backups:
- Zsh: `~/.zsh-backup/YYYYMMDD_HHMMSS/`
- Claude: `~/.claude-backup/YYYYMMDD_HHMMSS/`
- Codex: `~/.codex-backup/YYYYMMDD_HHMMSS/`

After deployment: `source ~/.zshrc`

`deploy.sh` copies its Claude and Codex files over the ones in `~`, so local edits to `~/.claude/settings.json`, `~/.claude/CLAUDE.md` or `~/.codex/config.toml` are lost. Read the diff before you confirm.

### Codex and Cursor agent

```bash
./deploy-agents.sh    # Safe to re-run; merges instead of overwriting
```

Gives Codex and Cursor agent the Claude Code setup: session and tool-call logs, the dangerous-command guard, the Read() deny rules, and one shared instruction file. It edits `~/.codex/hooks.json`, `~/.cursor/hooks.json` and `~/.cursor/cli-config.json` in place. Before each run it backs them up to `~/.codex-backup/` and `~/.cursor-backup/`. Hooks from other tools stay first, so Codex trust entries for them remain valid.

Codex runs a new hook only after you trust it. Open `codex` once after deploying and approve the shell-kit hooks.

Instructions: `~/.codex/AGENTS.md` and `~/AGENTS.md` become symlinks to `~/.claude/CLAUDE.md`. Cursor agent has no global rules file, but it reads `AGENTS.md` in every parent folder, so `~/AGENTS.md` reaches projects under your home directory. A file that already has its own content is left alone.

## Architecture

```
zshrc                    # Loader + Homebrew + completions + starship + zsh plugins
.zsh/
  docker-tools.zsh       # Docker/Compose aliases (dkps, dc, dcu, etc.)
  extras.zsh             # PATH exports, NVM, FZF config, Python venv helpers
  git-tools.zsh          # Git/worktree power-user commands (gwt-*, gbr-*, etc.)
  hunt.zsh               # Unified search using fd/rg/fzf
.claude/
  CLAUDE.md              # Personal defaults for all projects
  settings.json          # Permissions, hooks, statusline config
  statusline.sh          # Custom status bar script
  hooks/                 # Session logging hooks
  commands/              # Custom command definitions (e.g., squash-commits)
  tools/session-analyzer/ # Session analysis tool
.codex/
  config.toml            # Codex CLI settings (model, trust levels)
  tools/session-analyzer/ # Session analysis tool for Codex
.cursor/
  tools/session-analyzer/ # Session list, timeline and digest for Cursor agent
.agents/hooks/
  log-agent-event.sh     # Logs Codex/Cursor hook events to <project>/.<agent>-logs/
  guard-agent-command.sh # Blocks ~/.ssh, ~/.aws, ~/.do-* access and rm -rf / or ~
deploy-agents.sh         # Merges the above into ~/.codex and ~/.cursor
```

The logger writes selected fields only. Cursor puts the account email in every hook payload, so the raw payload never reaches the log. It masks tokens, API keys and passwords in commands and prompts.

## Help Commands

- `ghelp` - Git/worktree command reference
- `dkhelp` - Docker command reference
- `hunt -h` - Search command help
- `claude-session-analyzer --help` - Claude session analysis tool
- `codex-session-analyzer --help` - Codex session analysis tool
- `cursor-session-analyzer --help` - Cursor agent session analysis tool

Most functions also support `--help` flag:
- `gwt-ship --help`, `gwt-new --help`, `gwt-go --help`, `gwt-clone-bare --help`
- `dkexec --help`, `dcsh --help`

## Worktree Layout Convention

Git worktree commands (`gwt-*`) use a bare repository layout:
- `.bare/` directory at repo root contains the actual git data
- `.git` file (not directory) points to `.bare/`
- Worktrees are sibling directories named `{repo}-{branch}` (slashes become `__`)

Example: `gwt-ship myproject main` creates:
```
myproject/
  .bare/           # Bare git repo
  .git             # File containing "gitdir: ./.bare"
  myproject-main/  # Worktree for main branch
```

## Key Functions

**Repo initialization:**
- `gwt-ship <name> <branch>` - Create repo + GitHub remote + push (all-in-one)
- `gwt-clone-bare <url>` - Clone existing repo into bare structure

**Worktree ops:**
- `gwt-new <branch> [base]` - New branch + worktree
- `gwt-go <branch>` - cd to worktree
- `gwf` / `gwt-fzf` - Fuzzy find and switch worktree

**Search:**
- `hunt "*.py"` - Find files by name
- `hunt -c "pattern"` - Search file contents
- `hunt -i "*.tsx"` - Interactive mode with fzf preview

**Claude tools:**
- `claude-session-analyzer --list` - List all sessions
- `claude-session-analyzer --latest --open` - View latest session trace
- `claude-session-analyzer --latest --digest` - Markdown digest for session continuation

**Codex tools:**
- `codex-session-analyzer --list` - List all sessions
- `codex-session-analyzer --latest --open` - View latest session trace
- `codex-session-analyzer --latest --digest` - Markdown digest for session continuation

**Cursor tools:**
- `cursor-session-analyzer --list` - List all sessions
- `cursor-session-analyzer --latest` - Timeline of the latest session
- `cursor-session-analyzer --latest --digest` - Markdown digest for session continuation

## Dependencies

Required: `fd`, `rg` (ripgrep), `jq` (hooks)
Optional: `fzf`, `bat`, `eza`, `starship`, `gh` (GitHub CLI for gwt-ship)

**macOS:** `brew install fd ripgrep fzf bat eza starship gh`
**Ubuntu:** `sudo apt install fd-find ripgrep fzf` (starship via curl installer, fd/bat may need symlinks - deploy.sh handles this)
