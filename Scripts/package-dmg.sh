#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
source Scripts/build-number.sh
dist="$PWD/dist"
begin_local_build "$@"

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
    save_local_build
fi
printf '%s\n' "$output"
