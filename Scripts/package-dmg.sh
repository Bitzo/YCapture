#!/bin/bash
set -euo pipefail

bump_build=0
if [[ $# -eq 1 && "${1:-}" == --bump-build ]]; then
    bump_build=1
elif [[ $# -ne 0 ]]; then
    printf 'Usage: %s [--bump-build]\n' "$0" >&2
    exit 2
fi

cd "$(dirname "$0")/.."
dist="$PWD/dist"
counter="$dist/.ycapture-build-number"
lock="$dist/.ycapture-package.lock"
mkdir -p "$dist"
if ! mkdir "$lock" 2>/dev/null; then
    printf '%s\n' 'Another YCapture package is being generated in this checkout.' >&2
    exit 1
fi

staging=""
cleanup() {
    if [[ -n "$staging" ]]; then rm -rf "$staging"; fi
    rmdir "$lock"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
staging="$(mktemp -d "$dist/.ycapture-dmg.XXXXXX")"

if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    # Run 6 preceded the manual v0.3 build 12 update. Keep subsequent CI builds above it.
    build_number="$((GITHUB_RUN_NUMBER + 6))"
    if (( GITHUB_RUN_ATTEMPT > 1 )); then
        build_number="$build_number.$((GITHUB_RUN_ATTEMPT - 1))"
    fi
else
    previous=2
    if [[ -f "$counter" ]]; then previous="$(cat "$counter")"; fi
    if [[ ! "$previous" =~ ^[1-9][0-9]*$ ]]; then
        printf 'Invalid YCapture build counter: %s\n' "$counter" >&2
        exit 1
    fi
    # Recover the latest number if the counter was lost after publishing a DMG.
    for dmg in "$dist"/YCapture-*-build*-*.dmg; do
        name="${dmg##*/}"
        if [[ "$name" =~ -build([1-9][0-9]*)- && -f "$dmg" ]]; then
            number="${BASH_REMATCH[1]}"
            if (( number > previous )); then previous="$number"; fi
        fi
    done
    build_number="$((previous + bump_build))"
fi

payload="$staging/payload"
app="$payload/YCapture.app"
plist="$app/Contents/Info.plist"
YCAPTURE_APP_PATH="$app" YCAPTURE_BUILD_NUMBER="$build_number" ./Scripts/build-app.sh >&2
codesign --verify --strict "$app" >&2

version="$(plutil -extract CFBundleShortVersionString raw "$plist")"
if [[ -n "${YCAPTURE_RELEASE_TAG:-}" && "$YCAPTURE_RELEASE_TAG" != "v$version" ]]; then
    printf 'Tag %s does not match app version %s.\n' "$YCAPTURE_RELEASE_TAG" "$version" >&2
    exit 1
fi
architecture="$(lipo -archs "$app/Contents/MacOS/YCapture")"
if [[ -n "${YCAPTURE_ARCH:-}" && "$architecture" != "$YCAPTURE_ARCH" ]]; then
    printf 'Built binary architecture %s does not match requested %s.\n' "$architecture" "$YCAPTURE_ARCH" >&2
    exit 1
fi
filename="YCapture-${version}-build${build_number}-${architecture// /-}.dmg"
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    filename="YCapture-${version}-${architecture// /-}.dmg"
fi
output="$dist/$filename"

ln -s /Applications "$payload/Applications"
hdiutil create -format UDZO -volname "YCapture" -srcfolder "$payload" "$staging/$filename" >&2
hdiutil verify "$staging/$filename" >&2
mv "$staging/$filename" "$output"
if [[ "${GITHUB_ACTIONS:-}" != true ]]; then
    printf '%s\n' "$build_number" > "$staging/build-number"
    mv "$staging/build-number" "$counter"
fi
printf '%s\n' "$output"
