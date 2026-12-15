import AppKit

enum AdvancedFileCase: String {
    case preview = "RENAME-01", history = "RENAME-02", conflicts = "RENAME-03"
    case lateConflict = "RENAME-04", rollback = "RENAME-05"
    case equal = "COMPARE-01", different = "COMPARE-02", large = "COMPARE-03", stale = "COMPARE-04"
}

extension Checks {
    func checkAdvancedFiles(_ scenario: AdvancedFileCase, fault: ContextChecksFault) throws {
        let fm = FileManager.default
        let dir = root.appendingPathComponent("Проверка команд", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        let journal = root.appendingPathComponent("Journal/operations.json")
        func historyBytes() -> Data? { try? Data(contentsOf: journal) }
        let historyBefore = historyBytes()
        let rename = "Переименовать по шаблону…"
        let compare = "Сравнить содержимое файлов"
        let same = "Содержимое совпадает"
        let different = "Содержимое различается"
        var messages: [(title: String, detail: String)] = []
        let recordAlert: (NSAlert) -> NSApplication.ModalResponse = {
            messages.append(($0.messageText, $0.informativeText))
            return .alertFirstButtonReturn
        }
        defer { view.testingAlert = nil; explorer.testingAccess = nil; fault.hook = nil }

        func write(_ name: String, _ bytes: Data) throws -> URL {
            let url = dir.appendingPathComponent(name)
            try bytes.write(to: url)
            return url
        }
        func listing() throws -> [String: Data] {
            var result: [String: Data] = [:]
            for url in try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                result[url.lastPathComponent] = try Data(contentsOf: url)
            }
            return result
        }
        func load(_ urls: [URL]) throws {
            view.navigate(dir)
            try wait("listing ready") {
                view.tab.loaded && !explorer.busy && urls.allSatisfy { (try? contextRow(at: $0)) != nil }
            }
            try select(urls.map(\.lastPathComponent))
        }
        func command(_ title: String, at url: URL) throws -> NSMenuItem {
            guard let item = try contextMenu(at: url).item(withTitle: "Дополнительные команды")?.submenu?.item(withTitle: title),
                  item.isEnabled, !item.isHidden else { throw NSError(domain: "Missing enabled command «\(title)»", code: 1) }
            return item
        }
        func descendants(_ view: NSView) -> [NSView] {
            [view] + view.subviews.flatMap { descendants($0) }
        }
        func field<T: NSView>(_ type: T.Type, _ id: String, in sheet: NSWindow) throws -> T {
            guard let content = sheet.contentView,
                  let control = descendants(content).first(where: { $0.identifier?.rawValue == id }) as? T else {
                throw NSError(domain: "Missing control \(id) in rename sheet", code: 1)
            }
            return control
        }
        func setPattern(_ value: String, in sheet: NSWindow) throws {
            let edit = try field(NSTextField.self, "rename.pattern", in: sheet)
            sheet.makeFirstResponder(edit)
            edit.stringValue = value
            (edit.currentEditor() as? NSTextView)?.string = value
            NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: edit)
        }
        func preview(_ sheet: NSWindow) throws -> [[String]] {
            let table = try field(NSTableView.self, "rename.preview", in: sheet)
            return (0..<table.numberOfRows).map { row in
                [0, 1].map { column in
                    guard column < table.numberOfColumns, let cell = table.view(atColumn: column, row: row, makeIfNecessary: true)
                    else { return "" }
                    return descendants(cell).compactMap { ($0 as? NSTextField)?.stringValue }.first ?? ""
                }
            }
        }
        func checkPreviewLayout(_ sheet: NSWindow) throws {
            sheet.contentView?.layoutSubtreeIfNeeded()
            let edit = try field(NSTextField.self, "rename.pattern", in: sheet)
            let table = try field(NSTableView.self, "rename.preview", in: sheet)
            let fieldRect = edit.bounds.intersection(edit.visibleRect)
            let visible = table.bounds.intersection(table.visibleRect)
            let widths = (0..<table.numberOfColumns).map { visible.intersection(table.rect(ofColumn: $0)).width }
            let frames = "field \(fieldRect), table \(visible), columns \(widths)"
            try expect(fieldRect.width >= 400 && fieldRect.height >= 16,
                       "Template field clipped: \(frames)")
            try expect(widths.count == 2 && widths.allSatisfy { $0 >= 180 } &&
                       visible.height >= 3 * table.rowHeight, "Rename preview clipped: \(frames)")
            print("PASS · rename layout · \(frames)")
        }
        func result(_ item: NSMenuItem, _ expected: String, _ urls: [URL]) throws {
            messages.removeAll()
            let before = try listing()
            try dispatchContextItem(item)
            try wait("comparison result", timeout: 30) { !messages.isEmpty && !explorer.busy }
            let paths = urls.map { $0.resolvingSymlinksInPath().standardizedFileURL.path }
            let detail = messages[0].detail.replacingOccurrences(of: "/private/var/", with: "/var/")
            try expect(messages.count == 1 && messages[0].title == expected && paths.allSatisfy {
                detail.contains($0.replacingOccurrences(of: "/private/var/", with: "/var/"))
            }, "actual result: \(messages)")
            try expect(try listing() == before && historyBytes() == historyBefore, "comparison is read-only")
        }

        switch scenario {
        case .preview, .history, .conflicts, .lateConflict, .rollback:
            var inputs = [("A.jpg", "alpha"), ("B", "bravo"), ("C.txt", "charlie")]
            if scenario == .conflicts { inputs.append(("D.jpg", "delta")) }
            let urls = try inputs.map {
                try write($0.0, Data($0.1.utf8))
            }
            if scenario == .conflicts { _ = try write("Занято-001.jpg", Data("сосед".utf8)) }
            let original = try listing()
            try load(urls)
            let order = view.selected.map(\.lastPathComponent)
            let newNames = order.enumerated().map { index, name in
                let ext = (name as NSString).pathExtension
                return String(format: "Отпуск-%03d", index + 1) + (ext.isEmpty ? "" : "." + ext)
            }
            let pairs = Array(zip(order, newNames)).map { [$0.0, $0.1] }
            var renamed: [String: Data] = [:]
            for pair in pairs { renamed[pair[1]] = original[pair[0]] }
            let captured = try command(rename, at: urls[0])
            if scenario == .history { try select([urls[2].lastPathComponent]) }
            try dispatchContextItem(captured)
            try wait("rename preview opens") { view.window?.attachedSheet != nil }
            guard let sheet = view.window?.attachedSheet else { throw NSError(domain: "Missing sheet", code: 1) }
            view.testingAlert = recordAlert
            let apply = try field(NSButton.self, "rename.apply", in: sheet)
            try wait("rename sheet visible") { sheet.isVisible }
            try checkPreviewLayout(sheet)
            try setPattern("Отпуск-{n:3}", in: sheet)
            try wait("original/new names in actual preview") { (try? preview(sheet)) == pairs && apply.isEnabled }
            try checkPreviewLayout(sheet)
            try expect(try listing() == original && historyBytes() == historyBefore, "preview wrote to disk or journal")

            switch scenario {
            case .preview, .conflicts:
                if scenario == .conflicts {
                    for invalid in ["", "../{name}", "{unknown}", "Общее", "Занято-{n:3}"] {
                        try setPattern(invalid, in: sheet)
                        try wait("block invalid or occupied name «\(invalid)»") { !apply.isEnabled }
                        try checkPreviewLayout(sheet)
                        try setPattern("Отпуск-{n:3}", in: sheet)
                        try wait("valid again") { apply.isEnabled }
                    }
                }
                key(53, "\u{1b}", window: sheet)
                try wait("Escape dismisses sheet") { view.window?.attachedSheet == nil }
                try expect(try listing() == original && historyBytes() == historyBefore, "cancel changes nothing")
            case .history:
                apply.performClick(nil)
                try wait("group applied") { (try? listing()) == renamed && explorer.undoAvailable && !explorer.busy }
                key(6, "z", .command)
                try wait("one Undo restores all") { (try? listing()) == original && explorer.redoAvailable && !explorer.busy }
                try expect(!explorer.undoAvailable, "one group in history")
                key(6, "z", [.command, .shift])
                try wait("one Redo reapplies all") { (try? listing()) == renamed && !explorer.busy }
            case .lateConflict, .rollback:
                var expected = original
                if scenario == .lateConflict {
                    let neighbor = Data("чужой файл".utf8)
                    _ = try write(newNames[1], neighbor)
                    expected[newNames[1]] = neighbor
                }
                var steps = 0
                var observedChange = false
                if scenario == .rollback {
                    fault.hook = { phase, _ in
                        guard phase == .beforeGroupMove else { return }
                        steps += 1
                        if steps == 2 {
                            observedChange = try listing() != original
                            throw POSIXError(.EACCES)
                        }
                    }
                }
                var failed = false
                view.testingResult = { failed = !$0.errors.isEmpty }
                defer { view.testingResult = nil }
                apply.performClick(nil)
                try wait("actual failure reported") { (failed || !messages.isEmpty) && !explorer.busy }
                try expect(try listing() == expected && !explorer.undoAvailable && !explorer.redoAvailable,
                           "failed group leaves originals and any new neighbor intact")
                if scenario == .rollback { try expect(steps >= 2 && observedChange, "fault must follow a disk change") }
            default: break
            }
        case .equal, .different, .large, .stale:
            view.testingAlert = recordAlert
            func pair(_ a: Data, _ b: Data, _ expected: String, timestampDelta: TimeInterval = 0) throws {
                let left = try write("Первая копия.bin", a)
                let right = try write("Вторая копия.bin", b)
                let time = Date(timeIntervalSince1970: 1750000000)
                try fm.setAttributes([.modificationDate: time], ofItemAtPath: left.path)
                try fm.setAttributes([.modificationDate: time.addingTimeInterval(timestampDelta)], ofItemAtPath: right.path)
                try load([left, right])
                let item = try command(compare, at: left)
                try select([left.lastPathComponent])
                try result(item, expected, [left, right])
            }
            if scenario == .equal {
                try pair(Data(), Data(), same)
                try pair(Data([0, 255, 7]), Data([0, 255, 7]), same, timestampDelta: 3600)
            } else if scenario == .different {
                try pair(Data(), Data([0]), different)
                try pair(Data([0, 255, 7]), Data([0, 255, 8]), different)
            } else if scenario == .large {
                let bytes = Data(repeating: 0xA6, count: 8 * 1024 * 1024 + 17)
                try pair(bytes, bytes, same)
                var other = bytes
                other[other.count - 1] ^= 0x01
                try pair(bytes, other, different)
            } else {
                let left = try write("А.txt", Data("a".utf8))
                let right = try write("Б.txt", Data("b".utf8))
                try load([left, right])
                let denied = try command(compare, at: left)
                let replaced = try command(compare, at: left)
                func reject(_ item: NSMenuItem) throws {
                    messages.removeAll()
                    if item.isEnabled {
                        try dispatchContextItem(item)
                        try wait("comparison error") { !messages.isEmpty || !view.validateMenuItem(item) }
                    }
                    try expect(!messages.contains { [same, different].contains($0.title) } && historyBytes() == historyBefore,
                               "stale input must never yield a verdict")
                }
                explorer.testingAccess = { $0.lastPathComponent != right.lastPathComponent }
                try reject(denied)
                explorer.testingAccess = nil
                let saved = dir.appendingPathComponent("Старый файл")
                try fm.moveItem(at: right, to: saved)
                _ = try write(right.lastPathComponent, Data("замена".utf8))
                let before = try listing()
                try reject(replaced)
                try expect(try listing() == before, "all files unchanged on comparison error")
            }
        }
        try verifyDisk("baseline")
        print("PASS · \(scenario.rawValue)")
    }
}
