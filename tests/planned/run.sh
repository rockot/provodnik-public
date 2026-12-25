#!/bin/bash
# Opt-in acceptance checks. Keep unimplemented features out of the release test suite.
set -euo pipefail
cd "$(dirname "$0")/../.."
group=${1:-all}
case "$group" in
    51|51.2|54|21|53|53.1|53.2|control|all) ;;
    *) echo "Usage: bash tests/planned/run.sh [51|51.2|54|21|53|53.1|53.2|control|all] [path/to/Проводник.app]" >&2; exit 2 ;;
esac
app=${2:-build/release-$(cat VERSION)/Проводник.app}
info="$app/Contents/Info.plist"
if [[ "$group" = 51 || "$group" = 51.2 || "$group" = all ]]; then
    if [[ ! -r "$info" ]]; then
        echo "Missing Info.plist. Pass the .app for this revision as argument 2." >&2
        exit 2
    fi
    echo "Bundle metadata: $(plutil -extract CFBundleShortVersionString raw "$info") / $(plutil -extract ProvodnikRevision raw "$info")"
fi
tmp=$(mktemp -d -t provodnik-planned)
trap 'rm -rf -- "$tmp"' EXIT
sources=()
for source in Sources/*.swift; do
    if [[ "$source" != Sources/main.swift ]]; then sources+=("$source"); fi
done
. Scripts/zip-library.sh
build_zip_library "$tmp/zip" "$tmp/modules"
xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macosx13.0 \
    -module-cache-path "$tmp/modules" "${sources[@]}" tests/planned/*.swift \
    -I "$tmp/zip" -L "$tmp/zip" -lZIPFoundation -o "$tmp/checks"
python3 tests/planned/run.py "$tmp/checks" "$group" "$info"
