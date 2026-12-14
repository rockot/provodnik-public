# Provodnik roadmap

[English README](../README.en.md) · [Russian project plan](../ПЛАН-РАЗВИТИЯ.md)

This list covers the work remaining after the verified 0.2.2 build. The first group is items 48, 1, 8 and 9, in that order. The second group adds sidebar locations as item 49. Iteration 0.2-09 combines item 9 with items 2, 6, 28 and 50.

On December 11, 2026, the signed 0.2.6 candidate (`040bea3`) passed all 19 acceptance scenarios for items 2, 6, 9, 28 and 50, all three regression suites and the ZIP smoke test. The user verified two Option press-and-release cycles in the open menus for a pair of files and a sidebar folder. The last public release recorded on December 10 was 0.2.2. [Acceptance results](iterations/0.2-09-results.md) · [Public release](https://github.com/rockot/provodnik-public/releases/tag/v0.2.2)

The next proposed item is **51, macOS Services for showing a file or opening a folder in Provodnik**. [Iteration plan](iterations/0.2-11.md)

## Next work and acceptance

On December 14, 2026, the 0.2.7 layout fix passed the native sidebar, Name column and window resizing checks. The new cases measure the width of the text field on screen, including the point where a full name just fits. The Developer ID signed candidate (`32429d5`) passed signature and launch checks after extraction from the ZIP. [Layout regression and signed ZIP](iterations/0.2-10-name-width.md)

1. **File dragging (48).** The automated acceptance and signed ZIP checks passed for the 0.2.3 candidate. The window suite covers moves within the table, both directions between the table and tree, moves between tree branches, and drops onto tabs. It also checks Undo, modifiers, name conflicts and a second volume. The physical trackpad retake remains a follow-up. [Scenarios and results](iterations/0.2-06.en.md)
2. **Share (1).** Implemented in the local 0.2.4 candidate. Opening the macOS share picker and pinning the installed Telegram Desktop were verified from the unpacked build. On macOS, Provodnik delivers file URLs through Launch Services. A local receiver verified exact filenames and contents from the sandboxed sender. The user confirmed that sharing via Telegram works on December 4, 2026. A separate restart with the pin and changes to system extension availability remain follow-ups. [Acceptance scenarios](iterations/0.2-07.md)
3. **Pinned application (8).** Verified in the signed 0.2.5 candidate. The eight window cases, regression suites and two real editor checks from the unpacked ZIP passed. [Acceptance results](iterations/0.2-08-results.md)
4. **Advanced actions (9).** Verified in 0.2.6. Show in Finder (2), Open in Terminal (6), Rename by Pattern (28) and Compare File Contents (50) are available through a submenu. Holding Option shows the applicable commands directly. Fifteen native window scenarios and four checks from the unpacked ZIP passed. [Acceptance results](iterations/0.2-09-results.md)

**Second group (49).** Add Downloads, Documents and Desktop alongside user pins. Locations include Home, the current Mac, its startup disk, mounted volumes and available iCloud Drive and Google Drive folders. Network lists mounted network volumes. Trash opens the system Trash and uses the existing confirmation and Undo on drop. Verify the paths for local Desktop and Documents folders and a single connected Google Drive account. Check folder expansion, a test-file drop onto a valid folder, an absent provider, a newly mounted volume, an empty Network list, and confirming or cancelling a drop onto Trash. Full provider status and server connections remain in items 35–37. [Finder sidebar](https://support.apple.com/guide/mac-help/organize-your-files-in-the-finder-mchle9f0a1b2/mac) · [Drive for desktop](https://support.google.com/drive/answer/12178485)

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

11. Duplicate tabs and windows.
12. Save and restore named sets of tabs.
13. Add a dedicated Home shortcut.
14. Reorder pinned folders.
15. Show recently opened locations.
16. Expand symbolic links in the folder tree with access and cycle checks.
17. Autocomplete paths in the address field.
18. Show regular files in the tree.
19. Toggle filename extensions.
20. Add List, Icons, and Gallery views alongside the file table.
21. Save view, sorting, and size settings per folder.
22. Configure the tree and toolbar, including section order, visibility, row density, and button labels.
23. Add a persistent details pane with previews, permissions, and EXIF metadata.
24. Search with Spotlight by name, type, and date. Keep the existing directory scan for locations without an index.
25. Save and reopen named searches.
26. Play media in Gallery.
27. Recognize text in previews.

## File operations and archives

28. Batch rename with preview, collision checks and grouped Undo and Redo. Verified in 0.2.6.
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
47. **Developer ID signing** was verified on the 0.2.5 candidate. Notarization is deferred. [Signing and ZIP checks](iterations/0.2-08-results.md)

## Dragging and sidebar locations

48. Implemented dragging between the file table, folder tree and tabs. Accepted for the 0.2.3 candidate using the AppKit and file-operation suites, a verified signed ZIP and green GitHub Actions. Physical trackpad acceptance across the routes and second volume is deferred. [Iteration results](iterations/0.2-06-results.md)
49. **Sidebar locations.** Verified in signed candidate 0.2.7 with special-folder icons and Trash directly under Places. [Scope and status](iterations/0.2-10-results.md)

## File comparison

50. Compare the contents of two regular files byte for byte. Verified in 0.2.6. [Acceptance results](iterations/0.2-09-results.md)

## macOS Services

51. **Show in Provodnik / Open in Provodnik.** Planned for iteration 0.2-11, pending plan approval. Bundle both Services with the app. For a local file, open its parent and select the exact file. For a folder, show its contents in the active tab. Verify the signed ZIP on another Mac, including service discovery and both actions. Record how Finder, TextEdit and the Codex local-file menu expose the Services. [Full plan and twelve acceptance scenarios](iterations/0.2-11.md)
