# Provodnik roadmap

[English README](../README.en.md) · [Russian project plan](../ПЛАН-РАЗВИТИЯ.md)

This list covers the work remaining after the verified 0.2.2 build. The first group is items 48, 1, 8 and 9, in that order. The second group adds sidebar locations as item 49. Item 2 remains in the backlog.

## Next work and acceptance

1. **Start with file dragging (48).** [Twelve scenarios and baseline results](iterations/0.2-06.en.md). In a signed app unpacked from the ZIP, use two temporary folders. Cover table to subfolder, table to tree, tree to tree, tree to table and dropping onto a tab. Test a file, multiple files and a populated folder. Add dragging from ordinary folder nodes in the tree. Hover over a collapsed branch to reach a nested destination. Keep section headings, volume roots and pinned shortcuts from becoming movable sources. Check destination feedback against disk contents and source presence. On one volume expect a move by default, across volumes a copy. Option copies, Command moves and Control links. Check group Undo, name conflicts (Keep Both and Skip), Escape, the same parent on a move, a folder’s own subtree, a closed tab and an inaccessible target. Record physical trackpad evidence separately from AppKit handler tests and automated pointer input.
2. **Share (1).** Offer the system share picker for the original selection, access to macOS sharing extension settings, and a way to add, pin and remove supported destinations in Provodnik. For Telegram Desktop, verify its Send To mechanism reaches the chat chooser with the selected files attached. Check one file, a group, cancellation before sending, disabled extensions, removal of an app, duplicate entries and persistence. [Apple Share menu](https://support.apple.com/guide/mac-help/mh40614/mac) · [Telegram Desktop](https://github.com/telegramdesktop/tdesktop/wiki/Command-Line-Switches)
3. **Pinned application (8).** Pin a compatible application from Open With. Open the whole selection in one step and preserve the system default. Check mixed types, an uninstalled editor, unpinning and restart.
4. **Advanced actions (9).** Offer Copy Path and management of the pinned application when applicable. An explicit submenu and holding Option in the open menu expose the same actions for the original target. Check key release, right-click, Control-click, keyboard access and Option-drag copying.

**Second group (49).** Add Downloads, Documents and Desktop alongside user pins. Locations include Home, the current Mac, its startup disk, mounted volumes and available iCloud Drive and Google Drive folders. Network lists mounted network volumes. Trash opens the system Trash and uses the existing confirmation and Undo on drop. Verify the paths for local Desktop and Documents folders and a single connected Google Drive account. Check folder expansion, a test-file drop onto a valid folder, an absent provider, a newly mounted volume, an empty Network list, and confirming or cancelling a drop onto Trash. Full provider status and server connections remain in items 35–37. [Finder sidebar](https://support.apple.com/guide/mac-help/organize-your-files-in-the-finder-mchle9f0a1b2/mac) · [Drive for desktop](https://support.google.com/drive/answer/12178485)

## Context menu

1. **Share** selected items through the macOS sharing menu.
2. **Show in Finder** for a file, folder, or search result. Select items together when they are in the same folder.
3. Add and remove **Finder color tags**, including tags for a mixed selection.
4. Apply existing **Finder text tags** and create new ones.
5. Set and clear **one-to-five-star ratings** with metadata that follows the item through file operations.
6. **Open in Terminal** with the correct working directory.
7. **Show Get Info in Finder** for the selected item, subject to sandbox support.
8. **Open in a pinned application** when it supports the selection.
9. Expose **advanced actions** through an explicit menu entry and the Option key.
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

28. Batch rename with preview, collision checks, and grouped undo.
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
47. Developer ID signing and notarization for distribution.

## Dragging and sidebar locations

48. Complete dragging between the file table, folder tree and tabs, implement dragging from tree folders, and verify physical trackpad gestures across two volumes. Existing coverage includes AppKit drop handlers and file operations.
49. Add standard folders, drives, Network and Trash to the sidebar. Resolve each location on the current Mac.
