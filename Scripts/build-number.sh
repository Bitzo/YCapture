# Shared by the local app and DMG builds. The caller holds the lock until success.
begin_local_build() {
    local bump_build=1 previous dmg name number
    if [[ $# -eq 1 && "${1:-}" == --no-bump-build ]]; then
        bump_build=0
    elif [[ $# -ne 0 && ( $# -ne 1 || "${1:-}" != --bump-build ) ]]; then
        printf 'Usage: %s [--no-bump-build | --bump-build]\n' "$0" >&2
        exit 2
    fi
    counter="$PWD/dist/.ycapture-build-number"
    lock="$PWD/dist/.ycapture-package.lock"
    mkdir -p "$PWD/dist"
    if ! mkdir "$lock" 2>/dev/null; then
        echo 'Another YCapture build is in progress.' >&2
        exit 1
    fi
    trap 'rmdir "$lock"' EXIT
    previous=2
    if [[ -f "$counter" ]]; then previous="$(cat "$counter")"; fi
    if [[ ! "$previous" =~ ^[1-9][0-9]*$ ]]; then
        printf 'Invalid YCapture build counter: %s\n' "$counter" >&2
        exit 1
    fi
    # Recover the latest number if the counter was lost after publishing a DMG.
    for dmg in "$PWD/dist"/YCapture-*-build*-*.dmg; do
        name="${dmg##*/}"
        if [[ "$name" =~ -build([1-9][0-9]*)- && -f "$dmg" ]]; then
            number="${BASH_REMATCH[1]}"
            if (( number > previous )); then previous="$number"; fi
        fi
    done
    build_number="$((previous + bump_build))"
}

save_local_build() {
    printf '%s\n' "$build_number" > "$lock/build-number"
    mv "$lock/build-number" "$counter"
}
