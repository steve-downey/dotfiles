# If you come from bash you might have to change your $PATH.
# export PATH=$HOME/bin:$HOME/.local/bin:/usr/local/bin:$PATH

setopt no_auto_remove_slash

# Path to your Oh My Zsh installation.
export ZSH="$HOME/.oh-my-zsh"

# XDG locations. oh-my-zsh only sets HISTFILE and ZSH_COMPDUMP when unset, so
# these must come before it is sourced.
export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
HISTFILE="$XDG_STATE_HOME/zsh/history"
# oh-my-zsh only raises these to its defaults (50000 and 10000). A SAVEHIST
# below HISTSIZE trims the file each time it is rewritten, so keep them equal.
HISTSIZE=50000
SAVEHIST=50000
ZSH_COMPDUMP="$XDG_CACHE_HOME/zsh/zcompdump-${HOST%%.*}-${ZSH_VERSION}"
[[ -d ${HISTFILE:h} ]] || mkdir -p ${HISTFILE:h}
[[ -d ${ZSH_COMPDUMP:h} ]] || mkdir -p ${ZSH_COMPDUMP:h}

# Custom themes and plugins are versioned here, not inside the omz checkout.
ZSH_CUSTOM="$ZDOTDIR/omz-custom"

# Set name of the theme to load --- if set to "random", it will
# load a random theme each time Oh My Zsh is loaded, in which case,
# to know which specific one was loaded, run: echo $RANDOM_THEME
# See https://github.com/ohmyzsh/ohmyzsh/wiki/Themes
# Found in $ZSH_CUSTOM/themes, which is versioned in this repo.
ZSH_THEME="sdowney"

# Set list of themes to pick from when loading at random
# Setting this variable when ZSH_THEME=random will cause zsh to load
# a theme from this variable instead of looking in $ZSH/themes/
# If set to an empty array, this variable will have no effect.
# ZSH_THEME_RANDOM_CANDIDATES=( "robbyrussell" "agnoster" )

# Uncomment the following line to use case-sensitive completion.
# CASE_SENSITIVE="true"

# Uncomment the following line to use hyphen-insensitive completion.
# Case-sensitive completion must be off. _ and - will be interchangeable.
# HYPHEN_INSENSITIVE="true"

# Uncomment one of the following lines to change the auto-update behavior
# zstyle ':omz:update' mode disabled  # disable automatic updates
# zstyle ':omz:update' mode auto      # update automatically without asking
# zstyle ':omz:update' mode reminder  # just remind me to update when it's time

# Uncomment the following line to change how often to auto-update (in days).
# zstyle ':omz:update' frequency 13

# Uncomment the following line if pasting URLs and other text is messed up.
# DISABLE_MAGIC_FUNCTIONS="true"

# Uncomment the following line to disable colors in ls.
# DISABLE_LS_COLORS="true"

# Uncomment the following line to disable auto-setting terminal title.
# DISABLE_AUTO_TITLE="true"

# Uncomment the following line to enable command auto-correction.
# ENABLE_CORRECTION="true"

# Uncomment the following line to display red dots whilst waiting for completion.
# You can also set it to another string to have that shown instead of the default red dots.
# e.g. COMPLETION_WAITING_DOTS="%F{yellow}waiting...%f"
# Caution: this setting can cause issues with multiline prompts in zsh < 5.7.1 (see #5765)
# COMPLETION_WAITING_DOTS="true"

# Uncomment the following line if you want to disable marking untracked files
# under VCS as dirty. This makes repository status check for large repositories
# much, much faster.
# DISABLE_UNTRACKED_FILES_DIRTY="true"

# Uncomment the following line if you want to change the command execution time
# stamp shown in the history command output.
# You can set one of the optional three formats:
# "mm/dd/yyyy"|"dd.mm.yyyy"|"yyyy-mm-dd"
# or set a custom format using the strftime function format specifications,
# see 'man strftime' for details.
# HIST_STAMPS="mm/dd/yyyy"


# Which plugins would you like to load?
# Standard plugins can be found in $ZSH/plugins/
# Custom plugins may be added to $ZSH_CUSTOM/plugins/
# Example format: plugins=(rails git textmate ruby lighthouse)
# Add wisely, as too many plugins slow down shell startup.
plugins=(git gh git-prompt isodate ssh-agent command-not-found kitty)

fpath+=${ZSH_CUSTOM:-${ZSH:-~/.oh-my-zsh}/custom}/plugins/zsh-completions/src
fpath+=${ZSH_CUSTOM:-${ZSH:-~/.oh-my-zsh}/custom}/completions

# The omz `python` plugin's auto_vrun was buggy and fought pyenv over $PATH, so
# it's intentionally not loaded. pyenv-virtualenv activates only pyenv-managed
# envs named in .python-version; plain project .venv dirs are handled by the
# _venv_auto chpwd hook below (after the PYENV section).

# The ssh-agent plugin trusts any SSH_AUTH_SOCK it inherits. One that is not a
# socket (stale, or set by another shell's config) makes every ssh-add fail, so
# replace it with the user-service agent's socket where there is one, and
# otherwise drop it so that the plugin starts an agent. The distro names the
# socket: openssh_agent on Debian and Ubuntu, ssh-agent.socket elsewhere.
if [[ ! -S ${SSH_AUTH_SOCK:-} ]]; then
    unset SSH_AUTH_SOCK
    for _s in ${XDG_RUNTIME_DIR:-/run/user/$UID}/{openssh_agent,ssh-agent.socket}(N=); do
        export SSH_AUTH_SOCK=$_s
        break
    done
    unset _s
fi

zstyle :omz:plugins:ssh-agent agent-forwarding yes
zstyle :omz:plugins:ssh-agent identities id_rsa id_ed25519 id_git id_panix id_octopus id_nas1

source $ZSH/oh-my-zsh.sh

# User configuration

# export MANPATH="/usr/local/man:$MANPATH"

# You may need to manually set your language environment
export LANG=en_US.UTF-8

# EDITOR
export EDITOR='emacsclient -t'
export VISUAL='emacsclient -c'
export ALTERNATE_EDITOR=""

# Snippets shared with bash (bash+zsh compatible), from overlays and
# packages: proxies, CA bundles, site functions. Sorted by name.
for _f in ${XDG_CONFIG_HOME:-$HOME/.config}/shell/conf.d/*.sh(N); do source $_f; done

# XDG GTK
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-~/tmp/xdg}"
export NO_AT_BRIDGE=1 # DBUS warning message suppression
export GDK_DPI_SCALING=1.25

# GHC
[ -f "$HOME/.ghcup/env" ] && source "$HOME/.ghcup/env" # ghcup-env

# SSH Agent is managed by the oh-my-zsh ssh-agent plugin (see the zstyle
# agent-forwarding/identities config above, applied when oh-my-zsh.sh is
# sourced). No hand-rolled agent bootstrap needed.

# RUST
[ -f "$HOME/.cargo/env" ] && source "$HOME/.cargo/env"

# PYENV
export PYENV_ROOT="$HOME/.pyenv"
command -v pyenv >/dev/null || export PATH="$PYENV_ROOT/bin:$PATH"
# Both are optional: a machine without pyenv, or without the pyenv-virtualenv
# plugin, starts a shell without them and without an error.
if command -v pyenv >/dev/null; then
    eval "$(pyenv init -)"
    eval "$(pyenv virtualenv-init - 2>/dev/null)"
fi

# Project .venv: on cd, activate the nearest enclosing .venv; on leaving that
# project's tree, deactivate it. Only a venv this hook activated is ever
# deactivated by it; one you activated by hand is left alone, and an active
# venv is never replaced. Paths are compared resolved (:A) so symlinked
# checkouts don't flap.
_venv_auto() {
  local dir=$PWD venv=
  while :; do
    if [[ -f $dir/.venv/bin/activate ]]; then venv=${dir:A}/.venv; break; fi
    [[ $dir == / ]] && break
    dir=${dir:h}
  done
  if [[ -n $_VENV_AUTO && ${VIRTUAL_ENV:A} == $_VENV_AUTO && $venv != $_VENV_AUTO ]]; then
    # Don't let deactivate restore _OLD_VIRTUAL_PATH: that snapshot predates
    # every PATH edit made since activation (the rest of .zshrc, nvm use, ...).
    # Drop only the venv's own bin from the PATH as it stands now.
    local -a keep=(${path:#${VIRTUAL_ENV}/bin})
    keep=(${keep:#${_VENV_AUTO}/bin})
    (( $+functions[deactivate] )) && deactivate
    path=($keep)
    unset _VENV_AUTO
  fi
  if [[ -n $venv && -z $VIRTUAL_ENV ]]; then
    source $venv/bin/activate && typeset -g _VENV_AUTO=${VIRTUAL_ENV:A}
  fi
}
autoload -Uz add-zsh-hook
add-zsh-hook chpwd _venv_auto
# The initial _venv_auto call is at the end of this file, after every PATH edit.

# GO installation
export PATH=$PATH:/usr/local/go/bin:~/go/bin

# VCPKG
export VCPKG_ROOT=~/bld/vcpkg/master
export PATH=$VCPKG_ROOT:$PATH

[ -n "$EAT_SHELL_INTEGRATION_DIR" ] && \
    source "$EAT_SHELL_INTEGRATION_DIR/zsh"

export NVM_DIR="$HOME/.config/nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion

export PIP_REQUIRE_VIRTUALENV=true

# zsh-only snippets from overlays and host packages. Sorted by name.
for _f in ${XDG_CONFIG_HOME:-$HOME/.config}/zsh/conf.d/*.zsh(N); do source $_f; done
unset _f

# Deactivate whatever venv is active, without falling through to the
# pyenv-virtualenv 'deactivate' shim on PATH (which must be sourced).
_venv_deactivate() {
    if (( $+functions[deactivate] )); then
        deactivate
    elif [[ -n "$PYENV_VIRTUAL_ENV" ]]; then
        pyenv deactivate 2>/dev/null
    else
        # VIRTUAL_ENV inherited from a parent shell: no function, clean up by hand
        path=(${path:#$VIRTUAL_ENV/bin})
        unset VIRTUAL_ENV VIRTUAL_ENV_PROMPT
    fi
}

# Function to auto-activate/deactivate python virtual environments
_auto_venv_switch() {
    if [[ -d .venv ]]; then
        if [[ "$VIRTUAL_ENV" != "$PWD/.venv" ]]; then
            [[ -n "$VIRTUAL_ENV" ]] && _venv_deactivate
            source .venv/bin/activate
        fi
    elif [[ -n "$VIRTUAL_ENV" ]]; then
        _venv_deactivate
    fi
}
autoload -U add-zsh-hook
add-zsh-hook chpwd _auto_venv_switch

export FJ_FALLBACK_HOST=http://ceridwen.lan:3000

# opencode
export PATH="$HOME/.opencode/bin:$PATH"

# Per-machine identity: ~/.config/zsh/host is untracked (one line, e.g.
# "baguette") and is not synced by stow — it's created once per machine.
# It selects a tracked, machine-specific config file below, keyed by that
# name, for things (like which distrobox this host expects) that differ
# per physical/virtual machine rather than per dotfiles checkout.
if [[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/zsh/host" ]]; then
    export DOTFILES_HOST="$(<"${XDG_CONFIG_HOME:-$HOME/.config}/zsh/host")"
    [[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/zsh/hosts/${DOTFILES_HOST}.zsh" ]] && \
        source "${XDG_CONFIG_HOME:-$HOME/.config}/zsh/hosts/${DOTFILES_HOST}.zsh"
fi

export BROWSER="$HOME/.local/bin/xdg-open"

# emacs vterm
if [[ "$INSIDE_EMACS" = 'vterm' ]] \
       && [[ -f "${EMACS_VTERM_PATH}/etc/emacs-vterm-zsh.sh" ]]; then
    source "${EMACS_VTERM_PATH}/etc/emacs-vterm-zsh.sh"
fi

# Last so these are first in PATH
# set PATH so it includes user's private bin if it exists
if [ -d "$HOME/bin" ] ; then
    PATH="$HOME/bin:$PATH"
fi

# set PATH so it includes user's private .local/bin if it exists
if [ -d "$HOME/.local/bin" ] ; then
    PATH="$HOME/.local/bin:$PATH"
fi

# Activate a project .venv for a shell started inside one. Last, so the venv's
# bin leads PATH just as it does after a cd into the project.
_venv_auto
