# Build, test, and package Provodnik

[English README](../README.en.md) · [Contributor guide](../CONTRIBUTING.md#english)

## Requirements

Use an Apple silicon Mac, Xcode Command Line Tools with Swift 5.9 or later, and Python 3.11 or later. Run the window tests in a macOS desktop session with WindowServer available. The app targets macOS 13.0 and uses Swift and AppKit.

## How to test Open With in the 51.2 build

Use [0.2.9 RC 2](https://github.com/rockot/provodnik-public/releases/tag/v0.2.9-rc.2) for the joint Services and Open With test on both Macs. Download the [notarized ZIP](https://github.com/rockot/provodnik-public/releases/download/v0.2.9-rc.2/Provodnik-0.2.9-macOS-arm64.zip) and [SHA256SUMS](https://github.com/rockot/provodnik-public/releases/download/v0.2.9-rc.2/SHA256SUMS) to an empty folder and run `shasum -a 256 -c SHA256SUMS` there. The filename matches RC 1. The expected RC 2 SHA-256 is `e1fd6c0fbfd16790c3f2397f257ee513af568901045ad625beb4fa0f895d0a3d`.

Extract the verified ZIP. Set `app` to the path of the extracted `Проводник.app`. Run `xcrun stapler validate "$app"` and verify that `plutil -extract ProvodnikRevision raw "$app/Contents/Info.plist"` prints `ce820a6`. The [first Mac package checks](iterations/0.2-11-results.md#что-проверили-в-нотарифицированной-сборке-ce820a6) passed. The follow-up AppKit run stopped during group 51, before group 51.2 started. [Stage 51.2 closed at RC 2](iterations/0.2-11-results.md#почему-закрыли-этап-512-на-выпуске-rc-2) with the remaining window tests skipped. Only RC 1 was tested on a second Mac. The steps below describe how to reproduce the planned checks.

From the matching source checkout, run `bash tests/planned/run.sh 51.2 "$app"`. The harness compiles the sources and reads app metadata from the extracted bundle. It checks the alternate Viewer types and exercises the application delegate in an isolated session. Run `Scripts/test-windows.sh --0.2-03` for the outgoing editor and loop checks. Compare the defaults for ZIP, TXT, PDF and PNG before installation and after use. Verify [Finder and ChatGPT separately](iterations/0.2-11.md#как-проверить-команду-открыть-с-помощью-в-chatgpt-и-finder). [OPENIN-02 in ChatGPT](iterations/0.2-11-results.md#как-подтвердили-прямой-вызов-из-chatgpt-на-первом-mac) was observed on the earlier `3762a99` build.

## How to test macOS Services in the 0.2.9 candidate

Run `bash tests/planned/run.sh 51 "$app"` with the same bundle. Verify actual Finder and TextEdit delivery in the installed copy. Record the running binary path and revision to distinguish copies. The [RC 1 result](iterations/0.2-11-results.md#что-подтвердили-на-втором-mac-в-svc-12) covers the two Services on `9c060b5`.

For [SVC-12 and OPENIN-10 on another Apple silicon Mac](iterations/0.2-11.md#как-проверить-svc-12-на-втором-mac), verify the same RC 2 ZIP. Quit other copies, extract the app, move it to Applications and launch it there. Confirm `ce820a6` with `plutil -extract ProvodnikRevision raw /Applications/Проводник.app/Contents/Info.plist`.

1. Select the ZIP in Finder and choose **Services → Показать в Проводнике**. Only the ZIP should be selected, with no extraction.
2. Select a folder and choose **Services → Открыть в Проводнике**. The right pane should list that folder’s contents.
3. Right-click the same ZIP in Finder and choose **Open With → Проводник**. Check the same single selection and intact archive.

Record the macOS version, chip, checksum result, installed revision and all three outcomes. If macOS blocks launch, record the exact stage and keep both checks open. To diagnose a warning, run `codesign --verify --strict "$app"`, `syspolicy_check distribution "$app"` where available and `spctl --assess --type execute --verbose=4 "$app"` against a fresh extraction. Record signature and distribution results separately.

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
