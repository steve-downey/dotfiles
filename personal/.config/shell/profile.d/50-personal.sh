# Personal-machine login environment (from the pre-XDG ~/.profile).
export EMAIL="sdowney@gmail.com"
export SMTPSERVER="smtp.gmail.com"

ssh-add -L

[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"

export PYENV_ROOT="$HOME/.pyenv"
[ -d "$PYENV_ROOT/bin" ] && export PATH="$PYENV_ROOT/bin:$PATH"
command -v pyenv >/dev/null 2>&1 && eval "$(pyenv init -)"

export GO_ROOT="$HOME/go"
[ -d "$GO_ROOT/bin" ] && export PATH="$GO_ROOT/bin:$PATH"
