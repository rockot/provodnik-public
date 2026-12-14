# Provodnik for macOS

**[Download for macOS · ZIP 0.2.2](https://github.com/rockot/provodnik-public/releases/download/v0.2.2/Provodnik-0.2.2-macOS-arm64.zip)** · [Latest release](https://github.com/rockot/provodnik-public/releases/latest)

[Русский README](README.md) · [User guide](docs/USER-GUIDE.en.md) · [Build and test](docs/BUILDING.en.md)

Provodnik is a native file manager for Apple silicon Macs running macOS 13 Ventura or later. It has a Windows Explorer–inspired layout with a folder tree, a sortable file table, and tabs. The app interface is in Russian. The English guide includes the menu labels you will see in the app.

## Install

1. Download the app ZIP using the link at the top. To verify it, place the ZIP and the checksum file in the same folder and run `shasum -a 256 -c SHA256SUMS`. [SHA256SUMS](https://github.com/rockot/provodnik-public/releases/download/v0.2.2/SHA256SUMS)
2. Unzip the app and drag `Проводник.app` into **Applications**. The build is ad hoc signed. Follow Apple's instructions if macOS asks you to approve the first launch. [Apple's instructions](https://support.apple.com/en-us/102445)
3. Choose the folders or volumes the app can access. To grant access later, choose **Файл → Выбрать доступную папку…** (*File → Choose a folder to grant access*) or use the `⋯` menu.

## Features in 0.2.2

- Browse folders in tabs and windows, pin locations, search by name, and preview files with Quick Look.
- Copy, move, rename, and group files. Confirm deletion and undo supported file operations.
- Create ZIP archives, add files to existing ZIPs, or extract an archive into a new folder. Cancel extraction or undo the result with `⌘Z`.
- Open **Свойства** (*Properties*) with `⌘I`. Folder sizes are calculated in the background.
- Widen the folder tree or the Name column to reveal long names. The app remembers the tree width and restores scroll position when switching tabs.

## Contribute

The 0.2.7 candidate adds role-specific sidebar icons and a **Places** section for Home, This Computer, drives, available cloud folders, Network and Trash. Click Trash to see deleted files and folders in the current tab. Finder supplies the list in the background. Allow the macOS automation request on first use. You can change this permission under System Settings → Privacy & Security → Automation. Dropping files on Trash asks for confirmation. One Undo restores the whole group. Run `Scripts/test-windows.sh --places` for the focused acceptance suite. [User guide](docs/USER-GUIDE.en.md#browse-folders) · [Acceptance results](docs/iterations/0.2-10-results.md)

Fork the repository and open a pull request against `master`. [Contributor guide](CONTRIBUTING.md#english) · [English roadmap](docs/ROADMAP.en.md) · [MIT license](LICENSE)
