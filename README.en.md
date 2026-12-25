# Provodnik for macOS

**[Download stable 0.2.8 for macOS](https://github.com/rockot/provodnik-public/releases/download/v0.2.8/Provodnik-0.2.8-macOS-arm64.zip)** · [Latest stable release](https://github.com/rockot/provodnik-public/releases/latest)

[Русский README](README.md) · [User guide](docs/USER-GUIDE.en.md) · [Build and test](docs/BUILDING.en.md)

Provodnik is a native file manager for Apple silicon Macs running macOS 13 Ventura or later. It has a Windows Explorer–inspired layout with a folder tree, a sortable file table, and tabs. The app interface is in Russian. The English guide includes the menu labels you will see in the app.

## How to open folders and reveal files from other apps in the 0.2.9 candidate

**[Download the notarized 0.2.9 RC 2 ZIP](https://github.com/rockot/provodnik-public/releases/download/v0.2.9-rc.2/Provodnik-0.2.9-macOS-arm64.zip)** · [SHA256SUMS](https://github.com/rockot/provodnik-public/releases/download/v0.2.9-rc.2/SHA256SUMS) · [Prerelease notes](https://github.com/rockot/provodnik-public/releases/tag/v0.2.9-rc.2)

RC 2 (`ce820a6`) adds Open With and fixes file URL handling on Apple silicon Macs with macOS 13 or later. [RC 1](https://github.com/rockot/provodnik-public/releases/tag/v0.2.9-rc.1) introduced two Finder Services. The stable release is 0.2.8.

Both candidates use the same ZIP filename. Download the RC 2 ZIP and SHA256SUMS to an empty folder and run `shasum -a 256 -c SHA256SUMS` there. If it returns `OK`, quit other copies, extract the app, drag it to Applications and open it there.

- Select a file in Finder and choose **Services → Показать в Проводнике** to reveal it in its parent folder. This command may also appear in the context menu.
- Select a folder and choose **Services → Открыть в Проводнике** to see its contents.

Provodnik reuses a matching tab or adds one. [How to enable Services, send text paths and handle access prompts](docs/USER-GUIDE.en.md#how-to-send-a-path-to-provodnik-from-another-app)

### How to reveal a local file using Open With in the 51.2 build

Right-click a single local ZIP, TXT, PDF or PNG and choose **Open With → Проводник**. Provodnik selects the file in its folder, leaves archives intact and preserves your default apps. If the link menu only offers Show in Finder, use it and then run the file Service in Finder.

[An earlier build (`3762a99`) revealed a ZIP directly from ChatGPT for Mac](docs/iterations/0.2-11-results.md#как-подтвердили-прямой-вызов-из-chatgpt-на-первом-mac). [Remaining checks before a stable release](docs/iterations/0.2-11-results.md#что-проверили-в-нотарифицированной-сборке-ce820a6). On the [second Mac](docs/iterations/0.2-11.md#как-проверить-svc-12-на-втором-mac), check both Finder Services and use Open With on the downloaded ZIP. Both file actions should select just that archive without extracting it.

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
