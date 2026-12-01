#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d -t provodnik-supplemental)
trap 'rm -rf -- "$tmp"' EXIT
fixture=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new)
sources=()
for source in Sources/*.swift; do
    if [[ "$source" != Sources/main.swift ]]; then sources+=("$source"); fi
done
. Scripts/zip-library.sh
build_zip_library "$tmp/zip" "$tmp/modules"
xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macosx13.0 \
  -module-cache-path "$tmp/modules" "${sources[@]}" tests/native/DropInfo.swift tests/native/SupplementalChecks.swift \
  -I "$tmp/zip" -L "$tmp/zip" -lZIPFoundation -o "$tmp/checks"
"$tmp/checks" "$fixture"
python3 tests/acceptance/stand.py check "$fixture" baseline
