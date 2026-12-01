#!/bin/bash
set -euo pipefail
if [[ $# != 2 ]]; then
  printf '%s\n' 'Usage: verify-package.sh ZIP SHA256SUMS' >&2
  exit 2
fi
archive="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
checksum="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
name=$(basename "$archive")
expected=$(awk -v name="$name" '$2 == name { print $1 }' "$checksum")
actual=$(shasum -a 256 "$archive" | awk '{ print $1 }')
if [[ -z "$expected" || "$actual" != "$expected" ]]; then
  printf '%s\n' 'SHA-256 mismatch' >&2
  exit 1
fi
tmp=$(mktemp -d -t provodnik-package)
trap 'rm -rf -- "$tmp"' EXIT
ditto -x -k "$archive" "$tmp"
app="$tmp/Проводник.app"
binary="$app/Contents/MacOS/Provodnik"
test -x "$binary"
test "$(lipo -archs "$binary")" = arm64
test "$(/usr/libexec/PlistBuddy -c 'Print LSMinimumSystemVersion' "$app/Contents/Info.plist")" = 13.0
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
if [[ "$name" != "Provodnik-${version}-macOS-arm64.zip" ]]; then
    printf 'ZIP name does not match app version %s\n' "$version" >&2
    exit 1
fi
if [[ "$version" != 0.1.0 ]]; then
    icon=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIconFile' "$app/Contents/Info.plist")
    test "$icon" = Provodnik.icns
    iconutil -c iconset "$app/Contents/Resources/$icon" -o "$tmp/Provodnik.iconset"
    for size in 32 1024; do
        case "$size" in
            32) representation=icon_32x32.png ;;
            1024) representation=icon_512x512@2x.png ;;
        esac
        sips -g pixelWidth -g pixelHeight -g hasAlpha "$tmp/Provodnik.iconset/$representation" |
            awk -v size="$size" '
                /pixelWidth:/  { width = $2 }
                /pixelHeight:/ { height = $2 }
                /hasAlpha:/    { alpha = $2 }
                END { exit !(width == size && height == size && alpha == "yes") }
            '
    done
    printf 'PASS · App icon with alpha at 32 px and 1024 px\n'
fi
xcrun vtool -show-build "$binary" | awk '$1=="minos" && $2=="13.0" { found=1 } END { exit !found }'
codesign --verify --strict "$app"
codesign -d --xml --entitlements - "$app" > "$tmp/entitlements.plist"
for entitlement in app-sandbox files.user-selected.read-write files.bookmarks.app-scope; do
    test "$(/usr/libexec/PlistBuddy -c "Print com.apple.security.$entitlement" "$tmp/entitlements.plist")" = true
done
otool -L "$binary" | awk 'NR>1 && $1 !~ /^\/System\/Library\// && $1 !~ /^\/usr\/lib\// { invalid=1 } END { exit invalid }'
printf 'PASS · %s · %s\n' "$name" "$actual"
