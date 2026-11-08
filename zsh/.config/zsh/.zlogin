# End of an interactive login shell: snapshot dotfiles repos onto their host
# branches and warn (once per boot) when main has not absorbed a host branch.
# Non-interactive login shells (tools running `zsh -lc`) do not touch repos.
[[ -o interactive ]] && (( $+commands[dotfiles-sync] )) && dotfiles-sync --login
