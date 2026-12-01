#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

. Scripts/release-layout.sh
app="$output/Проводник.app"
codesign --verify --strict "$app"
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")" = "$version"
test "$(lipo -archs "$app/Contents/MacOS/Provodnik")" = arm64
test "$(/usr/libexec/PlistBuddy -c 'Print LSMinimumSystemVersion' "$app/Contents/Info.plist")" = 13.0
xcrun vtool -show-build "$app/Contents/MacOS/Provodnik" | awk '$1=="minos" && $2=="13.0" { found=1 } END { exit !found }'
ditto -c -k --keepParent "$app" "$output/$archive"
(cd "$output" && shasum -a 256 "$archive" > SHA256SUMS)
printf '%s\n' "$output/$archive"
