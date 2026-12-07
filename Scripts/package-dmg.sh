#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
app="$PWD/dist/YCapture.app"
plist="$app/Contents/Info.plist"

if [[ ! -f "$plist" ]]; then
    printf '%s\n' 'Build YCapture.app with Scripts/build-app.sh before packaging.' >&2
    exit 1
fi

version="$(plutil -extract CFBundleShortVersionString raw "$plist")"
architecture="$(lipo -archs "$app/Contents/MacOS/YCapture")"
filename="YCapture-${version}-${architecture// /-}.dmg"
output="$PWD/dist/$filename"
staging="$(mktemp -d "${TMPDIR:-/tmp}/ycapture-dmg.XXXXXX")"
trap 'rm -rf "$staging"' EXIT

ditto "$app" "$staging/YCapture.app"
ln -s /Applications "$staging/Applications"
hdiutil create -ov -format UDZO -volname "YCapture" -srcfolder "$staging" "$output" >&2
hdiutil verify "$output" >&2
printf '%s\n' "$output"
