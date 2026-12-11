import AppKit
import UniformTypeIdentifiers

enum PinnedOpenWithCase: String {
    case control = "PIN-CONTROL"
    case single = "PIN-01"
    case group = "PIN-02"
    case unavailable = "PIN-03"
    case picker = "PIN-04"
    case snapshot = "PIN-05"
    case removed = "PIN-06"
    case restart = "PIN-07"
    case resume = "PIN-07-resume"
    case resumeUnpinned = "PIN-07-unpinned"
    case replacement = "PIN-08"
}

extension Checks {
    func checkPinnedOpenWith(_ scenario: PinnedOpenWithCase) throws {
        try wait("pinned open-with initial window") {
            !explorer.windows.isEmpty && view.window?.isVisible == true && view.tab.loaded
        }
        let fm = FileManager.default
        let folder = root.appendingPathComponent("Открыть в закреплённой программе", isDirectory: true)
        let applications = folder.appendingPathComponent("Тестовые программы", isDirectory: true)
        let files = ["Отчёт 1.txt", "Отчёт 2.txt", "Обложка.png", "Чертёж.pdf"].map { folder.appendingPathComponent($0) }
        let applicationsByName = ["Редактор A", "Редактор B", "Просмотр PDF"].map { applications.appendingPathComponent($0 + ".app", isDirectory: true) }
        let original = files.map { Data($0.lastPathComponent.utf8) }
        if scenario != .resume && scenario != .resumeUnpinned {
            try fm.createDirectory(at: applications, withIntermediateDirectories: true)
            for (index, application) in applicationsByName.enumerated() {
                let contents = application.appendingPathComponent("Contents", isDirectory: true)
                let bin = contents.appendingPathComponent("MacOS", isDirectory: true)
                try fm.createDirectory(at: bin, withIntermediateDirectories: true)
                let info = ["CFBundleIdentifier": "dev.rockot.provodnik.tests.pinned.\(index)",
                            "CFBundlePackageType": "APPL", "CFBundleExecutable": "fixture",
                            "CFBundleDisplayName": application.deletingPathExtension().lastPathComponent]
                let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                try plist.write(to: contents.appendingPathComponent("Info.plist"))
                let executable = bin.appendingPathComponent("fixture")
                try Data("#!/bin/sh\nexit 99\n".utf8).write(to: executable)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
            }
            for (file, bytes) in zip(files, original) { try bytes.write(to: file) }
        }
        let editorA = applicationsByName[0]
        let editorB = applicationsByName[1]
        let pdfViewer = applicationsByName[2]
        var handlers = ["txt": [editorA, editorB], "png": [editorB], "pdf": [pdfViewer]]
        var launches: [(files: [URL], app: URL)] = []
        var launchError: Error?
        func resolvedPath(_ url: URL) -> String { url.resolvingSymlinksInPath().standardizedFileURL.path }
        explorer.documentApplications = DocumentApplications(
            candidates: { handlers[$0.pathExtension] ?? [] },
            accepts: { file, app in handlers[file.pathExtension]?.contains { resolvedPath($0) == resolvedPath(app) } == true },
            launch: { files, app, finish in
                launches.append((files, app))
                finish(launchError)
            }
        )
        defer { explorer.documentApplications = .system; explorer.testingAccess = nil; view.testingFilePicker = nil; view.testingAlert = nil }
        view.window?.makeKeyAndOrderFront(nil)
        view.navigate(folder)
        try waitForFiles("pinned open-with fixture")
        try wait("pinned open-with File menu owner") { explorer.front === view }
        var message = ""
        view.testingAlert = { message = $0.informativeText; return .alertFirstButtonReturn }

        func selectFiles(_ indexes: [Int]) throws { try select(indexes.map { files[$0].lastPathComponent }) }
        func menuItem(_ title: String, fromFile: Bool) -> NSMenuItem? {
            let item = fromFile ? fileCommand(title) : view.context(view.table.selectedRow)?.item(withTitle: title)
            return item?.isHidden == false ? item : nil
        }
        func management(_ title: String, fromFile: Bool) -> NSMenuItem? {
            guard let parent = menuItem(Command.openWith.title, fromFile: fromFile), parent.isEnabled,
                  let item = parent.submenu?.item(withTitle: title), !item.isHidden else { return nil }
            return item
        }
        func quick(_ editor: URL = editorB, fromFile: Bool = false) -> NSMenuItem? {
            menuItem("Открыть в " + DocumentApplications.title(editor), fromFile: fromFile)
        }
        func pin(_ editor: URL? = editorB, fromFile: Bool = false) throws {
            var pickerOpened = false
            var pickerConfigured = false
            view.testingFilePicker = { panel, finish in
                pickerOpened = true
                pickerConfigured = panel.allowedContentTypes == [.applicationBundle] && panel.canChooseFiles
                    && !panel.canChooseDirectories && !panel.allowsMultipleSelection
                finish(editor)
            }
            defer { view.testingFilePicker = nil }
            let item = management("Закрепить приложение…", fromFile: fromFile)
            try expect(item?.isEnabled == true, "\(scenario.rawValue): missing «Открыть с помощью → Закрепить приложение…»")
            try dispatchContextItem(item)
            try wait("pinned open-with application picker") { pickerOpened }
            try expect(pickerConfigured, "choose exactly one .app")
        }
        func requireLaunch(_ count: Int, app: URL = editorB, indexes: [Int]) throws {
            try wait("pinned open-with request \(count)") { launches.count >= count }
            let last = launches[count - 1]
            try expect(launches.count == count && resolvedPath(last.app) == resolvedPath(app) && last.files.count == indexes.count
                       && Set(last.files.map(\.path)) == Set(indexes.map { files[$0].path }),
                       "one request for the entire original selection in the exact pinned app")
        }
        func expectNoQuick(_ label: String, for editors: [URL] = applicationsByName, absent: Bool = false) throws {
            for fromFile in [true, false] {
                for editor in editors {
                    let item = quick(editor, fromFile: fromFile)
                    try expect(absent ? item == nil : item?.isEnabled != true,
                               "unexpected quick action for \(editor.lastPathComponent): \(label)")
                }
            }
        }
        func tryStaleItem(_ item: NSMenuItem?) throws {
            if item?.isEnabled == true { try dispatchContextItem(item) }
        }
        try selectFiles([0])
        switch scenario {
        case .control:
            try selectFiles([0, 2])
            for (index, fromFile) in [false, true].enumerated() {
                let editor = management(DocumentApplications.title(editorB), fromFile: fromFile)
                try dispatchContextItem(editor)
                try requireLaunch(index + 1, indexes: [0, 2])
            }
        case .single:
            try expectNoQuick("a new profile", absent: true)
            try pin()
            try expect(launches.isEmpty, "pinning never launches the document")
            try dispatchContextItem(quick())
            try requireLaunch(1, indexes: [0])
            try dispatchContextItem(quick(fromFile: true))
            try requireLaunch(2, indexes: [0])
        case .group:
            let defaultsBefore = files.map { NSWorkspace.shared.urlForApplication(toOpen: $0) }
            try expect(defaultsBefore[0] != nil, "the baseline must identify the default TXT application")
            try pin(fromFile: true)
            try expect(launches.isEmpty, "pinning through File does not launch")
            try selectFiles([0, 1])
            try dispatchContextItem(quick())
            try requireLaunch(1, indexes: [0, 1])
            try selectFiles([0, 2])
            try dispatchContextItem(quick(fromFile: true))
            try requireLaunch(2, indexes: [0, 2])
            try expect(files.map { NSWorkspace.shared.urlForApplication(toOpen: $0) } == defaultsBefore,
                       "system default handlers stay unchanged")
        case .unavailable:
            try pin()
            try expect(quick()?.isEnabled == true, "compatible selection enables quick opening")
            try selectFiles([0, 3])
            try expectNoQuick("mixed selection rejected by the editor")
            try selectFiles([3])
            try expectNoQuick("one unsupported file")
            for fromFile in [false, true] {
                try expect(management("Открепить " + DocumentApplications.title(editorB), fromFile: fromFile)?.isEnabled == true,
                           "a regular PDF still allows unpinning the incompatible editor")
            }
            try select([])
            try expectNoQuick("an empty selection")
            try select([applications.lastPathComponent])
            try expectNoQuick("a directory")
            try select([files[0].lastPathComponent, applications.lastPathComponent])
            try expectNoQuick("a file mixed with a directory")
            try selectFiles([0, 2])
            explorer.testingAccess = { $0.path != files[2].path }
            try expectNoQuick("a group with a denied file")
            explorer.testingAccess = nil
            try selectFiles([0])
            view.perform(.search)
            try expect(view.isEditingText && quick(fromFile: true)?.isEnabled != true, "text input owns the File menu focus")
            _ = view.handleEscape()
            try expect(launches.isEmpty, "unavailable action makes no launch request")
        case .picker:
            try pin()
            try pin(nil, fromFile: true)
            try dispatchContextItem(quick())
            try requireLaunch(1, indexes: [0])
            try selectFiles([0, 2])
            try pin(editorA, fromFile: true)
            try wait("incompatible app reports the rejected file") { message.contains(files[2].path) }
            try expect(quick(editorA, fromFile: true)?.isEnabled != true, "incompatible replacement is not saved")
            try dispatchContextItem(quick(fromFile: true))
            try requireLaunch(2, indexes: [0, 2])
        case .snapshot:
            try pin()
            let frozen = quick(fromFile: true)
            try expect(frozen?.isEnabled == true, "valid original snapshot")
            try selectFiles([1])
            try dispatchContextItem(frozen)
            try requireLaunch(1, indexes: [0])
            try selectFiles([0, 2])
            let beforeDenial = quick()
            try expect(beforeDenial?.isEnabled == true, "full group was accessible when the menu opened")
            explorer.testingAccess = { $0.path != files[2].path }
            try tryStaleItem(beforeDenial)
            try expect(launches.count == 1, "late denial prevents even a partial launch")
            explorer.testingAccess = nil
            let beforeTypeChange = quick(fromFile: true)
            try expect(beforeTypeChange?.isEnabled == true, "both types were supported when the menu opened")
            handlers["png"] = []
            try tryStaleItem(beforeTypeChange)
            try expect(launches.count == 1, "late incompatibility prevents even a partial launch")
            handlers["png"] = [editorB]
            try selectFiles([1])
            let stale = quick()
            try expect(stale?.isEnabled == true, "valid snapshot before replacement")
            let saved = folder.appendingPathComponent("Сохранённый оригинал")
            try fm.moveItem(at: files[1], to: saved)
            try Data("подмена".utf8).write(to: files[1])
            try tryStaleItem(stale)
            try expect(launches.count == 1, "same path with different identity must not launch")
            try expect(try Data(contentsOf: files[1]) == Data("подмена".utf8)
                       && Data(contentsOf: saved) == original[1], "the stale action leaves both files untouched")
            try fm.removeItem(at: files[1])
            try fm.moveItem(at: saved, to: files[1])
        case .removed:
            try pin()
            let stale = quick()
            try expect(stale?.isEnabled == true, "quick action before bundle removal")
            let movedEditor = applications.appendingPathComponent("Недоступный редактор", isDirectory: true)
            try fm.copyItem(at: editorB, to: movedEditor)
            try fm.removeItem(at: editorB)
            try tryStaleItem(stale)
            try expectNoQuick("an uninstalled editor")
            try dispatchContextItem(management("Открепить " + DocumentApplications.title(editorB), fromFile: true))
            try expect(management("Открепить " + DocumentApplications.title(editorB), fromFile: true)?.isEnabled != true, "removed editor can be unpinned")
            try fm.moveItem(at: movedEditor, to: editorB)
            try expectNoQuick("a restored editor after unpinning", absent: true)
            try expect(launches.isEmpty, "removed editor never launches or falls back")
        case .restart:
            try pin(fromFile: true)
            try expect(quick()?.isEnabled == true && launches.isEmpty, "pin saved before process exit")
            try expect(explorer.defaults.synchronize(), "flush test profile before restart")
        case .resume:
            let restored = quick()
            try expect(restored?.isEnabled == true, "PIN-07 restored quick command, editor=\(explorer.pinnedEditor.url?.path ?? "nil"), expected=\(editorB.path)" + debugState())
            try dispatchContextItem(restored)
            try requireLaunch(1, indexes: [0])
            try dispatchContextItem(management("Открепить " + DocumentApplications.title(editorB), fromFile: true))
            try expectNoQuick("a removed pin", absent: true)
            try expect(launches.count == 1, "unpinning does not launch")
            try expect(explorer.defaults.synchronize(), "flush cleared pin before the third process")
        case .resumeUnpinned:
            try expectNoQuick("another restart after unpinning", absent: true)
            try dispatchContextItem(management(DocumentApplications.title(editorB), fromFile: true))
            try requireLaunch(1, indexes: [0])
        case .replacement:
            let sharingKey = SharingDestination.telegramDesktop.preferenceKey
            let sharingPath = applications.appendingPathComponent("Telegram.app").path
            explorer.defaults.set(sharingPath, forKey: sharingKey)
            try pin()
            try pin(editorA, fromFile: true)
            try expectNoQuick("other editors after replacement", for: [editorB, pdfViewer])
            try expect(launches.isEmpty, "replacement does not launch")
            let detail = "Контрольная ошибка Launch Services"
            launchError = NSError(domain: "SyntheticPinnedOpenFailure", code: 1, userInfo: [NSLocalizedDescriptionKey: detail])
            try dispatchContextItem(quick(editorA, fromFile: true))
            try requireLaunch(1, app: editorA, indexes: [0])
            try wait("failed launch identifies editor and source") {
                message.contains(DocumentApplications.title(editorA)) && message.contains(files[0].path) && message.contains(detail)
            }
            try dispatchContextItem(management("Открепить " + DocumentApplications.title(editorA), fromFile: false))
            try expect(quick(editorA, fromFile: true)?.isEnabled != true, "context menu unpins the replacement")
            try expect(launches.count == 1 && explorer.defaults.string(forKey: sharingKey) == sharingPath,
                       "no fallback and no changes to the Telegram sharing pin")
        }
        try expect(try files.map { try Data(contentsOf: $0) } == original, "source file bytes stay unchanged")
        switch scenario {
        case .restart, .resume, .resumeUnpinned: print("STEP · \(scenario.rawValue)")
        default: print("PASS · \(scenario.rawValue)")
        }
    }
}
