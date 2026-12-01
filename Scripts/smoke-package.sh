#!/bin/bash
set -euo pipefail
if [[ $# != 2 ]]; then
  printf '%s\n' 'Usage: smoke-package.sh ZIP SHA256SUMS' >&2
  exit 2
fi
"$(dirname "$0")/verify-package.sh" "$1" "$2"
tmp=$(mktemp -d -t provodnik-zip-smoke)
trap 'rm -rf -- "$tmp"' EXIT
ditto -x -k "$1" "$tmp"
app="$tmp/Проводник.app"
info="$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Print ProvodnikRevision' "$info"
"$app/Contents/MacOS/Provodnik" --package-smoke
