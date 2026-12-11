#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d -t provodnik-window)
mount=
cleanup() {
    if [[ -n "$mount" ]]; then hdiutil detach "$mount" -quiet || true; fi
    rm -rf -- "$tmp"
}
trap cleanup EXIT
mkdir -p "$tmp/modules"
# These focused runs create a fresh stand for each case after compilation.
if [[ "${1:-}" != "--drag-routes" && "${1:-}" != "--pinned-open-with" && "${1:-}" != "--advanced-menu" && "${1:-}" != "--places" ]]; then
    fixture=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new --large)
    iteration=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new --large)
    context=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new --large)
    creation=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new)
    layout=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new --large)
    properties=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new)
    extraction=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new)
    interrupted=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new)
fi
sources=()
for source in Sources/*.swift; do
    if [[ "$source" != Sources/main.swift ]]; then sources+=("$source"); fi
done
. Scripts/zip-library.sh
build_zip_library "$tmp/zip" "$tmp/modules"
xcrun --sdk macosx swiftc -g -swift-version 5 -target arm64-apple-macosx13.0 \
  -module-cache-path "$tmp/modules" "${sources[@]}" tests/native/WindowChecks.swift tests/native/IterationChecks.swift \
  tests/native/ContextChecks.swift tests/native/TabChecks.swift tests/native/DragRouteChecks.swift \
  tests/native/OpenWithChecks.swift tests/native/PinnedOpenWithChecks.swift tests/native/AdvancedMenuChecks.swift \
  tests/native/AdvancedFileChecks.swift tests/native/AdvancedWorkspaceProbe.swift tests/native/PlacesChecks.swift \
  tests/native/ZipChecks.swift tests/native/ZipCreationChecks.swift tests/native/LayoutChecks.swift \
  tests/native/PropertiesChecks.swift tests/native/ExtractionChecks.swift \
  -I "$tmp/zip" -L "$tmp/zip" -lZIPFoundation -o "$tmp/windows"
with_volume() {
    local fixture="$1" mode="$2" volume="$1/Тестовый том"
    mkdir "$volume"
    hdiutil create -quiet -size 96m -fs APFS -volname 'Provodnik Window Test' "$tmp/window-volume.dmg"
    hdiutil attach -quiet -nobrowse -mountpoint "$volume" "$tmp/window-volume.dmg"
    mount="$volume"
    "$tmp/windows" "$fixture" "$mode"
    hdiutil detach "$mount" -quiet
    mount=
    rm -- "$tmp/window-volume.dmg"
}
check_extraction() {
    python3 tests/acceptance/extraction.py create "$extraction"
    python3 tests/acceptance/extraction.py create "$interrupted"
    "$tmp/windows" "$extraction" --0.2-05-extraction
    local status=0
    "$tmp/windows" "$interrupted" --0.2-05-extraction-interrupt || status=$?
    test "$status" -eq 137
    "$tmp/windows" "$interrupted" --0.2-05-extraction-resume
}
check_drag_routes() {
    local drag_fixture route result=0
    for route in DND-01 DND-02 DND-03 DND-04 DND-05 DND-06 DND-07 DND-08 DND-09-10 DND-11 DND-12 DND-CONFLICT; do
        drag_fixture=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new)
        echo "$route"
        "$tmp/windows" "$drag_fixture" "$route" || result=1
    done
    test "$result" -eq 0
    drag_fixture=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new)
    with_volume "$drag_fixture" DND-VOLUME
}
check_pinned_open_with() {
    local pinned_fixture scenario result=0
    pinned_fixture=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new)
    "$tmp/windows" "$pinned_fixture" PIN-CONTROL || return 1
    for scenario in PIN-01 PIN-02 PIN-03 PIN-04 PIN-05 PIN-06 PIN-07 PIN-08; do
        pinned_fixture=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new)
        echo "$scenario"
        if "$tmp/windows" "$pinned_fixture" "$scenario"; then
            if [[ "$scenario" = PIN-07 ]]; then
                if "$tmp/windows" "$pinned_fixture" PIN-07-resume && "$tmp/windows" "$pinned_fixture" PIN-07-unpinned; then
                    echo "PASS · PIN-07"
                else
                    result=1
                fi
            fi
        else
            if [[ "$scenario" = PIN-07 ]]; then
                echo "SKIP · PIN-07-resume and PIN-07-unpinned (pin was not created)"
            fi
            result=1
        fi
    done
    return "$result"
}
check_advanced_menu() {
    local stand scenario result=0
    stand=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new)
    "$tmp/windows" "$stand" MENU-ALT-CONTROL || return 1
    for scenario in MENU-ALT-01 MENU-ALT-02 MENU-ALT-03 MENU-ALT-04 MENU-ALT-05 MENU-ALT-06 \
                    RENAME-01 RENAME-02 RENAME-03 RENAME-04 RENAME-05 \
                    COMPARE-01 COMPARE-02 COMPARE-03 COMPARE-04; do
        stand=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new)
        echo "$scenario"
        "$tmp/windows" "$stand" "$scenario" || result=1
    done
    return "$result"
}
check_places() {
    local stand scenario result=0
    stand=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new)
    "$tmp/windows" "$stand" PLACES-CONTROL || return 1
    for scenario in PLACES-01 PLACES-02 PLACES-03 PLACES-04 PLACES-05 PLACES-06 PLACES-07 PLACES-08; do
        stand=$(TMPDIR="$tmp" python3 tests/acceptance/stand.py new)
        echo "$scenario"
        "$tmp/windows" "$stand" "$scenario" || result=1
    done
    return "$result"
}
if [[ "${1:-}" = "--places" ]]; then
    check_places
    exit
elif [[ "${1:-}" = "--advanced-menu" ]]; then
    check_advanced_menu
    exit
elif [[ "${1:-}" = "--pinned-open-with" ]]; then
    check_pinned_open_with
    exit
elif [[ "${1:-}" = "--drag-routes" ]]; then
    check_drag_routes
elif [[ "${PROVODNIK_WINDOW_BACKTRACE:-}" = "1" ]]; then
    xcrun lldb --batch -o run -k 'bt all' -- "$tmp/windows" "$fixture"
elif [[ "${1:-}" = "--iteration" ]]; then
    with_volume "$iteration" --iteration
elif [[ "${1:-}" = "--0.2-02" ]]; then
    "$tmp/windows" "$creation" --0.2-02
elif [[ "${1:-}" = "--0.2-03" ]]; then
    with_volume "$context" --0.2-03
elif [[ "${1:-}" = "--0.2-05-layout" ]]; then
    "$tmp/windows" "$layout" --0.2-05-layout
    "$tmp/windows" "$layout" --0.2-05-layout-resume
elif [[ "${1:-}" = "--0.2-05-properties" ]]; then
    "$tmp/windows" "$properties" --0.2-05-properties
elif [[ "${1:-}" = "--0.2-05-extraction" ]]; then
    check_extraction
elif [[ "${1:-}" = "--0.2-05" ]]; then
    "$tmp/windows" "$layout" --0.2-05-layout
    "$tmp/windows" "$layout" --0.2-05-layout-resume
    "$tmp/windows" "$properties" --0.2-05-properties
    check_extraction
elif [[ "${1:-}" = "--open-with-system" ]]; then
    "$tmp/windows" "$context" --open-with-system
else
    "$tmp/windows" "$fixture"
    "$tmp/windows" "$fixture" --resume
    with_volume "$iteration" --iteration
    with_volume "$context" --0.2-03
    "$tmp/windows" "$creation" --0.2-02
    "$tmp/windows" "$layout" --0.2-05-layout
    "$tmp/windows" "$layout" --0.2-05-layout-resume
    "$tmp/windows" "$properties" --0.2-05-properties
    check_extraction
    check_drag_routes
    check_pinned_open_with
    check_advanced_menu
    check_places
fi
if [[ "${PROVODNIK_SYSTEM_OPEN_WITH:-0}" = "1" && "${1:-}" != "--open-with-system" ]]; then
    "$tmp/windows" "$context" --open-with-system
fi
