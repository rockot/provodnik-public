import AppKit

extension PackageSmoke {
    func makePlacesExplorer(session: UUID) throws -> ExplorerApplication {
        let suite = "dev.rockot.provodnik.places." + session.uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { throw Failure("No isolated Places profile") }
        // Keep only permissions previously granted to the signed application. Tabs, pins and history are isolated.
        if defaults.object(forKey: "permissions") == nil, let grants = UserDefaults.standard.data(forKey: "permissions") {
            defaults.set(grants, forKey: "permissions")
        }
        let explorer = try ExplorerApplication(defaults: defaults, storage: root.appendingPathComponent(".journal"))
        try explorer.access.add(root)
        return explorer
    }

    func schedulePlaces(in app: NSApplication, explorer: ExplorerApplication) {
        setbuf(stdout, nil)
        Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [self] _ in
            do {
                guard let view = explorer.front, let window = view.window else { throw Failure("No Places window") }
                window.title = "Проводник · Приёмка мест"
                view.navigate(root)
                try wait("папка стенда") { view.tab.loaded && view.tab.location.path == root.path }
                try checkTableToTreeDrop(in: view, explorer: explorer, app: app, window: window)
                try checkPlacesDrop(in: view, app: app, window: window)
                view.navigate(root)
                if !explorer.favorites.contains(root) { view.perform(.pin) }
                print("READY · PLACES-09–12 · " + root.path)
                var previous = ""
                Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak view] timer in
                    guard let view, view.window?.isVisible == true else { timer.invalidate(); return }
                    guard view.tab.loaded, view.tab.failure == nil else { return }
                    let path = view.tab.location.path
                    if previous != path {
                        print("OPEN · " + path)
                        previous = path
                    }
                }
            } catch {
                print("FAIL · ZIP Places · " + error.localizedDescription)
                exit(1)
            }
        }
    }

    private func checkPlacesDrop(in view: BrowserWindow, app: NSApplication, window: NSWindow) throws {
        let project = root.appendingPathComponent("Проект", isDirectory: true)
        let id = UUID().uuidString
        let paths = ["A", "B"].map { project.appendingPathComponent("Places-" + id + "-" + $0 + ".bin") }
        let data = [Data([0, 0xff, 7]), Data([1, 0, 0x80])]
        for (path, bytes) in zip(paths, data) { try bytes.write(to: path, options: .withoutOverwriting) }
        view.navigate(project)
        try wait("пара в окне") { paths.allSatisfy { url in view.tab.items.contains { $0.url.path == url.path } } }
        guard let trash = (0..<view.tree.numberOfRows).compactMap({ view.tree.item(atRow: $0) as? TreeNode })
            .first(where: { $0.kind == .trash }) else { throw Failure("Нет строки Корзина") }

        func checkOriginals() throws {
            for (url, bytes) in zip(paths, data) where (try? Data(contentsOf: url)) != bytes {
                throw Failure("Не совпадают исходные байты " + url.path)
            }
        }
        func drop() throws {
            let rows = IndexSet(view.tab.items.indices.filter { index in paths.contains { $0.path == view.tab.items[index].url.path } })
            let writers = rows.compactMap { view.table.dataSource?.tableView?(view.table, pasteboardWriterForRow: $0) }
            guard writers.count == 2 else { throw Failure("Нет двух исходных URL") }
            window.makeFirstResponder(view.table)
            view.table.selectRowIndexes(rows, byExtendingSelection: false)
            let info = DropInfo(window: window, writers: writers)
            let row = view.tree.row(forItem: trash)
            view.tree.scrollRowToVisible(row)
            let rect = view.tree.rect(ofRow: row)
            info.draggingLocation = view.tree.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
            let onItem = NSOutlineViewDropOnItemIndex
            guard view.outlineView(view.tree, validateDrop: info, proposedItem: trash, proposedChildIndex: onItem) == .move,
                  view.outlineView(view.tree, acceptDrop: info, item: trash, childIndex: onItem) else {
                throw Failure("Сброс в Корзину не принят")
            }
        }
        func controls(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(controls) }
        var result: OperationResult?
        view.testingResult = { result = $0 }
        defer { view.testingResult = nil }
        try drop()
        try wait("панель отмены") { window.attachedSheet != nil }
        try checkOriginals()
        sendKey("\u{1b}", code: 53, in: window.attachedSheet!, app: app)
        try wait("Esc") { window.attachedSheet == nil }
        try checkOriginals()
        guard result == nil else { throw Failure("Esc вызвал операцию") }
        try drop()
        try wait("панель подтверждения") { window.attachedSheet?.contentView != nil }
        let fields = controls(window.attachedSheet!.contentView!)
        guard fields.compactMap({ $0 as? NSTextField }).contains(where: { $0.stringValue.contains("объектов: 2") }),
              let yes = fields.compactMap({ $0 as? NSButton }).first(where: { $0.title == "Переместить" })
        else { throw Failure("Нет подтверждения для двух объектов") }
        yes.performClick(nil)
        try wait("групповая операция") { !view.explorer.busy && result != nil }
        guard let moved = result, moved.errors.isEmpty, moved.completed.count == 2,
              paths.allSatisfy({ !FileOperations.exists($0) }) else {
            throw Failure("Корзина: " + (result?.errors.map(\.localizedDescription).joined(separator: ", ") ?? "нет результата"))
        }
        for (original, bytes) in zip(paths, data) {
            guard let trashed = moved.trashLocations[original], (try? Data(contentsOf: trashed)) == bytes else {
                throw Failure("Не совпадают байты в Корзине для " + original.lastPathComponent)
            }
        }
        print("TRASH · " + moved.trashLocations.values.map(\.path).joined(separator: " | "))
        let marker = project.appendingPathComponent("Маркер ' " + id + " #", isDirectory: true)
        let child = "Содержимое.txt"
        try FileManager.default.createDirectory(at: marker, withIntermediateDirectories: false)
        try data[0].write(to: marker.appendingPathComponent(child))
        var trashedMarker: NSURL?
        try FileManager.default.trashItem(at: marker, resultingItemURL: &trashedMarker)
        guard let markerReceipt = trashedMarker as URL? else { throw Failure("Нет системного пути маркера") }
        defer {
            if FileOperations.exists(markerReceipt), !FileOperations.exists(marker) {
                try? FileManager.default.moveItem(at: markerReceipt, to: marker)
            }
        }

        let subject = view.tab
        let tabCount = view.tabs.count
        let finderPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier
        func finderWindows() throws -> [Int] {
            guard let finderPID, let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]]
            else { throw Failure("Нет списка окон Finder") }
            return windows.filter {
                $0[kCGWindowOwnerPID as String] as? Int32 == finderPID && $0[kCGWindowLayer as String] as? Int == 0
            }.compactMap { $0[kCGWindowNumber as String] as? Int }
        }
        let before = try finderWindows()
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        func hasRow(_ name: String) -> Bool {
            guard let index = subject.items.firstIndex(where: { $0.name == name }),
                  let cell = view.table.view(atColumn: 0, row: index, makeIfNecessary: true) else { return false }
            return controls(cell).compactMap { $0 as? NSTextField }.contains { $0.stringValue == name }
        }
        func waitForList(_ title: String, _ match: @escaping () -> Bool) throws {
            try wait(title, timeout: 120) { subject.loaded && (subject.failure != nil || match()) }
            if let error = subject.failure { throw Failure(title + " · " + error) }
        }
        view.tree.open(trash)
        try waitForList("таблица Корзины") { hasRow(markerReceipt.lastPathComponent) && paths.allSatisfy { hasRow($0.lastPathComponent) } }
        guard view.tab === subject, view.tabs.count == tabCount, subject.location == FinderTrash.root,
              !view.enabled(.newFolder), !view.enabled(.paste),
              try finderWindows() == before,
              front != ProcessInfo.processInfo.processIdentifier || NSWorkspace.shared.frontmostApplication?.processIdentifier == front
        else { throw Failure("Щелчок изменил окно Finder, активную вкладку или её команды") }
        let folderIndex = subject.items.firstIndex { $0.name == markerReceipt.lastPathComponent && $0.folder }!
        view.table.selectRowIndexes(IndexSet(integer: folderIndex), byExtendingSelection: false)
        view.openSelection()
        try waitForList("вложенная удалённая папка") { hasRow(child) }
        guard subject.items.count == 1, subject.items[0].size == data[0].count, subject.items[0].date != nil
        else { throw Failure("Не совпали метаданные вложенного файла") }
        view.perform(.up)
        try waitForList("вверх в Корзину") { subject.location == FinderTrash.root && hasRow(markerReceipt.lastPathComponent) }
        view.perform(.back)
        try waitForList("назад к вложенному файлу") { hasRow(child) }
        view.perform(.forward)
        try waitForList("вперёд в Корзину") { subject.location == FinderTrash.root && paths.allSatisfy { hasRow($0.lastPathComponent) } }
        guard view.explorer.undoAvailable else { throw Failure("Нет групповой отмены") }
        result = nil
        sendKey("z", code: 6, modifiers: .command, in: window, app: app)
        try wait("⌘Z") { result != nil && !view.explorer.busy }
        try checkOriginals()
        try waitForList("Корзина обновилась после ⌘Z") {
            hasRow(markerReceipt.lastPathComponent) && paths.allSatisfy { original in
                !subject.items.contains { $0.name == original.lastPathComponent }
            }
        }
        try FileManager.default.moveItem(at: markerReceipt, to: marker)
        guard try Data(contentsOf: marker.appendingPathComponent(child)) == data[0], !FileOperations.exists(markerReceipt),
              try finderWindows() == before else { throw Failure("Проверка возврата маркера или окон Finder") }
        print("PASS · PLACES-12 · current tab, system Trash rows and metadata, nested folder, Up/Back/Forward, unchanged Finder windows, Esc and one Undo")

    }
}
