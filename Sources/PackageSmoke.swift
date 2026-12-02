import AppKit
import ZIPFoundation

// Exercise the distributed binary with an isolated preference domain and files created inside its sandbox.
final class PackageSmoke {
    private let root: URL
    private let defaultsName = "dev.rockot.provodnik.package-check." + UUID().uuidString
    private let files = FileManager.default
    private let payload = Data("Контрольный файл проверки ZIP\n".utf8)
    private var project: URL { root.appendingPathComponent("Проект", isDirectory: true) }
    private var inbound: URL { root.appendingPathComponent("Входящие", isDirectory: true) }
    private var control: URL { project.appendingPathComponent("Контроль.txt") }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("provodnik-package-check-" + UUID().uuidString, isDirectory: true)
            .resolvingSymlinksInPath().standardizedFileURL
        try files.createDirectory(at: project, withIntermediateDirectories: true)
        try files.createDirectory(at: inbound, withIntermediateDirectories: false)
        try payload.write(to: control, options: .atomic)
    }

    func makeExplorer() throws -> ExplorerApplication {
        guard let defaults = UserDefaults(suiteName: defaultsName) else { throw Failure("No isolated preferences") }
        return try ExplorerApplication(defaults: defaults, storage: root.appendingPathComponent(".journal"), testRoot: root)
    }

    func schedule(in app: NSApplication, explorer: ExplorerApplication) {
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { _ in
            let status: Int32
            do {
                try self.check(app, explorer: explorer)
                status = 0
            } catch {
                fputs("FAIL · package smoke: \(error.localizedDescription)\n", stderr)
                status = 1
            }
            explorer.defaults.removePersistentDomain(forName: self.defaultsName)
            explorer.windows.forEach { $0.window?.orderOut(nil) }
            try? self.files.removeItem(at: self.root)
            exit(status)
        }
    }

    func scheduleLayout(in app: NSApplication, explorer: ExplorerApplication, narrow: Bool) throws {
        setbuf(stdout, nil)
        for index in 1...40 {
            let folder = project.appendingPathComponent(String(format: "%03d Длинное название папки", index))
            try files.createDirectory(at: folder, withIntermediateDirectories: false)
            try Data("\(index)".utf8).write(to: folder.appendingPathComponent("Файл.txt"))
        }
        var seenWindow = false
        var previous = ""
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [self] timer in
            guard let view = explorer.windows.first, let window = view.window, window.isVisible else {
                if seenWindow {
                    timer.invalidate()
                    explorer.defaults.removePersistentDomain(forName: defaultsName)
                    try? files.removeItem(at: root)
                    app.terminate(nil)
                }
                return
            }
            if !seenWindow {
                seenWindow = true
                window.title = "Проводник · Приёмка 0.2-05"
                if narrow {
                    var frame = window.frame
                    frame.size = window.minSize
                    window.setFrame(frame, display: true)
                }
                view.navigate(project)
            }
            guard let split = view.tableScroll.superview as? NSSplitView else { return }
            let tree = Int(split.arrangedSubviews[0].frame.width.rounded())
            let table = Int(view.tableScroll.frame.width.rounded())
            let columns = view.table.tableColumns.enumerated().map { index, column in
                let edge = view.table.headerView.map { header in
                    let rect = header.convert(header.headerRect(ofColumn: index), to: nil)
                    return "@\(rect.maxX),\(window.frame.height - rect.midY)"
                } ?? ""
                return "\(column.identifier.rawValue)=\(Int(column.width.rounded()))\(edge)"
            }.joined(separator: " ")
            let sort = view.table.sortDescriptors.first.map { "\($0.key ?? ""):\($0.ascending)" } ?? ""
            let state = "window=\(Int(window.frame.width.rounded()))×\(Int(window.frame.height.rounded())) tree=\(tree) table=\(table) \(columns) sort=\(sort)"
            if state != previous { print(state); previous = state }
        }
    }

    private func check(_ app: NSApplication, explorer: ExplorerApplication) throws {
        try wait("initial window") { explorer.windows.first?.window?.isVisible == true }
        guard let view = explorer.windows.first, let window = view.window else { throw Failure("No AppKit window") }
        view.navigate(project)
        try wait("fixture file") { view.tab.items.contains { $0.name == control.lastPathComponent } }
        sendKey("t", code: 17, modifiers: .command, in: window, app: app)
        guard view.tabs.count == 2, view.active == 1, view.tab.location.path == project.path else {
            throw Failure("⌘T did not open the second tab")
        }

        func inboundRow() -> Int? {
            (0..<view.tree.numberOfRows).first { index in
                (view.tree.item(atRow: index) as? TreeNode)?.url?.path == inbound.path
            }
        }
        try wait("fixture folder in tree") { inboundRow() != nil }
        let row = inboundRow()!
        let rect = view.tree.rect(ofRow: row)
        let point = view.tree.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        guard let rightClick = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [],
                                                  timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                  clickCount: 1, pressure: 1) else { throw Failure("No right-click event") }
        var menuItems: [String] = []
        view.tree.testingContextPresentation = { menu, event in
            menuItems = menu.items.map(\.title)
            // Dismiss the real AppKit menu while it is tracking.
            let cancel = Timer(timeInterval: 0.15, repeats: false) { _ in menu.cancelTracking() }
            RunLoop.current.add(cancel, forMode: .eventTracking)
            NSMenu.popUpContextMenu(menu, with: event, for: view.tree)
            cancel.invalidate()
        }
        view.tree.rightMouseDown(with: rightClick)
        view.tree.testingContextPresentation = nil
        guard menuItems.contains(Command.openInNewTab.title), menuItems.contains(Command.copyPath.title),
              view.tabs.count == 2, view.tab.location.path == project.path else {
            throw Failure("Wrong tree context menu")
        }

        guard let item = view.tab.items.firstIndex(where: { $0.name == control.lastPathComponent }) else {
            throw Failure("No control file in the table")
        }
        window.makeFirstResponder(view.table)
        view.table.selectRowIndexes(IndexSet(integer: item), byExtendingSelection: false)
        sendKey("\u{7f}", code: 51, modifiers: .command, in: window, app: app)
        try wait("permanent deletion confirmation appeared") { window.attachedSheet != nil }
        guard let sheet = window.attachedSheet else { throw Failure("No confirmation sheet") }
        sendKey("\u{1b}", code: 53, in: sheet, app: app)
        try wait("Esc dismissed confirmation") { window.attachedSheet == nil }
        guard try Data(contentsOf: control) == payload, !explorer.busy else {
            throw Failure("Cancellation changed the test file")
        }
        try checkArchiveCommands(in: view, explorer: explorer, app: app)
        try checkExtractionAndProperties(in: view, explorer: explorer, app: app)
        try checkTableToTreeDrop(in: view, explorer: explorer, app: app, window: window)
        print("PASS · exact bundle \(Bundle.main.bundlePath)")
        print("PASS · two tabs, AppKit tree menu, Esc cancelled deletion, sandboxed ZIP creation and append with Undo")
    }

    private func checkTableToTreeDrop(in view: BrowserWindow, explorer: ExplorerApplication,
                                     app: NSApplication, window: NSWindow) throws {
        let sourceMaterials = inbound.appendingPathComponent("Материалы", isDirectory: true)
        let targetMaterials = project.appendingPathComponent("Материалы", isDirectory: true)
        let marker = sourceMaterials.appendingPathComponent("Соседняя папка.txt")
        let markerBytes = Data("Остаётся на месте\n".utf8)
        let source = inbound.appendingPathComponent("Смета.csv")
        let destination = targetMaterials.appendingPathComponent(source.lastPathComponent)
        try files.createDirectory(at: sourceMaterials, withIntermediateDirectories: false)
        try files.createDirectory(at: targetMaterials, withIntermediateDirectories: false)
        try markerBytes.write(to: marker)
        try payload.write(to: source)

        func checkDisk(moved: Bool) throws {
            let present = moved ? destination : source
            let absent = moved ? source : destination
            guard try Data(contentsOf: present) == payload, !FileOperations.exists(absent),
                  try Data(contentsOf: marker) == markerBytes,
                  !FileOperations.exists(project.appendingPathComponent(source.lastPathComponent)),
                  !FileOperations.exists(root.appendingPathComponent(sourceMaterials.lastPathComponent)) else {
                throw Failure("DND-02 changed the wrong item or folder")
            }
        }

        view.navigate(inbound)
        try wait("DND-02 source") { view.tab.items.contains { $0.url.path == source.path } }
        func treeNode(_ folder: URL) -> TreeNode? {
            (0..<view.tree.numberOfRows).lazy.compactMap { view.tree.item(atRow: $0) as? TreeNode }
                .first { $0.url?.path == folder.path }
        }
        try wait("DND-02 parents in tree") { treeNode(inbound) != nil && treeNode(project) != nil }
        guard let sourceParent = treeNode(inbound), let targetParent = treeNode(project),
              let row = view.tab.items.firstIndex(where: { $0.url.path == source.path }) else {
            throw Failure("DND-02 fixture is missing")
        }
        view.tree.expandItem(sourceParent)
        view.tree.expandItem(targetParent)
        try wait("DND-02 both Materials rows") { treeNode(sourceMaterials) != nil && treeNode(targetMaterials) != nil }
        guard let target = treeNode(targetMaterials) else { throw Failure("DND-02 target row is missing") }
        window.makeFirstResponder(view.table)
        view.table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        guard view.table.selectedRowIndexes == IndexSet(integer: row),
              let writer = view.table.dataSource?.tableView?(view.table, pasteboardWriterForRow: row) else {
            throw Failure("DND-02 selected file did not supply a pasteboard item")
        }
        let info = DropInfo(window: window, writers: [writer])
        let targetRow = view.tree.row(forItem: target)
        guard targetRow >= 0 else { throw Failure("DND-02 target is outside the outline") }
        view.tree.scrollRowToVisible(targetRow)
        let rect = view.tree.rect(ofRow: targetRow)
        info.draggingLocation = view.tree.convert(NSPoint(x: rect.midX, y: rect.minY + 2), to: nil)

        var result: OperationResult?
        view.testingDragModifiers = []
        view.testingResult = { result = $0 }
        defer { view.testingDragModifiers = nil; view.testingResult = nil }
        let onItem = NSOutlineViewDropOnItemIndex
        let earlierNotice = view.notice.stringValue
        let earlierUndo = explorer.undoAvailable
        let feedback = view.outlineView(view.tree, validateDrop: info, proposedItem: targetParent, proposedChildIndex: 0)
        guard feedback == .move, view.notice.stringValue.contains(target.title),
              !view.outlineView(view.tree, acceptDrop: info, item: targetParent, childIndex: onItem) else {
            throw Failure("DND-02 highlighted or accepted the parent instead of the row under the pointer")
        }
        try checkDisk(moved: false)
        guard view.outlineView(view.tree, validateDrop: info, proposedItem: target, proposedChildIndex: onItem) == .move else {
            throw Failure("DND-02 did not advertise a valid destination before cancellation")
        }
        view.tree.draggingExited(info)
        guard view.notice.stringValue == earlierNotice, explorer.undoAvailable == earlierUndo, result == nil else {
            throw Failure("Cancelling the packaged drop did not restore its previous state")
        }
        try checkDisk(moved: false)
        guard view.outlineView(view.tree, validateDrop: info, proposedItem: target, proposedChildIndex: onItem) == .move else {
            throw Failure("DND-02 rejected a fresh drop after cancellation")
        }
        guard view.outlineView(view.tree, acceptDrop: info, item: target, childIndex: onItem) else {
            throw Failure("DND-02 rejected the Materials row under the pointer")
        }
        try wait("DND-02 transfer finished") { result != nil && !explorer.busy }
        guard result?.errors.isEmpty == true, result?.completed.map(\.path) == [destination.path] else {
            throw Failure("DND-02 did not move the selected file to the exact target")
        }
        try checkDisk(moved: true)
        result = nil
        sendKey("z", code: 6, modifiers: .command, in: window, app: app)
        try wait("DND-02 Undo finished") { result != nil && !explorer.busy }
        guard result?.errors.isEmpty == true else { throw Failure("DND-02 Undo failed") }
        try checkDisk(moved: false)
        print("PASS · packaged DND-02 synthetic AppKit cancellation, drop, disk and one Command-Z")
    }

    private func checkExtractionAndProperties(in view: BrowserWindow, explorer: ExplorerApplication, app: NSApplication) throws {
        let source = project.appendingPathComponent("Контрольный.zip")
        let output = project.appendingPathComponent("Контрольный")
        let original = try Data(contentsOf: source)
        try wait("archive row visible") { view.tab.items.contains { $0.url.path == source.path } }
        guard let row = view.tab.items.firstIndex(where: { $0.url.path == source.path }),
              let command = view.context(row)?.item(withTitle: Command.extractZIP.title), command.isEnabled,
              let action = command.action else { throw Failure("No Extract All context command") }
        defer { view.testingAlert = nil; view.testingResult = nil }
        var proposed = ""
        var result: OperationResult?
        view.testingAlert = { alert in
            if alert.messageText == Command.extractZIP.title { proposed = alert.informativeText }
            return .alertFirstButtonReturn
        }
        view.testingResult = { result = $0 }
        guard app.sendAction(action, to: command.target, from: command) else { throw Failure("Extract All did not dispatch") }
        try wait("packaged extraction finished") { result != nil && !explorer.busy }
        let payload = Data("Существующая запись\n".utf8)
        guard result?.errors.isEmpty == true, result?.completed.map(\.path) == [output.path],
              proposed.contains(output.path), try Data(contentsOf: source) == original,
              try Data(contentsOf: output.appendingPathComponent("Прежний.txt")) == payload
        else { throw Failure(result?.errors.map(\.localizedDescription).joined(separator: "\n") ?? "Wrong packaged extraction") }

        try wait("result row loaded") { view.tab.items.contains { $0.url.path == output.path } }
        guard let resultRow = view.tab.items.firstIndex(where: { $0.url.path == output.path }), let window = view.window else {
            throw Failure("Extracted folder missing from table")
        }
        window.makeFirstResponder(view.table)
        view.table.selectRowIndexes(IndexSet(integer: resultRow), byExtendingSelection: false)
        sendKey("i", code: 34, modifiers: .command, in: window, app: app)
        try wait("packaged properties calculated") { view.propertiesPanel?.result != nil }
        guard let panel = view.propertiesPanel, panel.window?.isVisible == true, panel.result?.bytes == UInt64(payload.count),
              panel.facts.stringValue.contains(output.path) else { throw Failure("Wrong packaged Properties") }
        panel.close()
        print("PASS · packaged Extract All, unchanged source ZIP and exact physical bytes, Properties via ⌘I")
    }

    private func checkArchiveCommands(in view: BrowserWindow, explorer: ExplorerApplication, app: NSApplication) throws {
        let zip = project.appendingPathComponent("Контрольный.zip")
        let oldPayload = Data("Существующая запись\n".utf8)
        func makeArchive() throws {
            let archive = try Archive(url: zip, accessMode: .create)
            try archive.addEntry(with: "Прежний.txt", type: .file, uncompressedSize: Int64(oldPayload.count)) { _, _ in oldPayload }
        }
        try makeArchive()
        let before = try Data(contentsOf: zip)
        defer { view.testingFilePicker = nil; view.testingResult = nil }
        guard let row = view.tab.items.firstIndex(where: { $0.name == control.lastPathComponent }),
              let command = view.context(row)?.item(withTitle: Command.addToZIP.title),
              command.isEnabled, let action = command.action else { throw Failure("No ZIP context command") }
        var result: OperationResult?
        view.testingFilePicker = { _, complete in complete(zip) }
        view.testingResult = { result = $0 }
        guard app.sendAction(action, to: command.target, from: command) else { throw Failure("ZIP action not dispatched") }
        try wait("archive update finished") { result != nil && !explorer.busy }
        guard result?.errors.isEmpty == true, result?.completed.count == 1 else {
            throw Failure(result?.errors.map(\.localizedDescription).joined(separator: "\n") ?? "ZIP append didn't complete")
        }
        let updated = try Archive(url: zip, accessMode: .read)
        let entries = try updated.checkedEntries(beforeEntry: {})
        var records: [String: Data] = [:]
        for item in entries {
            var bytes = Data()
            let crc = try updated.extract(item) { bytes.append($0) }
            guard crc == item.checksum else { throw Failure("ZIP checksum mismatch") }
            records[item.path] = bytes
        }
        guard records == ["Прежний.txt": oldPayload, control.lastPathComponent: payload],
              FileOperations.exists(control) else { throw Failure("Wrong packaged ZIP contents") }
        result = nil
        view.perform(.undo)
        try wait("archive Undo finished") { result != nil && !explorer.busy }
        guard try Data(contentsOf: zip) == before else { throw Failure("Packaged ZIP Undo didn't restore the archive") }

        guard let row = view.tab.items.firstIndex(where: { $0.name == control.lastPathComponent }),
              let command = view.context(row)?.item(withTitle: Command.createZIP.title), command.isEnabled,
              let action = command.action else { throw Failure("No Create ZIP context command") }
        let created = project.appendingPathComponent("Контроль.zip")
        var pickerOpened = false
        view.testingFilePicker = { _, complete in pickerOpened = true; complete(nil) }
        result = nil
        guard app.sendAction(action, to: command.target, from: command) else { throw Failure("Create ZIP action not dispatched") }
        try wait("new ZIP created") { result != nil && !explorer.busy }
        guard result?.completed.map(\.path) == [created.path], !pickerOpened, view.window?.attachedSheet == nil
        else { throw Failure(result?.errors.map(\.localizedDescription).joined(separator: "\n") ?? "ZIP creation didn't complete") }
        let newZIP = try Archive(url: created, accessMode: .read)
        let newEntries = try newZIP.checkedEntries(beforeEntry: {})
        guard newEntries.count == 1, let member = newEntries.first, member.path == control.lastPathComponent
        else { throw Failure("Wrong name in created ZIP") }
        var content = Data()
        let crc = try newZIP.extract(member) { content.append($0) }
        guard crc == member.checksum, content == payload else { throw Failure("Wrong data in created ZIP") }
        result = nil
        view.perform(.undo)
        try wait("new ZIP Undo finished") { result != nil && !explorer.busy }
        guard !FileOperations.exists(created), try Data(contentsOf: control) == payload, try Data(contentsOf: zip) == before
        else { throw Failure("Packaged Undo didn't remove only the created ZIP") }
    }

    private func wait(_ label: String, until condition: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(8)
        while !condition() {
            guard Date() < deadline else { throw Failure("Timed out: " + label) }
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
    }

    private func sendKey(_ characters: String, code: UInt16, modifiers: NSEvent.ModifierFlags = [],
                         in window: NSWindow, app: NSApplication) {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                           context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                           isARepeat: false, keyCode: code) else { return }
        app.sendEvent(event)
    }
}
