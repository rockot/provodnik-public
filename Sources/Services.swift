import AppKit

private struct ServiceFailure: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

struct ServiceTarget {
    let url: URL
    let isFolder: Bool
    var directory: URL { isFolder ? url : url.deletingLastPathComponent() }

    init(_ board: NSPasteboard, folder: Bool) throws {
        let single = ServiceFailure("Выберите один файл или одну папку.")
        let invalid = ServiceFailure("Нужен полный путь к локальному объекту или адрес file://.")
        guard board.pasteboardItems?.count == 1 else { throw single }
        let names = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        let path: String
        if let files = board.propertyList(forType: names) as? [String] {
            guard files.count == 1 else { throw single }
            path = files[0]
        } else {
            guard let raw = board.string(forType: .fileURL) ?? board.string(forType: .string) else { throw invalid }
            let value = raw.trimmingCharacters(in: .newlines)
            if value.hasPrefix("/") {
                path = value
            } else {
                guard value.lowercased().hasPrefix("file://"), let parts = URLComponents(string: value),
                      ["", "localhost"].contains(parts.host?.lowercased() ?? ""),
                      parts.user == nil, parts.password == nil, parts.port == nil,
                      parts.query == nil, parts.fragment == nil else { throw invalid }
                path = parts.path
            }
        }
        guard path.hasPrefix("/"), !path.hasPrefix("//"),
              path.rangeOfCharacter(from: .controlCharacters) == nil else { throw invalid }
        url = URL(fileURLWithPath: path, isDirectory: folder).standardizedFileURL
        isFolder = folder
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
            let target = try ServiceTarget(board, folder: folder)
            if !started {
                guard startupService == nil else { throw ServiceFailure("Дождитесь открытия окна.") }
                startupService = target
                return
            }
            try dispatchService(target)
        } catch {
            result.pointee = error.localizedDescription as NSString
            front?.notice.stringValue = error.localizedDescription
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
                self.front?.notice.stringValue = "Доступ к папке не предоставлен."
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
                if let view = self.front { view.showError(error) }
                else { NSAlert(error: error).runModal() }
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
        checkRecovery(in: view)
    }
}
