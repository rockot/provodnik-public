import AppKit
import CryptoKit

extension Checks {
    private var incoming: URL { root.appendingPathComponent("Входящие", isDirectory: true) }
    private var mountedVolume: URL { root.appendingPathComponent("Тестовый том", isDirectory: true) }
    private var contract: URL { target.appendingPathComponent("Договор.txt") }
    private var fm: FileManager { .default }

    func runIteration() throws {
        try waitForFiles("iteration initial window")
        try makeFolder(incoming, file: "Заявка.txt", bytes: "Входящие")
        try checkTree()
        try checkDeletion()
        try checkTabs()
    }

    private func makeFolder(_ url: URL, file: String, bytes: String) throws {
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        try Data(bytes.utf8).write(to: url.appendingPathComponent(file))
    }

    private func snapshot(_ locations: [URL]) throws -> [String: String] {
        var entries: [String: String] = [:]
        func collect(_ url: URL) throws {
            guard FileOperations.exists(url) else { return }
            let kind = try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
            switch kind {
            case .typeSymbolicLink: entries[url.path] = "link:" + (try fm.destinationOfSymbolicLink(atPath: url.path))
            case .typeDirectory:
                entries[url.path] = "directory"
                for child in try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
                    try collect(child)
                }
            case .typeRegular: entries[url.path] = SHA256.hash(data: try Data(contentsOf: url)).description
            default: throw NSError(domain: "Unexpected fixture object: " + url.path, code: 1)
            }
        }
        for url in locations { try collect(url) }
        return entries
    }

    func treeRow(_ url: URL, kind: TreeNode.Kind = .folder) -> Int? {
        (0..<view.tree.numberOfRows).first {
            guard let node = view.tree.item(atRow: $0) as? TreeNode else { return false }
            return node.url?.path == url.path && node.kind == kind
        }
    }

    private func treeMenu(_ url: URL, kind: TreeNode.Kind = .folder) throws -> NSMenu {
        do { try wait("tree row \(url.path), \(kind)") { treeRow(url, kind: kind) != nil } }
        catch {
            let roots = view.roots.map {
                ($0.title, view.tree.row(forItem: $0), $0.children?.map { ($0.title, view.tree.row(forItem: $0), $0.loading, $0.children?.map(\.title)) } ?? [])
            }
            let visible = (0..<view.tree.numberOfRows).compactMap { (view.tree.item(atRow: $0) as? TreeNode)?.title }
            print("Tree diagnostic: \(roots) / \(visible)")
            throw error
        }
        return view.treeContext(treeRow(url, kind: kind)!)!
    }

    private func invoke(_ menu: NSMenu, _ command: Command) throws {
        guard let item = menu.items.first(where: { $0.title == command.title }), let action = item.action else {
            throw NSError(domain: "Missing menu action \(command)", code: 1)
        }
        try expect(item.isEnabled, "disabled menu action \(command)")
        try expect(app.sendAction(action, to: item.target, from: item), "AppKit did not deliver menu action \(command)")
    }

    private func titles(_ menu: NSMenu?) -> [String] { menu?.items.filter { !$0.isHidden }.map(\.title) ?? [] }

    private func checkTree() throws {
        NSPasteboard.general.clearContents()
        let files = [incoming, source, target]
        let baseline = try snapshot(files)
        view.navigate(target)
        try waitForFiles("TREE-01 Project")
        view.refreshTreeBranch(at: root)
        try select(["Договор.txt"])
        let beforeSelection = view.selected
        let beforeScroll = view.tableScroll.contentView.bounds.origin
        let ordinary = try treeMenu(incoming)
        try expect(titles(ordinary) == [Command.open, .openInNewTab, .copyPath, .cut, .rename, .trash, .delete].map(\.title)
                   + ["Дополнительные команды", Command.share.title, Command.properties.title],
                   "TREE-01 ordinary folder action set")
        let row = treeRow(incoming)!
        view.tree.scrollRowToVisible(row)
        let rect = view.tree.rect(ofRow: row)
        let point = view.tree.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        func mouse(_ type: NSEvent.EventType, _ modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: modifiers,
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: view.window!.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        var shown: NSMenu?
        view.tree.testingContextPresentation = { menu, _ in shown = menu }
        view.tree.rightMouseDown(with: mouse(.rightMouseDown))
        try expect(titles(shown) == titles(ordinary), "TREE-01 native right event")
        shown?.cancelTracking()
        shown = nil
        view.tree.mouseDown(with: mouse(.leftMouseDown, .control))
        try expect(titles(shown) == titles(ordinary), "TREE-01 native Control click")
        try invoke(shown!, .copyPath)
        view.tree.testingContextPresentation = nil
        try expect(NSPasteboard.general.string(forType: .string) == incoming.path && view.tab.location.path == target.path
                   && view.selected == beforeSelection && view.tableScroll.contentView.bounds.origin == beforeScroll,
                   "TREE-01 exact path, location, selection and scroll")
        app.postEvent(mouse(.leftMouseUp), atStart: true)
        view.tree.mouseDown(with: mouse(.leftMouseDown))
        try wait("TREE-01 left click navigates") { view.tab.location.path == incoming.path && view.tab.loaded }
        print("PASS · TREE-01 right and Control mouse handlers, cancellation, exact clipboard path, left click")

        view.navigate(target)
        try waitForFiles("TREE-02 Project")
        try select(["Договор.txt"])
        view.perform(.newTab)
        view.navigate(source)
        view.activateTab(0)
        try waitForFiles("TREE-02 initial active Project")
        let initial = view.tab
        let rightNeighbor = view.tabs[1]
        try invoke(treeMenu(incoming), .openInNewTab)
        try expect(view.tab === initial && view.tabs[1].location.path == incoming.path && view.tabs[2] === rightNeighbor
                   && view.selected.map(\.lastPathComponent) == ["Договор.txt"], "TREE-02 background insertion")
        try select(["Материалы"])
        let tableRow = view.table.selectedRow
        for _ in 0..<2 { try invoke(view.table.context(tableRow)!, .openInNewTab) }
        let materials = target.appendingPathComponent("Материалы")
        try expect(view.tab === initial && view.tabs[1...2].allSatisfy { $0.location.path == materials.path },
                   "TREE-02 duplicate inserted immediately to the right")
        try select(["Материалы", "Договор.txt"])
        let mixed = view.table.context(view.table.selectedRow)!
        try expect(mixed.items.first { $0.title == Command.openInNewTab.title }?.isEnabled == false, "TREE-02 mixed selection")
        view.activateTab(1)
        try waitForFiles("TREE-02 background contents")
        try expect(view.tab.items.contains { $0.name == "План.txt" }, "TREE-02 table shows background folder content")
        view.activateTab(0)
        print("PASS · TREE-02 first-right insertion, distinct tab identity, duplicate path and mixed selection")

        explorer.favorites = [incoming, root.appendingPathComponent("Исчезнувшее закрепление")]
        view.rebuildTree()
        let pin = try treeMenu(incoming, kind: .favorite)
        try expect(titles(pin) == [Command.open, .openInNewTab, .copyPath, .unpin].map(\.title)
                   + ["Дополнительные команды", Command.share.title, Command.properties.title],
                   "TREE-03 favorite commands")
        try invoke(pin, .unpin)
        let afterUnpin = try snapshot(files)
        try expect(!explorer.favorites.contains(incoming) && baseline == afterUnpin, "TREE-03 unpin only changes favorites")
        let rootMenu = try treeMenu(root, kind: .root)
        try expect(titles(rootMenu) == [Command.open, .openInNewTab, .copyPath].map(\.title)
                   + ["Дополнительные команды", Command.share.title, Command.properties.title]
                   && view.treeContext(0) == nil && view.treeContext(-1) == nil, "TREE-03 root, group and empty commands")
        let volume = try treeMenu(mountedVolume)
        try expect(!FileOperations.sameVolume(mountedVolume, root) && titles(volume) == titles(rootMenu),
                   "TREE-03 mounted APFS volume offers the same safe commands as the root")
        let unavailable = try treeMenu(explorer.favorites[0], kind: .favorite)
        try expect(titles(unavailable) == [Command.choose, .unpin].map(\.title), "TREE-03 unavailable favorite commands")
        print("PASS · TREE-03 safe node actions and unchanged disk after unpin")

        try select(["Договор.txt"])
        let renamed = root.appendingPathComponent("Обработанные")
        for name in [nil, "Загрузки", "Обработанные"] as [String?] {
            var initialName = ""
            var error = ""
            view.testingAlert = { alert in
                if let field = alert.accessoryView as? NSTextField {
                    initialName = field.stringValue
                    if let name { field.stringValue = name; return .alertFirstButtonReturn }
                    return .alertSecondButtonReturn
                }
                error = alert.informativeText
                return .alertFirstButtonReturn
            }
            try invoke(treeMenu(incoming), .rename)
            try wait("TREE-04 rename completed") { !explorer.busy }
            try expect(initialName == "Входящие", "TREE-04 dialog reflects clicked folder")
            if name == "Обработанные" {
                try expect(!FileOperations.exists(incoming) && content(renamed.appendingPathComponent("Заявка.txt")) == "Входящие",
                           "TREE-04 only clicked folder got renamed")
                key(6, "z", .command)
                try wait("TREE-04 undo") { !explorer.busy && FileOperations.exists(incoming) }
            } else if name != nil {
                try expect(error.contains("Имя уже занято") && error.contains("Загрузки"), "TREE-04 collision notice")
            }
            let after = try snapshot(files + [renamed])
            try expect(after == baseline, "TREE-04 cancel, collision and undo preserve independent snapshots")
        }
        print("PASS · TREE-04 existing name, Cancel, collision, exact rename and grouped Undo")

        let parked = root.appendingPathComponent("Временно убрано")
        for removed in [true, false] {
            let stale = try treeMenu(incoming)
            var message = ""
            view.testingAlert = { message = $0.informativeText; return .alertFirstButtonReturn }
            if removed { try fm.moveItem(at: incoming, to: parked) }
            else { explorer.testingAccess = { $0.path != self.incoming.path } }
            try invoke(stale, .cut)
            try expect(message.contains("Входящие") && message.contains("недоступен")
                       && explorer.pendingCut.isEmpty && view.tab.location.path == target.path, "TREE-05 stale target")
            if removed { try fm.moveItem(at: parked, to: incoming) }
            explorer.testingAccess = nil
            let after = try snapshot(files)
            try expect(after == baseline, "TREE-05 other files unchanged")
        }
        print("PASS · TREE-05 unavailable and withdrawn targets explain failure with no action elsewhere")

        try select(["Договор.txt"])
        try invoke(treeMenu(incoming), .cut)
        try expect(explorer.pendingCut.map(\.path) == [incoming.path], "TREE-06 cut has exact folder")
        key(9, "v", .command)
        let twin = target.appendingPathComponent("Входящие", isDirectory: true)
        try wait("TREE-06 moved") { !explorer.busy && FileOperations.exists(twin) }
        try expect(content(twin.appendingPathComponent("Заявка.txt")) == "Входящие"
                   && content(contract) == "Договор.\n" && !FileOperations.exists(incoming), "TREE-06 exact disk move")
        key(6, "z", .command)
        try wait("TREE-06 undo") { !explorer.busy && FileOperations.exists(incoming) }
        let afterUndo = try snapshot(files)
        try expect(afterUndo == baseline, "TREE-06 independent disk comparison after undo")
        print("PASS · TREE-06 keyboard paste and undo after tree Cut verified against both paths")

        try makeFolder(twin, file: "Заявка.txt", bytes: "Контроль")
        let origin = view
        let menu = try treeMenu(incoming)
        let earlier = root.appendingPathComponent("А замена строки", isDirectory: true)
        let beforeRow = treeRow(incoming)
        try makeFolder(earlier, file: "Новый", bytes: "Дерево обновлено")
        view.refreshTreeBranch(at: root)
        try wait("TREE-07 changed row") { treeRow(incoming) != nil && treeRow(incoming) != beforeRow }
        let other = explorer.makeWindow(locations: [twin], active: 0)
        try invoke(menu, .open)
        try expect(origin.tab.location.path == incoming.path && other.tab.location.path == twin.path
                   && content(twin.appendingPathComponent("Заявка.txt")) == "Контроль", "TREE-07 original window and exact path")
        let retired = try treeMenu(incoming)
        origin.window?.close()
        try invoke(retired, .cut)
        try expect(explorer.pendingCut.isEmpty && other.tab.location.path == twin.path, "TREE-07 retired menu cannot write")
        other.navigate(source)
        try waitForFiles("DELETE new window after closing origin")
        view.testingAlert = nil
        print("PASS · TREE-07 stale row and foreground window do not change the source, closed window rejects action")
    }

    private func checkDeletion() throws {
        let names = (1...3).map { "Удалить-\($0)-\(root.lastPathComponent).txt" }
        let candidates = names.map { source.appendingPathComponent($0) }
        for (index, url) in candidates.enumerated() { try Data("Файл \(index)\n".utf8).write(to: url) }
        view.refreshTabs()
        try wait("DELETE-01 files available") { view.tab.items.contains { $0.name == names[0] } }
        let locations = [source, target, incoming]
        let baseline = try snapshot(locations)
        let originalCandidates = try snapshot(candidates)
        let backspace: UInt16 = 51
        let forwardDelete: UInt16 = 117
        let deleteCharacter = String(UnicodeScalar(NSDeleteFunctionKey)!)
        var result: OperationResult?
        view.testingResult = { result = $0 }
        for (code, character) in [(UInt16(53), "\u{1b}"), (UInt16(36), "\r")] {
            try select(Array(names.prefix(2)))
            let undoBefore = explorer.undoAvailable
            let redoBefore = explorer.redoAvailable
            key(backspace, "\u{7f}")
            try wait("WIN-TRASH-01 actual confirmation sheet") { view.window?.attachedSheet != nil }
            try expect(try snapshot(locations) == baseline && result == nil && !explorer.busy,
                       "WIN-TRASH-01 no filesystem operation before confirmation")
            key(code, character, window: view.window?.attachedSheet)
            try wait("WIN-TRASH-01 safe cancellation") { view.window?.attachedSheet == nil }
            try expect(try snapshot(locations) == baseline && result == nil && explorer.undoAvailable == undoBefore
                       && explorer.redoAvailable == redoBefore, "WIN-TRASH-01 cancel leaves payloads and history unchanged")
        }
        var confirmedCounts: [String] = []
        view.testingAlert = { alert in
            if alert.messageText == "Переместить в Корзину?" {
                confirmedCounts.append(alert.informativeText)
                return .alertSecondButtonReturn
            }
            return .alertFirstButtonReturn
        }
        for (code, character) in [(backspace, "\u{7f}"), (forwardDelete, deleteCharacter)] {
            try select(Array(names.prefix(2)))
            result = nil
            key(code, character)
            try wait("DELETE-01 group arrived in Trash") { !explorer.busy && result != nil }
            let moved = result!.trashLocations
            for url in candidates.prefix(2) {
                try expect(!FileOperations.exists(url) && moved[url] != nil, "DELETE-01 exact real Trash path")
                let item = moved[url]!
                let current = try snapshot([item])
                try expect(current[item.path] != nil && current[item.path] == originalCandidates[url.path],
                           "DELETE-01 matching type and SHA-256 in Trash")
            }
            key(6, "z", .command)
            try wait("DELETE-01 group undo") { !explorer.busy && candidates.allSatisfy(FileOperations.exists) }
            try expect(moved.values.allSatisfy { !FileOperations.exists($0) }, "DELETE-01 real Trash copies returned")
            let actual = try snapshot(locations)
            try expect(actual == baseline, "DELETE-01 group undo snapshot")
            try wait("DELETE-01 group list refresh") { view.tab.items.contains { $0.name == names[0] } }
        }
        _ = try treeMenu(incoming)
        view.tree.selectRowIndexes(IndexSet(integer: treeRow(incoming)!), byExtendingSelection: false)
        view.window?.makeFirstResponder(view.tree)
        result = nil
        key(backspace, "\u{7f}")
        try wait("DELETE-01 tree folder in Trash") { !explorer.busy && result != nil }
        let trashedFolder = result!.trashLocations.values.first
        try expect(!FileOperations.exists(incoming) && trashedFolder != nil, "DELETE-01 tree takes priority over table selection")
        try expect(content(trashedFolder!.appendingPathComponent("Заявка.txt")) == "Входящие", "DELETE-01 folder payload")
        key(6, "z", .command)
        try wait("DELETE-01 tree folder undo") { !explorer.busy && FileOperations.exists(incoming) }
        let restored = try snapshot(locations)
        try expect(restored == baseline, "DELETE-01 folder Undo restores snapshot")
        try expect(confirmedCounts.count == 3 && confirmedCounts.prefix(2).allSatisfy { $0.contains("2") }
                   && confirmedCounts.last?.contains("1") == true && confirmedCounts.last?.contains(incoming.lastPathComponent) == true,
                   "WIN-TRASH-01 shows the correct count and single name")
        print("PASS · DELETE-01 actual system Trash URLs, both shortcuts, tree focus and one-step grouped Undo")
        print("PASS · WIN-TRASH-01 group count, real sheet, Esc and Return, confirmed Trash and grouped Undo")

        try select([names[2]])
        let parkedTrash = root.appendingPathComponent("Оригинал до Корзины.txt")
        var trashReplacement = false
        var trashReport = ""
        result = nil
        view.testingAlert = { alert in
            if alert.messageText == "Переместить в Корзину?" {
                do {
                    try fm.moveItem(at: candidates[2], to: parkedTrash)
                    try Data("Подмена на месте".utf8).write(to: candidates[2], options: .withoutOverwriting)
                    trashReplacement = true
                } catch { }
                return .alertSecondButtonReturn
            }
            trashReport = (alert.accessoryView as? NSScrollView)?.documentView.flatMap { ($0 as? NSTextView)?.string } ?? alert.informativeText
            return .alertFirstButtonReturn
        }
        try dispatchContextItem(fileCommand(.trash))
        try wait("WIN-TRASH-02 replacement reported") { !explorer.busy && result != nil }
        try expect(trashReplacement && result?.trashLocations.isEmpty == true && result?.errors.count == 1
                   && trashReport.contains(candidates[2].path) && content(parkedTrash) == "Файл 2\n"
                   && content(candidates[2]) == "Подмена на месте", "WIN-TRASH-02 captured identity and both files preserved")
        try fm.removeItem(at: candidates[2])
        try fm.moveItem(at: parkedTrash, to: candidates[2])
        print("PASS · WIN-TRASH-02 stable confirmed target rejects replacement and preserves both versions")

        try select([names[0]])
        var inspected = false
        view.testingAlert = { alert in
            inspected = alert.informativeText.contains(names[0]) && alert.buttons.first?.title == "Отмена"
                && alert.window.defaultButtonCell === alert.buttons[0].cell
                && alert.buttons[1].keyEquivalent.isEmpty
            return .alertFirstButtonReturn
        }
        key(backspace, "\u{7f}", .command)
        try expect(inspected, "DELETE-02 actual confirmation's name and default choice")
        view.testingAlert = nil
        for (code, character) in [(UInt16(53), "\u{1b}"), (UInt16(36), "\r")] {
            try select([names[0]])
            let undoBefore = explorer.undoAvailable
            let redoBefore = explorer.redoAvailable
            result = nil
            key(backspace, "\u{7f}", .command)
            try wait("DELETE-02 actual confirmation sheet") { view.window?.attachedSheet != nil }
            key(code, character, window: view.window?.attachedSheet)
            try wait("DELETE-02 key \(code) dismissed the sheet") { view.window?.attachedSheet == nil && !explorer.busy }
            let after = try snapshot(locations)
            try expect(after == baseline && result == nil && explorer.undoAvailable == undoBefore && explorer.redoAvailable == redoBefore,
                       "DELETE-02 actual keys left disk and history unchanged")
        }
        print("PASS · DELETE-02 Esc and Return cancel the real AppKit sheet and preserve files and history")

        try select(["Договор.txt"])
        key(120, String(UnicodeScalar(NSF2FunctionKey)!))
        view.textEditor?.insertText("Отменяемый", replacementRange: view.textEditor!.selectedRange())
        key(36, "\r")
        let renamed = source.appendingPathComponent("Отменяемый.txt")
        try wait("DELETE-03 unrelated rename") { !explorer.busy && FileOperations.exists(renamed) }
        try select(Array(names.prefix(2)))
        var proof = false
        view.testingAlert = { alert in
            let list = (alert.accessoryView as? NSScrollView)?.documentView as? NSTextView
            proof = alert.messageText == "Удалить окончательно?" && alert.informativeText.contains("2")
                && Set(list?.string.components(separatedBy: "\n") ?? []) == Set(candidates.prefix(2).map(\.path))
            return .alertSecondButtonReturn
        }
        result = nil
        key(backspace, "\u{7f}", .command)
        try wait("DELETE-03 group") { !explorer.busy && result?.completed.count == 2 }
        try expect(proof && result!.trashLocations.isEmpty && !FileOperations.exists(candidates[0])
                   && !FileOperations.exists(candidates[1]), "DELETE-03 proper group and disposal without Trash")
        if let trash = try? fm.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: source, create: false) {
            try expect(names.prefix(2).allSatisfy { !FileOperations.exists(trash.appendingPathComponent($0)) },
                       "DELETE-03 no matching new item in real Trash")
        }
        key(6, "z", .command)
        try wait("DELETE-03 unrelated undo") { !explorer.busy && !FileOperations.exists(renamed) }
        try expect(content(source.appendingPathComponent("Договор.txt")) == "Новая редакция договора.\n"
                   && !FileOperations.exists(candidates[0]) && !FileOperations.exists(candidates[1]), "DELETE-03 undo skips permanent group")
        view.navigate(target)
        try waitForFiles("DELETE-03 Project")
        try select(["Договор.txt"])
        let disposable = root.appendingPathComponent("Готово к удалению", isDirectory: true)
        try makeFolder(disposable, file: "Внутри.txt", bytes: "Данные")
        view.refreshTreeBranch(at: root)
        view.testingAlert = { _ in .alertSecondButtonReturn }
        result = nil
        try invoke(treeMenu(disposable), .delete)
        try wait("DELETE-03 exact context folder") { !explorer.busy && result?.completed.count == 1 }
        try expect(result?.completed.first?.path == disposable.path && !FileOperations.exists(disposable)
                   && content(contract) == "Договор.\n", "DELETE-03 context folder, unrelated table intact")
        print("PASS · DELETE-03 exact confirmation list, context folder, unchanged unrelated data, prior Undo")

        view.navigate(source)
        try waitForFiles("DELETE-05 source")
        try select([names[2]])
        let parked = source.appendingPathComponent("До подмены.txt")
        var replaced = false
        var reported = ""
        view.testingAlert = { alert in
            if alert.messageText == "Удалить окончательно?" {
                do {
                    try self.fm.moveItem(at: candidates[2], to: parked)
                    try Data("Подмена после открытия".utf8).write(to: candidates[2])
                    replaced = true
                } catch { reported = error.localizedDescription }
                return .alertSecondButtonReturn
            }
            reported = ((alert.accessoryView as? NSScrollView)?.documentView as? NSTextView)?.string ?? ""
            return .alertFirstButtonReturn
        }
        result = nil
        key(backspace, "\u{7f}", .command)
        try wait("DELETE-05 replacement reported") { !explorer.busy && result != nil }
        try expect(replaced && reported.contains(candidates[2].path) && reported.contains("изменился")
                   && result!.completed.isEmpty && content(parked) == "Файл 2\n"
                   && content(candidates[2]) == "Подмена после открытия", "DELETE-05 target identity was frozen before prompt")
        print("PASS · DELETE-05 AppKit confirms the captured object, reports replacement after opening and preserves both payloads")

        var report = ""
        view.testingAlert = { alert in
            let details = ((alert.accessoryView as? NSScrollView)?.documentView as? NSTextView)?.string ?? ""
            report = alert.informativeText + "\n" + details
            return .alertFirstButtonReturn
        }
        let denied = NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
        view.finish(OperationResult(completed: [candidates[0], candidates[1]],
                                    errors: [OperationError.deletionFailed(candidates[2], denied),
                                             OperationError.retainedDeletion(disposable, parked, denied, true)], isDeletion: true))
        try expect(report.contains("Обработано полностью: 2") && report.contains(candidates[2].path)
                   && report.contains("частично") && report.contains(parked.path), "DELETE-06 aggregate UI lists failures and retained location")
        print("PASS · DELETE-06 AppKit aggregates completed count and all reported paths including partial folder")
        view.navigate(target)
        try waitForFiles("DELETE-04 Project")

        let beforeEditing = try snapshot(locations)
        var dialogs = 0
        view.testingAlert = { _ in dialogs += 1; return .alertFirstButtonReturn }
        let editingKeys: [(UInt16, String, NSEvent.ModifierFlags)] = [
            (backspace, "\u{7f}", []), (forwardDelete, deleteCharacter, []), (backspace, "\u{7f}", .command)
        ]
        let external = target.appendingPathComponent("Обновление во время ввода.txt")
        for field in [Command.address, .search, .rename] {
            for (code, characters, mods) in editingKeys {
                try select(["Договор.txt"])
                view.perform(field)
                guard let editor = view.textEditor else { throw NSError(domain: "DELETE-04 missing field", code: 1) }
                editor.string = "abc"
                editor.setSelectedRange(NSRange(location: 1, length: 1))
                if field == .rename && code == backspace && mods.isEmpty {
                    try Data("Внешняя правка".utf8).write(to: external)
                    view.refreshTabs()
                    try wait("DELETE-04 background reading finished during rename") {
                        view.tab.items.contains { $0.name == external.lastPathComponent }
                    }
                    try expect(view.textEditor === editor && editor.string == "abc", "DELETE-04 background reload preserves editor")
                    try fm.removeItem(at: external)
                }
                try expect(!view.enabled(.trash) && !view.enabled(.delete), "DELETE-04 global menu disabled for editor")
                key(code, characters, mods)
                try expect(view.textEditor === editor && editor.string == "ac",
                           "DELETE-04 native editing of \(field), key \(code), modifiers \(mods.rawValue): \(editor.string)")
                key(53, "\u{1b}")
                try waitForFiles("DELETE-04 list restored")
            }
        }
        view.table.deselectAll(nil)
        try expect(!view.enabled(.trash) && !view.enabled(.delete), "DELETE-04 empty selection")
        let pinned = root.appendingPathComponent("Исчезнувшее закрепление")
        _ = try treeMenu(pinned, kind: .favorite)
        for protected in [treeRow(pinned, kind: .favorite)!, treeRow(root, kind: .root)!, 0] {
            view.tree.selectRowIndexes(IndexSet(integer: protected), byExtendingSelection: false)
            view.window?.makeFirstResponder(view.tree)
            try expect(!view.enabled(.trash) && !view.enabled(.delete), "DELETE-04 protected node")
            key(backspace, "\u{7f}")
            key(backspace, "\u{7f}", .command)
        }
        try select(["Договор.txt"])
        explorer.busy = true
        try expect(!view.enabled(.trash) && !view.enabled(.delete), "DELETE-04 busy queue")
        key(backspace, "\u{7f}")
        key(backspace, "\u{7f}", .command)
        explorer.busy = false
        let afterEditing = try snapshot(locations)
        try expect(dialogs == 0 && beforeEditing == afterEditing, "DELETE-04 no dialog or file write")
        print("PASS · DELETE-04 native field editing, menu validation, protected nodes and busy queue")

        // Supply the actual granted root as a table row to exercise validation from a table as well as a tree.
        view.tab.items.append(Entry(root))
        view.applyTable(restoreScroll: false)
        try select([root.lastPathComponent])
        try expect(!view.enabled(.trash) && !view.enabled(.delete) && FileOperations.exists(root), "DELETE-07 protected root in table")
        view.refreshTabs()
        try wait("DELETE-07 protected root row removed") { !view.tab.items.contains { $0.name == root.lastPathComponent } }
        view.navigate(root)
        try waitForFiles("DELETE-07 actual mount is in table")
        try select([mountedVolume.lastPathComponent])
        try expect(!view.enabled(.trash) && !view.enabled(.delete) && FileOperations.exists(mountedVolume),
                   "DELETE-07 mounted volume protected in table")
        view.navigate(target)
        try waitForFiles("DELETE-07 return to Project")

        for revoke in [false, true] {
            let folder = root.appendingPathComponent(revoke ? "Без доступа" : "Открытая папка", isDirectory: true)
            try makeFolder(folder, file: "Файл.txt", bytes: "Данные")
            view.refreshTreeBranch(at: root)
            let menu = try treeMenu(folder)
            let other = explorer.makeWindow(locations: [folder], active: 0)
            try wait("DELETE-07 second window ready") { other.tab.loaded && other.tab.failure == nil }
            if revoke {
                explorer.testingAccess = { _ in !Thread.isMainThread || FileOperations.exists(folder) }
            }
            view.testingAlert = { _ in .alertSecondButtonReturn }
            result = nil
            try invoke(menu, .delete)
            try wait("DELETE-07 removed directory and second window refreshed") {
                !explorer.busy && result != nil && other.tab.loaded && !FileOperations.exists(folder)
                    && (!revoke || other.tab.failure != nil)
            }
            if revoke {
                try expect(other.tab.location.path == folder.path && !other.folderButton.isHidden && other.tab.failure != nil,
                           "DELETE-07 inaccessible parent surfaces old path and grant control")
            } else {
                try expect(other.tab.location.path == root.path && other.tab.failure == nil, "DELETE-07 closest allowed parent")
            }
            explorer.testingAccess = nil
            other.window?.close()
        }
        view.testingResult = nil
        view.testingAlert = nil
        print("PASS · DELETE-07 protected table grant, cross-window navigation and revoked-parent fallback")
    }

    private func checkTabs() throws {
        let subject = view
        let window = subject.window!
        let content = window.contentView!
        let header = subject.tabScroll.superview!
        let layout = header.superview as! NSStackView
        try expect(layout.arrangedSubviews[0] === header && layout.arrangedSubviews[1] === subject.addressRow
                   && layout.arrangedSubviews[2] is NSSplitView, "TABS-01 exactly two rows above files")

        for count in 1...2 {
            if count == 2 { subject.addTabButton.performClick(nil) }
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                content.appearance = NSAppearance(named: appearance)
                for width in [CGFloat(725), 1050] {
                    var size = window.frame
                    size.size.width = width
                    window.setFrame(size, display: true)
                    content.layoutSubtreeIfNeeded()
                    let tabs = subject.tabBar.arrangedSubviews.compactMap { $0 as? FolderTabView }
                    try expect(tabs.count == count && tabs[subject.active].selected, "TABS-01 visual selection")
                    let active = tabs[subject.active]
                    try expect(active.bounds.contains(active.closeButton.frame), "TABS-01 close within selected tab")
                    let rows = [(header.bounds, [subject.tabScroll, subject.addTabButton] as [NSView]),
                                (subject.addressRow.bounds, subject.addressRow.arrangedSubviews)]
                    for (bounds, controls) in rows {
                        let rects = controls.filter { !$0.isHidden && $0.frame.width > 0 }.map(\.frame)
                        for (index, rect) in rects.enumerated() {
                            try expect(rect.minX >= 0 && rect.maxX <= bounds.maxX + 0.5,
                                       "TABS-01 control inside width \(width): \(rect) of \(bounds)")
                            if let overlapping = rects.dropFirst(index + 1).first(where: { rect.intersects($0) }) {
                                throw NSError(domain: "TABS-01 overlapping controls at \(width) pt, \(count) tabs: \(rect), \(overlapping)",
                                              code: 1)
                            }
                        }
                    }
                    try expect(!subject.search.isHidden && !subject.addTabButton.isHidden && !subject.overflowButton.isHidden,
                               "TABS-01 persistent controls visible")
                }
            }
        }
        content.appearance = nil
        print("PASS · TABS-01 exactly two rows, 725/1050 pt and Aqua/Dark Aqua geometry")

        var frame = window.frame
        frame.size.width = 725
        window.setFrame(frame, display: true)
        while subject.tabs.count < 12 { subject.perform(.newTab) }
        let longRoot = root.appendingPathComponent("Длинный родительский каталог с широким названием", isDirectory: true)
        for i in 0..<12 {
            let url = longRoot.appendingPathComponent("Назначение \(i) — очень длинное имя каталога для полосы и адреса",
                                                      isDirectory: true)
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            subject.activateTab(i)
            subject.navigate(url)
        }
        subject.activateTab(0)
        key(48, "\t", [.control, .shift])
        try expect(subject.active == 11, "TABS-02 Ctrl+Shift+Tab wraps backwards")
        func checkVisibleTab() throws {
            content.layoutSubtreeIfNeeded()
            let active = subject.tabBar.arrangedSubviews[subject.active] as! FolderTabView
            let visible = subject.tabScroll.documentVisibleRect
            try expect(active.frame.minX >= visible.minX - 0.5 && active.frame.maxX <= visible.maxX + 0.5,
                       "TABS-02 active tab visible: \(active.frame), strip: \(visible)")
            try expect(active.button.toolTip == subject.tab.location.path && active.button.lineBreakMode == .byTruncatingMiddle,
                       "TABS-02 tooltip and truncation")
            for button in [subject.addTabButton, subject.overflowButton, subject.search] {
                try expect(!button.isHidden && content.bounds.contains(button.convert(button.bounds, to: content)),
                           "TABS-02 control clipped on overflow")
            }
        }
        try checkVisibleTab()
        key(48, "\t", .control)
        try expect(subject.active == 0, "TABS-02 Ctrl+Tab wraps forwards")
        try checkVisibleTab()
        print("PASS · TABS-02 12 long paths, keyboard wrapping, viewport and tooltips")

        while subject.tabs.count > 3 {
            subject.activateTab(subject.tabs.count - 1)
            subject.perform(.close)
        }
        for (index, location) in [source, target, incoming].enumerated() {
            subject.activateTab(index)
            subject.navigate(location)
        }
        subject.activateTab(1)
        let close = (subject.tabBar.arrangedSubviews[0] as! FolderTabView).closeButton
        close.performClick(nil)
        try expect(subject.tab.location.path == target.path && subject.tabs.count == 2, "TABS-03 inactive close")
        key(13, "w", .command)
        try expect(subject.tab.location.path == incoming.path && subject.tabs.count == 1, "TABS-03 right neighbor")
        key(17, "t", .command)
        try expect(subject.active == 1 && subject.tab.location.path == incoming.path, "TABS-03 opens current path")
        subject.navigate(target)
        key(13, "w", .command)
        try expect(subject.tab.location.path == incoming.path && subject.tabs.count == 1, "TABS-03 left neighbor on right edge")

        let large = root.appendingPathComponent("Каталог 10000", isDirectory: true)
        subject.navigate(source)
        subject.navigate(large)
        try waitForFiles("TABS-04 10,000 entries")
        try select(["09990.txt"])
        subject.table.scrollRowToVisible(subject.table.selectedRow)
        let scroll = subject.tableScroll.contentView.bounds.origin.y
        try expect(scroll > 500, "TABS-04 fixture actually scrolls")
        subject.perform(.newTab)
        subject.navigate(target)
        subject.navigate(target.appendingPathComponent("Материалы", isDirectory: true))
        subject.activateTab(0)
        try expect(subject.tab.location.path == large.path && subject.selected.map(\.lastPathComponent) == ["09990.txt"]
                   && abs(subject.tableScroll.contentView.bounds.origin.y - scroll) <= subject.table.rowHeight,
                   "TABS-04 selection and scroll survive")
        let tabViews = subject.tabBar.arrangedSubviews.map { $0 as! FolderTabView }
        try expect(tabViews[0].button.isAccessibilitySelected() && !tabViews[1].button.isAccessibilitySelected()
                   && tabViews[0].closeButton.accessibilityLabel() == "Закрыть вкладку «Каталог 10000»"
                   && tabViews[1].closeButton.accessibilityLabel() == "Закрыть вкладку «Материалы»",
                   "TABS-04 accessibility selected state and names")
        subject.perform(.back)
        try expect(subject.tab.location.path == source.path, "TABS-04 first Back")
        subject.activateTab(1)
        subject.perform(.back)
        try expect(subject.tab.location.path == target.path, "TABS-04 independent second Back")
        print("PASS · TABS-04 independent history, selection, scroll and AppKit accessibility")

        let second = explorer.makeWindow(locations: [source], active: 0)
        window.makeKeyAndOrderFront(nil)
        key(13, "w", .command, window: window)
        key(13, "w", .command, window: window)
        try expect(!explorer.windows.contains { $0 === subject } && explorer.windows.contains { $0 === second },
                   "TABS-03 last view closes only its window")
        print("PASS · TABS-03 close via × and ⌘W, both neighbors, ⌘T and final window closure")
    }
}
