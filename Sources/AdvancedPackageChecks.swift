import AppKit

extension PackageSmoke {
    /// This mode runs only for an explicitly requested UUID in the app's temporary container.
    func scheduleAdvanced(in app: NSApplication, explorer: ExplorerApplication) throws {
        let session = root.appendingPathComponent("01 Путь O'Brien")
        let folder = session.appendingPathComponent("Ветка O'Brien")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["Альфа.txt", "Бета.txt"] {
            try Data(name.utf8).write(to: session.appendingPathComponent(name), options: .withoutOverwriting)
        }
        let rename = root.appendingPathComponent("02 Имена")
        let search = root.appendingPathComponent("03 Поиск")
        let stream = root.appendingPathComponent("04 Поток")
        for path in [rename.appendingPathComponent("Архив осень"), search.appendingPathComponent("Север"),
                     search.appendingPathComponent("Юг"), stream] {
            try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        }
        for (path, data) in [("Архив осень/Лист.txt", Data([0, 7, 255])), ("Отчёт.JPG", Data([254, 1]))] {
            try data.write(to: rename.appendingPathComponent(path), options: .withoutOverwriting)
        }
        for dir in ["Север", "Юг"] {
            try Data([0, 2, 255]).write(to: search.appendingPathComponent(dir + "/Двойник.bin"), options: .withoutOverwriting)
        }
        for name in ["А.bin", "Б.bin"] {
            try Data(repeating: 0xA6, count: 8 * 1024 * 1024 + 17)
                .write(to: stream.appendingPathComponent(name), options: .withoutOverwriting)
        }
        Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [self] _ in
            do {
                try wait("package window") { explorer.front?.window?.isVisible == true }
                guard let view = explorer.front, let window = view.window else { throw Failure("No package window") }
                try checkPattern(in: rename, view: view, window: window, app: app)
                try checkComparison(in: search, stream: stream, view: view, window: window, app: app)
                view.navigate(session)
                // Report visibility on the actual tracked menu, including transient modifier presses.
                var previous = ""
                NotificationCenter.default.addObserver(forName: NSMenu.didChangeItemNotification, object: nil, queue: nil) { note in
                    guard let menu = note.object as? AdvancedMenu, menu.highlightedItem != nil else { return }
                    let names = menu.items.filter { !$0.isHidden }.map(\.title).filter {
                        ["Дополнительные команды", "Показать в Finder", "Открыть в Терминале",
                         "Переименовать по шаблону…", "Сравнить содержимое файлов"].contains($0)
                    }
                    let value = names.joined(separator: " | ")
                    if value != previous { previous = value; print("Tracked menu · " + value); fflush(stdout) }
                }
                print("READY · Finder and Terminal · " + session.path)
            } catch { print("FAIL · package advanced · \(error.localizedDescription)") }
            fflush(stdout)
        }
    }

    private func dispatchAdvanced(_ title: String, view: BrowserWindow) throws {
        view.window?.makeFirstResponder(view.table)
        view.table.selectAll(nil)
        guard view.selected.count == 2, let item = view.context(view.table.selectedRow)?
            .item(withTitle: "Дополнительные команды")?.submenu?.item(withTitle: title),
              item.isEnabled, let action = item.action, NSApp.sendAction(action, to: item.target, from: item)
        else { throw Failure("Cannot dispatch \(title) for the visible pair") }
    }

    private func controls(_ window: NSWindow?) -> [NSView] {
        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
        return window?.contentView.map(descendants) ?? []
    }

    private func checkPattern(in dir: URL, view: BrowserWindow, window: NSWindow, app: NSApplication) throws {
        view.navigate(dir)
        try wait("mixed pair") { view.tab.loaded && view.tab.items.count == 2 }
        let expected = [["Архив осень", "Архив осень-1"], ["Отчёт.JPG", "Отчёт-2.JPG"]]
        guard view.tab.items.map(\.name) == expected.map({ $0[0] }) else { throw Failure("Unexpected row order") }
        func disk(_ column: Int) -> Bool {
            let names = expected.map { $0[column] }
            let folder = dir.appendingPathComponent(names[0])
            return (try? FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()) == names.sorted()
                && (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["Лист.txt"]
                && (try? Data(contentsOf: folder.appendingPathComponent("Лист.txt"))) == Data([0, 7, 255])
                && (try? Data(contentsOf: dir.appendingPathComponent(names[1]))) == Data([254, 1])
        }
        try dispatchAdvanced("Переименовать по шаблону…", view: view)
        try wait("rename sheet") { window.attachedSheet != nil }
        let views = controls(window.attachedSheet)
        guard let pattern = views.first(where: { $0.identifier?.rawValue == "rename.pattern" }) as? NSTextField,
              pattern.stringValue == "{name}-{n}",
              let preview = views.first(where: { $0.identifier?.rawValue == "rename.preview" }) as? NSTableView,
              let apply = views.first(where: { $0.identifier?.rawValue == "rename.apply" }) as? NSButton,
              preview.numberOfRows == 2, apply.isEnabled, disk(0) else { throw Failure("Incomplete rename preview") }
        window.attachedSheet?.contentView?.layoutSubtreeIfNeeded()
        let field = pattern.bounds.intersection(pattern.visibleRect)
        let table = preview.bounds.intersection(preview.visibleRect)
        guard field.width >= 400, field.height >= 16,
              table.height >= 2 * preview.rowHeight, preview.numberOfColumns == 2,
              (0..<2).allSatisfy({ table.intersection(preview.rect(ofColumn: $0)).width >= 180 })
        else { throw Failure("Clipped rename preview: \(field), \(table)") }
        print("PASS · RENAME-06 layout · field \(field) · table \(table)")
        for row in 0..<2 {
            for col in 0..<2 {
                guard (preview.view(atColumn: col, row: row, makeIfNecessary: true) as? NSTextField)?.stringValue == expected[row][col]
                else { throw Failure("Preview differs from the visible order") }
            }
        }
        apply.performClick(nil)
        try wait("new paths and bytes") { !view.explorer.busy && disk(1) && view.explorer.undoAvailable }
        sendKey("z", code: 6, modifiers: .command, in: window, app: app)
        try wait("original paths and bytes") { !view.explorer.busy && disk(0) && !view.explorer.undoAvailable }
        sendKey("z", code: 6, modifiers: [.command, .shift], in: window, app: app)
        try wait("redone paths and bytes") { !view.explorer.busy && disk(1) && !view.explorer.redoAvailable }
        print("PASS · RENAME-06 · \(expected) · exact nested and file bytes after Apply, Undo, Redo")
    }

    private func checkComparison(in dir: URL, stream: URL, view: BrowserWindow, window: NSWindow, app: NSApplication) throws {
        let journal = root.appendingPathComponent(".journal/operations.json")
        let before = try Data(contentsOf: journal)
        func result(_ title: String, paths: [URL]) throws {
            try wait("comparison result sheet") { window.attachedSheet != nil }
            let fields = controls(window.attachedSheet).compactMap { ($0 as? NSTextField)?.stringValue }
            guard fields.contains(title), paths.allSatisfy({ url in fields.contains { $0.contains(url.path) } }),
                  let button = controls(window.attachedSheet).compactMap({ $0 as? NSButton }).first(where: { $0.title == "OK" })
            else { throw Failure("Unexpected comparison sheet \(fields)") }
            print("Package comparison · \(fields)")
            button.performClick(nil)
            try wait("comparison sheet dismissed") { window.attachedSheet == nil }
        }
        view.navigate(dir)
        try wait("search root") { view.tab.loaded && view.tab.items.count == 2 }
        view.search.stringValue = "Двойник.bin"
        view.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: view.search))
        try wait("same-name search pair") { view.tab.loaded && view.tab.items.map(\.name) == ["Двойник.bin", "Двойник.bin"] }
        try dispatchAdvanced("Сравнить содержимое файлов", view: view)
        try result("Содержимое совпадает", paths: ["Север", "Юг"].map { dir.appendingPathComponent($0 + "/Двойник.bin") })

        view.navigate(stream)
        try wait("binary pair") { view.tab.loaded && view.tab.items.count == 2 && view.tab.items.allSatisfy { $0.name.hasSuffix(".bin") } }
        let file = stream.appendingPathComponent("Б.bin")
        let tabs = view.tabs.count
        view.testingComparisonBlock = {
            guard !Thread.isMainThread else { throw Failure("Reading on main thread") }
            // The reader waits after its first real block while AppKit processes a shortcut on the main queue.
            try DispatchQueue.main.sync {
                self.sendKey("t", code: 17, modifiers: .command, in: window, app: app)
                guard view.tabs.count == tabs + 1 else { throw Failure("Window did not handle Command-T during the read") }
                let handle = try FileHandle(forWritingTo: file)
                defer { try? handle.close() }
                try handle.write(contentsOf: Data([0xA7]))
            }
        }
        defer { view.testingComparisonBlock = nil }
        try dispatchAdvanced("Сравнить содержимое файлов", view: view)
        try result("Не удалось завершить действие", paths: [file])
        guard try Data(contentsOf: journal) == before, view.tabs.count == tabs + 1,
              try Data(contentsOf: file).first == 0xA7 else { throw Failure("Unexpected history, window or bytes") }
        print("PASS · COMPARE-05 · both search paths, Command-T after first MiB, changed byte detected, journal identical")
    }
}
