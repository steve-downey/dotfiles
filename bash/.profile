# ~/.profile: executed by the command interpreter for login shells.
# This file is not read by bash(1), if ~/.bash_profile or ~/.bash_login
# exists. zsh does not read it at all (see ~/.config/zsh/.zprofile).

# if running bash
if [ -n "$BASH_VERSION" ]; then
    # include .bashrc if it exists
    if [ -f "$HOME/.bashrc" ]; then
	. "$HOME/.bashrc"
    fi
fi

# set PATH so it includes user's private bin if it exists
if [ -d "$HOME/bin" ] ; then
    PATH="$HOME/bin:$PATH"
fi

# set PATH so it includes user's private bin if it exists
if [ -d "$HOME/.local/bin" ] ; then
    PATH="$HOME/.local/bin:$PATH"
fi

export NAME='Steve Downey'

# Login-time snippets from overlays and packages: ssh-agent strategy, identity,
# toolchains. These differ between machines, so none live here.
for _f in "${XDG_CONFIG_HOME:-$HOME/.config}"/shell/profile.d/*.sh; do
    [ -r "$_f" ] && . "$_f"
done
unset _f

[ -f "$HOME/.ghcup/env" ] && . "$HOME/.ghcup/env" # ghcup-env
export PATH="$HOME/.elan/bin:$PATH"

# Last: snapshot dotfiles onto the host branch (interactive bash logins only).
case $- in
    *i*) command -v dotfiles-sync >/dev/null 2>&1 && dotfiles-sync --login ;;
esac
