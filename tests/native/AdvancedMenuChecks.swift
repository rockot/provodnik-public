import AppKit

enum AdvancedMenuCase: String {
    case control = "MENU-ALT-CONTROL"
    case contents = "MENU-ALT-01"
    case targets = "MENU-ALT-02"
    case tree = "MENU-ALT-03"
    case editor = "MENU-ALT-04"
    case option = "MENU-ALT-05"
    case unavailable = "MENU-ALT-06"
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
        let finder = "Показать в Finder"
        let terminal = "Открыть в Терминале"
        let external = [finder, terminal]
        let openWith = Command.openWith.title
        guard let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") else {
            throw NSError(domain: "TextEdit missing from test Mac", code: 1)
        }
        let unpin = "Открепить " + DocumentApplications.title(editor)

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
        func menuPaths(in menu: NSMenu, option: Bool, parent: [String] = []) -> [[String]] {
            var paths: [[String]] = []
            for item in visible(menu, option: option) {
                let path = parent + [item.title]
                paths.append(path)
                if let submenu = item.submenu {
                    paths += menuPaths(in: submenu, option: option, parent: path)
                }
            }
            return paths
        }
        func actions(_ menu: NSMenu, option: Bool = false) throws -> [NSMenuItem] {
            if option {
                return visible(menu, option: true).filter { external.contains($0.title) }
            }
            let parents = visible(menu, option: false).filter { $0.title == more }
            try expect(parents.count == 1 && parents[0].isEnabled, "\(scenario.rawValue) — требуется подменю «\(more)»")
            guard let submenu = parents[0].submenu else { throw NSError(domain: "Missing advanced submenu", code: 1) }
            return visible(submenu, option: false)
        }
        func checkItems(_ menu: NSMenu, _ wanted: [String], option: Bool = false) throws {
            let items = try actions(menu, option: option)
            try expect(items.map(\.title) == wanted && items.allSatisfy(\.isEnabled),
                       "\(scenario.rawValue) — состав и порядок: \(items.map(\.title)), ожидалось \(wanted)")
            let expectedPaths = option ? wanted.map { [$0] } : [[more]] + wanted.map { [more, $0] }
            let actualPaths = menuPaths(in: menu, option: option).filter { path in
                guard let title = path.last else { return false }
                return title == more || external.contains(title)
            }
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
        func checkOriginalCommands(_ menu: NSMenu, option: Bool, requireEditorName: Bool = false) throws {
            let paths = menuPaths(in: menu, option: option)
            func routes(_ title: String) -> [[String]] { paths.filter { $0.last == title } }
            try expect(routes(copy) == [[copy]] && routes(pin) == [[openWith, pin]],
                       "Copy Path stays at the top and pinning stays inside Open With")
            if requireEditorName {
                try expect(routes(unpin) == [[openWith, unpin]] && routes("Снять закрепление").isEmpty,
                           "Open With has one unpin action naming the current editor")
            }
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
            try checkOriginalCommands(menu, option: false)
            try expect(view.selected.map(\.path) == orderedFiles.map(\.path), "existing table menu selection")
            key(8, "c", [.option, .command])
            try checkPaths(orderedFiles)
        case .contents:
            try checkItems(listMenu(files[0]), external)
            try checkItems(listMenu(folder), external)
            try select([names[0], folder.lastPathComponent])
            try checkItems(listMenu(folder), [finder])
            guard let background = view.context(-1) else { throw NSError(domain: "No folder background menu", code: 1) }
            try checkItems(background, [terminal])
        case .targets:
            for option in [false, true] {
                try select(names)
                let groupMenu = try listMenu(files[0], option: option)
                try checkItems(groupMenu, external, option: option)
                try expect(view.selected == orderedFiles, "a click in the group targets both files")
                let folderMenu = try listMenu(folder, option: option)
                try checkItems(folderMenu, external, option: option)
                try expect(view.selected.map(resolved) == [resolved(folder)], "a click outside selects the folder")
            }
        case .tree:
            let selection = view.selected
            for control in [false, true] {
                for option in [false, true] {
                    let menu = try treeMenu(control: control, option: option)
                    try checkItems(menu, external, option: option)
                    let paths = menuPaths(in: menu, option: option)
                    try expect(paths.filter { $0.last == copy } == [[copy]], "Copy Path stays on the tree menu")
                    try dispatchContextItem(menu.item(withTitle: copy))
                    let path = board.string(forType: .string) ?? ""
                    try expect(resolved(URL(fileURLWithPath: path)) == resolved(target), "clicked tree folder")
                    try expect(resolved(view.tab.location) == resolved(source) && view.selected == selection,
                               "tree menu preserves table location and selection")
                }
            }
            for row in [-1, 0] {
                if let menu = view.treeContext(row) {
                    try expect(!menuPaths(in: menu, option: false).contains { $0.contains(more) || external.contains($0.last ?? "") },
                               "blank tree area and heading have no external actions")
                }
            }
        case .editor:
            explorer.pinnedEditor.set(editor)
            try select([names[0]])
            for option in [false, true] {
                let menu = try listMenu(files[0], option: option)
                try checkItems(menu, external, option: option)
                try checkOriginalCommands(menu, option: option, requireEditorName: true)
            }
        case .option:
            let oldCount = board.changeCount
            for control in [false, true] {
                for (selection, clicked, wanted) in [
                    ([names[0]], files[0], external),
                    (names, files[0], external),
                    ([folder.lastPathComponent], folder, external),
                    ([names[0], folder.lastPathComponent], folder, [finder])
                ] {
                    try select(selection)
                    try compareModes(plain: listMenu(clicked, control: control),
                                     held: listMenu(clicked, option: true, control: control), wanted: wanted)
                }
                try compareModes(plain: treeMenu(control: control),
                                 held: treeMenu(control: control, option: true), wanted: external)
            }
            try expect(board.changeCount == oldCount, "opening with a modifier preserves clipboard")
        case .unavailable:
            try checkItems(listMenu(files[0]), external)
            explorer.testingAccess = { resolved($0) != resolved(files[1]) }
            defer { explorer.testingAccess = nil }
            for option in [false, true] {
                let menu = try listMenu(files[0], option: option)
                let paths = menuPaths(in: menu, option: option)
                try expect(!paths.contains { $0.contains(more) || external.contains($0.last ?? "") },
                           "an inaccessible group member suppresses both actions")
            }
        }
        try verifyDisk("baseline")
        print("PASS · \(scenario.rawValue)")
    }
}
