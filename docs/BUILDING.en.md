# Build, test, and package Provodnik

[English README](../README.en.md) · [Contributor guide](../CONTRIBUTING.md#english)

## Requirements

Use an Apple silicon Mac, Xcode Command Line Tools with Swift 5.9 or later, and Python 3.11 or later. Run the window tests in a macOS desktop session with WindowServer available. The app targets macOS 13.0 and uses Swift and AppKit.

## How to test Open With in the 51.2 build

Run `bash tests/planned/run.sh 51.2 "$app"` with the app built from this checkout. The harness checks the alternate Viewer types and exercises the application delegate with an isolated session. Run `Scripts/test-windows.sh --0.2-03` for the outgoing editor and loop checks. Verify Finder and ChatGPT separately using the [Open With acceptance steps](iterations/0.2-11.md#как-проверить-команду-открыть-с-помощью-в-chatgpt-и-finder). Compare the defaults for ZIP, TXT, PDF and PNG before installation and after use. The public RC 1 ZIP is the Services baseline. For 51.2, verify the [notarized `ce820a6` ZIP](iterations/0.2-11-results.md#что-проверили-в-нотарифицированной-сборке-ce820a6) and run both suites with the extracted app. Use the same ZIP for both Macs.

## How to test macOS Services in the 0.2.9 candidate

After building, run `bash tests/planned/run.sh 51 "build/release-0.2.9/Проводник.app"`. This checks the bundled declarations and exercises handlers in an isolated AppKit process. Verify actual Finder and TextEdit delivery in the unpacked signed app separately. Record the running binary path and revision to distinguish copies, then repeat both Finder calls on another Apple silicon Mac with the same ZIP. [Acceptance procedure](iterations/0.2-11.md)

If macOS blocks launch on the second Mac, record the exact stage and keep SVC-12 open. Report the macOS version, chip, checksum result, installed revision and the outcome of each Finder command. To check the installed revision, run `plutil -extract ProvodnikRevision raw /Applications/Проводник.app/Contents/Info.plist`. Run both Finder commands after verifying the installed copy. A successful smoke test on the build Mac covers only that Mac. [RC 1 acceptance and the scope of the second Mac check](iterations/0.2-11-results.md#что-подтвердили-на-втором-mac-в-svc-12)

To diagnose a launch warning, run `codesign --verify --strict "$app"`, `syspolicy_check distribution "$app"` (where available) and `spctl --assess --type execute --verbose=4 "$app"` against a fresh extraction. Record signature and distribution results separately. The [checks before notarization of 9c060b5](iterations/0.2-11-results.md#почему-gatekeeper-отклонил-кандидата-9c060b5-при-локальной-проверке) illustrate why signature verification alone cannot establish that the transferred app will open.

For the [notarized 0.2.9 RC 1 candidate](iterations/0.2-11-results.md#какой-zip-передать-на-второй-mac-для-проверки-служб), run `xcrun stapler validate "$app"` on the extracted app as well. Gatekeeper accepted the new copy as `Notarized Developer ID` on the build Mac. All three packages share a filename and revision. To reproduce the original 51.1 SVC-12 result, use the [public RC 1 ZIP](https://github.com/rockot/provodnik-public/releases/download/v0.2.9-rc.1/Provodnik-0.2.9-macOS-arm64.zip) and its [SHA256SUMS](https://github.com/rockot/provodnik-public/releases/download/v0.2.9-rc.1/SHA256SUMS). Run `shasum -a 256 -c SHA256SUMS` in the download folder before extracting the app. The public ZIP omits macOS metadata. All six files inside the app match the local copy with the Apple ticket byte for byte.

## Commands

Run these from the repository root.

```sh
Scripts/build.sh
zip=$(Scripts/package.sh)
sums="$(dirname "$zip")/SHA256SUMS"
Scripts/verify-package.sh "$zip" "$sums"
Scripts/test-engine.sh --volumes
Scripts/test-windows.sh
Scripts/test-supplemental.sh
Scripts/smoke-package.sh "$zip" "$sums"
```

- The engine suite mounts a temporary APFS disk image for cross-volume operations. It checks file changes on disk, undo and redo, and recovery after failures.
- The window suite opens native AppKit windows and checks menus, shortcuts, archive operations, properties, and layout against temporary fixtures.
- The supplemental suite exercises drag-and-drop handlers, cancellation, and controlled write failures.
- The package verifier checks the SHA-256 digest, signature, app icon, arm64 architecture, and minimum macOS version. The smoke test runs the app from a temporary extraction with isolated settings.
- To repeat PIN-09 and PIN-10, launch the unpacked executable with `--package-pinned-open <UUID>`. Reuse the same UUID across three launches. It creates six distinct TXT files and isolates test preferences. Use the normal menus, editor and application picker. [Acceptance steps](iterations/0.2-08.en.md)

For 0.2-09, launch the unpacked executable with `--package-pinned-open <fresh UUID> --advanced-fixture`. The app creates its test data inside the sandbox, checks the rename and comparison sheets, and prints their disk and UI results to stdout. After `READY`, use the open window for MENU-ALT-07 and MENU-ALT-08. The two TXT files are in a directory containing a space and an apostrophe. [Acceptance steps](iterations/0.2-09.md)

For 0.2-10, run `Scripts/test-windows.sh --places` for the control and eight native cases. The default window suite includes them. For the live ZIP cases, use Launch Services to start the extracted application with `open -n -a "/absolute/path/to/Проводник.app" --args --package-places <fresh UUID>`. This creates temporary fixtures and an independent preferences domain. It reuses folder permissions previously granted to the signed application. The test exercises a folder drop, Trash confirmation, the in-tab Trash table and nested folder, navigation history, Finder window state and one grouped Undo. It then leaves the window open for the real system locations. The console records successful navigation paths. [Acceptance](iterations/0.2-10.en.md) · [Results](iterations/0.2-10-results.md)

## Verify the published 0.2.8 package

Download the app ZIP and `SHA256SUMS` from [release 0.2.8](https://github.com/rockot/provodnik-public/releases/tag/v0.2.8). From the repository root, set `dir` to the folder containing both files and run the following command in a macOS desktop session.

```sh
Scripts/smoke-package.sh "$dir/Provodnik-0.2.8-macOS-arm64.zip" "$dir/SHA256SUMS"
```

The Developer ID signed app reports revision `3e997e8` and version `0.2.8`. The app has not been notarized. [Source for the signed app](https://github.com/rockot/provodnik-public/commit/3e997e8a7ba582fccc47c8cee676201e3438bffc) · [Release verification in Russian](iterations/0.2.8-release.md)

## How to check the batch rename preview in 0.2.8

Run `Scripts/test-windows.sh --advanced-menu` for RENAME-01 through RENAME-05. The tests measure the visible field and column widths and exercise invalid patterns, name collisions, rollback, undo and redo. To run RENAME-06 and COMPARE-05 from a fresh extraction, use the following commands.

```sh
tmp=$(mktemp -d)
ditto -x -k "$dir/Provodnik-0.2.8-macOS-arm64.zip" "$tmp"
"$tmp/Проводник.app/Contents/MacOS/Provodnik" --package-pinned-open "$(uuidgen)" --advanced-fixture
```

Look for `PASS · RENAME-06 layout`, `PASS · RENAME-06` and `PASS · COMPARE-05`. Once the app prints `READY`, quit the test window with ⌘Q. The checks use a separate profile and temporary files.

## Verify long names in 0.2.7

Run `Scripts/test-windows.sh --0.2-05-layout` to check navigation, resizing and restoration of the saved sidebar width. The default window suite includes LAYOUT-07 through LAYOUT-10.

For a visual check, extract the ZIP and run `./Проводник.app/Contents/MacOS/Provodnik --package-layout-minimum` from the extraction folder. Expand **Проект**, scroll to a nested folder, then widen the tree and the **Имя** column. The same names should become readable in both panes. The fixture uses temporary files and isolated preferences. [Test results](iterations/0.2-10-name-width.md)

## Build outputs

`Scripts/build.sh` and `Scripts/package.sh` read `VERSION`. The output directory is `build/release-X.Y.Z/` and contains `Проводник.app`, `Provodnik-X.Y.Z-macOS-arm64.zip`, and `SHA256SUMS`. Pass the same explicit output directory to both commands to build in a separate location. To override the version, set `PROVODNIK_VERSION` for both commands.

The `build` job in the **macOS** workflow runs the test suites, verifies and smoke-tests the package, and uploads a `Provodnik-X.Y.Z-macOS-arm64` artifact. Pull requests target the protected `master` branch. [GitHub Actions workflow](../.github/workflows/build.yml)
