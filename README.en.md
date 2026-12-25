# Provodnik for macOS

**[Download stable 0.2.8 for macOS](https://github.com/rockot/provodnik-public/releases/download/v0.2.8/Provodnik-0.2.8-macOS-arm64.zip)** · [Latest stable release](https://github.com/rockot/provodnik-public/releases/latest)

[Русский README](README.md) · [User guide](docs/USER-GUIDE.en.md) · [Build and test](docs/BUILDING.en.md)

Provodnik is a native file manager for Apple silicon Macs running macOS 13 Ventura or later. It has a Windows Explorer–inspired layout with a folder tree, a sortable file table, and tabs. The app interface is in Russian. The English guide includes the menu labels you will see in the app.

## How to open folders and reveal files from other apps in the 0.2.9 candidate

**To test the two Services in RC 1**, download the [notarized 0.2.9 RC 1 ZIP](https://github.com/rockot/provodnik-public/releases/download/v0.2.9-rc.1/Provodnik-0.2.9-macOS-arm64.zip) and [SHA256SUMS](https://github.com/rockot/provodnik-public/releases/download/v0.2.9-rc.1/SHA256SUMS) to an empty folder. Run `shasum -a 256 -c SHA256SUMS` there. If the result is `OK`, quit other copies, extract the app, drag it to Applications and open it there. This [prerelease](https://github.com/rockot/provodnik-public/releases/tag/v0.2.9-rc.1) uses revision `9c060b5`. [Finder Services testing is complete on two Macs](docs/iterations/0.2-11-results.md#что-подтвердили-на-втором-mac-в-svc-12). [Identify the public ZIP by its SHA-256](docs/iterations/0.2-11-results.md#какой-zip-передать-на-второй-mac-для-проверки-служб).

The 0.2.9 RC 1 prerelease includes two macOS Services. Stable 0.2.8 predates them. In Finder, right-click one file and choose **Показать в Проводнике** to reveal it without opening it. If the command is missing, keep the file selected and choose **Finder → Services → Показать в Проводнике**. For one folder, choose **Services → Открыть в Проводнике** to browse its contents. Provodnik reuses a matching tab or adds one. With RC 1 installed, in the tested ChatGPT for Mac conversation, the ZIP link offered Show in Finder and Copy Path. To use Finder, choose Show in Finder, keep the file selected, then choose Finder → Services → Показать в Проводнике. [Text paths and access prompts](docs/USER-GUIDE.en.md#how-to-send-a-path-to-provodnik-from-another-app) · [Acceptance log](docs/iterations/0.2-11-results.md)

### How to reveal a local file using Open With in the 51.2 build

In [candidate `ce820a6`](docs/iterations/0.2-11-results.md#что-проверили-в-нотарифицированной-сборке-ce820a6), choose **Open With → Проводник** for a single local ZIP, TXT, PDF or PNG if the source app offers the entry. Provodnik selects the file in its parent folder and leaves archives intact. The app preserves your default handlers. The public RC 1 download predates this feature. [The earlier `3762a99` build revealed a local ZIP directly from ChatGPT for Mac 26.1218.51550](docs/iterations/0.2-11-results.md#как-подтвердили-прямой-вызов-из-chatgpt-на-первом-mac). The updated candidate fixes file URL handling. ChatGPT and Finder checks on this build are pending.

## What changed in Provodnik 0.2.8

The Rename by Pattern dialog keeps the pattern field and both filename columns visible as you type. If the pattern is invalid, you can still see the original names. Correct it to see the new names and enable **Применить** (Apply).

Select several files, right-click the selection, and choose **Дополнительные команды → Переименовать по шаблону…**. Enter `Photo-{n:3}` to preview names such as `Photo-001.JPG` and `Photo-002.JPG`. Files keep their extensions. Press Esc to cancel before applying, or ⌘Z to undo the whole batch afterward.

[Release notes](https://github.com/rockot/provodnik-public/releases/tag/v0.2.8) · [Build and test](docs/BUILDING.en.md) · [Signed ZIP checks in Russian](docs/iterations/0.2.8-release.md)

## Provodnik screenshots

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

These screenshots show 0.2.7. The demo set the preview width for the batch rename screenshot. In 0.2.8, the app keeps the preview visible even when it displays a validation error.

## How to view long names and browse Places and Trash

- **Long names.** Widen the folder tree, the **Имя** (Name) column or the window. File and folder names expand as soon as they fit, even after scrolling through a nested folder. [Layout checks](docs/iterations/0.2-10-name-width.md)
- **Places.** The sidebar includes Home, This Computer, drives, available cloud folders, Network and Trash. Click **Корзина** (Trash) to see deleted files in the current tab. Finder supplies the list in the background. Allow macOS to grant access on first use. Drag files onto Trash and confirm to move them there. One Undo restores the whole group. [User guide](docs/USER-GUIDE.en.md#browse-folders) · [Acceptance results](docs/iterations/0.2-10-results.md)

## Install

1. For the stable version, download the 0.2.8 ZIP at the top. To verify it, place the ZIP and the checksum file in the same folder and run `shasum -a 256 -c SHA256SUMS`. [SHA256SUMS](https://github.com/rockot/provodnik-public/releases/download/v0.2.8/SHA256SUMS)
2. Unzip the app and drag `Проводник.app` into **Applications**. The published 0.2.8 release is signed with Developer ID Application. It has not been notarized by Apple. Follow Apple's instructions if macOS asks you to approve the first launch. [Apple's instructions](https://support.apple.com/en-us/102445)
3. Choose the folders or volumes the app can access. To grant access later, choose **Файл → Выбрать доступную папку…** (*File → Choose a folder to grant access*) or use the `⋯` menu.

## Everyday tasks

- Browse folders in tabs and windows, pin locations, search by name, and preview files with Quick Look.
- Copy, move, rename, and group files. Confirm deletion and undo supported file operations.
- Create ZIP archives, add files to existing ZIPs, or extract an archive into a new folder. Cancel extraction or undo the result with `⌘Z`.
- Open **Свойства** (*Properties*) with `⌘I`. Folder sizes are calculated in the background.
- Drag the divider to resize the tree or a column edge to resize that column. The app remembers the tree width and restores scroll position when switching tabs.

## Contribute

To build this release, use the [v0.2.8 source code](https://github.com/rockot/provodnik-public/tree/v0.2.8).

Fork the repository and open a pull request against `master`. [Contributor guide](CONTRIBUTING.md#english) · [English roadmap](docs/ROADMAP.en.md) · [MIT license](LICENSE)
