import AppKit

enum AdvancedMenuCase: String {
    case control = "MENU-ALT-CONTROL"
    case contents = "MENU-ALT-01"
    case paths = "MENU-ALT-02"
    case tree = "MENU-ALT-03"
    case editor = "MENU-ALT-04"
    case option = "MENU-ALT-05"
    case stale = "MENU-ALT-06"
}

extension Checks {
    func checkAdvancedMenu(_ scenario: AdvancedMenuCase) throws {
        try wait("advanced menu window") { !explorer.windows.isEmpty && view.window?.isVisible == true && view.tab.loaded }
        view.navigate(source)
        try waitForFiles("advanced menu source")
        let more = "Дополнительные команды"
        let copy = Command.copyPath.title
        let pin = "Закрепить приложение…"
        let names = ["Договор.txt", "Смета.csv"]
        let files = names.map { source.appendingPathComponent($0) }
        let folder = source.appendingPathComponent("Материалы", isDirectory: true)
        let board = NSPasteboard.general
        let fm = FileManager.default
        var pickerCalls = 0
        var launches = 0
        var alert = ""
        guard let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") else {
            throw NSError(domain: "TextEdit missing from test Mac", code: 1)
        }
        let unpin = "Открепить " + DocumentApplications.title(editor)
        func isAdvancedTitle(_ title: String) -> Bool {
            title == copy || title == pin || title == "Снять закрепление" || title.hasPrefix("Открепить ")
        }
        var pickerResult: URL? = editor
        view.testingFilePicker = { _, finish in pickerCalls += 1; finish(pickerResult) }
        view.testingAlert = { alert = $0.informativeText; return .alertFirstButtonReturn }
        explorer.documentApplications = DocumentApplications(
            candidates: { $0.pathExtension == "txt" ? [editor] : [] },
            accepts: { file, app in file.pathExtension == "txt" && app.path == editor.path },
            launch: { _, _, finish in launches += 1; finish(nil) })

        func event(_ list: NSTableView, row: Int, control: Bool, option: Bool) -> NSEvent {
            list.scrollRowToVisible(row)
            let rect = list.rect(ofRow: row)
            let point = list.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
            var flags: NSEvent.ModifierFlags = control ? [.control] : []
            if option { flags.insert(.option) }
            return NSEvent.mouseEvent(with: control ? .leftMouseDown : .rightMouseDown, location: point,
                    modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: view.window!.windowNumber, context: nil, eventNumber: 0,
                    clickCount: 1, pressure: 1)!
        }
        func listMenu(_ file: URL, option: Bool = false, control: Bool = false) throws -> NSMenu {
            let mouse = event(view.table, row: try contextRow(at: file), control: control, option: option)
            guard let menu = view.table.menu(for: mouse) else { throw NSError(domain: "No table menu", code: 1) }
            return menu
        }
        func visible(_ menu: NSMenu, option: Bool) -> [NSMenuItem] {
            // AppKit can model an Option row as an alternate of the preceding primary row.
            var rows: [NSMenuItem] = []
            var primary: NSMenuItem?
            for item in menu.items {
                if !item.isAlternate { primary = item }
                guard !item.isHidden && !item.isSeparatorItem else { continue }
                if item.isAlternate {
                    guard option && item.keyEquivalentModifierMask == .option else { continue }
                    if let primary, primary.keyEquivalent == item.keyEquivalent, rows.last === primary {
                        rows.removeLast()
                    }
                }
                rows.append(item)
            }
            return rows
        }
        func advancedPaths(in menu: NSMenu, option: Bool, parent: [String] = []) -> [[String]] {
            var paths: [[String]] = []
            for item in visible(menu, option: option) {
                let path = parent + [item.title]
                if item.title == more || isAdvancedTitle(item.title) { paths.append(path) }
                if let submenu = item.submenu {
                    paths += advancedPaths(in: submenu, option: option, parent: path)
                }
            }
            return paths
        }
        func actions(_ menu: NSMenu, option: Bool = false) throws -> [NSMenuItem] {
            if option {
                return visible(menu, option: true).filter { isAdvancedTitle($0.title) }
            }
            let parents = visible(menu, option: false).filter { $0.title == more }
            try expect(parents.count == 1 && parents[0].isEnabled, "\(scenario.rawValue) — требуется подменю «\(more)»")
            guard let submenu = parents[0].submenu else { throw NSError(domain: "Missing advanced submenu", code: 1) }
            return visible(submenu, option: false)
        }
        func command(_ menu: NSMenu, _ name: String, option: Bool = false) throws -> NSMenuItem {
            let matching = try actions(menu, option: option).filter { $0.title == name && $0.isEnabled }
            try expect(matching.count == 1, "\(scenario.rawValue) — требуется одна доступная команда «\(name)»")
            return matching[0]
        }
        func checkItems(_ menu: NSMenu, _ wanted: [String], option: Bool = false) throws {
            let items = try actions(menu, option: option)
            try expect(items.map(\.title) == wanted && items.allSatisfy(\.isEnabled),
                       "\(scenario.rawValue) — состав и порядок: \(items.map(\.title)), ожидалось \(wanted)")
            let expectedPaths = option ? wanted.map { [$0] } : [[more]] + wanted.map { [more, $0] }
            let actualPaths = advancedPaths(in: menu, option: option)
            try expect(actualPaths == expectedPaths,
                       "\(scenario.rawValue) — маршруты команд: \(actualPaths), ожидалось \(expectedPaths)")
        }
        func compareModes(plain: NSMenu, held: NSMenu, wanted: [String]) throws {
            try checkItems(plain, wanted)
            try checkItems(held, wanted, option: true)
            let before = visible(plain, option: false).map(\.title)
            let expected = before.flatMap { $0 == more ? wanted : [$0] }
            let during = visible(held, option: true).map(\.title)
            try expect(Set(before).count == before.count && during == expected,
                       "\(scenario.rawValue) — строки при ⌥: \(during), ожидалось \(expected)")
        }
        func checkPaths(_ urls: [URL]) throws {
            try expect(board.string(forType: .string) == urls.map(\.path).joined(separator: "\n"),
                       "\(scenario.rawValue) — absolute paths in row order")
        }
        func resolved(_ url: URL) -> String { url.resolvingSymlinksInPath().standardizedFileURL.path }
        func pick(_ file: URL, option: Bool) throws {
            let expected = pickerCalls + 1
            try dispatchContextItem(command(listMenu(file, option: option), pin, option: option))
            try wait("one application picker") { pickerCalls == expected }
        }
        func treeMenu(control: Bool, option: Bool = false) throws -> NSMenu {
            func targetRow() -> Int? {
                (0..<view.tree.numberOfRows).first { row in
                    guard let node = view.tree.item(atRow: row) as? TreeNode, node.kind == .folder, let url = node.url else { return false }
                    return resolved(url) == resolved(target)
                }
            }
            try wait("tree target") { targetRow() != nil }
            let mouse = event(view.tree, row: targetRow()!, control: control, option: option)
            var captured: NSMenu?
            view.tree.testingContextPresentation = { menu, _ in captured = menu }
            defer { view.tree.testingContextPresentation = nil }
            if control { view.tree.mouseDown(with: mouse) } else { view.tree.rightMouseDown(with: mouse) }
            guard let captured else { throw NSError(domain: "Tree context handler", code: 1) }
            return captured
        }
        try select(names)
        let orderedFiles = view.tab.items.filter { names.contains($0.name) }.map(\.url)
        try expect(orderedFiles.count == files.count && Set(orderedFiles.map(resolved)) == Set(files.map(resolved)),
                   "fixture paths: actual \(orderedFiles.map(\.path)), expected \(files.map(\.path))")
        switch scenario {
        case .control:
            let menu = try listMenu(files[0])
            guard let openWith = menu.item(withTitle: Command.openWith.title)?.submenu else {
                throw NSError(domain: "Missing Open With submenu", code: 1)
            }
            try expect(view.selected.map(\.path) == orderedFiles.map(\.path), "existing table menu selection" + debugState())
            key(8, "c", [.option, .command])
            try checkPaths(orderedFiles)
            // Inject an extra route into this detached menu to exercise the duplicate check on the baseline build.
            let before = advancedPaths(in: menu, option: false)
            let extra = NSMenuItem(title: copy, action: nil, keyEquivalent: "")
            openWith.addItem(extra)
            let after = advancedPaths(in: menu, option: false)
            let extraPath = [Command.openWith.title, copy]
            try expect(before.contains { $0.last == copy } && !before.contains(extraPath) &&
                       after.contains(extraPath) && after.filter { $0 != extraPath } == before,
                       "audit detects a second Copy Path route even inside Open With")
            openWith.removeItem(extra)
        case .contents:
            try checkItems(listMenu(files[0]), [copy, pin])
            try checkItems(listMenu(folder), [copy])
            try select([names[0], folder.lastPathComponent])
            try checkItems(listMenu(folder), [copy])
            try expect(view.context(-1)?.item(withTitle: more)?.isEnabled != true, "background has no advanced actions")
        case .paths:
            let item = try command(listMenu(files[0]), copy)
            try select([folder.lastPathComponent])
            try dispatchContextItem(item)
            try checkPaths(orderedFiles)
            try select(names)
            try dispatchContextItem(command(listMenu(folder), copy))
            try checkPaths([view.tab.items[try contextRow(at: folder)].url])
        case .tree:
            let selection = view.selected
            for control in [false, true] {
                let menu = try treeMenu(control: control)
                try checkItems(menu, [copy])
                try dispatchContextItem(command(menu, copy))
                let path = board.string(forType: .string) ?? ""
                try expect(path.hasPrefix("/") && !path.contains("\n") && resolved(URL(fileURLWithPath: path)) == resolved(target),
                           "clipboard contains only the clicked tree folder")
                try expect(resolved(view.tab.location) == resolved(source) && view.selected == selection, "tree target changes no table selection or location")
            }
            try expect(view.treeContext(-1)?.item(withTitle: more)?.isEnabled != true &&
                       view.treeContext(0)?.item(withTitle: more)?.isEnabled != true, "blank area and section header")
        case .editor:
            for option in [false, true] {
                try select([names[0]])
                pickerResult = nil
                try pick(files[0], option: option)
                try expect(explorer.pinnedEditor.url == nil, "canceling keeps empty pin")
                pickerResult = editor
                try pick(files[0], option: option)
                try expect(explorer.pinnedEditor.url?.path == editor.path, "compatible editor pinned")
                try checkItems(listMenu(files[0], option: option), [copy, pin, unpin], option: option)
                try select(names)
                alert = ""
                try pick(files[0], option: option)
                try wait("picker rejects CSV") { alert.contains(files[1].path) }
                try expect(explorer.pinnedEditor.url?.path == editor.path, "rejected replacement keeps pin")
                try dispatchContextItem(command(listMenu(files[0], option: option), unpin, option: option))
                try expect(explorer.pinnedEditor.url == nil && launches == 0, "unpin without launching")
                try checkItems(listMenu(files[0], option: option), [copy, pin], option: option)
            }
            try expect(pickerCalls == 6, "exactly one picker per pin action")
            var finishPicker: ((URL?) -> Void)?
            view.testingFilePicker = { _, finish in finishPicker = finish }
            alert = ""
            try select(names)
            try dispatchContextItem(command(listMenu(files[0], option: true), pin, option: true))
            try wait("deferred picker opened") { finishPicker != nil }
            try select([names[0]])
            finishPicker?(editor)
            try wait("original CSV still prevents pinning") { alert.contains(files[1].path) }
            try expect(explorer.pinnedEditor.url == nil && launches == 0, "picker uses original group after selection changes")
        case .option:
            explorer.pinnedEditor.set(editor)
            let oldCount = board.changeCount
            for control in [false, true] {
                for (selection, clicked, wanted) in [
                    ([names[0]], files[0], [copy, pin, unpin]),
                    (names, files[0], [copy, pin, unpin]),
                    ([folder.lastPathComponent], folder, [copy]),
                    ([names[0], folder.lastPathComponent], folder, [copy])
                ] {
                    try select(selection)
                    try compareModes(plain: listMenu(clicked, control: control),
                                     held: listMenu(clicked, option: true, control: control), wanted: wanted)
                }
                try compareModes(plain: treeMenu(control: control),
                                 held: treeMenu(control: control, option: true), wanted: [copy])
            }
            try expect(board.changeCount == oldCount && pickerCalls == 0 && launches == 0, "opening with a modifier executes nothing")
            try select(names)
            try dispatchContextItem(command(listMenu(files[0], option: true), copy, option: true))
            try checkPaths(orderedFiles)
        case .stale:
            let item = try command(listMenu(files[0]), copy)
            let oldCount = board.changeCount
            let held = try command(listMenu(files[0], option: true), copy, option: true)
            explorer.testingAccess = { resolved($0) != resolved(files[1]) }
            if held.isEnabled { try dispatchContextItem(held) }
            try expect(board.changeCount == oldCount, "late denial prevents partial copy from direct Option action")
            explorer.testingAccess = nil
            let saved = root.appendingPathComponent("Оригинал.csv")
            try fm.moveItem(at: files[1], to: saved)
            try Data("другая запись".utf8).write(to: files[1])
            if item.isEnabled { try dispatchContextItem(item) }
            try expect(board.changeCount == oldCount, "stale group must not overwrite the pasteboard, even partially")
            try expect(try Data(contentsOf: files[1]) == Data("другая запись".utf8), "replacement untouched")
            try fm.removeItem(at: files[1])
            try fm.moveItem(at: saved, to: files[1])
        }
        try verifyDisk("baseline")
        print("PASS · \(scenario.rawValue)")
    }
}
