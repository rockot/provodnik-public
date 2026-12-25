# Provodnik user guide

[English README](../README.en.md) · [Русский README](../README.md)

## How to send a path to Provodnik from another app

The [0.2.9 RC 1 prerelease](https://github.com/rockot/provodnik-public/releases/tag/v0.2.9-rc.1) includes two macOS Services. Copy the app to Applications and launch it once. Both commands are built into the app and were tested on two Macs. You can [check them in Finder on another Mac](iterations/0.2-11.md#как-проверить-svc-12-на-втором-mac) without installing any extra tools. If a command is disabled, open System Settings → Keyboard → Keyboard Shortcuts → Services → Files and Folders. Enable the command and click Done. In TextEdit, use TextEdit → Services → Services Settings to reach the same list. Each host app controls its own context menu.

1. In Finder, right-click one file and choose **Показать в Проводнике**. You can also select the file and choose **Finder → Services → Показать в Проводнике** in the menu bar. Provodnik opens the parent folder and scrolls to the selected file. Choosing a ZIP leaves it intact.
2. Select a single folder and choose **Services → Открыть в Проводнике** to see its contents. Both commands look for a matching folder tab, starting in the active window. If necessary, they add a tab. Search results and Trash stay open.
3. If the link menu offers **Show in Finder**, select it. With that file still selected, choose **Finder → Services → Показать в Проводнике**. If the app offers **Copy Path** instead, paste the path into TextEdit. Select the full absolute path or a local `file://` URL and choose the matching command from TextEdit → Services. Web addresses, relative paths and multiple selections are unsupported.
4. If asked, select the indicated folder in the access panel. For a file, choose the containing folder. Cancel keeps the current tab and selection.

With RC 1 installed, in the tested Codex chat, the macOS menu bar identified the app as ChatGPT. Its Services menu reported no services for the ZIP link. The link menu offered both **Show in Finder** and **Copy Path**. Use either route in step 3. RC 1 registers the two Services.

### How to use Open With to select a file in the 51.2 candidate

Choose **Open With → Проводник** for one local ZIP, TXT, PDF or PNG when the host app offers it. Provodnik reveals the file in a matching tab or adds a tab for the parent directory. If prompted for permission, select that directory. A web link or a group of files is unsupported. Default apps stay unchanged. Inside Provodnik, use **Открыть с помощью** to choose an external viewer. In ChatGPT for Mac 26.1218.51550, right-click the local ZIP link and choose **Open With → Проводник**. [Build `3762a99` selected the ZIP without extracting it](iterations/0.2-11-results.md#как-подтвердили-прямой-вызов-из-chatgpt-на-первом-mac).

The [updated candidate `ce820a6`](iterations/0.2-11-results.md#что-проверили-в-нотарифицированной-сборке-ce820a6) rejects file URLs containing an encoded NUL. For a file named `Photo%00.zip`, paste its full path unchanged. In a file URL, the same filename is `Photo%2500.zip` because `%25` represents the percent sign.

### What if macOS stops the first launch of the 0.2.9 candidate?

For 0.2.9 (`9c060b5`), download the [ZIP with the Apple ticket attached to the app](https://github.com/rockot/provodnik-public/releases/download/v0.2.9-rc.1/Provodnik-0.2.9-macOS-arm64.zip) and [SHA256SUMS](https://github.com/rockot/provodnik-public/releases/download/v0.2.9-rc.1/SHA256SUMS) into an empty folder. Earlier archives have the same filename. Verify that the archive came from a trusted source. With the candidate ZIP and its matching `SHA256SUMS` in the same folder, run `shasum -a 256 -c SHA256SUMS` there. Run `shasum -a 256 Provodnik-0.2.9-macOS-arm64.zip` and compare the result with the [new archive’s checksum](iterations/0.2-11-results.md#какой-zip-передать-на-второй-mac-для-проверки-служб). If the checksum differs or the source is uncertain, stop. For a first-launch warning, follow [Apple’s guidance](https://support.apple.com/en-us/102445). Once the app opens from Applications, test both Finder commands above.

## Browse folders

Choose the folders or volumes to grant access when you first open the app. You can add more through **Файл → Выбрать доступную папку…** (*File → Choose a folder to grant access*) or the `⋯` menu. Grant access again when setting up the app on another Mac.

**Быстрый доступ** (Quick Access) includes Downloads, Documents, Desktop and your pins. In **Места** (Places), click Home or a cloud provider to open its actual folder. Click **Этот компьютер** (This Computer) to expand disks and granted locations. Click **Сеть** (Network) to see mounted network volumes. macOS can ask you to select the folder for access. Each location has an icon for its role.

Click **Корзина** (Trash) to list deleted items in the current tab. Double-click a folder to browse its contents and use Up, Back or Forward to navigate. Finder supplies the listing in the background. On the first click, allow macOS to let Проводник control Finder. To change your choice later, open System Settings → Privacy & Security → Automation, expand Проводник and toggle Finder. Dropping files on this row opens a confirmation sheet with the number of items. Escape cancels. After confirmation, press ⌘Z once to restore the entire group. Section headers and Network reject file drops. [Sidebar acceptance](iterations/0.2-10.en.md)

Click the arrow beside a folder to expand its branch. Click the folder name to open it. Right-click, two-finger click, or Control-click a folder for its context menu. **Открыть в новой вкладке** opens it in a background tab. Use `+` or `⌘T` to open an active tab.

Drag the divider between the tree and the file table to resize the panes. Drag a column edge to resize it. Click a heading to sort. Opening a folder shows its first row. Switching tabs restores each tab's scroll position.

An ellipsis in a long name means it needs more space. Widen the tree on the left or drag the right edge of **Имя** (Name) in the table. The visible rows expand immediately, including nested folders after you scroll. Resizing keeps your selection and current folder. [Layout checks](iterations/0.2-10-name-width.md)

## Keyboard shortcuts

| Action | Shortcut |
|---|---|
| New window, new tab, close tab | `⌘N`, `⌘T`, `⌘W` |
| Previous and next tab | `Ctrl+Shift+Tab`, `Ctrl+Tab` |
| Back, forward, parent folder | `⌘[`, `⌘]`, `⌘↑` |
| Search by name in the current folder and its subfolders, enter a path | `⌘F`, `⌘⇧G` |
| Open selection, Quick Look | `Return` or `⌘O`, `Space` |
| Select all, clear selection | `⌘A`, `⌘⌥A` |
| Copy, cut, paste | `⌘C`, `⌘X`, `⌘V` |
| Move copied files into the current folder | `⌘C`, then `⌘⌥V` at the destination |
| Copy path, duplicate | `⌘⌥C`, `⌘D` |
| New folder, empty file | `⌘⇧N`, `⌘⌥N` |
| Rename, show hidden items | `F2` or `⌘Return`, `⌘.` |
| Undo, redo | `⌘Z`, `⌘⇧Z` |
| Move to Trash, permanently delete | `⌫` or `Fn+⌫`, `⌘⌫` |
| Properties | `⌘I` |

## File operations

- **Drag files and folders (0.2.3 candidate).** Drag files from the table onto a folder in the table or tree, or onto a tab. Drag ordinary folders from the tree into another branch or into the table. Hover to expand a collapsed folder. The highlighted row and status line show the destination and operation. The default is move on one volume and copy across volumes. While dragging, Option copies, Command moves, and Control creates a symbolic link. Command-Z undoes the transfer as one operation. [Acceptance scenarios](iterations/0.2-06.en.md)
- **Move to Trash.** Select the items, press `⌫`, and confirm. The dialog shows the number of items. `⌘Z` restores the group. **Permanent deletion.** `⌘⌫` opens a separate confirmation and removes the items immediately after confirmation. Escape and Return choose **Отмена** (*Cancel*) in both dialogs. When an address, search, or rename field has focus, deletion keys edit text.
- **Paste into a folder.** Right-click a folder and choose **Вставить в эту папку** to paste copied or cut objects into it. `⌘X` marks objects for a move. The files stay in place until you paste them. Escape clears a pending cut.
- **Open with.** Choose **Открыть с помощью** to pick an app compatible with the selection. **Другое приложение…** lets you select an `.app` manually.
- **Pinned editor.** Choose **Открыть с помощью → Закрепить приложение…** (*Open With → Pin Application*). Use **Открыть в ‹app›** in the file context menu or the File menu to open the entire compatible selection in one step. The pin applies to every tab and window and survives restart. Choose another compatible editor to replace it, or use **Открепить ‹app›** to clear it. The system default and sharing preferences are independent.
- **Share (0.2.4 candidate).** Choose **Поделиться… → Системное меню macOS** (*Share → macOS Share menu*) from the context menu or the File menu. The system lists sharing services for the original selection. Choose **Edit Extensions** there to adjust system services.
- **Share with Telegram Desktop.** In the File menu, choose **Настроить способы отправки… → Добавить приложение…** (*Configure sharing → Add application*) and select Telegram Desktop. The pinned **Telegram Desktop** action accepts one or more regular files. Choose a chat and confirm sending in Telegram. Use the same settings to remove the pin.
- **Create a ZIP.** Choose **Создать ZIP**. A single item is archived immediately. For a group, the app asks for the archive name. The archive is created in the open folder.
- **Update or extract a ZIP.** Choose **Добавить в ZIP…** to select an existing ZIP, or drop files onto a ZIP row. Choose **Извлечь всё…** for a single ZIP and confirm the suggested folder beside the archive or choose another destination. The source ZIP remains intact. A name conflict gets a numbered suffix when extracting. **Остановить** cancels extraction and removes the partial output. `⌘Z` undoes a completed archive operation. `⌘⇧Z` redoes it.
- **Inspect properties.** Select **Свойства** or press `⌘I`. For a group, the panel shows the selection count and combined logical size. Folder size is calculated in the background, including hidden files. The app counts files without following symbolic links.

## Advanced actions

Right-click or Control-click and open **Дополнительные команды**. Hold Option to bring applicable actions into the main context menu. Clicking a selected row targets the whole selection.

- **Показать в Finder** selects the original items, grouped by parent folder.
- **Открыть в Терминале** opens one Terminal session for a folder, the common parent of selected files, or the current folder when invoked on the list background.
- **Переименовать по шаблону…** (Rename by Pattern) works with two or more files or folders. Compare **Исходное имя** (Original name) with **Новое имя** (New name) as you type. Use `{name}` for the original stem, `{n}` for the row number and `{n:3}` for three digits. For example, `Photo-{n:3}` turns the first JPG into `Photo-001.JPG`. Files keep their last extension. If a name is taken or a pattern is invalid, the original names and the warning stay visible. Correct the pattern, then click **Применить** (Apply), or press Esc to cancel. ⌘Z undoes the entire group and ⇧⌘Z repeats it.
- **Сравнить содержимое файлов** compares two regular files in the background. The result identifies both paths, including for search results with identical names.
