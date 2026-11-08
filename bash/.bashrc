# ~/.bashrc: bash only reads this path. The real file is under XDG_CONFIG_HOME.
[ -r "${XDG_CONFIG_HOME:-$HOME/.config}/bash/bashrc" ] && . "${XDG_CONFIG_HOME:-$HOME/.config}/bash/bashrc"
