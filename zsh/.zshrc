# Powerlevel10k instant prompt. Must stay at the top: anything that may prompt
# for input (passwords, [y/n]) goes above this block.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# ----------------------------------------------------------------------------
# Environment
# ----------------------------------------------------------------------------
typeset -U path PATH
path=("$HOME/.local/bin" $path)

export DOTFILES="${DOTFILES:-$HOME/.dotfiles}"

# ----------------------------------------------------------------------------
# Oh My Zsh
# ----------------------------------------------------------------------------
export ZSH="$HOME/.oh-my-zsh"
ZSH_CUSTOM=${ZSH_CUSTOM:-$ZSH/custom}
ZSH_THEME="powerlevel10k/powerlevel10k"
zstyle ':omz:update' mode reminder

plugins=(git)
(( $+commands[kitty] )) && plugins+=(kitty)
# zsh-syntax-highlighting must be loaded last.
plugins+=(zsh-autosuggestions zsh-syntax-highlighting)

[[ -f $ZSH/oh-my-zsh.sh ]] && source $ZSH/oh-my-zsh.sh
[[ -f ~/.p10k.zsh ]] && source ~/.p10k.zsh

# ----------------------------------------------------------------------------
# Aliases & functions
# ----------------------------------------------------------------------------
# Only ll uses eza: its flags differ from ls (e.g. -t takes an argument).
if (( $+commands[eza] )); then
  alias ll='eza -al --group-directories-first'
else
  alias ll='ls -al'
fi

function cl() {
  builtin cd "$@" && ll
}
# Claude Code shells set CLAUDECODE=1: the directory listing would flood their context.
[[ -z $CLAUDECODE ]] && alias cd="cl"

# Run git on the dotfiles repository; without arguments, show its status.
function dot() {
  if (( $# )); then
    git -C "$DOTFILES" "$@"
  else
    git -C "$DOTFILES" status --short --branch
  fi
}

# ----------------------------------------------------------------------------
# Machine-specific settings (not tracked)
# ----------------------------------------------------------------------------
[[ -f ~/.zshrc.local ]] && source ~/.zshrc.local
