# Personal-machine bash settings (from the pre-XDG ~/.bashrc).
export GCC_COLORS='error=01;31:warning=01;35:note=01;36:caret=01;32:locus=01:quote=01'

alias emacs-master='~/install/emacs-master/bin/emacs-28.0.50 -Q --eval "(progn (setq user-emacs-directory \"$HOME/.emacs-master.d/\") (load-file \"$HOME/.emacs-master.d/init.el\"))"'

# ssh-agent runs as a user service on the personal machines.
export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/ssh-agent.socket"

export PYENV_ROOT="$HOME/.pyenv"
[[ -d $PYENV_ROOT/bin ]] && export PATH="$PYENV_ROOT/bin:$PATH"
eval "$(pyenv init -)"
eval "$(pyenv virtualenv-init -)"

[ -n "$EAT_SHELL_INTEGRATION_DIR" ] && \
    source "$EAT_SHELL_INTEGRATION_DIR/bash"
