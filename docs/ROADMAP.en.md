# Provodnik roadmap

[English README](../README.en.md) · [Russian project plan](../ПЛАН-РАЗВИТИЯ.md)

**December 25, 2026 · [0.2.9 RC 2](https://github.com/rockot/provodnik-public/releases/tag/v0.2.9-rc.2) is available for testing.** The [notarized ZIP](https://github.com/rockot/provodnik-public/releases/download/v0.2.9-rc.2/Provodnik-0.2.9-macOS-arm64.zip) and [SHA256SUMS](https://github.com/rockot/provodnik-public/releases/download/v0.2.9-rc.2/SHA256SUMS) matched local copies byte for byte after anonymous download. Gatekeeper accepted build `ce820a6`. Stable 0.2.8 remains the default. [Release verification](iterations/0.2-11-results.md#как-проверили-опубликованный-предрелиз-029-rc-2) · [Why stage 51.2 closed at RC 2](iterations/0.2-11-results.md#почему-закрыли-этап-512-на-выпуске-rc-2)

**December 25, 2026 · [0.2.9 RC 1 is available for testing on another Mac](https://github.com/rockot/provodnik-public/releases/tag/v0.2.9-rc.1) (items 47 and 51).** The public ZIP includes the notarized app at `9c060b5`. Both anonymous downloads matched the local files. Gatekeeper, launch, CONTROL and SVC-01–07 passed on the build Mac. [SVC-12](iterations/0.2-11.md#как-проверить-svc-12-на-втором-mac) now has [user confirmation of launch and both Finder commands on a second Mac](iterations/0.2-11-results.md#что-подтвердили-на-втором-mac-в-svc-12). Stable 0.2.8 remains available.

**December 15, 2026 · [Provodnik 0.2.8 released](https://github.com/rockot/provodnik-public/releases/tag/v0.2.8) (item 28).** The pattern field and both filename columns remain visible when the pattern changes or a validation error appears. RENAME-01–06 and three regression suites passed. Both public downloads matched the local files byte for byte. The extracted Developer ID–signed app renamed a file and a folder, then undid and repeated the operation. [Release verification in Russian](iterations/0.2.8-release.md#что-проверили-после-публикации-на-github)

**December 15, 2026 · [Screenshots for issue #1](https://github.com/rockot/provodnik-public/issues/1).** The [English](../README.en.md#provodnik-screenshots) and [Russian](../README.md#как-выглядит-проводник) READMEs show five screenshots of [Provodnik 0.2.7](https://github.com/rockot/provodnik-public/releases/tag/v0.2.7) with fictional data. All five passed visual, text and metadata checks. The demo sets the batch rename preview width. The fix in 0.2.8 removes the need to set the width in the demo.

**[Release 0.2.7](https://github.com/rockot/provodnik-public/releases/tag/v0.2.7)** includes file dragging, sharing, pinned applications, advanced actions, sidebar locations, in-tab Trash and the long-name layout fix. The arm64 ZIP is signed with Developer ID Application. The app has not been notarized by Apple. On December 14, 2026, both public downloads matched the local files byte for byte. The extracted app passed both launch tests. [Release verification](iterations/0.2-10-name-width.md#проверка-опубликованного-релиза)

On December 11, 2026, the signed 0.2.6 candidate (`040bea3`) passed all 19 acceptance scenarios for items 2, 6, 9, 28 and 50, all three regression suites and the ZIP smoke test. The user verified two Option press-and-release cycles in the open menus for a pair of files and a sidebar folder. [Acceptance results](iterations/0.2-09-results.md)

**December 25, 2026 · [Open With build `ce820a6`](iterations/0.2-11-results.md#что-проверили-в-нотарифицированной-сборке-ce820a6) fixes file URL handling.** Apple accepted the submission. Gatekeeper, the extracted package smoke test, three regression suites and related menu checks passed on the first Mac. The repeat AppKit run was interrupted. Stage 51.2 closed at RC 2 with the remaining window tests skipped. Only RC 1 was tested on a second Mac. The public RC 1 download is unchanged.

## In what order will the next four features be developed?

**December 23, 2026 · The agreed order is 51 → 54 → 21 → 53.** Item 54 adds inline renaming in the file table and folder tree. The [acceptance plan](iterations/0.2-11a.md), [baseline report](iterations/0.2-11a-results.md) and [four development commands](../GOAL.md) are ready. Development of item 54 awaits a separate start after item 51. The target versions of items 21 and 53 have moved forward by one patch release.

Versions below are targets. Part 51.1 (two Services) is implemented in the signed 0.2.9 candidate (`9c060b5`), with 11 passes and one documented ChatGPT limitation. Part 51.1 is complete. Three regression suites, the advanced menu check and both Finder calls from the unpacked ZIP passed. Finder shows the file command in both its context menu and its Services menu on the test Mac. On December 19 the Codex chat in ChatGPT offered no direct Service for the ZIP link. The path supplied in the chat worked in TextEdit. On December 23, SVC-09 was accepted with this ChatGPT limitation. The Copy Path step no longer requires confirmation. OPENIN-02 passed in ChatGPT on build `3762a99`. [The Services registry check for that build](iterations/0.2-11-results.md#как-проверили-службы-macos-в-сборке-3762a99-этапа-512) also passed. Each Service points to the installed copy in Applications exactly once. On the second Mac, macOS stopped the first launch before notarization. The user subsequently confirmed launch and both Finder commands. For RC 1 the user accepted SVC-12 without additional system or build details from that Mac. The next ZIP still requires its own test. Items 21 and 53 await separate approval to start. The isolated [AppKit suite](../tests/planned/README.md) passed its control on 0.2.8. Its original 25 feature checks exposed the missing behavior.

**December 25, 2026 · Work on Open With (51.2) started at `c49a9fd`.** A user should be able to right-click a local file link in ChatGPT for Mac, choose Open With → Проводник and see the file selected in its parent folder. A ZIP must stay intact. Existing default applications must remain unchanged. The [ten additional checks](iterations/0.2-11.md#как-проверить-команду-открыть-с-помощью-в-chatgpt-и-finder) include a direct call from the actual ChatGPT menu, independently of Finder. If ChatGPT omits the app, that check fails. The baseline recorded the four default handlers and reproduced the missing command in ChatGPT.

| Priority and target version | What users will be able to do | Acceptance plan and baseline |
|---|---|---|
| 1. Item 51 · 0.2.9 | Reveal a file or open a folder through Services. Add Open With → Проводник for files in ChatGPT and Finder. | [22 cases](iterations/0.2-11.md) · [Results and planned checks](iterations/0.2-11-results.md) |
| 2. Item 54 · 0.2.10 | Click the selected name again after a pause to rename a file or folder in place. | [18 cases](iterations/0.2-11a.md) · [Baseline](iterations/0.2-11a-results.md) |
| 3. Item 21 · 0.2.11 | Save per-folder column layouts and sorting, fit widths, set defaults, apply to descendants and reset. | [14 cases](iterations/0.2-12.md) · [Results](iterations/0.2-12-results.md) |
| 4. Item 53 · 0.2.12 | Manage tabs from their context menus, restore the last 20 closed tabs and customize each tab. | [18 cases](iterations/0.2-13.md) · [Results](iterations/0.2-13-results.md) |

## Next work and acceptance

On December 14, 2026, the 0.2.7 layout fix passed the native sidebar, Name column and window resizing checks. The new cases measure the width of the text field on screen, including the point where a full name just fits. The locally signed build (`32429d5`) passed Developer ID and launch checks after extraction. [Corresponding source](https://github.com/rockot/provodnik-public/commit/3cf964abd89a0b81ba8fdce48961c2a057759993) · [Layout regression and signed ZIP](iterations/0.2-10-name-width.md)

1. **File dragging (48).** The automated acceptance and signed ZIP checks passed for the 0.2.3 candidate. The window suite covers moves within the table, both directions between the table and tree, moves between tree branches, and drops onto tabs. It also checks Undo, modifiers, name conflicts and a second volume. The physical trackpad retake remains a follow-up. [Scenarios and results](iterations/0.2-06.en.md)
2. **Share (1).** Implemented in the local 0.2.4 candidate. Opening the macOS share picker and pinning the installed Telegram Desktop were verified from the unpacked build. On macOS, Provodnik delivers file URLs through Launch Services. A local receiver verified exact filenames and contents from the sandboxed sender. The user confirmed that sharing via Telegram works on December 4, 2026. A separate restart with the pin and changes to system extension availability remain follow-ups. [Acceptance scenarios](iterations/0.2-07.md)
3. **Pinned application (8).** Verified in the signed 0.2.5 candidate. The eight window cases, regression suites and two real editor checks from the unpacked ZIP passed. [Acceptance results](iterations/0.2-08-results.md)
4. **Advanced actions (9).** Verified in 0.2.6. Show in Finder (2), Open in Terminal (6), Rename by Pattern (28) and Compare File Contents (50) are available through a submenu. Holding Option shows the applicable commands directly. Fifteen native window scenarios and four checks from the unpacked ZIP passed. [Acceptance results](iterations/0.2-09-results.md)

**Sidebar locations (49).** Quick Access contains Downloads, Documents, Desktop and pinned folders. Places includes Home, This Computer with its drives, available cloud folders, Network and Trash. Network lists mounted network volumes. Opening Trash shows its contents in the current tab. Dropping files onto Trash asks for confirmation and supports Undo. Full provider status and server connections remain in items 35–37. [Finder sidebar](https://support.apple.com/guide/mac-help/organize-your-files-in-the-finder-mchle9f0a1b2/mac) · [Drive for desktop](https://support.google.com/drive/answer/12178485)

Item 49 passed all 12 cases, its independent control, three regression suites and the signed ZIP smoke test in 0.2.7 (`7918e03`). Trash displays its files and folders in the current tab. One Undo restored both files and removed their rows. [Acceptance and regression](iterations/0.2-10.en.md) · [Results](iterations/0.2-10-results.md)

## Context menu

1. **Share** is implemented. The user confirmed sending files through Telegram Desktop. Retest the saved destination after restart and changes to system sharing extensions. [Share acceptance](iterations/0.2-07.md)
2. **Show in Finder** selects the original items, grouping them by parent folder. Verified in 0.2.6.
3. Add and remove **Finder color tags**, including tags for a mixed selection.
4. Apply existing **Finder text tags** and create new ones.
5. Set and clear **one-to-five-star ratings** with metadata that follows the item through file operations.
6. **Open in Terminal** opens one session in the working directory for the selection or list background. Verified in 0.2.6.
7. **Show Get Info in Finder** for the selected item, subject to sandbox support.
8. **Open in a pinned application** when it supports the selection. Verified in 0.2.5.
9. **Advanced actions** are available through the submenu and the Option key. Verified in 0.2.6.
10. **Customize the context menu**.

## Navigation, views, and search

11. Duplicate tabs and windows. Item 53 covers tab duplication and opening or moving one tab into another window. Duplicating an entire window is separate.
12. Save and restore named sets of tabs.
13. Add a dedicated Home shortcut.
14. Reorder pinned folders.
15. Show recently opened locations.
16. Expand symbolic links in the folder tree with access and cycle checks.
17. Autocomplete paths in the address field.
18. Show regular files in the tree.
19. Toggle filename extensions.
20. Add List, Icons, and Gallery views alongside the file table.
21. **Remember folder views.** Save column widths, order, visibility, sort key and direction locally. Share the view across tabs for the same folder and keep scroll position and selection independent. Keep separate settings for search and Trash. Support the additional view modes once item 20 is implemented.
22. Configure the tree and toolbar, including section order, visibility, row density, and button labels.
23. Add a persistent details pane with previews, permissions, and EXIF metadata.
24. Search with Spotlight by name, type, and date. Keep the existing directory scan for locations without an index.
25. Save and reopen named searches.
26. Play media in Gallery.
27. Recognize text in previews.

## File operations and archives

28. Batch rename with preview, collision checks and grouped Undo and Redo. Version 0.2.8 fixes the missing pattern field and preview columns. [Test results](iterations/0.2.8-release.md)
29. Keep a file shelf for collecting items from several folders before copying or moving them.
30. Apply one conflict decision to remaining file or folder conflicts in a batch.
31. Add a **Replace older items only** conflict option.
32. Browse ZIP archives as folders and preview or extract individual entries.
33. Support archive formats beyond ZIP.
34. Create documents from templates.

## Cloud and network

35. Show iCloud Drive and other provider locations, download status, and offline behavior.
36. Work reliably on SMB shares already mounted by macOS.
37. Connect to SMB shares and recover after a disconnect.
38. Evaluate SFTP connections.
39. Evaluate WebDAV connections.
40. Evaluate NFS connections.
41. Evaluate FTP and FTPS connections.
42. Evaluate S3 connections.

## Optional extensions

43. Git integration.
44. User-defined scripts.
45. A command-line interface.
46. Access to an iPhone.
47. **Developer ID signing and notarization.** Apple accepted 0.2.9 (`9c060b5`). We stapled the ticket to the app and verified the [repacked ZIP](iterations/0.2-11-results.md#какой-zip-передать-на-второй-mac-для-проверки-служб) with Gatekeeper and a launch test on December 25, 2026. The user confirmed that the app launched and both Finder commands worked on a second Mac. The published 0.2.8 release is unchanged.

## Dragging and sidebar locations

48. Implemented dragging between the file table, folder tree and tabs. Accepted for the 0.2.3 candidate using the AppKit and file-operation suites, a verified signed ZIP and green GitHub Actions. Physical trackpad acceptance across the routes and second volume is deferred. [Iteration results](iterations/0.2-06-results.md)
49. **Sidebar locations.** Released in 0.2.7 with special-folder icons and Trash directly under Places. [Scope and status](iterations/0.2-10-results.md)

## File comparison

50. Compare the contents of two regular files byte for byte. Verified in 0.2.6. [Acceptance results](iterations/0.2-09-results.md)

## macOS Services

51. **Show in Provodnik / Open in Provodnik.** Services are implemented in the [0.2.9 candidate](iterations/0.2-11-results.md). Both Services ship in the app. A local file is revealed in its parent. A folder opens to show its contents. A matching tab takes priority over creating a new one. [How to use the Services](USER-GUIDE.en.md#how-to-send-a-path-to-provodnik-from-another-app) RC 2 adds an alternate Open With handler for ZIP, TXT, PDF and PNG. Three regression suites passed. OPENIN-02 passed with a local ZIP in ChatGPT for Mac on the earlier `3762a99` build. Finder and the second Mac are tracked in the [51.2 report](iterations/0.2-11-results.md).

## Distribution and tab management

52. Reserved for a proposed DMG installer, outside the four approved iterations.
53. **Tab context menu.** Stage 53.1 covers actions on the clicked tab, including opening, duplicating, moving, refreshing, copying its path, Quick Access, Finder, Terminal and restoring up to 20 closed tabs. The only group close commands are Close Other Tabs and Close All Tabs. Stage 53.2 adds pinning, independent navigation locks, custom labels and colors. Mass closing preserves pinned tabs. Verify persistence after restart.

## How will users rename files and folders with the mouse?

54. **Rename in place.** Click the selected name again after a pause in the table or folder tree. Select the file name without its extension or the entire folder name. Return or a click outside saves the edit. Escape cancels it. Undo restores the previous name. Keep double-clicks, dragging and multiple selection working as before.

## How will visitors try and download Provodnik?

55. **Provodnik product page.** Planned on December 25, 2026, with [Miracle](https://manannikov-nikita.github.io/miracle/) as the reference for a dark landing page, tabbed demos and expandable release notes. Show the five existing screenshots with fictional data, then walk through finding photos, renaming them and undoing the change. Link to the stable macOS ZIP, checksum, installation steps, documentation, releases and issue tracker. Label prereleases separately. Check the keyboard controls, responsive layout, privacy and downloads. Keep both READMEs and the page in sync at release time. GitHub Pages is proposed for hosting. The four approved priorities stay unchanged. [Proposed layout and acceptance criteria](../ПЛАН-РАЗВИТИЯ.md#как-представить-проводник-на-странице-проекта)
