import AppKit

private struct ServiceFailure: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

struct ServiceTarget {
    let url: URL
    let isFolder: Bool
    var directory: URL { isFolder ? url : url.deletingLastPathComponent() }

    private static let single = ServiceFailure("Выберите один файл или одну папку.")
    private static let invalid = ServiceFailure("Нужен полный путь к локальному объекту или адрес file://.")

    private static func localPath(_ address: String) throws -> String {
        guard address.lowercased().hasPrefix("file://"), let parts = URLComponents(string: address),
              ["", "localhost"].contains(parts.host?.lowercased() ?? ""),
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.query == nil, parts.fragment == nil else { throw invalid }
        // Foundation can preserve an encoded NUL as the literal filename text "%00".
        // A real percent sign is encoded as %25, so check before decoding.
        guard !parts.percentEncodedPath.contains("%00") else { throw invalid }
        return parts.path
    }

    private init(path: String, folder: Bool) throws {
        guard path.hasPrefix("/"), !path.hasPrefix("//"),
              path.rangeOfCharacter(from: .controlCharacters) == nil else { throw Self.invalid }
        url = URL(fileURLWithPath: path, isDirectory: folder).standardizedFileURL
        isFolder = folder
    }

    init(documents: [URL]) throws {
        guard documents.count == 1, let file = documents.first else {
            throw ServiceFailure("Для показа в «Проводнике» выберите один файл.")
        }
        guard file.isFileURL, file.baseURL == nil else { throw Self.invalid }
        try self.init(path: Self.localPath(file.absoluteString), folder: false)
    }

    init(_ board: NSPasteboard, folder: Bool) throws {
        guard board.pasteboardItems?.count == 1 else { throw Self.single }
        let names = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        let path: String
        if let files = board.propertyList(forType: names) as? [String] {
            guard files.count == 1 else { throw Self.single }
            path = files[0]
        } else {
            guard let raw = board.string(forType: .fileURL) ?? board.string(forType: .string) else { throw Self.invalid }
            let value = raw.trimmingCharacters(in: .newlines)
            path = try value.hasPrefix("/") ? value : Self.localPath(value)
        }
        try self.init(path: path, folder: folder)
    }

    func validate(checkDirectory: Bool = true) throws {
        let fm = FileManager.default
        var actual: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &actual) else {
            throw ServiceFailure("Объект «\(url.lastPathComponent)» удалён или недоступен.")
        }
        guard actual.boolValue == isFolder else {
            throw ServiceFailure(isFolder ? "Для открытия выберите папку." : "Для показа выберите файл.")
        }
        if checkDirectory && (!fm.isReadableFile(atPath: directory.path) || !fm.isExecutableFile(atPath: directory.path)) {
            throw ServiceFailure("Нет доступа к содержимому папки «\(directory.lastPathComponent)».")
        }
        if !isFolder && url.lastPathComponent.hasPrefix(".Проводник-") {
            throw ServiceFailure("Этот файл используется для внутренних операций «Проводника».")
        }
    }
}

extension ExplorerApplication {
    @objc(showFileInProvodnik:userData:error:)
    func showFileInProvodnik(_ board: NSPasteboard, userData: String?,
                             error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        handleService(board, folder: false, error: error)
    }

    @objc(openFolderInProvodnik:userData:error:)
    func openFolderInProvodnik(_ board: NSPasteboard, userData: String?,
                               error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        handleService(board, folder: true, error: error)
    }

    private func handleService(_ board: NSPasteboard, folder: Bool,
                               error result: AutoreleasingUnsafeMutablePointer<NSString?>) {
        do {
            try receiveTarget(ServiceTarget(board, folder: folder))
        } catch {
            result.pointee = error.localizedDescription as NSString
            front?.notice.stringValue = error.localizedDescription
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        do {
            try receiveTarget(ServiceTarget(documents: urls))
        } catch {
            if started { reportIncomingFailure(error.localizedDescription) }
            else { startupFailure = error.localizedDescription }
        }
    }

    private func receiveTarget(_ target: ServiceTarget) throws {
        if !started {
            guard startupService == nil else { throw ServiceFailure("Дождитесь открытия окна.") }
            startupService = target
            return
        }
        try dispatchService(target)
    }

    func reportIncomingFailure(_ message: String) {
        if let view = front ?? windows.last {
            view.notice.stringValue = message
            checkIncomingRecovery(in: view)
        } else {
            // A cancelled cold request has no browser yet. A fallback tab would
            // both obscure the reason and survive a subsequent successful retry.
            let alert = NSAlert()
            alert.messageText = message
            alert.runModal()
            if files.needsRecovery || files.hasExtractionRecovery {
                checkIncomingRecovery(in: makeWindow())
            }
        }
    }

    func dispatchService(_ target: ServiceTarget) throws {
        guard servicePanel == nil else { throw ServiceFailure("Сначала завершите выбор папки.") }
        if permits(target.directory) {
            try target.validate()
            try presentServiceTarget(target)
            return
        }
        guard testRoot == nil else { throw ServiceFailure("Папка находится за пределами доступа.") }
        // Finder can grant access to the selected file alone. Checking the
        // parent before the user picks it would prevent the access prompt.
        if FileManager.default.fileExists(atPath: target.url.path) { try target.validate(checkDirectory: false) }
        welcomePanel?.cancel(nil)
        welcomePanel = nil
        requestServiceAccess(target)
    }

    private func requestServiceAccess(_ target: ServiceTarget) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.directoryURL = target.directory
        panel.message = "Выберите папку «\(target.directory.path)», чтобы открыть её в «Проводнике»."
        panel.prompt = "Открыть доступ"
        servicePanel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            guard let self else { return }
            self.servicePanel = nil
            guard response == .OK, let chosen = panel.url else {
                self.reportIncomingFailure("Доступ к папке не предоставлен.")
                return
            }
            do {
                guard chosen.resolvingSymlinksInPath().standardizedFileURL.path ==
                      target.directory.resolvingSymlinksInPath().standardizedFileURL.path else {
                    throw ServiceFailure("Выбрана другая папка. Повторите команду для нужной папки.")
                }
                try target.validate()
                try self.access.add(chosen)
                self.windows.forEach { $0.rebuildTree() }
                try self.presentServiceTarget(target)
            } catch {
                self.reportIncomingFailure(error.localizedDescription)
            }
        }
    }

    private func presentServiceTarget(_ target: ServiceTarget) throws {
        let folder = target.directory.resolvingSymlinksInPath().standardizedFileURL
        guard permits(folder) else { throw ServiceFailure("Не удалось получить доступ к папке.") }
        let preferred = front ?? windows.last
        let ordered = [preferred].compactMap { $0 } + windows.filter { $0 !== preferred }
        func matches(_ tab: BrowserTab) -> Bool {
            tab.query.isEmpty && tab.location.isFileURL && tab.location.resolvingSymlinksInPath().path == folder.path
        }
        let view: BrowserWindow
        if let found = ordered.first(where: { $0.tabs.contains(where: matches) }) {
            view = found
        } else if let preferred {
            view = preferred
        } else {
            view = makeWindow(locations: [folder])
        }
        guard view.window?.attachedSheet == nil, view.renameField == nil else {
            throw ServiceFailure("Сначала завершите действие в окне «Проводника».")
        }
        if !matches(view.tab) {
            if let index = view.tabs.firstIndex(where: matches) {
                view.activateTab(index)
            } else {
                view.tabs.append(BrowserTab(folder))
                view.renderTabs()
                view.activateTab(view.tabs.count - 1)
            }
        }
        if target.isFolder {
            view.read(view.tab)
        } else {
            view.revealServiceFile(folder.appendingPathComponent(target.url.lastPathComponent))
        }
        view.window?.deminiaturize(nil)
        view.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        checkIncomingRecovery(in: view)
    }
}
