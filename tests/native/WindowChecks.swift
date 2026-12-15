import AppKit
import QuickLookUI

private struct CheckFailure: LocalizedError {
    let reason: String
    var errorDescription: String? { reason }
}

@main
struct WindowChecks {
    static func main() {
        setbuf(stdout, nil)
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        do {
            let args = CommandLine.arguments
            let root = URL(fileURLWithPath: args[1], isDirectory: true).resolvingSymlinksInPath()
            let defaults = UserDefaults(suiteName: "dev.rockot.provodnik.tests." + root.lastPathComponent)!
            let fault = ContextChecksFault()
            let explorer = try ExplorerApplication(defaults: defaults, storage: root.appendingPathComponent("Journal"),
                                                   testRoot: root) { phase, url in try fault.hook?(phase, url) }
            app.delegate = explorer
            _ = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { _ in
                do {
                    let checks = Checks(root: root, app: app, explorer: explorer)
                    if let id = args.last, let route = DragRoute(rawValue: id) { try checks.checkDragRoute(route) }
                    else if let id = args.last, id.hasPrefix("PLACES-") {
                        guard let scenario = PlacesCase(rawValue: id) else { throw CheckFailure(reason: "Unknown case " + id) }
                        try checks.checkPlaces(scenario)
                    }
                    else if let id = args.last, id.hasPrefix("MENU-ALT-") {
                        guard let scenario = AdvancedMenuCase(rawValue: id) else { throw CheckFailure(reason: "Unknown case " + id) }
                        try checks.checkAdvancedMenu(scenario)
                    }
                    else if let id = args.last, let scenario = AdvancedFileCase(rawValue: id) {
                        try checks.checkAdvancedFiles(scenario, fault: fault)
                    }
                    else if let id = args.last, let scenario = PinnedOpenWithCase(rawValue: id) { try checks.checkPinnedOpenWith(scenario) }
                    else if args.contains("--resume") { try checks.resume() }
                    else if args.contains("--iteration") { try checks.runIteration() }
                    else if args.contains("--0.2-02") { try checks.checkZIPCreation(fault) }
                    else if args.contains("--0.2-03") { try checks.runContextChecks(fault) }
                    else if args.contains("--0.2-05-layout") { try checks.checkLayout() }
                    else if args.contains("--0.2-05-layout-resume") { try checks.checkLayoutResume() }
                    else if args.contains("--0.2-05-properties") { try checks.checkProperties() }
                    else if args.contains("--0.2-05-extraction") { try checks.checkExtraction(fault) }
                    else if args.contains("--0.2-05-extraction-interrupt") { try checks.interruptExtraction(fault) }
                    else if args.contains("--0.2-05-extraction-resume") { try checks.resumeExtraction() }
                    else if args.contains("--open-with-system") { try checks.checkSystemOpenWith() }
                    else { try checks.run() }
                    fflush(stdout)
                    exit(0)
                } catch {
                    fputs("FAIL · \(error.localizedDescription)\n", stderr)
                    exit(1)
                }
            }
            withExtendedLifetime(explorer) { app.run() }
        } catch {
            fputs("FAIL · \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}

struct Checks {
    let root: URL
    let app: NSApplication
    let explorer: ExplorerApplication
    var source: URL { root.appendingPathComponent("Загрузки") }
    var target: URL { root.appendingPathComponent("Проект") }
    var view: BrowserWindow { explorer.windows[0] }

    func expect(_ state: Bool, _ message: String) throws {
        guard state else { throw CheckFailure(reason: message) }
    }

    func wait(_ label: String, timeout: TimeInterval = 8, until condition: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            try expect(Date() < deadline, label + debugState())
            RunLoop.current.run(until: Date().addingTimeInterval(0.012))
        }
    }

    func debugState() -> String {
        guard let window = explorer.windows.first else { return " | no windows" }
        let names = window.tab.items.prefix(12).map(\.name)
        let selected = window.selected.prefix(12).map(\.lastPathComponent)
        let path = window.tab.location.path
        return " | tab=\(path) busy=\(explorer.busy) cut=\(explorer.pendingCut.count)"
            + " files=\(names) (\(window.tab.items.count) total) selected=\(selected) message=\(window.notice.stringValue)"
    }

    func key(_ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = [],
             ignoring: String? = nil, window: NSWindow? = nil) {
        let win = window ?? view.window!
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber,
                                     context: nil, characters: characters, charactersIgnoringModifiers: ignoring ?? characters,
                                     isARepeat: false, keyCode: code)!
        app.sendEvent(event)
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))
    }

    func select(_ names: [String]) throws {
        let rows = IndexSet(view.tab.items.indices.filter { names.contains(view.tab.items[$0].name) })
        try expect(rows.count == names.count, "missing rows \(names)")
        view.window?.makeFirstResponder(view.table)
        view.table.selectRowIndexes(rows, byExtendingSelection: false)
    }

    func verifyDisk(_ state: String) throws {
        let python = Process()
        python.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        python.arguments = ["python3", "tests/acceptance/stand.py", "check", root.path, state]
        try python.run()
        python.waitUntilExit()
        try expect(python.terminationStatus == 0, "disk snapshot \(state)")
    }

    func content(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    func waitForFiles(_ label: String) throws {
        try wait(label) { !explorer.busy && view.tab.loaded && view.tab.failure == nil }
    }

    func run() throws {
        try wait("initial AppKit window must be visible and loaded") {
            !explorer.windows.isEmpty && view.window?.isVisible == true && view.tab.loaded
        }
        view.testingAlert = { alert in
            if alert.messageText.contains("уже есть") {
                if !alert.informativeText.contains("46 байт") || !alert.informativeText.contains("16 байт") {
                    fputs("Неверные данные диалога: \(alert.informativeText)\n", stderr)
                    exit(10)
                }
                return .alertFirstButtonReturn
            }
            fputs("Неожиданный диалог: \(alert.informativeText)\n", stderr)
            exit(11)
        }
        view.navigate(source)
        try waitForFiles("Загрузки")
        key(17, "t", .command)
        try expect(view.tabs.count == 2, "⌘T")
        view.navigate(target)
        try waitForFiles("Проект")
        key(48, "\t", .control)
        try expect(view.tab.location.path == source.path, "Ctrl+Tab")

        try select(["Договор.txt", "Смета.csv"])
        key(7, "x", .command)
        try expect(explorer.pendingCut.count == 2, "⌘X")
        try verifyDisk("baseline")
        key(48, "\t", .control)
        key(9, "v", .command)
        try wait("B04 destination updated") { view.selected.count == 2 && view.tab.items.contains { $0.name == "Договор (2).txt" } }
        try verifyDisk("kept-both")
        key(6, "z", .command)
        try wait("B04 return") { !explorer.busy && !view.tab.items.contains { $0.name == "Договор (2).txt" } }
        try verifyDisk("baseline")
        print("B04 · AppKit, clipboard, conflict sheet fields, selection, grouped undo and disk")

        key(48, "\t", .control)
        try select(["Смета.csv"])
        key(7, "ч", .command)
        try expect(!explorer.pendingCut.isEmpty, "Russian ⌘X")
        key(53, "\u{1b}")
        try expect(explorer.pendingCut.isEmpty, "cut cancellation")
        key(48, "\t", .control)
        key(9, "м", .command)
        try verifyDisk("baseline")
        print("B05 · Escape cancels Russian-layout cut")

        key(48, "\t", .control)
        try select(["Смета.csv"])
        key(8, "с", .command)
        try expect(explorer.clipboardURLs.first?.lastPathComponent == "Смета.csv", "Russian ⌘C URL")
        key(48, "\t", .control)
        key(9, "м", .command)
        try wait("copied list") { !explorer.busy && view.tab.items.contains { $0.name == "Смета.csv" } }
        try verifyDisk("copied")
        key(6, "я", .command)
        try wait("undo") { !explorer.busy && !view.tab.items.contains { $0.name == "Смета.csv" } }
        try verifyDisk("baseline")
        key(6, "Я", [.shift, .command])
        try wait("redo") { !explorer.busy && view.tab.items.contains { $0.name == "Смета.csv" } }
        try verifyDisk("copied")
        key(6, "z", .command)
        try wait("undo redo") { !explorer.busy && !view.tab.items.contains { $0.name == "Смета.csv" } }
        print("B06/K03 · AppKit event route, Russian physical keys, copy/undo/redo")

        key(48, "\t", .control)
        key(0, "a", .command)
        try expect(view.selected.count == 5, "select every visible row")
        key(0, "a", [.option, .command])
        try expect(view.selected.isEmpty, "deselect every row")
        try select(["Заметки.txt"])
        key(0, "\u{1}", .control, ignoring: "a")
        try expect(view.selected.count == 1, "physical Control not bound")
        key(120, String(UnicodeScalar(NSF2FunctionKey)!))
        try expect(view.textEditor?.selectedRange().length == "Заметки".count, "F2 base only")
        key(53, "\u{1b}")
        key(36, "\r", .command)
        try expect(view.textEditor != nil, "⌘Return rename")
        view.textEditor?.insertText("Черновик", replacementRange: view.textEditor!.selectedRange())
        key(36, "\r")
        let renamed = source.appendingPathComponent("Черновик.txt")
        try wait("rename on disk") { !explorer.busy && FileOperations.exists(renamed) }
        key(5, "g", [.command, .shift])
        try expect(view.textEditor?.string == source.path, "path focus")
        key(51, "\u{7f}")
        try expect(view.textEditor?.string.isEmpty == true, "Backspace edits path")
        key(53, "\u{1b}")
        key(6, "z", .command)
        try wait("rename undone") { !explorer.busy && !FileOperations.exists(renamed) }
        try verifyDisk("baseline")
        print("B07/K01 · AppKit select, edit and undo with distinct focus")

        for field in ["path", "search", "rename"] {
            switch field {
            case "path": key(5, "g", [.command, .shift])
            case "search": key(3, "f", .command)
            default:
                try select(["Заметки.txt"])
                key(36, "\r", .shift)
            }
            guard let editor = view.textEditor else { throw CheckFailure(reason: "focus in " + field) }
            editor.selectAll(nil)
            editor.insertText("Первая версия", replacementRange: editor.selectedRange())
            key(0, "ф", .command)
            key(8, "с", .command)
            editor.insertText("Вторая", replacementRange: editor.selectedRange())
            key(0, "a", .command)
            key(9, "v", .command)
            try expect(editor.string == "Первая версия", field + " text paste")
            key(0, "a", .command)
            key(7, "x", .command)
            try expect(editor.string.isEmpty, field + " text cut")
            key(6, "z", .command)
            try expect(editor.string == "Первая версия", field + " text undo")
            key(6, "z", [.command, .shift])
            try expect(editor.string.isEmpty, field + " text redo")
            key(53, "\u{1b}")
            try wait("cleared " + field) { view.tab.items.count == 5 }
            try verifyDisk("baseline")
        }
        print("K02 · path, search and rename editors with both shortcut layouts, copy, cut, paste, undo and redo")

        for letter in ["З", "а", "м", "е"] { key(1, letter) }
        try expect(view.selected.first?.lastPathComponent == "Заметки.txt", "prefix matches Notes")
        key(3, "f", .command)
        try expect(view.search.currentEditor() != nil, "search focus")
        view.textEditor?.insertText("План", replacementRange: view.textEditor!.selectedRange())
        key(36, "\r")
        try wait("recursive query") { view.tab.items.count == 1 && view.tab.items[0].name == "План.txt" }
        key(0, "a", .command)
        try expect(view.selected.count == 1, "select search result")
        key(53, "\u{1b}")
        try wait("clear search") { view.tab.items.count == 5 }
        view.navigate(source.appendingPathComponent("Материалы"))
        try waitForFiles("entered child")
        key(126, String(UnicodeScalar(NSUpArrowFunctionKey)!), .command)
        try wait("up selects child") { view.selected.first?.lastPathComponent == "Материалы" }
        key(33, "[", .command)
        try expect(view.tab.location.lastPathComponent == "Материалы", "history back")
        key(30, "]", .command)
        try expect(view.tab.location.path == source.path, "history forward")
        try wait("source listed again") { view.tab.items.count == 5 }
        key(5, "g", [.command, .shift])
        if let editor = view.textEditor {
            editor.insertText(source.appendingPathComponent("Несуществующая").path, replacementRange: editor.selectedRange())
        }
        key(36, "\r")
        try expect(view.notice.stringValue.contains("Несуществующая") && view.tab.location.path == source.path,
                   "invalid path shows cause without changing directory")
        key(53, "\u{1b}")
        try expect(view.path.isHidden && view.tab.items.count == 5, "recover from invalid address")
        print("B01/B03/R01/R02 · window histories, path focus and nested file search")

        key(48, "\t", .control)
        view.navigate(source)
        try waitForFiles("second view of source folder")
        key(48, "\t", .control)
        try select(["Смета.csv"])
        let external = source.appendingPathComponent("Извне.txt")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/touch")
        process.arguments = [external.path]
        try process.run()
        process.waitUntilExit()
        try wait("external change in both tabs") {
            view.tabs.allSatisfy { $0.items.contains { $0.name == "Извне.txt" } }
        }
        let renamedExternal = source.appendingPathComponent("Готово.txt")
        let renameProcess = Process()
        renameProcess.executableURL = URL(fileURLWithPath: "/bin/mv")
        renameProcess.arguments = [external.path, renamedExternal.path]
        try renameProcess.run()
        renameProcess.waitUntilExit()
        try wait("external rename in both tabs") {
            view.tabs.allSatisfy { $0.items.contains { $0.name == "Готово.txt" } && !$0.items.contains { $0.name == "Извне.txt" } }
        }
        try expect(view.selected.map(\.lastPathComponent) == ["Смета.csv"], "watch preserves unrelated selection")
        try FileManager.default.removeItem(at: renamedExternal)
        try wait("watch delivered removal") { !view.tab.items.contains { $0.name == "Готово.txt" } }
        key(48, "\t", .control)
        view.navigate(target)
        try waitForFiles("restore second tab")
        key(48, "\t", .control)
        print("R12 · both AppKit tabs receive an external creation and rename, retaining selection")
        try moreCases()
    }

    func resume() throws {
        try wait("restored app window") { !explorer.windows.isEmpty && view.tab.loaded }
        try expect(view.tabs.count == 2 && view.active == 1, "session tabs restored")
        try expect(view.tabs[0].location.path == source.path, "first session path")
        try expect(view.tab.location.path == target.appendingPathComponent("Материалы").path, "active session folder")
        try expect(explorer.favorites.map(\.path).contains(view.tab.location.path), "pinned folder persisted")
        key(17, "t", [.control, .command])
        try expect(explorer.favorites.isEmpty, "keyboard unpin")
        print("R13/R16 · restarted process restores tabs, active folder and pins")
    }

    func moreCases() throws {
        let launchedWindow = view.window
        key(45, "n", .command)
        try wait("second window") { explorer.windows.count == 2 }
        let extraWindow = explorer.windows[1].window!
        key(13, "w", .command, window: extraWindow)
        try wait("original window remains") { explorer.windows.count == 1 && view.window === launchedWindow }
        try expect(Command.key(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                                timestamp: 0, windowNumber: view.window!.windowNumber, context: nil,
                                                characters: "\t", charactersIgnoringModifiers: "\t",
                                                isARepeat: false, keyCode: 48)!) == nil, "⌘Tab remains system-managed")
        view.table.deselectAll(nil)
        let copyItem = explorer.menuItem(.copy)
        let cutItem = explorer.menuItem(.cut)
        try expect(copyItem.keyEquivalent == "c" && copyItem.keyEquivalentModifierMask == .command,
                   "copy shows the normal menu shortcut")
        try expect(!explorer.validateMenuItem(copyItem) && !explorer.validateMenuItem(cutItem), "menu disabled without selection")
        try select(["Смета.csv"])
        try expect(explorer.validateMenuItem(copyItem) && explorer.validateMenuItem(cutItem), "menu enabled after selecting")
        print("K04/K06 · new window, close command, Cmd-Tab ownership and live menu validation")

        try select(["Смета.csv"])
        key(8, "c", [.option, .command])
        try expect(NSPasteboard.general.string(forType: .string)?.hasSuffix("/Загрузки/Смета.csv") == true,
                   "copy path")
        key(2, "d", .command)
        try wait("duplicate") { view.tab.items.contains { $0.name == "Смета (2).csv" } }
        try expect(content(source.appendingPathComponent("Смета (2).csv")) == content(source.appendingPathComponent("Смета.csv")),
                   "duplicate bytes")
        key(6, "z", .command)
        try wait("duplicate undone") { !view.tab.items.contains { $0.name == "Смета (2).csv" } }
        try verifyDisk("baseline")
        let invisible = source.appendingPathComponent(".черновик")
        try Data("тест".utf8).write(to: invisible)
        key(47, ".", .command)
        try wait("show hidden files") { view.tab.items.contains { $0.name == ".черновик" } }
        key(47, ".", .command)
        try wait("hide hidden files") { !view.tab.items.contains { $0.name == ".черновик" } }
        try expect(content(invisible) == "тест", "hidden file stays on disk")
        try FileManager.default.removeItem(at: invisible)
        print("K08 · copy path, duplicate, undo, toggle hidden")

        try select(["Смета.csv"])
        key(8, "c", .command)
        key(48, "\t", .control)
        key(9, "v", [.option, .command])
        try wait("move pasted") { !explorer.busy && view.tab.items.contains { $0.name == "Смета.csv" } }
        try verifyDisk("moved")
        key(6, "z", .command)
        try wait("move paste undone") { !explorer.busy && !view.tab.items.contains { $0.name == "Смета.csv" } }
        try verifyDisk("baseline")
        print("K07 · paste as move via AppKit")

        let large = root.appendingPathComponent("Каталог 10000")
        view.navigate(large)
        key(48, "\t", .control)
        try expect(view.tab.location.path == source.path && view.tab.items.count == 5, "other tab remains usable")
        key(48, "\t", [.control, .shift])
        try wait("10,000 rows loaded", timeout: 15) { view.tab.items.count == 10000 }
        view.navigate(target)
        try waitForFiles("return after large directory")
        print("R14 · tab can switch while 10,000 entries load")

        let previousAlert = view.testingAlert
        view.testingAlert = { alert in
            if alert.messageText == "Новая папка" {
                (alert.accessoryView as? NSTextField)?.stringValue = "Согласование"
                return .alertFirstButtonReturn
            }
            if alert.messageText == "Новый пустой файл" {
                (alert.accessoryView as? NSTextField)?.stringValue = "Итог.txt"
                return .alertFirstButtonReturn
            }
            return previousAlert?(alert) ?? .abort
        }
        key(45, "N", [.command, .shift])
        try wait("new directory") { !explorer.busy && view.tab.items.contains { $0.name == "Согласование" } }
        let fresh = target.appendingPathComponent("Согласование")
        try select(["Согласование"])
        key(36, "\r")
        try wait("open newly created directory") { view.tab.location.path == fresh.path && view.tab.loaded }
        key(45, "n", [.command, .option])
        let empty = fresh.appendingPathComponent("Итог.txt")
        try wait("empty file") { !explorer.busy && FileOperations.exists(empty) }
        try expect(content(empty) == "", "empty text payload")
        key(6, "z", .command)
        try wait("empty file undone") { !explorer.busy && !FileOperations.exists(empty) }
        key(126, String(UnicodeScalar(NSUpArrowFunctionKey)!), .command)
        try waitForFiles("parent of folder")
        key(6, "z", .command)
        try wait("folder undone") { !explorer.busy && !FileOperations.exists(fresh) }
        try verifyDisk("baseline")
        view.testingAlert = previousAlert
        print("R04/K05 · native actions create folder and empty file, undo on disk")

        key(48, "\t", .control)
        try waitForFiles("source for trash and preview")
        view.testingAlert = { $0.messageText == "Переместить в Корзину?" ? .alertSecondButtonReturn : .alertFirstButtonReturn }
        for (code, characters, flags) in [(UInt16(117), String(UnicodeScalar(NSDeleteFunctionKey)!), NSEvent.ModifierFlags()),
                                           (UInt16(51), "\u{7f}", [])] {
            try select(["Заметки.txt"])
            key(code, characters, flags)
            let note = source.appendingPathComponent("Заметки.txt")
            try wait("trash move") { !explorer.busy && !FileOperations.exists(note) }
            key(6, "z", .command)
            try wait("trash undo") { !explorer.busy && FileOperations.exists(note) }
            try verifyDisk("baseline")
            try wait("trash undo refreshed") { view.tab.items.contains { $0.name == "Заметки.txt" } }
        }
        view.testingAlert = previousAlert
        view.table.sortDescriptors = [NSSortDescriptor(key: "size", ascending: true)]
        try expect(view.tab.items.filter { !$0.folder && !$0.symbolic }.map(\.size) == [38, 42, 46], "size ascending")
        view.table.sortDescriptors = [NSSortDescriptor(key: "size", ascending: false)]
        try expect(view.tab.items.filter { !$0.folder && !$0.symbolic }.map(\.size) == [46, 42, 38], "size descending")
        print("R16 · sort via native table descriptors in both directions")
        print("B08 · Backspace and Forward Delete use the system Trash and support undo")

        try select(["Заметки.txt"])
        key(49, " ")
        try wait("real Quick Look panel") { QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible }
        try expect(view.numberOfPreviewItems(in: QLPreviewPanel.shared()) == 1, "preview data source")
        try expect(view.previewItemURLForCheck()?.lastPathComponent == "Заметки.txt", "preview URL")
        if let panel = QLPreviewPanel.shared() { panel.orderOut(nil) }
        print("R03 · real Quick Look panel and selected file URL")

        key(48, "\t", .control)
        view.navigate(target.appendingPathComponent("Материалы"))
        try waitForFiles("persist target folder")
        key(17, "t", [.command, .control])
        try expect(explorer.favorites.count == 1, "pin current folder")
        explorer.quitForTest = { view.persist(); explorer.defaults.synchronize() }
        key(12, "q", .command)
    }
}

private extension BrowserWindow {
    func previewItemURLForCheck() -> URL? {
        previewURLs.first
    }
}
