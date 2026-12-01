import AppKit

final class ContextChecksFault {
    var hook: FileOperations.Hook?
}

extension Checks {
    func runContextChecks(_ fault: ContextChecksFault) throws {
        try waitForFiles("0.2-03 initial window")
        try checkPasteIntoFolder(fault)
        try checkRevealLocation()
        try checkGrouping(fault)
        try checkClassicTabs()
        try checkOpenWith()
        try checkZIPAppend(fault)
    }

    func contextRow(at url: URL) throws -> Int {
        let wanted = url.resolvingSymlinksInPath().standardizedFileURL.path
        guard let row = view.tab.items.firstIndex(where: { $0.url.resolvingSymlinksInPath().standardizedFileURL.path == wanted }) else {
            throw NSError(domain: "No table row for " + wanted + debugState(), code: 1)
        }
        return row
    }

    func contextMenu(at url: URL) throws -> NSMenu {
        let row = try contextRow(at: url)
        guard let menu = view.context(row) else { throw NSError(domain: "No table context menu", code: 1) }
        return menu
    }

    func contextItem(_ command: Command, in menu: NSMenu?) -> NSMenuItem? {
        menu?.item(withTitle: command.title)
    }

    func dispatchContextItem(_ item: NSMenuItem?) throws {
        guard let item, let action = item.action else { throw NSError(domain: "No context action", code: 1) }
        try expect(item.isEnabled, "disabled context action " + item.title)
        try expect(app.sendAction(action, to: item.target, from: item), "AppKit dispatch " + item.title)
    }

    private func checkPasteIntoFolder(_ fault: ContextChecksFault) throws {
        let fm = FileManager.default
        let incoming = target.appendingPathComponent("Входящие", isDirectory: true)
        let neighbor = target.appendingPathComponent("Рядом.txt")
        let volume = root.appendingPathComponent("Тестовый том", isDirectory: true)
        let inputs = ["Копия 1.txt", "Копия 2.txt"].map { source.appendingPathComponent($0) }
        let bytes = ["первый файл", "второй файл"]
        func installed(in folder: URL) -> [URL] { inputs.map { folder.appendingPathComponent($0.lastPathComponent) } }
        func match(_ urls: [URL]) -> Bool { urls.map(content) == bytes.map(Optional.some) }
        func absent(_ urls: [URL]) -> Bool { !urls.contains(where: FileOperations.exists) }
        func pasteTable(_ folder: URL) throws -> NSMenuItem? { contextItem(.pasteIntoFolder, in: try contextMenu(at: folder)) }
        func pasteTree(_ folder: URL) throws -> NSMenuItem? {
            func row(_ url: URL) -> Int? {
                let path = url.resolvingSymlinksInPath().standardizedFileURL.path
                return (0..<view.tree.numberOfRows).first {
                    (view.tree.item(atRow: $0) as? TreeNode)?.url?.resolvingSymlinksInPath().standardizedFileURL.path == path
                }
            }
            let parent = folder.deletingLastPathComponent()
            try wait("paste tree parent " + parent.path) { row(parent) != nil }
            view.tree.expandItem(view.tree.item(atRow: row(parent)!))
            try wait("paste tree row " + folder.path) { row(folder) != nil }
            return contextItem(.pasteIntoFolder, in: view.treeContext(row(folder)!))
        }
        try fm.createDirectory(at: incoming, withIntermediateDirectories: false)
        try Data("рядом".utf8).write(to: neighbor)
        for (url, text) in zip(inputs, bytes) { try Data(text.utf8).write(to: url) }
        view.navigate(source)
        try waitForFiles("paste source")
        try select(inputs.map(\.lastPathComponent))
        view.perform(.copy)
        view.perform(.newTab)
        view.navigate(target)
        try waitForFiles("paste destination")
        for tree in [false, true] {
            try dispatchContextItem(tree ? pasteTree(incoming) : pasteTable(incoming))
            try wait("PASTE-01 copied") { !explorer.busy && match(installed(in: incoming)) }
            try expect(match(inputs) && absent(installed(in: target)) && view.tab.location.path == target.path,
                       "PASTE-01 untouched sources and listing")
            key(6, "z", .command)
            try wait("PASTE-01 whole group undone") { !explorer.busy && absent(installed(in: incoming)) }
        }
        print("PASS · PASTE-01 table and tree copy, exact destination and bytes, one undo per group")
        for folder in [incoming, volume] {
            try expect(folder != volume || !FileOperations.sameVolume(source, volume), "PASTE-02 second mounted volume")
            view.activateTab(0)
            try waitForFiles("paste source for cut")
            try wait("restored cut sources in table") { inputs.allSatisfy { (try? contextRow(at: $0)) != nil } }
            try select(inputs.map(\.lastPathComponent))
            view.perform(.cut)
            view.activateTab(1)
            try dispatchContextItem(folder == incoming ? pasteTable(folder) : pasteTree(folder))
            try wait("PASTE-02 moved") { !explorer.busy && match(installed(in: folder)) && absent(inputs) }
            key(6, "z", .command)
            try wait("PASTE-02 whole group restored") { !explorer.busy && absent(installed(in: folder)) && match(inputs) }
        }
        print("PASS · PASTE-02 same-volume and cross-volume cut with one undo per group")

        explorer.writeClipboard(inputs, cut: false)
        let captured = try pasteTree(incoming)
        view.refreshTreeBranch(at: target)
        let other = explorer.makeWindow(locations: [source])
        defer { other.window?.close() }
        try dispatchContextItem(captured)
        try wait("PASTE-03 deferred menu used original target") { !explorer.busy && match(installed(in: incoming)) }
        view.window?.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(view.table)
        key(6, "z", .command)
        try wait("PASTE-03 reset destination") { !explorer.busy && absent(installed(in: incoming)) }
        var message = ""
        view.testingAlert = { message = $0.informativeText; return .alertFirstButtonReturn }
        defer { view.testingAlert = nil; fault.hook = nil; explorer.testingAccess = nil }
        for text in [true, false] {
            explorer.writeClipboard(inputs, cut: false)
            let old = try pasteTable(incoming)
            if text {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("Обычный текст", forType: .string)
            } else {
                explorer.writeClipboard([neighbor], cut: false)
            }
            message = ""
            try dispatchContextItem(old)
            try expect(message.contains("Буфер обмена изменился") && !explorer.busy && match(inputs)
                       && absent(installed(in: incoming)) && absent(installed(in: target))
                       && content(neighbor) == "рядом"
                       && !FileOperations.exists(incoming.appendingPathComponent(neighbor.lastPathComponent)),
                       "PASTE-03 changed clipboard must cause no writes")
        }
        print("PASS · PASTE-03 captured tree target survives window switch, text and file clipboard changes rejected")

        NSPasteboard.general.clearContents()
        try expect(try pasteTable(incoming) == nil, "PASTE-04 empty clipboard")
        explorer.writeClipboard(inputs, cut: false)
        try expect(try pasteTable(neighbor) == nil, "PASTE-04 file target")
        explorer.testingAccess = { $0.path != incoming.path }
        try expect(try pasteTable(incoming) == nil, "PASTE-04 inaccessible folder")
        explorer.testingAccess = nil
        let collision = installed(in: incoming)[0]
        try Data("существующая версия".utf8).write(to: collision)
        var conflict = false
        view.testingAlert = {
            conflict = $0.buttons.first?.title == "Сохранить оба"
            return .alertFirstButtonReturn
        }
        try dispatchContextItem(pasteTable(incoming))
        let alternate = incoming.appendingPathComponent("Копия 1 (2).txt")
        try wait("PASTE-04 existing conflict rules") { !explorer.busy && content(alternate) == bytes[0] }
        try expect(conflict && content(collision) == "существующая версия", "PASTE-04 preserve colliding bytes")
        key(6, "z", .command)
        try wait("PASTE-04 undo conflict copies") { !explorer.busy && absent([alternate, installed(in: incoming)[1]]) }
        try fm.removeItem(at: collision)
        fault.hook = { phase, _ in
            if phase == .beforeCopy {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES), userInfo: [NSFilePathErrorKey: incoming.path])
            }
        }
        view.testingAlert = { message = $0.informativeText; return .alertFirstButtonReturn }
        try dispatchContextItem(pasteTable(incoming))
        try wait("PASTE-04 denied write") { !explorer.busy && message.contains(incoming.path) }
        try expect(match(inputs) && content(neighbor) == "рядом" && absent(installed(in: incoming)),
                   "PASTE-04 denied writes preserve fixture")
        print("PASS · PASTE-04 empty buffer, file target, unavailable folder, collision undo and write denial")
    }

    private func checkRevealLocation() throws {
        let fm = FileManager.default
        let searchRoot = root.appendingPathComponent("Поиск", isDirectory: true)
        let first = searchRoot.appendingPathComponent("А", isDirectory: true)
        let second = searchRoot.appendingPathComponent("Б", isDirectory: true)
        let names = ["Я Искомый-совпадение.txt", "Я Искомый-совпадение.txt"]
        let matches = zip([first, second], names).map { $0.appendingPathComponent($1) }
        for (index, folder) in [first, second].enumerated() {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("вариант \(index)".utf8).write(to: matches[index])
        }
        for index in 0..<72 {
            try Data().write(to: second.appendingPathComponent("А Искомый-\(index).txt"))
        }
        view.navigate(searchRoot)
        try waitForFiles("reveal search root")
        func query(_ value: String) throws {
            view.search.stringValue = value
            view.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: view.search))
            try wait("loaded reveal search " + value) { view.tab.loaded && view.tab.query == value }
        }
        try query("Искомый")
        try wait("reveal search results") { view.tab.items.count == 74 }
        let index = try contextRow(at: matches[1])
        view.table.scrollRowToVisible(index)
        let menu = try contextMenu(at: matches[1])
        let origin = view.tableScroll.contentView.bounds.origin.y
        let sourceTab = view.tab
        let sourceIndex = view.active
        func selectedMatch() -> Bool {
            view.selected.map { $0.resolvingSymlinksInPath().standardizedFileURL.path } == [matches[1].path]
        }
        try expect(origin > 0 && selectedMatch(), "LOC-01 fixture selection and nonzero scroll (row \(index), y \(origin))" + debugState())
        try dispatchContextItem(contextItem(.revealLocation, in: menu))
        try wait("LOC-01 select and reveal exact path") {
            view.tab.location.path == second.path && selectedMatch()
        }
        let destinationRow = try contextRow(at: matches[1])
        try expect(view.active == sourceIndex + 1 && view.table.visibleRect.intersects(view.table.rect(ofRow: destinationRow))
                   && content(view.selected[0]) == "вариант 1", "LOC-01 adjacent active tab and visible correct result")
        view.activateTab(sourceIndex)
        try expect(view.tab === sourceTab && view.tab.query == "Искомый" && selectedMatch()
                   && abs(view.tableScroll.contentView.bounds.origin.y - origin) < 1, "LOC-01 search scroll restored")
        print("PASS · LOC-01 same-name paths, newly active adjacent tab, visible selection, restored search and scroll")

        var error = ""
        view.testingAlert = { error = $0.informativeText; return .alertFirstButtonReturn }
        defer { view.testingAlert = nil; explorer.testingAccess = nil }
        let count = view.tabs.count
        let removed = contextItem(.revealLocation, in: try contextMenu(at: matches[0]))
        try fm.removeItem(at: matches[0])
        try dispatchContextItem(removed)
        try expect(error.contains(matches[0].path) && view.tab === sourceTab && view.tabs.count == count
                   && view.search.stringValue == "Искомый", "LOC-02 missing file")
        let denied = contextItem(.revealLocation, in: try contextMenu(at: matches[1]))
        explorer.testingAccess = { $0.path != second.path }
        error = ""
        try dispatchContextItem(denied)
        try expect(error.contains(matches[1].path) && view.tab === sourceTab && view.tabs.count == count
                   && view.search.stringValue == "Искомый", "LOC-02 revoked parent permission")
        explorer.testingAccess = nil
        print("PASS · LOC-02 missing result and revoked parent retain search with exact-path error")
        view.table.selectRowIndexes(IndexSet([0, 1]), byExtendingSelection: false)
        try expect(contextItem(.revealLocation, in: view.context(0))?.isEnabled == false, "LOC-03 multi-selection")
        try query("нет такого результата 4X")
        try wait("empty search results") { view.tab.items.isEmpty }
        try expect(contextItem(.revealLocation, in: view.context(-1)) == nil, "LOC-03 empty search")
        view.navigate(second)
        try waitForFiles("ordinary listing")
        try expect(contextItem(.revealLocation, in: try contextMenu(at: matches[1])) == nil, "LOC-03 ordinary list")
        print("PASS · LOC-03 unavailable on multiple rows, an empty result and an ordinary listing")
    }

    private func checkGrouping(_ fault: ContextChecksFault) throws {
        let fm = FileManager.default
        let parent = root.appendingPathComponent("Группировка", isDirectory: true)
        let folder = parent.appendingPathComponent("Готово", isDirectory: true)
        let names = ["Первый.txt", "Файл 2.txt"]
        let files = names.map { parent.appendingPathComponent($0) }
        let grouped = names.map { folder.appendingPathComponent($0) }
        let bytes = ["первый исходник", "второй исходник"]
        try fm.createDirectory(at: parent, withIntermediateDirectories: false)
        for (file, value) in zip(files, bytes) { try Data(value.utf8).write(to: file) }
        view.navigate(parent)
        try waitForFiles("group original listing")
        var proposed = folder.lastPathComponent
        var answer: NSApplication.ModalResponse = .alertFirstButtonReturn
        var failure = ""
        var retry = false
        view.testingAlert = { alert in
            if let field = alert.accessoryView as? NSTextField {
                field.stringValue = proposed
                return answer
            }
            failure = alert.informativeText
            retry = alert.buttons.first?.title == "Изменить имя"
            return retry ? .alertSecondButtonReturn : .alertFirstButtonReturn
        }
        defer { view.testingAlert = nil; fault.hook = nil }
        func selectGroup(_ items: [String]) throws {
            try wait("group rows refreshed") { items.allSatisfy { name in view.tab.items.contains { $0.name == name } } }
            try select(items)
        }
        func invokeGroup(at file: URL) throws {
            try dispatchContextItem(contextItem(.groupInFolder, in: try contextMenu(at: file)))
        }
        func original() -> Bool { files.map(content) == bytes.map(Optional.some) && !FileOperations.exists(folder) }
        for count in [2, 1] {
            try selectGroup(Array(names.prefix(count)))
            try invokeGroup(at: files[0])
            try wait("GROUP-01 group created") { !explorer.busy && Array(grouped.prefix(count)).map(content) == bytes.prefix(count).map(Optional.some) }
            let contents = try fm.contentsOfDirectory(atPath: folder.path)
            try expect(Set(contents) == Set(names.prefix(count)) && !files.prefix(count).contains(where: FileOperations.exists)
                       && (count == 2 || content(files[1]) == bytes[1]), "GROUP-01 exact group and moved paths")
            key(6, "z", .command)
            do { try wait("GROUP-01 one undo") { !explorer.busy && original() } }
            catch { throw NSError(domain: (error.localizedDescription + " · " + failure), code: 1) }
        }
        print("PASS · GROUP-01 one file and two files, exact new contents and one undo")

        answer = .alertSecondButtonReturn
        try selectGroup(names)
        try invokeGroup(at: files[0])
        try expect(original() && !explorer.busy, "GROUP-02 Escape response")
        answer = .alertFirstButtonReturn
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        let occupied = folder.appendingPathComponent("сохранить.txt")
        try Data("не менять".utf8).write(to: occupied)
        try invokeGroup(at: files[0])
        try expect(retry && failure.contains(folder.path) && content(occupied) == "не менять"
                   && files.map(content) == bytes.map(Optional.some), "GROUP-02 existing folder and retry")
        try fm.removeItem(at: folder)
        let anotherFolder = parent.appendingPathComponent("Подпапка", isDirectory: true)
        let anotherFile = anotherFolder.appendingPathComponent(names[0])
        try fm.createDirectory(at: anotherFolder, withIntermediateDirectories: false)
        try Data("подпапка".utf8).write(to: anotherFile)
        view.search.stringValue = "Первый.txt"
        view.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: view.search))
        try wait("two results from different parents") { view.tab.items.count == 2 && view.tab.items.allSatisfy { $0.name == names[0] } }
        view.table.selectAll(nil)
        try expect(contextItem(.groupInFolder, in: try contextMenu(at: files[0]))?.isEnabled == false,
                   "GROUP-02 different parents")
        _ = view.handleEscape()
        print("PASS · GROUP-02 cancel, existing name with rename option, and mixed search parents")

        let journal = root.appendingPathComponent("Journal/operations.json")
        let baseline = try Data(contentsOf: journal)
        proposed = folder.lastPathComponent
        for occupiedPath in [false, true] {
            failure = ""
            var firstMoved: URL?
            fault.hook = { phase, url in
                guard phase == .beforeGroupMove else { return }
                if let firstMoved {
                    let retained = folder.appendingPathComponent(firstMoved.lastPathComponent)
                    guard FileOperations.exists(retained) else { throw NSError(domain: "first move never ran", code: 1) }
                    if occupiedPath { try Data("внешний файл".utf8).write(to: firstMoved, options: .withoutOverwriting) }
                    throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Контрольный отказ второго переноса: " + url.path])
                }
                firstMoved = url
            }
            try selectGroup(names)
            try invokeGroup(at: files[0])
            try wait("GROUP-03 injected error") { !explorer.busy && failure.contains("Контрольный отказ") }
            let onDisk = try Data(contentsOf: journal)
            let unchangedJournal = (try JSONSerialization.jsonObject(with: baseline) as? NSDictionary)
                == (try JSONSerialization.jsonObject(with: onDisk) as? NSDictionary)
            try expect(unchangedJournal && !explorer.files.needsRecovery && content(anotherFile) == "подпапка",
                       "GROUP-03 untouched undo history and unrelated file")
            if occupiedPath {
                guard let firstMoved, let index = files.firstIndex(where: { $0.lastPathComponent == firstMoved.lastPathComponent }) else {
                    throw NSError(domain: "Missing first grouped file", code: 1)
                }
                try expect(content(firstMoved) == "внешний файл" && content(grouped[index]) == bytes[index]
                           && content(files[1 - index]) == bytes[1 - index] && failure.contains(grouped[index].path),
                           "GROUP-03 retain and report both versions")
            } else {
                try expect(original(), "GROUP-03 restore entire snapshot")
            }
        }
        print("PASS · GROUP-03 controlled second move failure, full rollback, retained path on occupied original, unchanged journal")
    }
}
