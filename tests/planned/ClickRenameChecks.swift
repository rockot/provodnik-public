import AppKit

extension Trial {
    func clickRename() throws {
        guard let window = view.window else { throw Expectation("no test window") }
        let table = view.table
        let tree = view.tree
        let pause = NSEvent.doubleClickInterval + 0.15
        func settle(_ delay: TimeInterval) {
            RunLoop.current.run(until: Date().addingTimeInterval(delay))
        }

        func row(_ name: String) throws -> Int {
            guard let index = view.tab.items.firstIndex(where: { $0.name == name }) else {
                throw Expectation("missing row " + name)
            }
            return index
        }

        func treeRow() -> Int? {
            (0..<tree.numberOfRows).first {
                guard let node = tree.item(atRow: $0) as? TreeNode else { return false }
                return node.kind == .folder && node.url?.path == empty.path
            }
        }

        func cell(_ list: NSTableView, _ index: Int) throws -> NSView {
            list.scrollRowToVisible(index)
            window.contentView?.layoutSubtreeIfNeeded()
            let column = list === tree ? 0 : table.column(withIdentifier: NSUserInterfaceItemIdentifier("name"))
            guard column >= 0, let cell = list.view(atColumn: column, row: index, makeIfNecessary: true) else {
                throw Expectation("missing Name cell")
            }
            return cell
        }

        enum Target { case name, icon, trailingSpace }
        func click(_ list: NSTableView, _ index: Int, _ target: Target = .name,
                   count: Int = 1, flags: NSEvent.ModifierFlags = []) throws {
            let item = try cell(list, index)
            guard let label = item.subviews.compactMap({ $0 as? NSTextField }).first,
                  let icon = item.subviews.compactMap({ $0 as? NSImageView }).first else {
                throw Expectation("expected label and icon")
            }
            let point: NSPoint
            switch target {
            case .name:
                point = label.convert(NSPoint(x: 6, y: label.bounds.midY), to: nil)
            case .icon:
                point = icon.convert(NSPoint(x: icon.bounds.midX, y: icon.bounds.midY), to: nil)
            case .trailingSpace:
                let x = label.bounds.maxX - 6
                try require(x > label.intrinsicContentSize.width + 5, "no blank space beyond text")
                point = label.convert(NSPoint(x: x, y: label.bounds.midY), to: nil)
            }
            let local = list.convert(point, from: nil)
            try require(list.visibleRect.contains(local) && list.row(at: local) == index, "wrong click position")
            let time = ProcessInfo.processInfo.systemUptime
            func mouse(_ type: NSEvent.EventType) throws -> NSEvent {
                guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags,
                    timestamp: time, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 1, clickCount: count, pressure: 1) else { throw Expectation("missing event") }
                return event
            }
            // AppKit may consume mouseUp synchronously while tracking the row.
            NSApp.postEvent(try mouse(.leftMouseUp), atStart: true)
            list.mouseDown(with: try mouse(.leftMouseDown))
            settle(0.03)
        }

        func key(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = []) throws {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)
            else { throw Expectation("missing key event") }
            NSApp.sendEvent(event)
            settle(0.06)
        }

        func noEditor() throws {
            try require(view.textEditor == nil && view.renameField == nil && window.attachedSheet == nil,
                        "unexpected editor or sheet")
        }

        func select(_ name: String) throws {
            try click(table, row(name))
            settle(pause)
            try noEditor()
            let names = view.selected.map(\.lastPathComponent)
            try require(names == [name], "expected selection \(name), got \(names)")
        }

        func editor(_ list: NSTableView, _ index: Int, _ name: String, _ base: String) throws -> NSTextView {
            let item = try cell(list, index)
            guard let text = view.textEditor, window.attachedSheet == nil,
                  item.subviews.contains(where: { ($0 as? NSTextField)?.currentEditor() === text }) else {
                throw Expectation("no inline editor for " + name)
            }
            try require(text.string == name &&
                        text.selectedRange() == NSRange(location: 0, length: (base as NSString).length),
                        "wrong text or selection for " + name)
            return text
        }

        func repeatClick(_ name: String, _ base: String) throws -> NSTextView {
            try select(name)
            try click(table, row(name))
            settle(pause)
            return try editor(table, row(name), name, base)
        }

        func cancel() throws {
            try key(53, "\u{1b}")
            try noEditor()
            try require(!explorer.undoAvailable, "Esc added a file operation")
        }

        // NSTableView can consume the first click to activate a background
        // window. Establish focus before sending any of the gestures under test.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        do {
            try waitFor("window did not become key") { window.isKeyWindow }
        } catch { throw InitialFocusFailure(reason: "window did not become key") }
        settle(0.25)
        guard window.isKeyWindow, window.makeFirstResponder(table), window.firstResponder === table else {
            throw InitialFocusFailure(reason: "table did not receive focus in test window")
        }
        switch id {
        case "CLICK-01":
            try select("00.txt")
            try select("01.txt")
            try require(view.tab.location.path == a.path, "single click changed folder")
        case "CLICK-02":
            let text = try repeatClick("00.txt", "00")
            text.insertText("Отмена", replacementRange: text.selectedRange())
            try cancel()
        case "CLICK-03", "CLICK-05":
            try activate(1, b)
            let folder = "Вложенная"
            if id == "CLICK-03" {
                _ = try repeatClick(folder, folder)
                try require(view.tab.location.path == b.path, "folder opened on slow click")
                try cancel()
            } else {
                try select(folder)
                let index = try row(folder)
                try click(table, index)
                try click(table, index, count: 2)
                try ready(b.appendingPathComponent(folder, isDirectory: true))
                settle(pause)
                try noEditor()
                try require(view.tabs.count == 3 && view.tab.items.map(\.name) == ["Глубже"], "wrong folder")
            }
        case "CLICK-04":
            try waitFor("missing test folder in tree") { treeRow() != nil }
            guard let first = treeRow() else { throw Expectation("tree changed") }
            try click(tree, first)
            try ready(empty)
            settle(pause)
            try noEditor()
            guard let second = treeRow(), tree.selectedRow == second else { throw Expectation("wrong tree selection") }
            try click(tree, second)
            settle(pause)
            try require(view.tab.location.path == empty.path, "tree click navigated away")
            _ = try editor(tree, second, "Пустая", "Пустая")
            try cancel()
        case "CLICK-06":
            try select("00.txt")
            for part in [Target.icon, .trailingSpace] {
                try click(table, row("00.txt"), part)
                settle(pause)
                try noEditor()
                try require(view.selected.map(\.lastPathComponent) == ["00.txt"], "lost selection")
            }
        case "CLICK-07":
            try select("00.txt")
            try click(table, row("01.txt"), flags: .command)
            settle(pause)
            try noEditor()
            try require(Set(view.selected.map(\.lastPathComponent)) == ["00.txt", "01.txt"], "no multiple selection")
            try click(table, row("00.txt"))
            settle(pause)
            try noEditor()
        case "CLICK-08":
            try select("00.txt")
            try click(table, row("00.txt"))
            try activate(1, b)
            settle(pause)
            try noEditor()
            try activate(0, a)
            settle(pause)
            try noEditor()
        case "CLICK-09":
            try select("00.txt")
            for (code, text, flags) in [(UInt16(120), String(UnicodeScalar(NSF2FunctionKey)!), NSEvent.ModifierFlags()),
                                        (36, "\r", .command), (36, "\r", .shift)] {
                try key(code, text, flags)
                _ = try editor(table, row("00.txt"), "00.txt", "00")
                try cancel()
            }
        case "CLICK-10", "CLICK-11":
            let text = try repeatClick("00.txt", "00")
            text.insertText("Черновик", replacementRange: text.selectedRange())
            if id == "CLICK-10" { try key(36, "\r") }
            else { try click(table, row("01.txt")) }
            let old = a.appendingPathComponent("00.txt")
            let new = a.appendingPathComponent("Черновик.txt")
            try waitFor("rename did not commit") {
                !explorer.busy && !FileOperations.exists(old) && FileOperations.exists(new)
            }
            try noEditor()
            let data = try Data(contentsOf: new)
            try require(data == Data("x".utf8) && explorer.undoAvailable, "wrong contents or missing Undo")
            try key(6, "z", .command)
            try waitFor("Undo did not restore original") {
                !explorer.busy && FileOperations.exists(old) && !FileOperations.exists(new)
            }
            try require(!explorer.undoAvailable, "more than one file operation")
        case "CLICK-12":
            try visit(root.appendingPathComponent("Примеры", isDirectory: true))
            for (name, base) in [("Итог 📄.tar.gz", "Итог 📄.tar"), ("Без расширения", "Без расширения"),
                                 ("Глава 1.2", "Глава 1.2")] {
                _ = try repeatClick(name, base)
                try cancel()
            }
        default: throw Expectation("unknown click scenario")
        }
    }
}
