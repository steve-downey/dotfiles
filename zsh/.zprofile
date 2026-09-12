export LD_RUN_PATH=/home/sdowney/.local/lib64:/home/sdowney/.local/lib
export PYENV_ROOT="$HOME/.pyenv"
export PATH="$PYENV_ROOT/bin:$PATH"
eval "$(pyenv init --path)"

setopt no_nomatch

export PATH="$HOME/.elan/bin:$PATH"
