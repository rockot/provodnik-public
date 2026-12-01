import AppKit
import Darwin

extension Checks {
    func checkProperties() throws {
        try waitForFiles("properties initial window")
        let fm = FileManager.default
        let folder = root.appendingPathComponent("Свойства")
        let branch = folder.appendingPathComponent("Набор папка")
        let hidden = branch.appendingPathComponent(".скрытая")
        let emptyFolder = branch.appendingPathComponent("Пустая")
        try fm.createDirectory(at: hidden, withIntermediateDirectories: true)
        try fm.createDirectory(at: emptyFolder, withIntermediateDirectories: true)
        let text = folder.appendingPathComponent("Кириллица.txt")
        let empty = folder.appendingPathComponent("Пустой.txt")
        let zip = folder.appendingPathComponent("Архив.zip")
        let nested = branch.appendingPathComponent("Набор файл.txt")
        let hiddenFile = hidden.appendingPathComponent("Скрытый.txt")
        let date = Date(timeIntervalSince1970: 1_722_222_200)
        for (index, item) in [text, empty, zip, nested, hiddenFile].enumerated() {
            try Data(repeating: UInt8(index), count: [11, 0, 123, 17, 7][index]).write(to: item)
            try fm.setAttributes([.modificationDate: date], ofItemAtPath: item.path)
        }
        let links = ["На файл", "На папку", "Битая"].map { folder.appendingPathComponent($0) }
        for (link, target) in Swift.zip(links, [text, branch, folder.appendingPathComponent("Нет файла")]) {
            try fm.createSymbolicLink(at: link, withDestinationURL: target)
        }
        try fm.createSymbolicLink(atPath: branch.appendingPathComponent("Цикл").path, withDestinationPath: ".")
        view.navigate(folder)
        try waitForFiles("properties fixture")

        func pathKey(_ url: URL) -> String {
            let parent = url.deletingLastPathComponent()
            let canonical = parent.withUnsafeFileSystemRepresentation { path -> String in
                guard let path, let value = realpath(path, nil) else { return parent.path }
                defer { free(value) }
                return String(cString: value)
            }
            return (canonical + "/" + url.lastPathComponent).precomposedStringWithCanonicalMapping
        }

        func selectURLs(_ urls: [URL]) throws {
            let paths = Set(urls.map(pathKey))
            let rows = IndexSet(view.tab.items.indices.filter { paths.contains(pathKey(view.tab.items[$0].url)) })
            try expect(rows.count == urls.count, "properties fixture rows \(paths)")
            view.window?.makeKeyAndOrderFront(nil)
            view.window?.makeFirstResponder(view.table)
            view.table.selectRowIndexes(rows, byExtendingSelection: false)
        }

        func opened(_ label: String, waitForResult: Bool = true) throws -> FilePropertiesPanel {
            guard let panel = view.propertiesPanel else { throw NSError(domain: "\(label) missing panel", code: 1) }
            try expect(panel.window?.isVisible == true, "\(label) panel visible")
            if waitForResult { try wait(label) { panel.result != nil } }
            return panel
        }

        func fromTable(_ urls: [URL]) throws -> FilePropertiesPanel {
            try selectURLs(urls)
            key(34, "i", .command)
            return try opened(urls.map(\.lastPathComponent).joined(separator: ", "))
        }

        func commandFor(_ url: URL) throws -> NSMenuItem? {
            guard let row = view.tab.items.firstIndex(where: { pathKey($0.url) == pathKey(url) }) else {
                throw NSError(domain: "Missing exact properties row \(url.path)" + debugState(), code: 1)
            }
            return contextItem(.properties, in: view.context(row))
        }

        func treeRow(_ url: URL) -> Int? {
            (0..<view.tree.numberOfRows).first { (view.tree.item(atRow: $0) as? TreeNode)?.url?.path == url.path }
        }

        func query(_ value: String) throws {
            view.search.stringValue = value
            view.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: view.search))
            try wait("properties query \(value)") { view.tab.loaded && view.tab.query == value }
        }

        try dispatchContextItem(commandFor(text))
        let context = try opened("PROP-01 context")
        let shortcut = try fromTable([text])
        try expect(context.urls.map(pathKey) == [pathKey(text)] && shortcut.urls.map(pathKey) == [pathKey(text)], "PROP-01 menu and keyboard path")
        try wait("PROP-01 parent available") { treeRow(folder) != nil }
        view.tree.expandItem(view.tree.item(atRow: treeRow(folder)!))
        try wait("PROP-01 tree available") { treeRow(branch) != nil }
        let row = treeRow(branch)!
        try dispatchContextItem(contextItem(.properties, in: view.treeContext(row)))
        let treeContext = try opened("PROP-01 tree context")
        view.tree.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        view.window?.makeFirstResponder(view.tree)
        key(34, "ш", .command)
        let treeKey = try opened("PROP-01 tree shortcut")
        try expect(treeContext.urls.map(pathKey) == [pathKey(branch)] && treeKey.urls.map(pathKey) == [pathKey(branch)], "PROP-01 tree chosen over table selection")
        print("PASS · PROP-01 native context and shortcut on exact table and tree objects")

        for (item, count) in [(text, 11), (empty, 0), (zip, 123)] {
            let panel = try fromTable([item])
            let metadata = panel.result?.item
            let expected = try item.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
            try expect(metadata.map { pathKey($0.url) } == pathKey(item) && metadata?.kind == S_IFREG && panel.result?.bytes == UInt64(count)
                        && abs((metadata?.created?.timeIntervalSince(expected.creationDate ?? .distantPast) ?? -1)) < 0.001
                        && abs((metadata?.modified.timeIntervalSince(expected.contentModificationDate ?? .distantPast) ?? -1)) < 0.001
                        && panel.facts.stringValue.contains(item.lastPathComponent) && panel.facts.stringValue.contains("Тип:"),
                       "PROP-02 exact metadata for \(item.lastPathComponent)")
        }
        print("PASS · PROP-02 names, exact metadata and bytes for text, empty file and ZIP")

        let total = try fromTable([branch])
        try expect(total.result?.bytes == 24 && total.result?.issues.isEmpty == true, "PROP-03 folder with hidden file")
        view.navigate(branch)
        try waitForFiles("PROP-03 nested fixture")
        let zero = try fromTable([emptyFolder])
        try expect(zero.result?.bytes == 0 && zero.size.stringValue.contains("0 байт"), "PROP-03 empty folder")
        print("PASS · PROP-03 recursive bytes with hidden and empty folders")

        view.navigate(folder)
        try waitForFiles("PROP-04 root")
        let mixed = try fromTable([text, zip, branch])
        try expect(mixed.result?.bytes == 158 && mixed.facts.stringValue.contains("3"), "PROP-04 actual selected count")
        try query("Набор")
        try wait("PROP-04 search overlap") { view.tab.items.count == 2 }
        let overlap = try fromTable([branch, nested])
        try expect(overlap.result?.bytes == 24 && overlap.facts.stringValue.contains("2"), "PROP-04 deduplicate selected descendant")
        print("PASS · PROP-04 exact group count and descendants counted once")

        try query("")
        try wait("PROP-05 root table") { view.tab.items.contains { pathKey($0.url) == pathKey(links[0]) } }
        for link in links {
            let panel = try fromTable([link])
            let target = try fm.destinationOfSymbolicLink(atPath: link.path)
            try expect(panel.result?.item?.kind == S_IFLNK && panel.result?.item?.link == target
                        && panel.facts.stringValue.contains(target) && panel.result?.bytes == 0,
                       "PROP-05 link shown without counting target")
        }
        try expect(total.result?.issues.isEmpty == true, "PROP-05 cycle never traversed")
        print("PASS · PROP-05 file, folder, broken links and a self-referencing link without traversal")

        let destinations = [folder.appendingPathComponent("А"), folder.appendingPathComponent("Б")]
        let matches = destinations.map { $0.appendingPathComponent("Совпадение.txt") }
        for (index, match) in matches.enumerated() {
            try fm.createDirectory(at: match.deletingLastPathComponent(), withIntermediateDirectories: false)
            try Data(repeating: 3, count: index + 3).write(to: match)
        }
        try query("Совпадение")
        try wait("PROP-06 duplicate search results") { view.tab.items.count == 2 }
        let captured = try commandFor(matches[0])
        try selectURLs([matches[1]])
        try dispatchContextItem(captured)
        let exact = try opened("PROP-06 original file")
        try expect(exact.urls.map(pathKey) == [pathKey(matches[0])] && exact.result?.bytes == 3, "PROP-06 initial file survives changed selection")
        try selectURLs(matches)
        let group = try commandFor(matches[0])
        view.perform(.newTab)
        try dispatchContextItem(group)
        let exactGroup = try opened("PROP-06 original group")
        try expect(Set(exactGroup.urls.map(pathKey)) == Set(matches.map(pathKey)) && exactGroup.result?.bytes == 7, "PROP-06 group survives tab switch")
        print("PASS · PROP-06 captured search paths survive selection and tab changes")

        view.navigate(branch)
        try waitForFiles("PROP-07 neutral folder")
        view.table.deselectAll(nil)
        key(34, "i", .command)
        try expect(view.propertiesPanel === exactGroup, "PROP-07 nothing opens without selection")
        try selectURLs([nested])
        func checkEditor(_ name: String) throws {
            guard let text = view.textEditor else { throw NSError(domain: "PROP-07 missing \(name) editor", code: 1) }
            let range = NSRange(location: 0, length: min(2, text.string.utf16.count))
            text.setSelectedRange(range)
            key(34, "i", .command)
            try expect(view.propertiesPanel === exactGroup && view.textEditor === text && text.selectedRange() == range,
                       "PROP-07 \(name) keeps focus and selection")
        }
        view.perform(.search)
        try checkEditor("search")
        view.focusPath()
        try checkEditor("path")
        view.window?.makeFirstResponder(view.table)
        view.perform(.rename)
        try checkEditor("rename")
        key(53, "\u{1b}")
        print("PASS · PROP-07 no selection and all three editor focus conditions")

        let missing = try commandFor(nested)
        try fm.removeItem(at: nested)
        try dispatchContextItem(missing)
        let lost = try opened("PROP-08 removed file")
        try expect(lost.issues.stringValue.contains(nested.path), "PROP-08 missing original path and failure")
        view.navigate(folder)
        try waitForFiles("PROP-08 folder fixture")
        view.testingPropertiesRead = { if pathKey($0) == pathKey(hidden) { throw NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES)) } }
        let incomplete = try fromTable([branch])
        try expect(incomplete.result?.bytes == 0 && incomplete.size.stringValue.contains("Неполный")
                    && incomplete.issues.stringValue.contains(hidden.path), "PROP-08 partial branch, reason and path")
        print("PASS · PROP-08 vanished object and denied child reported with paths and partial size")

        let entered = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        defer { resume.signal(); view.testingPropertiesRead = nil }
        view.testingPropertiesRead = { url in
            if pathKey(url) == pathKey(hidden) {
                entered.signal()
                _ = resume.wait(timeout: .now() + 10)
            }
        }
        try selectURLs([branch])
        key(34, "i", .command)
        let pending = try opened("PROP-09 pending", waitForResult: false)
        try wait("PROP-09 background walk reached child") { entered.wait(timeout: .now()) == .success }
        let oldIndex = view.active
        view.activateTab(oldIndex == 0 ? 1 : 0)
        try expect(view.active != oldIndex && !explorer.busy && pending.result == nil, "PROP-09 UI interactive while counting")
        pending.stop.performClick(nil)
        resume.signal()
        try wait("PROP-09 cancellation") { pending.result?.stopped == true }
        try expect(pending.size.stringValue.contains("Неполный"), "PROP-09 unfinished size labelled")
        print("PASS · PROP-09 background counting, tab switch and stop via panel button")

        view.navigate(branch)
        view.navigate(folder)
        try waitForFiles("PROP-10 fixture")
        try selectURLs([branch])
        key(34, "i", .command)
        let stale = try opened("PROP-10 stale", waitForResult: false)
        try wait("PROP-10 background walk reached child") { entered.wait(timeout: .now()) == .success }
        stale.close()
        view.testingPropertiesRead = nil
        let fresh = try fromTable([zip])
        resume.signal()
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        try expect(stale.window?.isVisible == false && view.propertiesPanel === fresh && fresh.result?.bytes == 123
                    && fresh.facts.stringValue.contains(zip.path), "PROP-10 stale result never changes new panel")
        print("PASS · PROP-10 closing a pending scan isolates later results")

        func snapshot() throws -> [String: String] {
            var result: [String: String] = [:]
            for path in try fm.subpathsOfDirectory(atPath: folder.path) {
                let url = folder.appendingPathComponent(path)
                var info = stat()
                try expect(lstat(url.path, &info) == 0, "PROP-11 snapshot \(path)")
                switch info.st_mode & S_IFMT {
                case S_IFREG: result[path] = try Data(contentsOf: url).base64EncodedString()
                case S_IFLNK: result[path] = try fm.destinationOfSymbolicLink(atPath: url.path)
                default: result[path] = "Папка"
                }
            }
            return result
        }
        let disk = try snapshot()
        let journal = root.appendingPathComponent("Journal/operations.json")
        let originalJournal = try? Data(contentsOf: journal)
        for selection in [[text], [branch], [text, branch]] {
            let panel = try fromTable(selection)
            try expect(!explorer.busy, "PROP-11 keeps file operation queue free")
            panel.close()
        }
        let finalDisk = try snapshot()
        try expect(finalDisk == disk && (try? Data(contentsOf: journal)) == originalJournal, "PROP-11 disk and journal unchanged")
        print("PASS · PROP-11 all paths, file bytes, symlinks and journal unchanged")
    }
}
