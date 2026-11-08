# ~/.zshenv: the one zsh file that must live in $HOME. Everything else is in
# $ZDOTDIR, which zsh uses for .zprofile, .zshrc and .zlogin after this file.
export ZDOTDIR="${XDG_CONFIG_HOME:-$HOME/.config}/zsh"
[ -r "$ZDOTDIR/.zshenv" ] && . "$ZDOTDIR/.zshenv"
