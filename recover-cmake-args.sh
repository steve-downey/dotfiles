#!/usr/bin/env bash
# Reconstruct the cmake command line that configured a build tree.
#
#   recover-cmake-args.sh BUILD_DIR [MAX_PASSES]
#
# CMake keeps no record of its command line, and once a project declares a
# variable with option() or set(CACHE), the cache entry no longer says that
# the value came from -D. So: configure the same source again, from scratch,
# with the same cmake and generator, and diff the two caches. Every entry
# that differs was set by hand (directly, or through a -C cache file). Repeat
# with what has been recovered so far, because some variables only exist
# once others are set (LLVM_ENABLE_PROJECTS brings in clang's options), until
# nothing new turns up.
#
# Only configures, never builds. LLVM takes a minute or two per pass.
#
# Prints the reconstructed command on stdout. Entries that exist only in the
# original cache, and so could not be compared, are listed as comments
# afterwards: most come from features enabled above, but check them.

set -uo pipefail
export LC_ALL=C   # sort and join must agree on order

bld=$(cd "${1:?usage: $0 BUILD_DIR [MAX_PASSES]}" && pwd)
max_passes=${2:-4}
cache=$bld/CMakeCache.txt
[[ -f $cache ]] || { echo "no CMakeCache.txt in $bld" >&2; exit 1; }

get() { grep -a "^$1:" "$cache" | head -1 | cut -d= -f2-; }
src=$(get CMAKE_HOME_DIRECTORY)
gen=$(get CMAKE_GENERATOR)
cmake_bin=$(get CMAKE_COMMAND)
[[ -x $cmake_bin ]] || cmake_bin=$(command -v cmake)
[[ -d $src ]] || { echo "source dir $src is gone" >&2; exit 1; }

scratch=$(mktemp -d "${TMPDIR:-/tmp}/recover-cmake.XXXXXX")
cleanup() {
    [[ -n ${worktree:-} ]] && git -C "$src" worktree remove --force "$worktree" 2>/dev/null
    rm -rf "$scratch"
    git -C "$src" worktree prune 2>/dev/null
}
trap cleanup EXIT

# Compare against the source the build was made from, not whatever the
# checkout holds now: defaults drift between revisions, and a drifted
# default looks exactly like a hand-set value. LLVM records its revision in
# the build tree; for anything else, the current checkout is all there is.
rev=$(sed -nE 's/^#define LLVM_REVISION R"\((.*)\)"$/\1/p' "$bld/include/llvm/Support/VCSRevision.h" 2>/dev/null)
cfg_src=$src
src_top=$(git -C "$src" rev-parse --show-toplevel 2>/dev/null || echo "$src")
cfg_top=$src_top
if [[ -n $rev ]] && head=$(git -C "$src" rev-parse HEAD 2>/dev/null) && [[ $head != "$rev"* ]]; then
    if git -C "$src" cat-file -e "$rev^{commit}" 2>/dev/null; then
        cfg_top=$scratch/src
        worktree=$scratch/src
        echo "checking out the build's revision ${rev:0:12} (source is now at ${head:0:12})" >&2
        git -C "$src" worktree add --quiet --detach "$worktree" "$rev" >&2 || exit 1
        cfg_src=$worktree${src#"$src_top"}
    else
        echo "warning: built from $rev, which $src does not have; comparing against HEAD" >&2
    fi
fi

# NAME<TAB>VALUE for every user-facing entry: not INTERNAL or STATIC, and
# with the build dir's own path normalised so it compares equal.
entries() {  # entries CACHE BUILD_DIR_IN_IT SOURCE_TOP_IN_IT
    grep -aE '^[A-Za-z_][A-Za-z0-9_.+-]*:[A-Z]+=' "$1" \
        | grep -avE '^[^:]+:(INTERNAL|STATIC)=' \
        | grep -avE '^(CMAKE_INSTALL_PREFIX|CMAKE_COMMAND|CMAKE_CTEST_COMMAND|CMAKE_CPACK_COMMAND):' \
        | sed -E "s|$2|@BUILD@|g; s|$3|@TOP@|g; s/^([^:]+):[A-Z]+=/\1\t/" \
        | sort
}
entries "$cache" "$bld" "$src_top" > "$scratch/orig.tsv"

declare -A recovered=()
# entries CMake still marks as given on the command line are certain, even
# when a fresh configure can't produce them to compare against
while IFS= read -r k; do
    recovered[$k]=$(grep -a "^$k:" "$cache" | head -1 | cut -d= -f2- | sed "s|$bld|@BUILD@|g; s|$src_top|@TOP@|g")
done < <(grep -a -A1 '^//No help, variable specified on the command line' "$cache" \
             | grep -av '^//\|^--' | cut -d: -f1)
for ((pass = 1; pass <= max_passes; pass++)); do
    args=()
    for k in "${!recovered[@]}"; do
        v=${recovered[$k]//@BUILD@/$scratch/b}
        args+=("-D$k=${v//@TOP@/$cfg_top}")
    done
    rm -rf "$scratch/b"
    echo "pass $pass: configuring $src with ${#args[@]} recovered settings" >&2
    # from inside scratch: a relative path that slips through lands there
    (cd "$scratch" && exec "$cmake_bin" -S "$cfg_src" -B "$scratch/b" -G "$gen" "${args[@]}") > "$scratch/log.$pass" 2>&1 \
        || { echo "  configure FAILED (exit $?); later passes would compare a partial cache:" >&2
             grep -a -A8 'CMake Error' "$scratch/log.$pass" | head -30 >&2
             failed=1; }
    [[ -f $scratch/b/CMakeCache.txt ]] || { echo "  no cache produced:" >&2; tail -20 "$scratch/log.$pass" >&2; exit 1; }
    entries "$scratch/b/CMakeCache.txt" "$scratch/b" "$cfg_top" > "$scratch/fresh.tsv"

    new=0
    # in both, different value -> set by hand
    while IFS=$'\t' read -r k v; do
        [[ -n ${recovered[$k]+x} ]] && continue
        recovered[$k]=$v; new=$((new + 1))
    done < <(join -t$'\t' "$scratch/orig.tsv" "$scratch/fresh.tsv" | awk -F'\t' '$2 != $3 {print $1 "\t" $2}')
    echo "  $new new" >&2
    ((new)) || break
done
if ((${failed:-0})); then
    echo "  the result below is incomplete: a configure failed (see above)" >&2
fi

# in the original only: could not be compared
join -t$'\t' -v1 "$scratch/orig.tsv" "$scratch/fresh.tsv" > "$scratch/only-orig.tsv"

q() {  # quote a value for the shell only if it needs it
    local v=${1//@BUILD@/$bld}
    v=${v//@TOP@/$src_top}
    v=${v/#"$HOME"/\~}
    if [[ $v =~ ^[A-Za-z0-9_./~:=+,@%-]*$ ]]; then printf '%s' "$v"; else printf "'%s'" "${v//\'/\'\\\'\'}"; fi
}
tilde() { printf '%s' "${1/#"$HOME"/\~}"; }

echo "# recovered from $(tilde "$bld")/CMakeCache.txt on $(date +%F) by diffing against a fresh configure"
[[ -n $rev ]] && echo "# built from revision $rev (git -C $(tilde "$src") checkout $rev)"
if [[ $cfg_src != "$src" ]]; then
    echo "# compared against a fresh configure of that revision"
else
    echo "# compared against $(tilde "$src") as it is now ($(git -C "$src" describe --tags --always 2>/dev/null || echo 'not git')); if the build is older, drifted defaults show up here too"
fi
((${failed:-0})) && echo "# INCOMPLETE: a fresh configure failed, so settings that only exist after it may be missing"
echo "# a value equal to the project's default cannot show up; check shell history for what was meant"
printf '%s -S %s -B %s -G %s \\\n' "$(tilde "$cmake_bin")" "$(tilde "$src")" "$(tilde "$bld")" "$(q "$gen")"
printf '  -DCMAKE_INSTALL_PREFIX=%s' "$(q "$(get CMAKE_INSTALL_PREFIX)")"
# Entries that usually follow from others (the compiler choice, the
# enabled projects, the source version, what was found on the machine) go
# in a commented block: kept for reference, but not part of the command.
derived='^(CMAKE_(ADDR2LINE|AR|NM|DLLTOOL|LINKER|MT|OBJCOPY|OBJDUMP|RANLIB|READELF|STRIP|TAPI)|CMAKE_ASM_COMPILER.*|CMAKE_C(XX)?_COMPILER_(AR|RANLIB)|LLVM_TOOL_.*_BUILD|LLVM_EXTERNAL_.*_SOURCE_DIR|LLVM_ENABLE_PROJECTS_USED|LIBC_NAMESPACE|LLDB_TEST_.*|LLDB_PYTHON_.*|.*_FOUND|.*_VERSION|.*_EXECUTABLE|.*_DIR)$'
deriv=()
for k in $(printf '%s\n' "${!recovered[@]}" | sort); do
    if [[ $k =~ $derived ]]; then deriv+=("$k"); continue; fi
    printf ' \\\n  -D%s=%s' "$k" "$(q "${recovered[$k]}")"
done
echo
if ((${#deriv[@]})); then
    echo
    echo "# ${#deriv[@]} differ too, but probably follow from the settings above or the machine:"
    for k in "${deriv[@]}"; do echo "#   -D$k=$(q "${recovered[$k]}")"; done
fi
if [[ -s $scratch/only-orig.tsv ]]; then
    echo
    echo "# $(wc -l < "$scratch/only-orig.tsv") entries exist only in the original cache (could not be compared):"
    while IFS=$'\t' read -r k v; do echo "#   $k=$(q "$v")"; done < "$scratch/only-orig.tsv"
fi
