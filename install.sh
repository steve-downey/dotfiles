#!/usr/bin/env bash
# Stow dotfile packages into $HOME, after checking that $HOME is in a known state.
#
#   install.sh [--check|--fix|--dry-run] [manifest]
#
#   --check    (default) classify every target; change nothing
#   --fix      repair what is safe to repair, then stow:
#                same     real file / foreign link with identical content:
#                         moved to ~/.local/state/dotfiles/replaced/<time>/
#                FOLDED   parent dir is a symlink (old stow folding): replaced
#                         by a real dir of per-file links to the same targets
#                STALE    dangling link into a dotfiles repo: removed
#              DIFFERS (real file, different content) is never touched; it
#              blocks stowing until reconciled by hand.
#   --dry-run  like --fix, printing actions instead of doing them
#
# manifest (default ~/.config/dotfiles/manifest), one line per repo:
#   repo <path> <package>...
# Without one, stows the defaults for a personal machine from this repo.
# All stowing uses --no-folding: directories in $HOME stay real, so files that
# tools create there never land in a repo by accident.
#
# Every mode also reports missing dependencies (things these dotfiles load but
# do not carry). --fix clones the ones the shell cannot start cleanly without
# (oh-my-zsh and its plugins); the rest are reported and left to the machine.
# --fix also points each repo's git hooks at its .githooks/, so later
# pulls that add, move or delete files rerun this script on their own.

set -uo pipefail

mode=check
case "${1:-}" in
    --check) shift ;;
    --fix) mode=fix; shift ;;
    --dry-run|-n) mode=dry; shift ;;
esac

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
manifest="${1:-${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/manifest}"
default_packages=(zsh bash git ssh tmux stow dotfiles-sync personal claude elan fontconfig ghostty)
backup="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/replaced/$(date +%Y%m%dT%H%M%S)"

command -v stow >/dev/null || { echo "error: stow not found (apt install stow)" >&2; exit 1; }

# shellcheck disable=SC2088  # matching a literal ~ on purpose
expand() { local p=$1; [[ $p == "~"* ]] && p="$HOME${p:1}"; printf '%s' "$p"; }

declare -a R=() P=()    # parallel arrays: repo, "pkg pkg ..."
if [[ -r $manifest ]]; then
    while read -r kind path pkgs; do
        [[ $kind == repo ]] || continue
        R+=("$(expand "$path")"); P+=("$pkgs")
    done < "$manifest"
else
    echo "no manifest at $manifest; using defaults from $here"
    R+=("$here"); P+=("${default_packages[*]}")
fi

act() { if [[ $mode == dry ]]; then echo "    would: $*"; else "$@"; fi; }
stash() {   # move a $HOME path into the backup dir, keeping its relative path
    local rel=${1#"$HOME"/}
    act mkdir -p "$backup/$(dirname "$rel")"
    act mv "$1" "$backup/$rel"
}

# 1. stale links: dangling symlinks shallow in $HOME that point into a repo
for repo in "${R[@]}"; do
    while IFS= read -r -d '' l; do
        t=$(readlink -m "$l")
        [[ $t == "$repo"/* && ! -e $l ]] || continue
        echo "STALE    ${l#"$HOME"/} -> $(readlink "$l")"
        [[ $mode == check ]] || act rm "$l"
    done < <(find "$HOME" -maxdepth 4 \
               \( -path "$HOME/src" -o -path "$HOME/.cache" -o -path "$HOME/.local/share" \
                  -o -path "$HOME/.ssh" \) -prune -o -type l -print0 2>/dev/null
             # ~/.ssh is not scanned; only the one file stow may own there.
             [[ -L $HOME/.ssh/config ]] && printf '%s\0' "$HOME/.ssh/config")
done

# 2. classify every package file's target
blocked=0
declare -A unfolded=()
for i in "${!R[@]}"; do
    repo=${R[i]}
    for pkg in ${P[i]}; do
        [[ -d $repo/$pkg ]] || { echo "MISSING-PACKAGE $repo/$pkg"; blocked=1; continue; }
        while IFS= read -r -d '' src; do
            rel=${src#"$repo/$pkg"/}
            [[ $rel == README.md || ${rel##*/} == .gitignore || $rel == *~ ]] && continue   # stow ignores these too
            dst="$HOME/$rel"

            # a folded parent: some ancestor of dst is a symlink to a directory
            d=$(dirname "$dst")
            while [[ $d != "$HOME" ]]; do
                if [[ -L $d && -z ${unfolded[$d]:-} ]]; then
                    echo "FOLDED   ${d#"$HOME"/} -> $(readlink "$d")"
                    unfolded[$d]=1
                    if [[ $mode != check ]]; then
                        real=$(readlink -f "$d")
                        act rm "$d"; act mkdir -p "$d"
                        if [[ -d $real ]]; then
                            # recreate per-file links so nothing changes yet;
                            # relative, as stow only claims relative links
                            while IFS= read -r -d '' f; do
                                fr=${f#"$real"/}
                                act mkdir -p "$d/$(dirname "$fr")"
                                act ln -sr "$f" "$d/$fr"
                            done < <(find "$real" -type f -print0)
                        fi
                    fi
                fi
                d=$(dirname "$d")
            done

            # ok only if relative: stow calls an absolute link, even to the
            # right file, "not owned by stow"; those fall through to 'same'
            if [[ -L $dst && $(readlink "$dst") != /* &&
                  $(readlink -f "$dst") == "$(readlink -f "$src")" ]]; then
                continue    # ok
            elif [[ ! -e $dst && ! -L $dst ]]; then
                echo "new      $rel"
            elif cmp -s "$src" "$dst"; then
                echo "same     $rel ($( [[ -L $dst ]] && echo "link -> $(readlink "$dst")" || echo file))"
                [[ $mode == check ]] || stash "$dst"
            else
                echo "DIFFERS  $rel ($( [[ -L $dst ]] && echo "link -> $(readlink "$dst")" || echo file)) vs $pkg"
                blocked=1
            fi
        done < <(find "$repo/$pkg" \( -type f -o -type l \) -print0)
    done
done

# Things these dotfiles load but do not carry. Two kinds:
#   need  a git checkout .zshrc loads unconditionally. --fix clones it, before
#         stowing, so the config never lands ahead of what it sources.
#   want  reported, not installed: each has its own installer, and which ones
#         a machine wants is its call.
# shellcheck disable=SC2016  # the inner bash expands these
check_dependencies() {
    local zsh_dir=${ZSH:-$HOME/.oh-my-zsh}
    local zsh_custom=${XDG_CONFIG_HOME:-$HOME/.config}/zsh/omz-custom
    local missing=0
    want() {  # want <description> <test...>
        local what=$1; shift
        if ! "$@" >/dev/null 2>&1; then
            echo "MISSING  $what"
            missing=$((missing + 1))
        fi
    }
    need() {  # need <description> <file that proves it> <dir> <git url>
        local what=$1 proof=$2 dir=$3 url=$4
        [[ -e $proof ]] && return
        if [[ $mode != check ]]; then
            echo "install  $what"
            act mkdir -p "$(dirname "$dir")"
            act git clone --quiet --depth 1 "$url" "$dir"
            [[ $mode == dry || -e $proof ]] && return
        fi
        echo "MISSING  $what"
        missing=$((missing + 1))
    }
    need "oh-my-zsh ($zsh_dir): .zshrc sources it" \
        "$zsh_dir/oh-my-zsh.sh" "$zsh_dir" \
        https://github.com/ohmyzsh/ohmyzsh.git
    need "zsh-completions plugin ($zsh_custom/plugins/zsh-completions)" \
        "$zsh_custom/plugins/zsh-completions/src" \
        "$zsh_custom/plugins/zsh-completions" \
        https://github.com/zsh-users/zsh-completions.git
    want "pyenv: .zshrc runs 'pyenv init'" \
        bash -c 'command -v pyenv || test -x "$HOME/.pyenv/bin/pyenv"'
    want "pyenv-virtualenv: .zshrc runs 'pyenv virtualenv-init'" \
        bash -c 'PATH="$HOME/.pyenv/bin:$PATH" pyenv commands | grep -qx virtualenv-init'
    want "tpm (~/.tmux/plugins/tpm): tmux.conf clones it on first start" \
        test -d "$HOME/.tmux/plugins/tpm"
    want "nvm (~/.config/nvm/nvm.sh): optional, .zshrc skips it if absent" \
        test -s "${XDG_CONFIG_HOME:-$HOME/.config}/nvm/nvm.sh"
    want "host name file (~/.config/zsh/host): per-machine zsh config is skipped without it" \
        test -s "${XDG_CONFIG_HOME:-$HOME/.config}/zsh/host"
    ((missing)) || echo "deps: all present"
}
check_dependencies

if [[ $mode == check ]]; then
    if (( blocked )); then echo "check: DIFFERS/MISSING-PACKAGE present; reconcile before --fix"; else echo "check: ok"; fi
    exit $blocked
fi
if (( blocked )); then
    echo "not stowing: reconcile DIFFERS/MISSING-PACKAGE first" >&2
    exit 1
fi

# 3. stow
# ~/.ssh must be private; stow would create it with the default mode.
[[ -d $HOME/.ssh ]] || act mkdir -m 700 "$HOME/.ssh"
for i in "${!R[@]}"; do
    args=(--no-folding --target "$HOME" --dir "${R[i]}" --stow)  # not --restow: its unstow scan of all of $HOME trips on absolute links (stow 2.3.1)
    [[ $mode == dry ]] && args+=(--simulate)
    # shellcheck disable=SC2086
    stow "${args[@]}" ${P[i]} || exit 1
done
[[ -d ${backup} ]] && echo "replaced files kept in $backup"

# 4. git hooks: rerun this script after pulls that add, move or delete files
for repo in "${R[@]}"; do
    [[ -d $repo/.githooks ]] || continue
    current=$(git -C "$repo" config --get core.hooksPath || true)
    [[ $current == .githooks ]] && continue
    echo "hooks    ${repo/#"$HOME"/\~}: core.hooksPath .githooks (was: ${current:-unset})"
    act git -C "$repo" config core.hooksPath .githooks
done
echo "done"
