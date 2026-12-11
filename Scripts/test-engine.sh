#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d -t provodnik-engine)
mount=
cleanup() {
  if [[ -n "$mount" ]]; then hdiutil detach "$mount" -quiet || true; fi
  rm -rf -- "$tmp"
}
trap cleanup EXIT
mkdir -p "$tmp/modules"
xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macosx13.0 \
  -module-cache-path "$tmp/modules" Sources/FileOperations.swift Sources/RenamePattern.swift tests/native/EngineChecks.swift -o "$tmp/engine"
if [[ "${1:-}" = "--volumes" ]]; then
  mount="$tmp/nested/mount"
  mkdir -p "$mount"
  hdiutil create -quiet -size 96m -fs APFS -volname 'Provodnik Test' "$tmp/target.dmg"
  hdiutil attach -quiet -nobrowse -mountpoint "$mount" "$tmp/target.dmg"
  "$tmp/engine" "$tmp" "$mount"
else
  "$tmp/engine" "$tmp"
fi
