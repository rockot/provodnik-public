import AppKit
import UniformTypeIdentifiers

extension Trial {
    // Invoke the optional AppKit callback, including on an unmodified baseline
    // where it is absent. Registration in Finder and ChatGPT is tested separately.
    func deliverDocuments(_ urls: [URL]) throws {
        guard NSApp.delegate?.application?(NSApp, open: urls) != nil else {
            throw Expectation("missing application:openURLs:")
        }
    }

    private func checkDocumentTypes() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: plist))
        let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        guard let types = info?["CFBundleDocumentTypes"] as? [[String: Any]], !types.isEmpty else {
            throw Expectation("missing CFBundleDocumentTypes in Info.plist")
        }
        var declared = Set<String>()
        for item in types {
            guard let identifiers = item["LSItemContentTypes"] as? [String], !identifiers.isEmpty else {
                throw Expectation("missing LSItemContentTypes")
            }
            try require(item["CFBundleTypeRole"] as? String == "Viewer" &&
                        item["LSHandlerRank"] as? String == "Alternate" && item["NSDocumentClass"] == nil,
                        "expected an alternate viewer without NSDocument")
            declared.formUnion(identifiers)
        }
        let expected: [UTType] = [.zip, .plainText, .pdf, .png]
        try require(declared == Set(expected.map(\.identifier)), "unexpected types \(declared.sorted())")
        try require((info?["NSServices"] as? [[String: Any]])?.count == 2, "lost Services")
        try require(explorer.responds(to: NSSelectorFromString("application:openURLs:")),
                    "missing document handler")
    }

    private func checkReveal(_ file: URL, in window: BrowserWindow) throws {
        // Compare physical parents so /tmp and /private/tmp are equivalent.
        func exactAndVisible() -> Bool {
            guard explorer.front === window, window.tab.loaded, window.tab.failure == nil,
                  window.selected.count == 1, let selected = window.selected.first,
                  selected.lastPathComponent == file.lastPathComponent,
                  selected.deletingLastPathComponent().resolvingSymlinksInPath().path ==
                  file.deletingLastPathComponent().resolvingSymlinksInPath().path,
                  window.tab.location.resolvingSymlinksInPath().path ==
                  file.deletingLastPathComponent().resolvingSymlinksInPath().path else { return false }
            let row = window.table.selectedRow
            guard row >= 0 else { return false }
            let rect = window.table.rect(ofRow: row)
            return window.table.visibleRect.minY <= rect.minY && window.table.visibleRect.maxY >= rect.maxY
        }
        try waitFor("wrong selection, window or clipped row for " + file.lastPathComponent) { exactAndVisible() }
        // Scrollers may appear after initial layout.
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        try require(exactAndVisible(), "selection changed or clipped after layout")
    }

    func openIn() throws {
        let file = b.appendingPathComponent("Я архив.zip")
        let sample = root.appendingPathComponent("Обычные файлы/Тест 1.txt")
        if id == "OPENIN-03" && phase != "save" {
            try checkReveal(file, in: view)
            let expected = phase == "clean" ? [b.path] : [a.path, b.path, empty.path]
            try require(explorer.windows.count == 1 && view.tabs.map { $0.location.path } == expected &&
                        view.table.selectedRow == 76, "extra cold tab, lost session or wrong last row (\(phase))")
            return
        }
        try ready(a)
        let initial = view.tabs
        try require(initial.map { $0.location.path } == [a.path, b.path, empty.path], "ordinary startup changed")
        switch id {
        case "OPENIN-01": try checkDocumentTypes()
        case "OPENIN-03":
            // The harness persists these tabs and launches a distinct process with the ZIP.
            try activate(2, empty)
        case "OPENIN-04":
            try visit(a.deletingLastPathComponent())
            try visit(a)
            view.table.selectRowIndexes(IndexSet(integer: 58), byExtendingSelection: false)
            let selection = view.selected
            let history = view.tab.history
            try require(selection.count == 1, "source selection not set")
            initial[1].query = "архив"
            let trash = BrowserTab(FinderTrash.root)
            view.tabs.append(trash)
            view.renderTabs()
            let other = explorer.makeWindow(locations: [empty, b])
            NSApp.activate(ignoringOtherApps: true)
            try waitFor("second window did not open") { explorer.front === other && other.tab.loaded }
            view.window?.makeKeyAndOrderFront(nil)
            try waitFor("source window did not become active") { explorer.front === view }
            let target = other.tabs[1]
            try deliverDocuments([file])
            try checkReveal(file, in: other)
            other.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            other.table.scrollRowToVisible(0)
            try require(other.table.visibleRect.maxY < other.table.rect(ofRow: 76).minY, "failed to reset scroll")
            try deliverDocuments([file])
            try checkReveal(file, in: other)
            try require(other.tab === target && other.tabs.count == 2, "duplicate tab on repeat")
            try deliverDocuments([sample])
            try checkReveal(sample, in: other)
            try require(other.tabs.count == 3 && other.active == 2, "new folder did not get one tab")
            try require(view.tab === initial[0] && view.tab.history == history && view.selected == selection,
                        "source tab changed")
            let north = a.appendingPathComponent("Я архив.zip")
            try deliverDocuments([north])
            try checkReveal(north, in: view)
            try require(explorer.windows.count == 2 && view.tabs.count == 4 && view.tab === initial[0] &&
                        view.tabs[1] === initial[1] && initial[1].query == "архив" &&
                        view.tabs[3] === trash && trash.location == FinderTrash.root,
                        "duplicate tab or search/Trash replaced")
        case "OPENIN-05":
            for ext in ["txt", "pdf", "png"] {
                let url = sample.deletingPathExtension().appendingPathExtension(ext)
                try deliverDocuments([url])
                try checkReveal(url, in: view)
                try require(view.tabs.count == 4 && explorer.windows.count == 1, "extra window or tab")
            }
        case "OPENIN-06", "OPENIN-07":
            view.table.selectRowIndexes(IndexSet(integer: 5), byExtendingSelection: false)
            let selection = view.selected
            try require(selection.count == 1, "source selection not set")
            func rejected(_ urls: [URL]) throws {
                view.notice.stringValue = ""
                try deliverDocuments(urls)
                try waitFor("no explanation for rejected request") { !view.notice.stringValue.isEmpty }
                try require(explorer.windows.count == 1 && view.tabs.count == 3 &&
                            view.tab === initial[0] && view.tab.location.path == a.path &&
                            view.selected == selection, "partial navigation on rejected request")
            }
            if id == "OPENIN-06" {
                // This covers the access gate. Exercise NSOpenPanel separately on the installed app.
                explorer.testingAccess = { $0.path != b.path }
                try rejected([file])
                explorer.testingAccess = nil
                try deliverDocuments([file])
                try checkReveal(file, in: view)
            } else {
                let path = file.path(percentEncoded: true)
                for request in [[], [file, sample], [file, a.appendingPathComponent("Я архив.zip")],
                                [b.appendingPathComponent("Уже удалён.zip")], [b],
                                [URL(string: "https://example.invalid/test.zip")!],
                                [URL(string: "file://example.invalid" + path)!],
                                [URL(string: file.absoluteString + "?test")!],
                                [URL(string: file.absoluteString + "#test")!]] {
                    try rejected(request)
                }
                // Encoded NUL must not resolve to the file whose name literally contains "%00".
                let literal = b.appendingPathComponent("Имя%00пример.zip")
                let encoded = literal.absoluteString
                try require(encoded.contains("%2500"), "literal percent was not encoded")
                let malformed = encoded.replacingOccurrences(of: "%2500", with: "%00")
                try rejected([URL(string: malformed)!])
                try require(view.notice.stringValue.contains("полный путь к локальному объекту"),
                            "encoded NUL did not produce the invalid path explanation")
                try deliverDocuments([URL(string: encoded)!])
                try checkReveal(literal, in: view)
            }
        default: throw Expectation("unknown OPENIN case")
        }
    }
}
