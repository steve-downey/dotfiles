# Personal-machine bash settings (from the pre-XDG ~/.bashrc).
alias emacs-master='~/install/emacs-master/bin/emacs-28.0.50 -Q --eval "(progn (setq user-emacs-directory \"$HOME/.emacs-master.d/\") (load-file \"$HOME/.emacs-master.d/init.el\"))"'

# ssh-agent runs as a user service on the personal machines. The distro names
# the socket: openssh_agent on Debian and Ubuntu, ssh-agent.socket elsewhere.
# A socket the session already has (a forwarded agent) is kept.
if [[ ! -S ${SSH_AUTH_SOCK:-} ]]; then
    for _s in "$XDG_RUNTIME_DIR"/openssh_agent "$XDG_RUNTIME_DIR"/ssh-agent.socket; do
        [[ -S $_s ]] && { export SSH_AUTH_SOCK="$_s"; break; }
    done
    unset _s
fi

export PYENV_ROOT="$HOME/.pyenv"
[[ -d $PYENV_ROOT/bin ]] && export PATH="$PYENV_ROOT/bin:$PATH"
# Both are optional: a machine without pyenv, or without the pyenv-virtualenv
# plugin, starts a shell without them and without an error.
if command -v pyenv >/dev/null 2>&1; then
    eval "$(pyenv init -)"
    eval "$(pyenv virtualenv-init - 2>/dev/null)"
fi

[ -n "$EAT_SHELL_INTEGRATION_DIR" ] && \
    source "$EAT_SHELL_INTEGRATION_DIR/bash"
