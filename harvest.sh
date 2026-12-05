#!/usr/bin/env bash
# Snapshot how this machine is set up, as raw material for rebuilding it.
#
#   harvest.sh [-o DIR] [--recover-cmake]
#
#   --recover-cmake  for each CMake-built prefix, reconstruct the cmake
#                    command line (recover-cmake-args.sh); slow: an LLVM
#                    tree takes several minutes
#
# Read-only; needs no root. Writes a dated inventory, by default to
#   ${XDG_STATE_HOME:-~/.local/state}/dotfiles/inventory/<host>/<time>/
# which is deliberately outside this (public) repo: it lists every repo in
# ~/src with its remotes, and greps shell history. Curated lists distilled
# from it are what belong in the repo. Copy it off the machine before a
# clean install.
#
# Layout of the output:
#   system.txt              os, kernel, host
#   apt/                    manual + installed packages, sources, keys, pins,
#                           install commands found in shell history
#   snap.txt flatpak.txt
#   managers/               pyenv, nvm, elan, rustup, cargo, ghcup, go, uv, pipx…
#   local/                  ~/install prefixes: build tree, source, configure
#                           line, stow links; stray binaries; other ~/.local links
#   src/repos.tsv           every git repo under ~/src and its state
#   src/at-risk.txt         repos with work that exists only on this machine
#   user/                   user services, cron, autostart, fonts
#   SUMMARY.txt

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
host=$(hostname -s)
out="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/inventory/$host/$(date +%Y%m%dT%H%M%S)"
recover_cmake=0
while (($#)); do
    case $1 in
        -o) out=$2; shift 2 ;;
        --recover-cmake) recover_cmake=1; shift ;;
        *) echo "usage: $0 [-o DIR] [--recover-cmake]" >&2; exit 2 ;;
    esac
done
src_root=${HARVEST_SRC:-$HOME/src}
bld_roots=("$HOME/bld" "$src_root")
install_root=${HARVEST_INSTALL:-$HOME/install}

mkdir -p "$out"/{apt/sources,apt/keys,managers,local/configure,src,user}
have() { command -v "$1" >/dev/null 2>&1; }
note() { printf '%s\n' "$*" >> "$out/SUMMARY.txt"; }
step() { printf '  %s\n' "$*" >&2; }
echo "harvesting into $out" >&2

# --- system --------------------------------------------------------------
step system
{
    echo "harvested: $(date -Is)"
    echo "host:      $host"
    echo "kernel:    $(uname -srm)"
    grep -E '^(PRETTY_NAME|VERSION_CODENAME)=' /etc/os-release
    echo "shell:     $SHELL"
} > "$out/system.txt"

# --- apt -----------------------------------------------------------------
step apt
if have apt-mark; then
    apt-mark showmanual > "$out/apt/manual.txt"
    # "pkg/suite version arch [installed,...]": the suite says which repo;
    # ",local]" means no configured repo carries it any more (cruft, or
    # something installed from a .deb by hand)
    apt list --installed 2>/dev/null | tail -n +2 > "$out/apt/installed.txt"
    grep ',local\]' "$out/apt/installed.txt" | cut -d/ -f1 > "$out/apt/no-repo.txt"
    # third-party origin of every installed package (not the Ubuntu archive)
    grep -vE '/(resolute|questing|plucky|oracular|noble|now)[-, ]' "$out/apt/installed.txt" \
        | grep -v ',local\]' > "$out/apt/third-party.txt"
fi
for f in /etc/apt/sources.list /etc/apt/sources.list.d/*; do
    [[ -f $f ]] || continue
    case $f in *.save|*.bak|*~|*.distUpgrade|*.dpkg-*) continue ;; esac
    cp "$f" "$out/apt/sources/"
done
[[ -d /etc/apt/preferences.d ]] && cp -r /etc/apt/preferences.d "$out/apt/preferences.d" 2>/dev/null
# keys: copy the non-Ubuntu ones (public keys), and record what each trusts
for k in /etc/apt/keyrings/* /usr/share/keyrings/* /etc/apt/trusted.gpg.d/*; do
    [[ -f $k ]] || continue
    case ${k##*/} in ubuntu-*|*~) continue ;; esac
    where=${k%/*}
    cp "$k" "$out/apt/keys/${where//\//_}__${k##*/}"
    printf '%s\n' "== $k$([[ $where == /etc/apt/trusted.gpg.d ]] && echo '   (trusted for EVERY source)')"
    gpg --show-keys --with-colons "$k" 2>/dev/null | awk -F: '$1=="fpr"{print "   fpr " $10} $1=="uid"{print "   uid " $10}' | sort -u
done > "$out/apt/keys.txt"
# which keys no enabled source names in Signed-By
grep -rhoE '(signed-by=|Signed-By: *)[^] ]+' "$out/apt/sources" 2>/dev/null \
    | sed -E 's/^(signed-by=|Signed-By: *)//' | sort -u > "$out/apt/keys-used.txt"
# install commands from shell history (zsh extended history: ": ts:0;cmd")
hist=()
for h in "$HOME/.zsh_history" "${ZDOTDIR:-$HOME/.config/zsh}/.zsh_history" "$HOME/.bash_history"; do
    [[ -f $h ]] && hist+=("$h")
done
for h in "${hist[@]}"; do
    grep -aE '(apt(-get)?|snap|flatpak|pipx|uv tool|cargo|go|npm|gem|ghcup|elan|rustup|pyenv) +(install|add)|dpkg -i|make install|ninja install|cmake --install|stow ' "$h" \
        | sed -E 's/^: ([0-9]+):[0-9]+;/\1\t/' \
        | while IFS= read -r line; do
              if [[ $line == [0-9]*$'\t'* ]]; then
                  printf '%s\t%s\n' "$(date -d "@${line%%$'\t'*}" +%F 2>/dev/null)" "${line#*$'\t'}"
              else
                  printf '?\t%s\n' "$line"
              fi
          done
done | sort -u > "$out/apt/history-installs.tsv"

# --- snap / flatpak ------------------------------------------------------
step snap/flatpak
have snap && snap list 2>/dev/null > "$out/snap.txt"
have flatpak && flatpak list --app --columns=application,origin,version 2>/dev/null > "$out/flatpak.txt"

# --- per-user toolchain managers -----------------------------------------
step managers
m=$out/managers
run() {  # run <file> <cmd...>: record a manager's state if it's there
    local f=$1; shift
    "$@" > "$m/$f" 2>&1 || echo "(exit $?)" >> "$m/$f"
}
pyenv_bin=$(command -v pyenv || echo "$HOME/.pyenv/bin/pyenv")
[[ -x $pyenv_bin ]] && run pyenv.txt "$pyenv_bin" versions
nvm_sh=${NVM_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/nvm}/nvm.sh
[[ -s $nvm_sh ]] && run nvm.txt bash -c ". '$nvm_sh'; nvm ls --no-colors; echo; for v in \$(nvm ls --no-colors --no-alias | grep -oE 'v[0-9.]+' | sort -u); do echo \"== \$v\"; nvm exec --silent \$v npm ls -g --depth=0 2>/dev/null; done"
have elan && run elan.txt elan toolchain list
have rustup && run rustup.txt rustup toolchain list
have cargo && run cargo.txt cargo install --list
have ghcup && run ghcup.txt ghcup list -c installed -r
have stack && run stack.txt stack --version
have go && run go.txt bash -c 'go version; ls "$(go env GOPATH)/bin" 2>/dev/null'
have uv && { run uv-tools.txt uv tool list; run uv-python.txt uv python list --only-installed; }
have pipx && run pipx.txt pipx list --short
have npm && run npm-global.txt npm ls -g --depth=0

# --- local builds --------------------------------------------------------
step "local builds (scanning build trees)"
l=$out/local
# Map install prefix -> top-level build tree, from config.status (autoconf)
# and CMakeCache.txt. Sub-builds (gcc's per-library dirs) name the same
# prefix; the shortest path is the top.
for r in "${bld_roots[@]}"; do
    [[ -d $r ]] || continue
    find "$r" -maxdepth 4 \( -name .git -o -name node_modules -o -name .venv \) -prune \
         -o \( -name config.status -o -name CMakeCache.txt -o -name GIT-PREFIX \) -print 2>/dev/null
done | while IFS= read -r f; do
    case $f in
        *CMakeCache.txt) p=$(grep -a '^CMAKE_INSTALL_PREFIX:' "$f" | cut -d= -f2-) ;;
        # git's in-tree 'make prefix=...' leaves the prefix last in GIT-PREFIX
        *GIT-PREFIX) p=$(sed -E 's/.*:([^:]*):[^:]*$/\1/' "$f" | head -1) ;;
        *) p=$(grep -a '^ac_cs_config=' "$f" | grep -o -- "--prefix=[^' ]*" | head -1); p=${p#--prefix=} ;;
    esac
    p=${p%/}
    [[ $p == "$install_root"/* ]] && printf '%s\t%s\t%s\n' "${p#"$install_root"/}" "${#f}" "$f"
done | sort -t$'\t' -k1,1 -k2,2n | awk -F'\t' '!seen[$1]++ {print $1 "\t" $3}' > "$l/build-trees.tsv"

{
    printf 'prefix\tlinks-in-~/.local\tbuild-tree\tsource\tremote\tcommit\n'
    for d in "$install_root"/*/; do
        name=$(basename "$d")
        links=$(find "$HOME/.local" -maxdepth 3 -type l -lname "*install/$name/*" 2>/dev/null | wc -l)
        cfg=$(awk -F'\t' -v n="$name" '$1==n {print $2}' "$l/build-trees.tsv")
        srcdir='' remote='' commit=''
        if [[ -n $cfg ]]; then
            case $cfg in
                *CMakeCache.txt)
                    # CMake keeps no command line. --recover-cmake rebuilds it
                    # by diffing against a fresh configure (minutes each);
                    # otherwise keep the whole cache, which is enough to do
                    # that later, as long as the source tree survives too.
                    srcdir=$(grep -a '^CMAKE_HOME_DIRECTORY:' "$cfg" | cut -d= -f2-)
                    cp "$cfg" "$l/configure/$name.CMakeCache.txt"
                    if ((recover_cmake)); then
                        step "  recovering cmake args for $name"
                        "$here/recover-cmake-args.sh" "${cfg%/*}" > "$l/configure/$name.txt" 2> "$l/configure/$name.recover.log"
                    fi ;;
                *GIT-PREFIX)
                    srcdir=${cfg%/*}
                    { echo "cd $srcdir"; echo "make prefix=${install_root}/$name all install"
                      echo "# build options:"; sed 's/^/#   /' "$srcdir/GIT-BUILD-OPTIONS" 2>/dev/null; } > "$l/configure/$name.txt" ;;
                *)
                    # config.log keeps the exact command, from the build dir
                    top=$(grep -a -m1 '^  \$ .*configure' "${cfg%/*}/config.log" 2>/dev/null | sed 's/^  \$ //')
                    [[ -n $top ]] || top="configure $(grep -a '^ac_cs_config=' "$cfg" | cut -d= -f2-)"
                    printf 'cd %s\n%s\n' "${cfg%/*}" "$top" > "$l/configure/$name.txt"
                    s=${top%% *}; s=${s%/configure}
                    [[ $s == configure ]] || srcdir=$(cd "${cfg%/*}" 2>/dev/null && cd "$s" 2>/dev/null && pwd) ;;
            esac
            if [[ -n $srcdir ]] && git -C "$srcdir" rev-parse --git-dir >/dev/null 2>&1; then
                remote=$(git -C "$srcdir" remote get-url origin 2>/dev/null || git -C "$srcdir" remote | head -1)
                commit=$(git -C "$srcdir" describe --tags --always 2>/dev/null)
            fi
        fi
        # what history says was typed: intent, including values equal to a
        # default, which no cache diff can show (but maybe not what ran last)
        name_re=${name//./\\.}
        ((${#hist[@]})) && grep -ahE "(cmake|configure|make)\b.*install/${name_re}/?([ \"']|$)" "${hist[@]}" \
            | sed -E 's/^: ([0-9]+):[0-9]+;/\1\t/' \
            | while IFS= read -r line; do
                  if [[ $line == [0-9]*$'\t'* ]]; then
                      printf '# %s\n%s\n' "$(date -d "@${line%%$'\t'*}" +%F 2>/dev/null)" "${line#*$'\t'}"
                  else
                      printf '# (undated)\n%s\n' "$line"
                  fi
              done > "$l/configure/$name.history.txt"
        [[ -s $l/configure/$name.history.txt ]] || rm -f "$l/configure/$name.history.txt"
        printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$links" "${cfg%/*}" "$srcdir" "$remote" "$commit"
    done
} > "$l/prefixes.tsv"

# what the stowed binaries report about themselves (the only record when the
# build tree is gone)
{
    for g in "$HOME"/.local/bin/gcc-[0-9]*; do
        [[ -x $g && $g != *-ar-* && $g != *-nm-* && $g != *-ranlib-* ]] || continue
        echo "== $(basename "$g")"; "$g" -v 2>&1 | grep -E '^(Configured with|gcc version)'
    done
    for e in "$install_root"/emacs-*/bin/emacs; do
        [[ -x $e ]] || continue
        echo "== $e"; "$e" -Q --batch --eval '(princ (format "%s\n%s\n" emacs-version system-configuration-options))' 2>/dev/null
    done
    for c in "$install_root"/*/bin/clang; do
        [[ -x $c ]] && { echo "== $c"; "$c" --version 2>/dev/null | head -1; }
    done
    for g in "$install_root"/git-*/bin/git; do
        [[ -x $g ]] && { echo "== $g"; "$g" version --build-options 2>/dev/null; }
    done
} > "$l/self-reported.txt"

# ~/.local/bin and /usr/local/bin: links not into ~/install, and stray files
{
    for f in "$HOME"/.local/bin/* /usr/local/bin/*; do
        [[ -e $f || -L $f ]] || continue
        if [[ -L $f ]]; then
            t=$(readlink "$f")
            [[ $t == *install/* ]] || printf 'link\t%s\t%s\n' "$f" "$t"
        else
            v=$(timeout 5 "$f" --version </dev/null 2>/dev/null | head -1)
            printf 'file\t%s\t%s\n' "$f" "${v:-?}"
        fi
    done
} > "$l/other-bin.tsv"

# --- ~/src ---------------------------------------------------------------
step "repos under $src_root"
s=$out/src
printf 'path\tkind\tbranch\tmodified\tuntracked\tunpushed\tstashes\tpyproject\tremotes\n' > "$s/repos.tsv"
: > "$s/at-risk.txt"
find "$src_root" -maxdepth 3 \( -name node_modules -o -name .venv \) -prune \
     -o \( -name .git -o \( -type d -name '*.git' \) \) -print 2>/dev/null | sort |
while IFS= read -r g; do
    if [[ ${g##*/} == .git ]]; then
        d=${g%/.git}; [[ -f $g ]] && kind=worktree || kind=repo
    else
        d=$g; [[ -f $d/HEAD ]] || continue; kind=bare
    fi
    rel=${d#"$src_root"/}
    G() { timeout 20 git -C "$d" "$@" 2>/dev/null; }
    remotes=$(G remote -v | awk '$3=="(fetch)"{printf "%s=%s ", $1, $2}')
    unpushed=$(G log --branches --not --remotes --oneline | wc -l)
    if [[ $kind == bare ]]; then
        branch=- dirty=- stashes=- untracked=-
    else
        branch=$(G symbolic-ref --short -q HEAD || echo detached)
        dirty=$(G status --porcelain --untracked-files=no | wc -l)
        untracked=$(G status --porcelain --untracked-files=normal | grep -c '^??')
        stashes=$(G stash list | wc -l)
    fi
    py=$([[ -f $d/pyproject.toml ]] && echo y || echo -)
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$rel" "$kind" "$branch" "$dirty" "$untracked" "$unpushed" "$stashes" "$py" "${remotes% }" >> "$s/repos.tsv"
    why=()
    [[ -z $remotes ]] && why+=("no remote")
    ((unpushed > 0)) && why+=("$unpushed unpushed")
    [[ $dirty != - ]] && ((dirty > 0)) && why+=("$dirty modified")
    [[ $untracked != - ]] && ((untracked > 0)) && why+=("$untracked untracked")
    [[ $stashes != - ]] && ((stashes > 0)) && why+=("$stashes stashed")
    ((${#why[@]})) && printf '%s\t%s\n' "$rel" "$(IFS=,; echo "${why[*]}")" >> "$s/at-risk.txt"
done
# plain directories in ~/src that aren't repos at all
find "$src_root" -mindepth 1 -maxdepth 1 -type d | while IFS= read -r d; do
    [[ -e $d/.git || -f $d/HEAD ]] || compgen -G "$d/*/.git" >/dev/null || compgen -G "$d/*.git" >/dev/null \
        || compgen -G "$d/*/*/.git" >/dev/null || echo "${d#"$src_root"/}"
done | sort > "$s/not-git.txt"

# --- user-level services, cron, fonts ------------------------------------
step "user services, fonts"
u=$out/user
have systemctl && systemctl --user list-unit-files --state=enabled --no-legend 2>/dev/null > "$u/systemd-user-enabled.txt"
crontab -l > "$u/crontab.txt" 2>/dev/null || rm -f "$u/crontab.txt"
ls "${XDG_CONFIG_HOME:-$HOME/.config}/autostart" > "$u/autostart.txt" 2>/dev/null
find "$HOME/.local/share/fonts" "$HOME/.fonts" -maxdepth 2 2>/dev/null | sed "s|^$HOME/||" > "$u/fonts.txt"

# --- summary -------------------------------------------------------------
count() { [[ -f $1 ]] && wc -l < "$1" | tr -d ' ' || echo 0; }
note "inventory of $host, $(date -Is)"
note ""
note "apt:    $(count "$out/apt/manual.txt") manual, $(count "$out/apt/installed.txt") installed, $(count "$out/apt/third-party.txt") from third-party repos, $(count "$out/apt/no-repo.txt") in no configured repo"
note "        $(count "$out/apt/history-installs.tsv") install commands found in shell history"
note "local:  $(($(count "$l/prefixes.tsv") - 1)) prefixes in ${install_root/#"$HOME"/\~}, $(awk -F'\t' 'NR>1 && $3!=""' "$l/prefixes.tsv" | wc -l) with a build tree found"
awk -F'\t' 'NR>1 && $3=="" {printf "        no build tree: %s\n", $1}' "$l/prefixes.tsv" >> "$out/SUMMARY.txt"
awk -F'\t' 'NR>1 && $2==0 {printf "        not stowed:    %s\n", $1}' "$l/prefixes.tsv" >> "$out/SUMMARY.txt"
note "src:    $(($(count "$s/repos.tsv") - 1)) repos, $(count "$s/at-risk.txt") with something only on this machine (src/at-risk.txt):"
for r in 'no remote' unpushed stashed modified untracked; do
    note "          $(grep -c "$r" "$s/at-risk.txt") $r"
done
note "        $(count "$s/not-git.txt") top-level dirs in ${src_root/#"$HOME"/\~} with no repo in them (src/not-git.txt)"
cat "$out/SUMMARY.txt"
