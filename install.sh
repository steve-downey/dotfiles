#!/usr/bin/env bash
# Stow dotfile packages into $HOME, after checking that $HOME is in a known state.
#
#   install.sh [--check|--fix|--dry-run] [--adopt] [-v] [manifest]
#
#   --check    (default) classify every target; change nothing
#   --fix      repair what is safe to repair, then stow:
#                same     real file / foreign link with identical content:
#                         moved to ~/.local/state/dotfiles/replaced/<time>/
#                FOLDED   parent dir is a symlink (old stow folding): replaced
#                         by a real dir of per-file links to the same targets
#                STALE    dangling link into a dotfiles repo: removed
#              DIFFERS (real file, different content) is never touched; it
#              blocks stowing until reconciled by hand, or by --adopt.
#   --dry-run  like --fix, printing actions instead of doing them
#   --adopt    with --fix (implied) or --dry-run: take each DIFFERS real file
#              into the repo instead of blocking, the way stow --adopt does,
#              then link it. Only when the repo's copy is a tracked file with
#              no uncommitted changes, so 'git diff' shows exactly what was
#              adopted and 'git checkout' undoes it. The $HOME file is also
#              kept in the replaced/ backup.
#   -v, --verbose  show the diff behind each DIFFERS, override, relink,
#              elsewhere and uncommitted line
#
# Also reported, never blocking or touched:
#   override     a later repo in the manifest ships the same file, and wins;
#                -v shows how the overlay's copy has drifted from this one
#   elsewhere    the target is a link stow laid down from a package in a git
#                repo not in the manifest; that repo owns it, and stow is told
#                to leave it alone
#   uncommitted  the target is linked here, but the repo file has changes not
#                committed, or is untracked
# Reported and repaired by --fix:
#   relink       the target links into a manifest repo that a later one
#                overrides; the link is replaced by one to the winner
# Blocking:
#   CONFLICT     two packages of the same repo ship the same file
#
# manifest (default ~/.config/dotfiles/manifest), one line per repo:
#   repo <path> <package>...
# Without a manifest, stows the defaults for a personal machine from this repo.
# Repos are listed general to specific: when two ship the same file, the
# later one's copy is stowed and the earlier one's is left out, file by file.
# All stowing uses --no-folding: directories in $HOME stay real, so files that
# tools create there never land in a repo by accident.
#
# Every mode also reports missing dependencies (things these dotfiles load but
# do not carry). --fix clones the ones the shell cannot start cleanly without
# (oh-my-zsh and its plugins); the rest are reported and left to the machine.
# --fix also points each repo's git hooks at its .githooks/, so later
# pulls that add, move or delete files rerun this script on their own.

set -uo pipefail

mode=check explicit_check=0 adopt=0 verbose=0
while (( $# )); do
    case $1 in
        --check) mode=check; explicit_check=1 ;;
        --fix) mode=fix ;;
        --dry-run|-n) mode=dry ;;
        --adopt) adopt=1 ;;
        --verbose|-v) verbose=1 ;;
        -h|--help) sed -n '2,/^$/s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; exit 0 ;;
        --) shift; break ;;
        -*) echo "error: unknown option $1 (see --help)" >&2; exit 2 ;;
        *) break ;;
    esac
    shift
done
if (( adopt )) && [[ $mode == check ]]; then
    (( explicit_check )) && { echo "error: --adopt changes things; use it with --fix or --dry-run" >&2; exit 2; }
    mode=fix
fi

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
describe() {   # how a $HOME target exists: "link -> where" or "file"
    if [[ -L $1 ]]; then echo "link -> $(readlink "$1")"; else echo file; fi
}
show_diff() {  # show_diff <a> <b> <label-a> <label-b>; -v only
    (( verbose )) || return 0
    local color=never; [[ -t 1 ]] && color=always
    if [[ -d $1 || -d $2 ]]; then
        diff -ru --color=$color "$1" "$2"
    else
        diff -u --color=$color --label "$3" --label "$4" "$1" "$2"
    fi | sed 's/^/    /'
}
# leave_alone <rel>: have stow skip this target of the current repo ($i).
# For elsewhere targets; and under --dry-run, for targets a real run would
# clear first, which the simulated stow would otherwise call conflicts.
leave_alone() {
    ignores[i]+="^$(printf '%s' "$1" | sed 's/[][\\.^$*+?(){}|/]/\\&/g')"$'\n'
}
# stowed_from <dst> <rel> <repo>: if dst is a link stow laid down from a
# package of some other git repo -- relative, resolving to <top>/<pkg>/<rel>
# with <top> a git checkout -- print "<top> <pkg>".
stowed_from() {
    local dst=$1 rel=$2 repo=$3 l t pkgdir top
    l=$(readlink "$dst") || return 1
    [[ $l == /* ]] && return 1
    t=$(realpath -ms "$(readlink -f "$(dirname "$dst")")/$l")
    [[ $t == */"$rel" && -e $t ]] || return 1
    pkgdir=${t%/"$rel"}; top=${pkgdir%/*}
    [[ -d $pkgdir && -e $top/.git ]] || return 1
    [[ $(readlink -f "$top") != "$(readlink -f "$repo")" ]] || return 1
    printf '%s %s' "$top" "${pkgdir##*/}"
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

# files stow skips, so neither do we look at them
skipped() { [[ $1 == README.md || ${1##*/} == .gitignore || $1 == *~ ]]; }
# in_manifest <dir>: succeed if <dir> is one of the manifest's repos
in_manifest() {
    local t r; t=$(readlink -f "$1")
    for r in "${R[@]}"; do [[ $(readlink -f "$r") == "$t" ]] && return 0; done
    return 1
}

# 2a. which manifest repo owns each target: the last one that ships it.
# Repos are listed general to specific, so a private overlay listed after
# the base overrides it file by file. Two packages of one repo shipping the
# same target is a mistake in that repo, and blocks.
blocked=0
declare -A owner=()     # rel -> "<repo index> <pkg>"
for i in "${!R[@]}"; do
    unset in_repo; declare -A in_repo=()   # rel -> pkg, within this repo
    for pkg in ${P[i]}; do
        [[ -d ${R[i]}/$pkg ]] || continue
        while IFS= read -r -d '' src; do
            rel=${src#"${R[i]}/$pkg"/}
            skipped "$rel" && continue
            if [[ -n ${in_repo[$rel]:-} ]]; then
                echo "CONFLICT $rel (in both ${in_repo[$rel]} and $pkg of ${R[i]/#"$HOME"/\~})"
                blocked=1
            fi
            in_repo[$rel]=$pkg
            owner[$rel]="$i $pkg"
        done < <(find "${R[i]}/$pkg" \( -type f -o -type l \) -print0)
    done
done

# 2b. classify every package file's target
declare -A unfolded=()
declare -a ignores=()   # per repo: newline-separated stow --ignore regexes
declare -a adopt_src=() adopt_dst=()
for i in "${!R[@]}"; do
    repo=${R[i]}
    ignores[i]=""
    # git state of package files: path relative to repo -> porcelain XY
    unset gitstate; declare -A gitstate=()
    if git -C "$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        while IFS= read -r -d '' entry; do
            xy=${entry:0:2}; path=${entry:3}
            gitstate[$path]=$xy
            [[ $xy == R* || $xy == C* ]] && IFS= read -r -d '' _   # rename source
        done < <(# shellcheck disable=SC2086
                 git -C "$repo" status --porcelain=v1 -z --untracked-files=all -- ${P[i]} 2>/dev/null)
    fi
    for pkg in ${P[i]}; do
        [[ -d $repo/$pkg ]] || { echo "MISSING-PACKAGE $repo/$pkg"; blocked=1; continue; }
        while IFS= read -r -d '' src; do
            rel=${src#"$repo/$pkg"/}
            skipped "$rel" && continue
            dst="$HOME/$rel"

            # a later manifest repo overrides this file: leave it to that one
            win=${owner[$rel]} wi=${win%% *} wpkg=${win#* }
            if (( wi != i )); then
                wfile="${R[wi]}/$wpkg/$rel"
                if cmp -s "$src" "$wfile"; then how=identical; else how=differs; fi
                echo "override $rel (${repo/#"$HOME"/\~}/$pkg by ${R[wi]/#"$HOME"/\~}/$wpkg, $how)"
                [[ $how == differs ]] && show_diff "$src" "$wfile" "${repo##*/}/$pkg/$rel" "${R[wi]##*/}/$wpkg/$rel"
                leave_alone "$rel"
                continue
            fi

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
                # ok; say so only if the repo copy is not committed
                case ${gitstate[$pkg/$rel]:-} in
                    '') ;;
                    '??')
                        echo "uncommitted $rel (untracked in ${repo/#"$HOME"/\~}/$pkg)" ;;
                    *)
                        echo "uncommitted $rel (modified in ${repo/#"$HOME"/\~}/$pkg)"
                        (( verbose )) && git -C "$repo" --no-pager diff \
                            --color="$( [[ -t 1 ]] && echo always || echo never )" \
                            HEAD -- "$pkg/$rel" | sed 's/^/    /' ;;
                esac
            elif [[ ! -e $dst && ! -L $dst ]]; then
                echo "new      $rel"
            elif other=$(stowed_from "$dst" "$rel" "$repo"); then
                otop=${other% *} opkg=${other##* }
                ofile="$otop/$opkg/$rel"
                if cmp -s "$src" "$ofile" 2>/dev/null ||
                   { [[ -d $src && -d $ofile ]] && diff -rq "$src" "$ofile" >/dev/null 2>&1; }; then
                    how=identical
                else
                    how=differs
                fi
                if in_manifest "$otop"; then
                    # linked from a manifest repo this one overrides: it is only
                    # a link into a repo, so swap it for ours
                    # (the override line from that repo already showed the diff)
                    echo "relink   $rel (was ${otop/#"$HOME"/\~}/$opkg, $how)"
                    [[ $mode == check ]] || act rm "$dst"
                    [[ $mode == dry ]] && leave_alone "$rel"
                else
                    # a repo outside the manifest owns this target; leave it be
                    echo "elsewhere $rel (managed by ${otop/#"$HOME"/\~}/$opkg, $how)"
                    [[ $how == differs ]] && show_diff "$src" "$ofile" "$pkg/$rel" "${otop##*/}/$opkg/$rel"
                    leave_alone "$rel"
                fi
            elif cmp -s "$src" "$dst"; then
                echo "same     $rel ($(describe "$dst"))"
                [[ $mode == check ]] || stash "$dst"
                [[ $mode == dry ]] && leave_alone "$rel"   # still there to simulate against
            elif (( adopt )) && [[ -f $dst && ! -L $dst && -f $src && ! -L $src ]] &&
                 git -C "$repo" ls-files --error-unmatch -- "$pkg/$rel" >/dev/null 2>&1 &&
                 [[ -z ${gitstate[$pkg/$rel]:-} ]]; then
                echo "ADOPT    $rel (file) into $pkg"
                show_diff "$src" "$dst" "$pkg/$rel" "${dst/#"$HOME"/\~}"
                adopt_src+=("$src"); adopt_dst+=("$dst")
                [[ $mode == dry ]] && leave_alone "$rel"
            else
                why=""
                if (( adopt )); then
                    if [[ -L $dst || ! -f $dst ]]; then why=" [not adoptable: not a regular file]"
                    elif [[ -L $src || ! -f $src ]]; then why=" [not adoptable: repo copy is not a regular file]"
                    else why=" [not adoptable: repo copy is untracked or has uncommitted changes]"
                    fi
                fi
                echo "DIFFERS  $rel ($(describe "$dst")) vs $pkg$why"
                show_diff "$src" "$dst" "$pkg/$rel" "${dst/#"$HOME"/\~}"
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

    # tmux plugins tpm installed that no @plugin line names any more. tpm
    # reads @plugin lines from tmux.conf and the files it sources; so do we.
    local tconf=${XDG_CONFIG_HOME:-$HOME/.config}/tmux named d
    if [[ -d $HOME/.tmux/plugins && -e $tconf/tmux.conf ]]; then
        named=$(cat "$tconf/tmux.conf" "$tconf"/conf.d/*.conf 2>/dev/null |
                awk '/^[ \t]*set(-option)? +-g +@plugin/ { gsub(/["\047]/, ""); print $4 }' |
                sed 's|#.*||; s|\.git$||; s|.*/||')
        for d in "$HOME"/.tmux/plugins/*/; do
            d=${d%/}; d=${d##*/}
            grep -qxF -- "$d" <<< "$named" ||
                echo "unused   ~/.tmux/plugins/$d: no @plugin line names it (tpm: prefix + alt-u removes it)"
        done
    fi
}
check_dependencies

if [[ $mode == check ]]; then
    if (( blocked )); then echo "check: DIFFERS/MISSING-PACKAGE/CONFLICT present; reconcile before --fix"; else echo "check: ok"; fi
    exit $blocked
fi
if (( blocked )); then
    echo "not stowing: reconcile DIFFERS/MISSING-PACKAGE/CONFLICT first" >&2
    exit 1
fi

# 3. stow
# ~/.ssh must be private; stow would create it with the default mode.
[[ -d $HOME/.ssh ]] || act mkdir -m 700 "$HOME/.ssh"
# --adopt: only now, with nothing blocking, so a $HOME file is never moved
# out of the way unless stow is about to link the adopted copy back in.
# Copy rather than move, so the repo file keeps its own mode; then the
# $HOME file goes to the backup like any replaced file.
for j in "${!adopt_src[@]}"; do
    act cp "${adopt_dst[j]}" "${adopt_src[j]}"
    stash "${adopt_dst[j]}"
done
for i in "${!R[@]}"; do
    args=(--no-folding --target "$HOME" --dir "${R[i]}" --stow)  # not --restow: its unstow scan of all of $HOME trips on absolute links (stow 2.3.1)
    [[ $mode == dry ]] && args+=(--simulate)
    # leave targets another repo owns (elsewhere) to that repo; stow matches
    # each regex against the whole target path, anchored at both ends
    while IFS= read -r re; do
        [[ -n $re ]] && args+=("--ignore=$re")
    done <<< "${ignores[i]}"
    # shellcheck disable=SC2086
    stow "${args[@]}" ${P[i]} || exit 1
done
[[ -d ${backup} ]] && echo "replaced files kept in $backup"
if (( ${#adopt_src[@]} )) && [[ $mode == dry ]]; then
    echo "would adopt ${#adopt_src[@]} file(s) into the repo"
elif (( ${#adopt_src[@]} )); then
    echo "adopted ${#adopt_src[@]} file(s) into the repo: review with 'git diff', commit what is wanted,"
    echo "  'git checkout -- <file>' to go back to the repo's version"
fi

# 4. git hooks: rerun this script after pulls that add, move or delete files
for repo in "${R[@]}"; do
    [[ -d $repo/.githooks ]] || continue
    current=$(git -C "$repo" config --get core.hooksPath || true)
    [[ $current == .githooks ]] && continue
    echo "hooks    ${repo/#"$HOME"/\~}: core.hooksPath .githooks (was: ${current:-unset})"
    act git -C "$repo" config core.hooksPath .githooks
done
echo "done"
