#!/usr/bin/env bash
# Stow all dotfile packages in this repo into $HOME.
# Run from anywhere; the script locates itself.
#
#   install.sh        prune dead links, stow, check dependencies
#   install.sh -n     dry run: report what would change, change nothing
#
# Also points this clone's git hooks at .githooks/, so later pulls that add,
# move or delete files rerun this script on their own.
#
# Packages skipped:
#   uv  - contains a tool receipt, not a config file

set -euo pipefail

# Physical path (-P), so link targets compare equal however the repo was reached.
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

DRY_RUN=false
if [[ "${1:-}" == "-n" || "${1:-}" == "--dry-run" ]]; then
    DRY_RUN=true
fi

if ! command -v stow >/dev/null 2>&1; then
    echo "error: stow not found — install it first (apt install stow)" >&2
    exit 1
fi

SKIP_PACKAGES=(uv)

skip_reason() {
    case "$1" in
        uv) echo "contains tool receipt, not config" ;;
        *)  echo "unknown" ;;
    esac
}

is_skipped() {
    local pkg="$1"
    for skip in "${SKIP_PACKAGES[@]}"; do
        [[ "$pkg" == "$skip" ]] && return 0
    done
    return 1
}

mapfile -t packages < <(
    find "$DOTFILES_DIR" -maxdepth 1 -mindepth 1 -type d -not -name '.*' \
    | sort | xargs -I{} basename {}
)

# Links in $HOME that point into this repo at a file that no longer exists.
# stow --restow only revisits files still in a package, so a file moved or
# deleted in the repo leaves its old link behind. Left alone, that link is a
# trap: an editor saving through it recreates the file at the old path, and
# the next catch-all commit puts the moved file back. (That is how bare
# copies of the ghostty and fontconfig files came back after being moved
# into their .config/ wrappers.)
#
# Searched: $HOME itself, and each top-level directory a package installs
# into (.config, .local, .claude, .ssh, ...), a few levels deep. find does
# not descend through symlinked directories, so folded package directories
# are not searched twice.
dead_repo_links() {
    local -a roots=()
    local pkg entry name
    for pkg in "${packages[@]}"; do
        for entry in "$DOTFILES_DIR/$pkg"/.[!.]* "$DOTFILES_DIR/$pkg"/*; do
            [[ -d $entry && ! -L $entry ]] || continue
            name=${entry##*/}
            [[ -d $HOME/$name && ! -L $HOME/$name ]] && roots+=("$HOME/$name")
        done
    done
    {
        find "$HOME" -maxdepth 1 -xtype l
        ((${#roots[@]})) && printf '%s\0' "${roots[@]}" | sort -zu \
            | xargs -0 -I{} find {} -xdev -maxdepth 4 -xtype l 2>/dev/null
    } | sort -u | while IFS= read -r link; do
        [[ $(realpath -m -- "$link") == "$DOTFILES_DIR"/* ]] && printf '%s\n' "$link"
    done
    return 0
}

prune_dead_links() {
    local link found=false
    while IFS= read -r link; do
        found=true
        if $DRY_RUN; then
            echo "PRUNE (dry run) $link -> $(readlink -- "$link")"
        else
            echo "PRUNE $link -> $(readlink -- "$link")"
            rm -- "$link"
        fi
    done < <(dead_repo_links)
    $found || echo "No dead links into the repo."
}

# Things these dotfiles load but do not carry. Reported, not installed:
# each has its own installer, and which ones a machine wants is its call.
check_dependencies() {
    local zsh_dir=${ZSH:-$HOME/.oh-my-zsh}
    local missing=0
    want() {  # want <description> <test...>
        local what=$1; shift
        if ! "$@" >/dev/null 2>&1; then
            echo "MISSING $what"
            missing=$((missing + 1))
        fi
    }
    want "oh-my-zsh ($zsh_dir) — .zshrc sources it" \
        test -f "$zsh_dir/oh-my-zsh.sh"
    want "zsh-completions plugin ($zsh_dir/custom/plugins/zsh-completions)" \
        test -d "$zsh_dir/custom/plugins/zsh-completions"
    want "pyenv — .zshrc runs 'pyenv init'" \
        bash -c 'command -v pyenv || test -x "$HOME/.pyenv/bin/pyenv"'
    want "pyenv-virtualenv — .zshrc runs 'pyenv virtualenv-init'" \
        bash -c 'PATH="$HOME/.pyenv/bin:$PATH" pyenv commands | grep -qx virtualenv-init'
    want "tpm (~/.tmux/plugins/tpm) — .tmux.conf loads plugins through it" \
        test -d "$HOME/.tmux/plugins/tpm"
    want "nvm (~/.config/nvm/nvm.sh) — optional, .zshrc skips it if absent" \
        test -s "${XDG_CONFIG_HOME:-$HOME/.config}/nvm/nvm.sh"
    want "host name file (~/.config/zsh/host) — per-machine zsh config is skipped without it" \
        test -s "${XDG_CONFIG_HOME:-$HOME/.config}/zsh/host"
    ((missing)) || echo "All dependencies present."
}

echo "Dotfiles: $DOTFILES_DIR"
echo "Target:   $HOME"
$DRY_RUN && echo "Mode:     dry run"
echo ""

# Directories that other tools also write into must exist as real
# directories before stowing, or stow folds them into a single symlink
# into this repo and everything installed there lands in the checkout.
# ~/.config and ~/.ssh matter most on a fresh machine, where they may not
# exist yet.
if ! $DRY_RUN; then
    mkdir -p "$HOME/.config" "$HOME/.local/bin" "$HOME/.claude/skills" "$HOME/.tmux/plugins"
    mkdir -p -m 700 "$HOME/.ssh"
fi

echo "== Dead links"
prune_dead_links
echo ""

stow_args=(--verbose --target "$HOME" --restow --dir "$DOTFILES_DIR")
$DRY_RUN && stow_args+=(--simulate)

echo "== Stow"
for pkg in "${packages[@]}"; do
    if is_skipped "$pkg"; then
        echo "SKIP $pkg — $(skip_reason "$pkg")"
        continue
    fi
    echo "Stowing $pkg..."
    stow "${stow_args[@]}" "$pkg"
done
echo ""

# Check again: anything left now is a link stow itself could not account for.
if ! $DRY_RUN; then
    leftover=$(dead_repo_links)
    if [[ -n $leftover ]]; then
        echo "warning: dead links into the repo remain after stowing:" >&2
        sed 's/^/  /' <<<"$leftover" >&2
    fi
fi

echo "== Dependencies"
check_dependencies
echo ""

echo "== Git hooks"
current=$(git -C "$DOTFILES_DIR" config --get core.hooksPath || true)
if [[ $current == .githooks ]]; then
    echo "core.hooksPath already .githooks"
elif $DRY_RUN; then
    echo "would set core.hooksPath to .githooks (was: ${current:-unset})"
else
    git -C "$DOTFILES_DIR" config core.hooksPath .githooks
    echo "set core.hooksPath to .githooks (was: ${current:-unset})"
fi
