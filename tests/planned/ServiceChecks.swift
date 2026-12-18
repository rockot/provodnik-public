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
        func request(_ title: String, _ path: String, type: NSPasteboard.PasteboardType = .fileURL) throws -> String? {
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
            try require(board.setString(path, forType: type), "test pasteboard write")
            typealias Handler = @convention(c) (AnyObject, Selector, NSPasteboard, NSString?,
                AutoreleasingUnsafeMutablePointer<NSString?>) -> Void
            let handler = unsafeBitCast(method_getImplementation(method), to: Handler.self)
            var error: NSString?
            handler(provider, selector, board, entry["NSUserData"] as? NSString, &error)
            return error as String?
        }
        let file = b.appendingPathComponent("Я архив.zip")
        let original = view.tabs
        func visible() -> Bool {
            let row = view.table.selectedRow
            return view.tab === original[1] && view.tab.loaded && view.selected.map(\.path) == [file.path]
                && row >= 0 && view.table.visibleRect.intersects(view.table.rect(ofRow: row))
        }
        func valid(_ title: String, _ value: String, _ type: NSPasteboard.PasteboardType = .fileURL) throws {
            if let error = try request(title, value, type: type) { throw Expectation(error) }
        }
        switch id {
        case "SVC-01":
            try valid(show, file.absoluteString)
            try valid(open, b.absoluteString)
        case "SVC-03":
            try valid(show, file.absoluteString)
            try waitFor("wrong selection or tab") { visible() }
            view.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            view.table.scrollRowToVisible(0)
            try valid(show, file.absoluteString)
            try waitFor("repeat did not reveal the file") { visible() }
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
            for (action, path) in [(show, "https://example.invalid/x.zip"), (open, file.path),
                                   (show, b.path), (show, a.appendingPathComponent("missing").path)] {
                view.notice.stringValue = ""
                let reason = try request(action, path, type: .string)
                try require(reason?.isEmpty == false || !view.notice.stringValue.isEmpty, "no rejection reason")
                try require(view.tab === original[0] && view.tab.location.path == a.path, "unexpected navigation")
            }
        default: throw Expectation("unknown SVC case")
        }
        try require(explorer.windows.count == 1 && view.tabs.count == (id == "SVC-05" ? 4 : 3),
                    "window or tab count changed")
        for (index, item) in original.enumerated() {
            try require(view.tabs.contains { $0 === item } && item.location.path == [a, b, empty][index].path,
                        "original tab replaced")
        }
    }
}
