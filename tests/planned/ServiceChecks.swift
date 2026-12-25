import AppKit

extension Trial {
    // Use the selectors advertised by the actual bundle. No substitute service or registration.
    func services() throws {
        let show = "Показать в Проводнике"
        let open = "Открыть в Проводнике"
        let data = try Data(contentsOf: URL(fileURLWithPath: plist))
        let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        guard let entries = info?["NSServices"] as? [[String: Any]] else {
            throw Expectation("missing NSServices in Info.plist")
        }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        func request(_ title: String, _ path: String, type: NSPasteboard.PasteboardType = .fileURL, multiple: Bool = false) throws -> String? {
            guard let entry = entries.first(where: { ($0["NSMenuItem"] as? [String: String])?["default"] == title }),
                  let message = entry["NSMessage"] as? String, !message.isEmpty,
                  let port = entry["NSPortName"] as? String, !port.isEmpty,
                  let types = entry["NSSendTypes"] as? [String], !types.isEmpty else {
                throw Expectation("missing service fields for " + title)
            }
            if id == "SVC-01" { return nil }
            let selector = NSSelectorFromString(message + ":userData:error:")
            guard let provider = NSApp.servicesProvider as? NSObject, provider.responds(to: selector),
                  let method = class_getInstanceMethod(Swift.type(of: provider), selector),
                  method_getNumberOfArguments(method) == 5 else {
                throw Expectation("missing service handler for " + title)
            }
            board.clearContents()
            if multiple {
                try require(board.writeObjects([a as NSURL, b as NSURL]), "multi-URL pasteboard write")
            } else {
                try require(board.setString(path, forType: type), "test pasteboard write")
            }
            typealias Handler = @convention(c) (AnyObject, Selector, NSPasteboard, NSString?,
                AutoreleasingUnsafeMutablePointer<NSString?>) -> Void
            let handler = unsafeBitCast(method_getImplementation(method), to: Handler.self)
            var error: NSString?
            handler(provider, selector, board, entry["NSUserData"] as? NSString, &error)
            return error as String?
        }
        let file = b.appendingPathComponent("Я архив.zip")
        let original = view.tabs
        // Foundation can report the same temporary directory as /tmp or /private/tmp.
        // Compare physical parents and the full leaf, preserving the identity of symlinks.
        func exactSelection(_ window: BrowserWindow, _ expected: URL) -> Bool {
            guard window.selected.count == 1, let actual = window.selected.first else { return false }
            return actual.lastPathComponent == expected.lastPathComponent &&
                actual.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path ==
                expected.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
        }
        func visible() -> Bool {
            let row = view.table.selectedRow
            return view.tab === original[1] && view.tab.loaded && exactSelection(view, file)
                && row >= 0 && view.table.visibleRect.minY <= view.table.rect(ofRow: row).minY
                && view.table.visibleRect.maxY >= view.table.rect(ofRow: row).maxY
        }
        func valid(_ title: String, _ value: String, _ type: NSPasteboard.PasteboardType = .fileURL) throws {
            if let error = try request(title, value, type: type) { throw Expectation(error) }
        }
        switch id {
        case "SVC-01":
            try require(entries.count == 2, "expected two services")
            for (name, uti) in [(show, "public.data"), (open, "public.folder")] {
                let svc = entries.first { ($0["NSMenuItem"] as? [String: String])?["default"] == name }
                try require((svc?["NSSendFileTypes"] as? [String]) == [uti] &&
                            (svc?["NSSendTypes"] as? [String])?.contains("public.plain-text") == true,
                            "wrong file or text type for " + name)
            }
            try valid(show, file.absoluteString)
            try valid(open, b.absoluteString)
        case "SVC-03":
            try valid(show, file.absoluteString)
            try waitFor("wrong selection or tab") { visible() }
            view.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            view.table.scrollRowToVisible(0)
            try valid(show, file.absoluteString)
            try waitFor("repeat did not reveal the file") { visible() }
            let hiddenFile = b.appendingPathComponent(".скрытый.txt")
            try valid(show, hiddenFile.absoluteString)
            try waitFor("individual hidden file not revealed") { exactSelection(view, hiddenFile) }
            try require(!explorer.hidden, "changed global visibility")
        case "SVC-05":
            let newFolder = root.appendingPathComponent("Новая пустая", isDirectory: true)
            try valid(open, newFolder.absoluteString)
            try ready(newFolder)
            try require(view.tabs.count == 4 && view.table.numberOfRows == 0, "expected one new empty tab")
            let opened = view.tab
            try activate(0, a)
            try valid(open, newFolder.absoluteString)
            try ready(newFolder)
            try require(view.tabs.count == 4 && view.tab === opened, "duplicate tab created")
            try valid(open, b.absoluteString)
            try ready(b)
            try require(view.tab === original[1] && view.tab.items.count == 77, "nonempty folder not reused")
        case "SVC-06":
            for value in [file.path, file.absoluteString] {
                try activate(0, a)
                try valid(show, value, .string)
                try waitFor("text path did not reveal the exact ZIP") { visible() }
            }
            for value in [empty.path, empty.absoluteString] {
                try activate(0, a)
                try valid(open, value, .string)
                try ready(empty)
                try require(view.tab === original[2] && view.table.numberOfRows == 0, "empty tab not reused")
            }
        case "SVC-07":
            view.table.selectRowIndexes(IndexSet(integer: 5), byExtendingSelection: false)
            let selection = view.selected
            let history = view.tab.history
            try require(selection.count == 1, "source selection not set")
            func rejected(_ action: String, _ path: String, _ expected: String, multiple: Bool = false) throws {
                view.notice.stringValue = ""
                let error = try request(action, path, type: .string, multiple: multiple)
                try require(error?.contains(expected) == true && view.notice.stringValue == error,
                            "expected matching explanations for caller and window: " + expected)
                try require(explorer.windows.count == 1 && view.tabs.count == original.count &&
                            view.tab === original[0] && view.tab.location.path == a.path &&
                            view.tab.history == history && view.selected == selection,
                            "rejected request changed the window, history or selection")
            }
            try rejected(open, "", "один файл или одну папку", multiple: true)
            try rejected(show, "", "один файл или одну папку", multiple: true)
            for path in ["https://example.invalid/x.zip", "file://example.invalid/x.zip", "Я архив.zip",
                         file.path + "\n" + a.path, "file:///tmp/x%00suffix"] {
                try rejected(show, path, "полный путь к локальному объекту")
            }
            try rejected(open, file.path, "выберите папку")
            try rejected(show, b.path, "выберите файл")
            try rejected(show, a.appendingPathComponent("missing").path, "удалён или недоступен")
            let literal = b.appendingPathComponent("Имя%00пример.zip")
            let encoded = literal.absoluteString
            try require(encoded.contains("%2500"), "expected escaped percent in file URL")
            try rejected(show, encoded.replacingOccurrences(of: "%2500", with: "%00"),
                         "полный путь к локальному объекту")
            for value in [literal.path, encoded] {
                try valid(show, value, .string)
                try waitFor("literal percent in filename lost") { exactSelection(view, literal) }
                try activate(0, a)
            }
        default: throw Expectation("unknown SVC case")
        }
        if id == "SVC-03" {
            try activate(0, a)
            try visit(a.deletingLastPathComponent())
            try visit(a)
            let history = view.tab.history
            view.table.selectRowIndexes(IndexSet(integer: 58), byExtendingSelection: false)
            view.table.scrollRowToVisible(58)
            let offset = view.table.visibleRect.origin
            let selected = view.selected.map(\.path)
            try require(offset.y > 0 && selected.count == 1, "source tab not positioned")
            let other = explorer.makeWindow(locations: [empty, b])
            // Let AppKit finish ordering the new window before switching back.
            NSApp.activate(ignoringOtherApps: true)
            try waitFor("second test window did not finish opening") {
                other.tab.loaded && other.window?.isVisible == true && explorer.front === other
            }
            view.window?.makeKeyAndOrderFront(nil)
            try waitFor("first window did not become active") { explorer.front === view }
            try valid(show, file.absoluteString)
            try waitFor("same-window match lost priority") { visible() && explorer.front === view }
            try activate(0, a)
            try require(view.tab.history == history && view.selected.map(\.path) == selected &&
                        abs(view.table.visibleRect.minY - offset.y) < 1, "source history, selection or scroll changed")
            try activate(1, b)
            view.tab.query = "архив"
            try activate(0, a)
            try valid(show, file.absoluteString)
            try waitFor("existing tab in another window not revealed") {
                explorer.front === other && other.active == 1 && exactSelection(other, file)
            }
            try require(view.tabs[1].query == "архив" && other.tabs.count == 2, "search replaced or tab duplicated")
            try valid(show, a.appendingPathComponent("Я архив.zip").absoluteString)
            try waitFor("source window not reactivated") {
                explorer.front === view && exactSelection(view, self.a.appendingPathComponent("Я архив.zip"))
            }
            other.window?.performClose(nil)
            try waitFor("second test window did not close") { explorer.windows.count == 1 }
            try valid(show, file.absoluteString)
            try waitFor("missing new ordinary tab alongside search") {
                view.tabs.count == 4 && view.active == 3 && exactSelection(view, file)
            }
            try require(view.tabs[1].query == "архив", "search replaced")
            view.perform(.close)
        }
        try require(explorer.windows.count == 1 && view.tabs.count == (id == "SVC-05" ? 4 : 3),
                    "window or tab count changed")
        for (index, item) in original.enumerated() {
            try require(view.tabs.contains { $0 === item } && item.location.path == [a, b, empty][index].path,
                        "original tab replaced")
        }
    }
}
