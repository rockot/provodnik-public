import AppKit

final class Faults {
    enum Mode { case none, stop, access, full }
    var mode = Mode.none
    let reached = DispatchSemaphore(value: 0)
    let up = DispatchSemaphore(value: 0)

    func inject(_ phase: OperationPhase, _ url: URL) throws {
        if mode == .stop, phase == .copyingData, url.lastPathComponent == "Заметки.txt" {
            reached.signal()
            _ = up.wait(timeout: .now() + 12)
        }
        if mode == .access && phase == .beforeCopy {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
        }
        if mode == .full && phase == .copyingData {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        }
    }
}

@main
enum SupplementalChecks {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true).resolvingSymlinksInPath()
        let app = NSApplication.shared
        let defaults = UserDefaults(suiteName: "dev.rockot.provodnik.drag." + root.lastPathComponent)!
        let faults = Faults()
        let explorer = try ExplorerApplication(defaults: defaults, storage: root.appendingPathComponent("Journal"),
                                                testRoot: root, hook: faults.inject)
        let from = root.appendingPathComponent("Загрузки")
        let to = root.appendingPathComponent("Проект")
        let input = from.appendingPathComponent("Смета.csv")
        let output = to.appendingPathComponent("Смета.csv")
        app.setActivationPolicy(.regular)
        app.delegate = explorer
        _ = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { _ in
            do {
                guard let view = explorer.windows.first else { throw NSError(domain: "No window", code: 1) }
                view.navigate(from)
                view.perform(.newTab)
                view.navigate(to)
                view.activateTab(0)
                let tab = (view.tabBar.arrangedSubviews[1] as! FolderTabView).button
                let info = DropInfo(window: view.window, file: input)
                guard tab.draggingEntered(info) == .move,
                    view.notice.stringValue == "Переместить → Проект" else {
                        throw NSError(domain: "Wrong drag mode or feedback", code: 2)
                    }
                RunLoop.current.run(until: Date().addingTimeInterval(0.65))
                guard view.active == 1, (view.tabBar.arrangedSubviews[1] as? FolderTabView)?.button === tab else {
                    throw NSError(domain: "Hover removed destination control", code: 3)
                }
                guard view.tableView(view.table, validateDrop: info, proposedRow: -1, proposedDropOperation: .on) == .move else {
                    throw NSError(domain: "Wrong accepted drop operation", code: 4)
                }
                guard view.tableView(view.table, acceptDrop: info, row: -1, dropOperation: .on) else {
                    throw NSError(domain: "Table rejected drop", code: 5)
                }
                let deadline = Date().addingTimeInterval(6)
                while explorer.busy && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.03)) }
                guard !explorer.busy, !FileOperations.exists(input), FileOperations.exists(output), view.notice.stringValue.contains("Готово: 1") else {
                    throw NSError(domain: "Drop did not move file", code: 6)
                }
                view.perform(.undo)
                let undoDeadline = Date().addingTimeInterval(6)
                while explorer.busy && Date() < undoDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.03)) }
                guard FileOperations.exists(input), !FileOperations.exists(output) else {
                    throw NSError(domain: "Undo did not restore file", code: 7)
                }
                print("PASS · R09 AppKit drag feedback, tab hover, accepted table drop, real move and undo")

                func wait(for check: () -> Bool) throws {
                    let deadline = Date().addingTimeInterval(6)
                    while !check() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.025)) }
                    if !check() { throw NSError(domain: "Timed out waiting for UI", code: 8) }
                }
                faults.mode = .stop
                let note = from.appendingPathComponent("Заметки.txt")
                let copiedNote = to.appendingPathComponent("Заметки.txt")
                view.transfer([input, note], to: to, mode: .copy)
                var paused = false
                try wait {
                    if !paused { paused = faults.reached.wait(timeout: .now()) == .success }
                    return paused
                }
                guard explorer.busy, view.notice.stringValue.contains("2 из 2"), FileOperations.exists(output) else {
                    faults.up.signal()
                    throw NSError(domain: "Second item did not pause after the first item", code: 9)
                }
                view.stopButton.performClick(nil)
                faults.up.signal()
                try wait { !explorer.busy }
                guard view.notice.stringValue.contains("Остановлено"), !FileOperations.exists(copiedNote),
                      FileOperations.exists(input), FileOperations.exists(note) else {
                    throw NSError(domain: "Stop did not preserve originals", code: 10)
                }
                view.perform(.undo)
                try wait { !explorer.busy && !FileOperations.exists(output) }
                print("PASS · F02 real AppKit Stop button, progress, disk and grouped Undo")

                var alertText = ""
                view.testingAlert = { alert in
                    alertText = alert.informativeText
                    return .alertFirstButtonReturn
                }
                for (fault, expected) in [(Faults.Mode.access, "Нет разрешения"), (.full, "На диске недостаточно места")] {
                    alertText = ""
                    faults.mode = fault
                    view.transfer([input], to: to, mode: .copy)
                    try wait { !explorer.busy && !alertText.isEmpty }
                    guard alertText.contains(expected), FileOperations.exists(input),
                          !FileOperations.exists(output) else {
                        throw NSError(domain: "Incorrect failure UI: " + alertText, code: 11)
                    }
                    faults.mode = .none
                    view.transfer([input], to: to, mode: .copy)
                    try wait { !explorer.busy && FileOperations.exists(output) }
                    view.perform(.undo)
                    try wait { !explorer.busy && !FileOperations.exists(output) }
                }
                print("PASS · F03 native alert distinguishes access and full disk, successful retry")

                let inbound = root.appendingPathComponent("Входящие", isDirectory: true)
                try FileManager.default.createDirectory(at: inbound, withIntermediateDirectories: false)
                let hidden = from.appendingPathComponent(".контроль.txt")
                let payload = Data("Контроль".utf8)
                try payload.write(to: hidden)
                view.navigate(from)
                try wait { view.tab.loaded }
                func require(_ condition: Bool, _ message: String) throws {
                    if !condition { throw NSError(domain: message, code: 12) }
                }
                func trigger(_ command: Command) throws {
                    let menu = view.overflowMenu()
                    guard let item = menu.items.first(where: { $0.title == command.title }), let action = item.action else {
                        throw NSError(domain: "Missing ⋯ command \(command)", code: 13)
                    }
                    try require(item.isEnabled && app.sendAction(action, to: item.target, from: item),
                                "⋯ did not invoke \(command)")
                }
                func checkOverflow() throws {
                    let menu = view.overflowMenu()
                    try require(menu.items.map(\.title) == BrowserWindow.overflowCommands.map(\.title), "TABS-05 menu order")
                    for (command, item) in zip(BrowserWindow.overflowCommands, menu.items) {
                        let systemItem = explorer.menuItem(command)
                        try require(item.isEnabled == explorer.validateMenuItem(systemItem), "TABS-05 same availability: \(command)")
                    }
                }
                view.window?.makeFirstResponder(view.table)
                view.table.deselectAll(nil)
                try checkOverflow()
                let row = view.tab.items.firstIndex { $0.name == "Заметки.txt" }!
                view.table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                try checkOverflow()
                view.testingAlert = { alert in
                    (alert.accessoryView as? NSTextField)?.stringValue = "Создано через меню"
                    return .alertFirstButtonReturn
                }
                try trigger(.newFolder)
                let created = from.appendingPathComponent("Создано через меню")
                try wait { !explorer.busy && FileOperations.exists(created) }
                try require(!view.tab.items.contains { $0.name == hidden.lastPathComponent }, "TABS-05 initially hides the control file")
                try trigger(.hidden)
                try wait { view.tab.items.contains { $0.name == hidden.lastPathComponent } }
                try require(try Data(contentsOf: hidden) == payload, "TABS-05 show hidden preserves bytes")
                try trigger(.choose)
                try wait { view.window?.attachedSheet is NSOpenPanel }
                (view.window?.attachedSheet as? NSOpenPanel)?.cancel(nil)
                try wait { view.window?.attachedSheet == nil }
                try require(view.tab.location.path == from.path, "TABS-05 cancel access preserves path")
                view.testingAlert = nil
                view.perform(.newTab)
                view.navigate(inbound)
                let destination = view.active
                let drag = (view.tabBar.arrangedSubviews[destination] as! FolderTabView).button
                view.activateTab(0)
                let noteDrop = DropInfo(window: view.window, file: note)
                let movedNote = inbound.appendingPathComponent(note.lastPathComponent)
                let noteBytes = try Data(contentsOf: note)
                try require(drag.draggingEntered(noteDrop) == .move, "TABS-05 direct AppKit tab feedback")
                try wait { view.active == destination }
                try require(drag.performDragOperation(noteDrop), "TABS-05 direct AppKit tab drop")
                try wait { !explorer.busy && !FileOperations.exists(note) && FileOperations.exists(movedNote) }
                try require(try Data(contentsOf: movedNote) == noteBytes, "TABS-05 exact destination bytes")
                view.perform(.undo)
                try wait { !explorer.busy && FileOperations.exists(note) && !FileOperations.exists(movedNote) }
                try require(try Data(contentsOf: note) == noteBytes, "TABS-05 exact Undo bytes")
                print("PASS · TABS-05 ⋯ parity, real folder and hidden item, cancel access, direct AppKit tab drop and Undo")

                view.activateTab(0)
                try require(drag.draggingEntered(noteDrop) == .move, "TABS-06 valid destination before order change")
                let earlier = (view.tabBar.arrangedSubviews[1] as! FolderTabView).closeButton
                earlier.performClick(nil)
                try wait { view.tab.location.path == inbound.path }
                try require(view.active != destination && drag.performDragOperation(noteDrop), "TABS-06 same target after index shift")
                try wait { !explorer.busy && FileOperations.exists(movedNote) }
                view.perform(.undo)
                try wait { !explorer.busy && FileOperations.exists(note) && !FileOperations.exists(movedNote) }
                view.activateTab(0)
                try require(drag.draggingEntered(noteDrop) == .move, "TABS-06 destination is valid before closure")
                let other = explorer.makeWindow(locations: [to], active: 0)
                let closing = (view.tabBar.arrangedSubviews[1] as! FolderTabView).closeButton
                closing.performClick(nil)
                try require(!drag.performDragOperation(noteDrop) && !explorer.busy
                            && FileOperations.exists(note) && !FileOperations.exists(movedNote)
                            && !FileOperations.exists(to.appendingPathComponent(note.lastPathComponent))
                            && other.tab.location.path == to.path, "TABS-06 cancelled stale drop never affects another window")
                view.window?.makeKeyAndOrderFront(nil)
                view.perform(.search)
                guard let editor = view.textEditor else { throw NSError(domain: "TABS-06 missing search editor", code: 14) }
                editor.string = "Текст остаётся"
                view.renderTabs()
                try require(view.textEditor === editor && editor.string == "Текст остаётся", "TABS-06 strip refresh preserves focus")
                print("PASS · TABS-06 stable destination over index changes, closed target rejected, search editor retained")

                other.window?.close()
                try FileManager.default.removeItem(at: hidden)
                try FileManager.default.removeItem(at: created)
                exit(0)
            } catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
        }
        withExtendedLifetime(explorer) { app.run() }
    }
}
