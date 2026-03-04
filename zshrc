#!/bin/zsh
# ~/.zshrc - Ubuntu 24 configuration

# Protect against bash sourcing this file
if [[ -z "$ZSH_VERSION" ]]; then
  return 0
fi

# ============================================================================
# HOMEBREW (Linux Homebrew)
# ============================================================================

if [[ -x /home/linuxbrew/.linuxbrew/bin/brew ]]; then
  eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
fi

# ============================================================================
# LOAD MODULAR CONFIGS
# ============================================================================

if [[ -d ~/.zsh ]]; then
  for config in ~/.zsh/*.zsh; do
    [[ -f "$config" ]] && source "$config"
  done
fi

# ============================================================================
# COMPLETIONS
# ============================================================================

autoload -Uz compinit
compinit -C

# ============================================================================
# ZSH PLUGINS
# ============================================================================

# Autosuggestions (from apt: zsh-autosuggestions)
if [[ -f /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh ]]; then
  source /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh
fi

# Syntax highlighting (from apt: zsh-syntax-highlighting)
if [[ -f /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]]; then
  source /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
fi

# ============================================================================
# PATH & TOOLS
# ============================================================================

export PATH="$HOME/.local/bin:$PATH"

# pnpm
export PNPM_HOME="$HOME/.local/share/pnpm"
[[ ":$PATH:" == *":$PNPM_HOME:"* ]] || export PATH="$PNPM_HOME:$PATH"

# bun
export BUN_INSTALL="$HOME/.bun"
[[ -s "$BUN_INSTALL/_bun" ]] && source "$BUN_INSTALL/_bun"
[[ ":$PATH:" == *":$BUN_INSTALL/bin:"* ]] || export PATH="$BUN_INSTALL/bin:$PATH"

# ============================================================================
# STARSHIP PROMPT
# ============================================================================

if command -v starship >/dev/null 2>&1; then
  eval "$(starship init zsh)"
fi
