# Provodnik for macOS

[Русский README](README.md) · [User guide](docs/USER-GUIDE.en.md) · [Build and test](docs/BUILDING.en.md)

Provodnik is a native file manager for Apple silicon Macs running macOS 13 Ventura or later. It has a Windows Explorer–inspired layout with a folder tree, a sortable file table, and tabs. The app interface is in Russian. The English guide includes the menu labels you will see in the app.

## Install

1. Sign in to GitHub and open the **macOS** workflow. Click the title of a successful run for the `master` branch, then scroll down its **Summary** page to **Artifacts**. [Master branch builds](https://github.com/rockot/provodnik-public/actions/workflows/build.yml?query=branch%3Amaster)
2. Click `Provodnik-X.Y.Z-macOS-arm64` or its download icon. Extract the downloaded archive to get the app ZIP and `SHA256SUMS`. To verify the checksum, run `shasum -a 256 -c SHA256SUMS` from the directory with both files. Then extract the app ZIP. [GitHub artifact downloads](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts?tool=webui)
3. Drag `Проводник.app` into **Applications**, or launch it from the extracted folder. The build is ad hoc signed. Follow Apple's instructions if macOS asks you to approve the first launch. [Apple's instructions](https://support.apple.com/en-us/102445)
4. Choose the folders or volumes the app can access. To grant access later, choose **Файл → Выбрать доступную папку…** (*File → Choose a folder to grant access*) or use the `⋯` menu.

## Features in 0.2.2

- Browse folders in tabs and windows, pin locations, search by name, and preview files with Quick Look.
- Copy, move, rename, and group files. Confirm deletion and undo supported file operations.
- Create ZIP archives, add files to existing ZIPs, or extract an archive into a new folder. Cancel extraction or undo the result with `⌘Z`.
- Open **Свойства** (*Properties*) with `⌘I`. Folder sizes are calculated in the background.
- Resize the folder tree and the table columns. The app remembers the tree width and restores scroll position when switching tabs.

## Contribute

Fork the repository and open a pull request against `master`. [Contributor guide](CONTRIBUTING.md#english) · [English roadmap](docs/ROADMAP.en.md) · [MIT license](LICENSE)
