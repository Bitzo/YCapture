#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
app="${YCAPTURE_APP_PATH:-$PWD/dist/YCapture.app}"
build_number="${YCAPTURE_BUILD_NUMBER:-2}"
if [[ -z "${YCAPTURE_BUILD_NUMBER:-}" && -f dist/.ycapture-build-number ]]; then
    build_number="$(cat dist/.ycapture-build-number)"
fi
if [[ ! "$build_number" =~ ^[1-9][0-9]*(\.[0-9]+)?$ ]]; then
    printf 'Invalid YCapture build number: %s\n' "$build_number" >&2
    exit 1
fi
arch="${YCAPTURE_ARCH:-$(uname -m)}"
case "$arch" in
    arm64|x86_64) ;;
    *)
        printf 'Unsupported YCapture architecture: %s (expected arm64 or x86_64)\n' "$arch" >&2
        exit 1
        ;;
esac

work="$(mktemp -d "${TMPDIR:-/tmp}/ycapture-build.XXXXXX")"
trap 'rm -rf "$work"' EXIT
module_cache="$PWD/.build/manifest-modules-$arch"
mkdir -p .build/manifest-modules "$module_cache" "$app/Contents/MacOS" "$app/Contents/Resources"
languages="Sources/YCapture/Languages"
resources="$app/Contents/Resources"
mkdir -p "$resources/Languages"
screen_capture_usage="$(plutil -extract screenCaptureUsageDescription raw -expect string "$languages/en.json")"
for dictionary in "$languages"/*.json; do
    filename="${dictionary##*/}"
    language="${filename%.json}"
    if [[ ! "$language" =~ ^[A-Za-z]{2,8}(-[A-Za-z0-9]{1,8})*$ ]]; then
        printf 'Invalid language code in %s\n' "$dictionary" >&2
        exit 1
    fi
    name="$(plutil -extract name raw -expect string "$dictionary")"
    keys="$(plutil -extract strings raw -expect dictionary "$dictionary")"
    if [[ ! "$name" =~ [^[:space:]] || -z "$keys" ]]; then
        printf 'Missing language name or translations in %s\n' "$dictionary" >&2
        exit 1
    fi
    mkdir -p "$work/Languages" "$work/$language.lproj"
    cp "$dictionary" "$work/Languages/$filename"
    usage="$(plutil -extract screenCaptureUsageDescription raw -expect string "$dictionary" 2>/dev/null || true)"
    info_strings="$work/$language.lproj/InfoPlist.strings"
    plutil -create binary1 "$info_strings"
    plutil -insert NSScreenCaptureUsageDescription -string "${usage:-$screen_capture_usage}" "$info_strings"
done
for previous in "$resources/Languages"/*.json; do
    [[ -f "$previous" ]] || continue
    filename="${previous##*/}"
    if [[ ! -f "$work/Languages/$filename" ]]; then
        obsolete="$resources/${filename%.json}.lproj"
        rm -f "$previous" "$obsolete/InfoPlist.strings"
        rmdir "$obsolete" 2>/dev/null || true
    fi
done
cp "$work/Languages/"*.json "$resources/Languages/"
for localized in "$work/"*.lproj; do
    destination="$resources/${localized##*/}"
    mkdir -p "$destination"
    cp "$localized/InfoPlist.strings" "$destination/"
done
swiftc -module-cache-path "$PWD/.build/manifest-modules" \
  Sources/YCapture/BrandMark.swift Scripts/draw-app-icon.swift -o "$work/draw-app-icon"
"$work/draw-app-icon" "$work/YCapture.iconset" "$app/Contents/Resources/YCapture.icns"
swiftc -O -parse-as-library -module-name YCapture \
  -module-cache-path "$module_cache" \
  -target "${arch}-apple-macosx14.0" \
  Sources/YCapture/*.swift -o "$app/Contents/MacOS/YCapture"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.yucap.local</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleName</key><string>YCapture</string>
  <key>CFBundleDisplayName</key><string>YCapture</string>
  <key>CFBundleIconFile</key><string>YCapture</string>
  <key>CFBundleExecutable</key><string>YCapture</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.8</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
plutil -insert CFBundleVersion -string "$build_number" "$app/Contents/Info.plist"
plutil -insert NSScreenCaptureUsageDescription -string "$screen_capture_usage" "$app/Contents/Info.plist"

sign_identity="${SIGN_IDENTITY:-}"
if [[ -z "$sign_identity" ]]; then
    local_identity="$(security find-identity -p codesigning 2>/dev/null | awk '/"YCaptureLocal"/ && !/CSSMERR_TP_CERT_EXPIRED/ { print $2; exit }')"
    sign_identity="${local_identity:--}"
fi

sign_args=(--force --sign "$sign_identity")
if [[ -n "${SIGN_KEYCHAIN:-}" ]]; then
    sign_args+=(--keychain "$SIGN_KEYCHAIN")
fi
codesign "${sign_args[@]}" "$app"
printf '%s\n' "$app"
