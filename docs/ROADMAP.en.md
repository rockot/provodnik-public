# Provodnik roadmap

[English README](../README.en.md) · [Russian project plan](../ПЛАН-РАЗВИТИЯ.md)

**December 15, 2026 · [Screenshots for issue #1](https://github.com/rockot/provodnik-public/issues/1).** The [English](../README.en.md#provodnik-027-screenshots) and [Russian](../README.md#как-выглядит-проводник-027) READMEs show five screenshots of [Provodnik 0.2.7](https://github.com/rockot/provodnik-public/releases/tag/v0.2.7) with fictional data. All five passed visual, text and metadata checks. The demo sets the batch rename preview width. Verify that layout separately in the signed app.

The list below records the earlier 0.2.2 plan on `master`. See the [roadmap for 0.2.7](https://github.com/rockot/provodnik-public/blob/v0.2.7/docs/ROADMAP.en.md) for the status at release.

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

## Remaining acceptance check

48. Verify file drag-and-drop with a physical trackpad gesture onto folders and tabs and across two volumes. The existing AppKit handler checks already cover this behavior with test events.
