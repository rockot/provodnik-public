# Provodnik for macOS

**[Download for macOS · ZIP 0.2.7](https://github.com/rockot/provodnik-public/releases/download/v0.2.7/Provodnik-0.2.7-macOS-arm64.zip)** · [Latest release](https://github.com/rockot/provodnik-public/releases/latest)

[Русский README](README.md) · [User guide](docs/USER-GUIDE.en.md) · [Build and test](docs/BUILDING.en.md)

Provodnik is a native file manager for Apple silicon Macs running macOS 13 Ventura or later. It has a Windows Explorer–inspired layout with a folder tree, a sortable file table, and tabs. The app interface is in Russian. The English guide includes the menu labels you will see in the app.

## Provodnik 0.2.7 screenshots

The sample project is a fictional Festival of Lights. Click any screenshot to view it at full size.

<a href="docs/screenshots/overview.png"><img src="docs/screenshots/overview.png" alt="The main Provodnik window with three tabs, a folder tree, Places and the festival files"></a>

<table>
  <tr>
    <td width="50%" valign="top"><strong>Extra commands for two selected files</strong><br><a href="docs/screenshots/context-menu.png"><img src="docs/screenshots/context-menu.png" alt="Holding Option shows commands to reveal files in Finder, open Terminal, rename files and compare their contents"></a></td>
    <td width="50%" valign="top"><strong>File search in the active tab</strong><br><a href="docs/screenshots/search.png"><img src="docs/screenshots/search.png" alt="The Projects tab shows 11 filenames containing Афиша (poster) while two other tabs stay open"></a></td>
  </tr>
  <tr>
    <td width="50%" valign="top"><strong>Batch renaming for five photos</strong><br><a href="docs/screenshots/rename.png"><img src="docs/screenshots/rename.png" alt="A preview of five new filenames numbered 001 to 005 with the .jpg extension preserved"></a></td>
    <td width="50%" valign="top"><strong>Trash contents in the active tab</strong><br><a href="docs/screenshots/trash.png"><img src="docs/screenshots/trash.png" alt="Trash is selected in the sidebar and the right pane lists deleted folders and files from the sample project"></a></td>
  </tr>
</table>

The demo window uses a fixed preview width for the batch rename screenshot.

## What’s new in 0.2.7

[Release notes](https://github.com/rockot/provodnik-public/releases/tag/v0.2.7) · [Build and test](docs/BUILDING.en.md)

- **Long names.** Widen the folder tree, the **Имя** (Name) column or the window. File and folder names expand as soon as they fit, even after scrolling through a nested folder. [Layout checks](docs/iterations/0.2-10-name-width.md)
- **Places.** The sidebar includes Home, This Computer, drives, available cloud folders, Network and Trash. Click **Корзина** (Trash) to see deleted files in the current tab. Finder supplies the list in the background. Allow macOS to grant access on first use. Drag files onto Trash and confirm to move them there. One Undo restores the whole group. [User guide](docs/USER-GUIDE.en.md#browse-folders) · [Acceptance results](docs/iterations/0.2-10-results.md)

## Install

1. Download the app ZIP using the link at the top. To verify it, place the ZIP and the checksum file in the same folder and run `shasum -a 256 -c SHA256SUMS`. [SHA256SUMS](https://github.com/rockot/provodnik-public/releases/download/v0.2.7/SHA256SUMS)
2. Unzip the app and drag `Проводник.app` into **Applications**. The app is signed with Developer ID Application. It has not been notarized by Apple. Follow Apple's instructions if macOS asks you to approve the first launch. [Apple's instructions](https://support.apple.com/en-us/102445)
3. Choose the folders or volumes the app can access. To grant access later, choose **Файл → Выбрать доступную папку…** (*File → Choose a folder to grant access*) or use the `⋯` menu.

## Everyday tasks

- Browse folders in tabs and windows, pin locations, search by name, and preview files with Quick Look.
- Copy, move, rename, and group files. Confirm deletion and undo supported file operations.
- Create ZIP archives, add files to existing ZIPs, or extract an archive into a new folder. Cancel extraction or undo the result with `⌘Z`.
- Open **Свойства** (*Properties*) with `⌘I`. Folder sizes are calculated in the background.
- Drag the divider to resize the tree or a column edge to resize that column. The app remembers the tree width and restores scroll position when switching tabs.

## Contribute

To build the version shown in the screenshots, use the [v0.2.7 source code](https://github.com/rockot/provodnik-public/tree/v0.2.7).

Fork the repository and open a pull request against `master`. [Contributor guide](CONTRIBUTING.md#english) · [English roadmap](docs/ROADMAP.en.md) · [MIT license](LICENSE)
