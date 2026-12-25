import AppKit
import UniformTypeIdentifiers

extension Checks {
    func fileCommand(_ command: Command) -> NSMenuItem? {
        fileCommand(command.title)
    }

    func fileCommand(_ title: String) -> NSMenuItem? {
        let file = app.mainMenu?.items.compactMap(\.submenu).first { $0.title == "Файл" }
        if let file { file.delegate?.menuNeedsUpdate?(file) }
        file?.update()
        return file?.item(withTitle: title)
    }

    func checkOpenWith() throws {
        let fm = FileManager.default
        let folder = root.appendingPathComponent("Открыть файл", isDirectory: true)
        let applications = folder.appendingPathComponent("Приложения", isDirectory: true)
        try fm.createDirectory(at: applications, withIntermediateDirectories: true)
        let handlers = ["A", "B", "C"].map { applications.appendingPathComponent($0 + ".app", isDirectory: true) }
        for app in handlers { try fm.createDirectory(at: app, withIntermediateDirectories: false) }
        let names = ["Отчёт 1.txt", "Отчёт 2.txt", "Обложка.png", "Чертёж.pdf"]
        let paths = names.map { folder.appendingPathComponent($0) }
        for path in paths { try Data(path.lastPathComponent.utf8).write(to: path) }
        let handlerLists = ["txt": Array(handlers.prefix(2)), "png": Array(handlers.suffix(2)), "pdf": [handlers[2]]]
        var calls: [(files: [URL], app: URL)] = []
        var completionError: Error?
        explorer.documentApplications = DocumentApplications(
            candidates: { handlerLists[$0.pathExtension] ?? [] },
            accepts: { file, app in handlerLists[file.pathExtension]?.map(\.path).contains(app.path) == true },
            launch: { files, app, finish in
                calls.append((files, app))
                finish(completionError)
            }
        )
        defer { explorer.documentApplications = .system; explorer.testingAccess = nil; view.testingFilePicker = nil; view.testingAlert = nil }
        view.window?.makeKeyAndOrderFront(nil)
        view.navigate(folder)
        try waitForFiles("open-with fixture")
        try wait("original window for File menu") { explorer.front === view }
        func top(_ fromFile: Bool) throws -> NSMenuItem? {
            if fromFile { return fileCommand(.openWith) }
            return contextItem(.openWith, in: view.context(view.table.selectedRow))
        }
        func option(_ title: String, fromFile: Bool = false) throws -> NSMenuItem? {
            try top(fromFile)?.submenu?.item(withTitle: title)
        }
        func actions(_ fromFile: Bool) throws -> [String] {
            let management = ["Другое приложение…", "Закрепить приложение…"]
            return try top(fromFile)?.submenu?.items.filter { !$0.isSeparatorItem && !management.contains($0.title) && !$0.title.hasPrefix("Открепить ") }.map(\.title) ?? []
        }
        func assertCall(_ index: Int, app: URL, files: [URL], _ label: String) throws {
            let actual = calls.indices.contains(index) ? calls[index] : nil
            let wanted = Set(files.map { $0.resolvingSymlinksInPath().standardizedFileURL.path })
            let received = actual?.files.map { $0.resolvingSymlinksInPath().standardizedFileURL.path } ?? []
            try expect(actual?.app.path == app.path && received.count == files.count && Set(received) == wanted, label)
        }
        var message = ""
        view.testingAlert = { message = $0.informativeText; return .alertFirstButtonReturn }
        for fromFile in [false, true] {
            try select([names[0]])
            let actual = try actions(fromFile)
            try expect(actual == ["A", "B"], "OPENWITH-01 both common handlers, File menu \(fromFile), actual \(actual)" + debugState())
            try dispatchContextItem(option("B", fromFile: fromFile))
            try assertCall(fromFile ? 1 : 0, app: handlers[1], files: [paths[0]], "OPENWITH-01 exact alternate and URL")
        }
        try expect(calls.count == 2 && handlerLists["txt"]?.first == handlers[0], "OPENWITH-01 unchanged default fixture")
        print("PASS · OPENWITH-01 each menu dispatched B and the exact file; no operation changes the default association")

        calls.removeAll()
        for (indexes, expected) in [([0, 1], ["A", "B"]), ([0, 2], ["B"]), ([0, 3], ["Нет общего приложения"])] {
            try select(indexes.map { names[$0] })
            for fromFile in [false, true] {
                try expect(try actions(fromFile) == expected, "OPENWITH-02 intersection \(indexes)")
            }
            if indexes.last == 3 {
                try expect(try option("Нет общего приложения")?.isEnabled == false && calls.count == 2,
                           "OPENWITH-02 empty intersection cannot launch")
            } else {
                try dispatchContextItem(option("B"))
                try assertCall(calls.count - 1, app: handlers[1], files: indexes.map { paths[$0] }, "OPENWITH-02 one complete request")
            }
        }
        try expect(calls.count == 2, "OPENWITH-02 exact call count")
        print("PASS · OPENWITH-02 .txt+.txt, .txt+.png and .txt+.pdf with exact intersections and full URLs")

        calls.removeAll()
        try select([names[0], names[2]])
        var pickerURL: URL? = handlers[1]
        var pickerCount = 0
        var pickerConfigured = false
        view.testingFilePicker = { panel, finish in
            pickerCount += 1
            pickerConfigured = panel.allowedContentTypes == [.applicationBundle] && panel.canChooseFiles
                && !panel.canChooseDirectories && !panel.allowsMultipleSelection
            finish(pickerURL)
        }
        try dispatchContextItem(option("Другое приложение…"))
        try assertCall(0, app: handlers[1], files: [paths[0], paths[2]], "OPENWITH-03 suitable chosen app")
        pickerURL = handlers[2]
        try dispatchContextItem(option("Другое приложение…", fromFile: true))
        try expect(message.contains("не поддерживает") && message.contains(paths[0].path) && calls.count == 1,
                   "OPENWITH-03 unsuitable app")
        pickerURL = nil
        try dispatchContextItem(option("Другое приложение…"))
        try expect(pickerCount == 3 && pickerConfigured && calls.count == 1, "OPENWITH-03 picker configuration and Escape response")
        print("PASS · OPENWITH-03 native .app picker settings, compatible B, rejected C with path, and cancellation")

        // A renamed copy of the incoming document handler must never be its own outgoing editor.
        do {
            let copy = applications.appendingPathComponent("Копия.app", isDirectory: true)
            let contents = copy.appendingPathComponent("Contents", isDirectory: true)
            try fm.createDirectory(at: contents, withIntermediateDirectories: true)
            let originalData = try paths.map { try Data(contentsOf: $0) }
            let originalHandlers = explorer.documentApplications
            let originalPin = explorer.pinnedEditor.url
            defer {
                explorer.documentApplications = originalHandlers
                explorer.pinnedEditor.set(originalPin)
                try? fm.removeItem(at: copy)
            }
            let info = ["CFBundleIdentifier": "dev.rockot.provodnik", "CFBundlePackageType": "APPL"]
            let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try plist.write(to: contents.appendingPathComponent("Info.plist"))
            try expect(Bundle(url: copy)?.bundleIdentifier == "dev.rockot.provodnik", "OPENIN-09 copy fixture")
            explorer.documentApplications = DocumentApplications(
                candidates: { _ in [copy, handlers[1]] }, accepts: { _, _ in true }, launch: originalHandlers.launch)
            calls.removeAll()
            try select([names[0]])
            for fromFile in [false, true] {
                try expect(try actions(fromFile) == ["B"], "OPENIN-09 exclude renamed copy from both menus")
            }
            pickerURL = copy
            for title in ["Другое приложение…", "Закрепить приложение…"] {
                message = ""
                try dispatchContextItem(option(title))
                try expect(!message.isEmpty && calls.isEmpty && explorer.pinnedEditor.url == originalPin,
                           "OPENIN-09 reject manual selection of self: " + title)
            }
            explorer.pinnedEditor.set(copy)
            let quickTitle = "Открыть в " + DocumentApplications.title(copy)
            try expect(fileCommand(quickTitle)?.isEnabled != true &&
                       view.context(view.table.selectedRow)?.item(withTitle: quickTitle)?.isEnabled != true,
                       "OPENIN-09 stale self pin unavailable in both menus")
            try dispatchContextItem(option("B"))
            try expect(calls.count == 1, "OPENIN-09 one external request")
            try assertCall(0, app: handlers[1], files: [paths[0]], "OPENIN-09 exact external editor and file")
            calls.removeAll()
            explorer.documentApplications.defaultApplication = { _ in copy }
            message = ""
            view.perform(.open)
            try expect(!message.isEmpty && calls.isEmpty, "OPENIN-09 reject self as the default application")
            explorer.documentApplications.defaultApplication = { _ in handlers[1] }
            view.perform(.open)
            try expect(calls.count == 1, "OPENIN-09 one normal Open request")
            try assertCall(0, app: handlers[1], files: [paths[0]], "OPENIN-09 exact default editor and file")
            let finalData = try paths.map { try Data(contentsOf: $0) }
            try expect(finalData == originalData, "OPENIN-09 unchanged sources")
            print("PASS · OPENIN-09 Open With rejects self in menus, picker and pins, dispatches external editor once")
        }

        calls.removeAll()
        try select([names[0]])
        let frozenMenu = try option("B", fromFile: true)
        var finishPicker: ((URL?) -> Void)?
        view.testingFilePicker = { _, finish in finishPicker = finish }
        try dispatchContextItem(option("Другое приложение…"))
        let other = explorer.makeWindow(locations: [folder])
        defer { other.window?.close() }
        try wait("other window loaded") { other.tab.loaded && explorer.front === other }
        if let row = other.tab.items.firstIndex(where: { $0.name == names[1] }) {
            other.table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        view.table.selectRowIndexes(IndexSet(integer: try contextRow(at: paths[2])), byExtendingSelection: false)
        try dispatchContextItem(frozenMenu)
        finishPicker?(handlers[1])
        try assertCall(0, app: handlers[1], files: [paths[0]], "OPENWITH-04 frozen top menu")
        try assertCall(1, app: handlers[1], files: [paths[0]], "OPENWITH-04 frozen picker")
        var finishClosed: ((URL?) -> Void)?
        other.testingFilePicker = { _, finish in finishClosed = finish }
        let closedMenu = other.openWithMenuItem().submenu
        try dispatchContextItem(closedMenu?.item(withTitle: "Другое приложение…"))
        other.window?.close()
        try expect(finishClosed != nil && !explorer.windows.contains { $0 === other }, "OPENWITH-04 original closed while choosing")
        finishClosed?(handlers[1])
        try expect(calls.count == 2, "OPENWITH-04 closed window must never launch")
        view.window?.makeKeyAndOrderFront(nil)
        try wait("restore File menu owner") { explorer.front === view }
        print("PASS · OPENWITH-04 menu and picker keep original selection across window switches; closed owner prevents launch")

        calls.removeAll()
        try select([names[1]])
        let staleFile = try option("B")
        try fm.removeItem(at: paths[1])
        message = ""
        try dispatchContextItem(staleFile)
        try expect(message.contains(paths[1].path) && calls.isEmpty, "OPENWITH-05 missing file")
        try select([names[0]])
        let staleApp = try option("B")
        try fm.removeItem(at: handlers[1])
        message = ""
        try dispatchContextItem(staleApp)
        try expect(message.contains(handlers[1].path) && calls.isEmpty, "OPENWITH-05 missing app")
        try fm.createDirectory(at: handlers[1], withIntermediateDirectories: false)
        completionError = NSError(domain: "SyntheticLaunchService", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "Контрольная ошибка запуска"])
        message = ""
        try dispatchContextItem(option("B"))
        try wait("OPENWITH-05 async response") {
            message.contains(paths[0].path) && message.contains("«B»") && message.contains("Контрольная ошибка запуска")
        }
        try expect(calls.count == 1, "OPENWITH-05 no fallback application")
        print("PASS · OPENWITH-05 missing file, missing app, async original-window error and no fallback")

        calls.removeAll()
        view.table.deselectAll(nil)
        for fromFile in [false, true] {
            try expect(try top(fromFile)?.isEnabled != true, "OPENWITH-06 empty selection")
        }
        try select([applications.lastPathComponent])
        for fromFile in [false, true] {
            try expect(try top(fromFile)?.isEnabled != true, "OPENWITH-06 directory")
        }
        try select([names[0], names[2]])
        explorer.testingAccess = { $0.path != paths[2].path }
        for fromFile in [false, true] {
            try expect(try top(fromFile)?.isEnabled != true, "OPENWITH-06 inaccessible file in group")
        }
        explorer.testingAccess = nil
        try select([names[0]])
        view.perform(.search)
        try expect(view.isEditingText && fileCommand(.openWith)?.isEnabled != true && calls.isEmpty,
                   "OPENWITH-06 text editor owns native focus")
        _ = view.handleEscape()
        print("PASS · OPENWITH-06 both menu entry points reject empty, folder and unavailable selections; File menu rejects text focus")
    }

    func checkSystemOpenWith() throws {
        let document = root.appendingPathComponent("Системная проверка — текст.txt")
        try Data("Проверка открытия через NSWorkspace\n".utf8).write(to: document)
        view.navigate(root)
        try wait("system-open fixture ready") { (try? contextRow(at: document)) != nil }
        let system = DocumentApplications.system
        let initialDefault = NSWorkspace.shared.urlForApplication(toOpen: document)
        let candidates = system.candidates(document)
        guard let chosen = candidates.first(where: { Bundle(url: $0)?.bundleIdentifier == "com.apple.TextEdit" }) else {
            throw NSError(domain: "TextEdit missing from Launch Services", code: 1)
        }
        var returned = false
        var launchedError: Error?
        var launchedURL: URL?
        var sent: [URL] = []
        explorer.documentApplications = DocumentApplications(candidates: system.candidates, accepts: system.accepts, launch: {
            urls, selected, finish in
            launchedURL = selected
            sent = urls
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.addsToRecentItems = false
            NSWorkspace.shared.open(urls, withApplicationAt: selected, configuration: config) { app, error in
                DispatchQueue.main.async {
                    launchedError = error ?? (app?.bundleIdentifier != "com.apple.TextEdit" ? POSIXError(.ESRCH) : nil)
                    returned = true
                    finish(launchedError)
                }
            }
        })
        let menu = try contextMenu(at: document)
        let item = contextItem(.openWith, in: menu)?.submenu?.items.first { $0.toolTip == chosen.path }
        try dispatchContextItem(item)
        try wait("real NSWorkspace opens temporary document", timeout: 15) { returned }
        if let launchedError { throw launchedError }
        try expect(launchedURL?.path == chosen.path && sent.map(\.lastPathComponent) == [document.lastPathComponent]
                   && NSWorkspace.shared.urlForApplication(toOpen: document) == initialDefault, "real workspace exact app, file and unchanged default")
        print("PASS · NSWorkspace system smoke · \(chosen.path) · \(document.lastPathComponent) · completed for TextEdit, default unchanged")
    }
}
