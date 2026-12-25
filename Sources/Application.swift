import AppKit

final class ExplorerApplication: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate {
    let defaults: UserDefaults
    let access: AccessStore
    let files: FileOperations
    let queue = DispatchQueue(label: "dev.rockot.provodnik.files", qos: .userInitiated)
    var windows: [BrowserWindow] = []
    var started = false
    var startupService: ServiceTarget?
    var startupFailure: String?
    weak var welcomePanel: NSOpenPanel?
    var servicePanel: NSOpenPanel?
    var cutURLs: [URL] = []
    var cutCount = -1
    var token: StopToken?
    var busy = false
    var undoAvailable = false
    var redoAvailable = false
    var mountedVolumes = SidebarVolume.mounted
    var favorites: [URL]
    var hidden: Bool
    var keyMonitor: Any?
    let testRoot: URL?
    var testingAccess: ((URL) -> Bool)?
    var quitForTest: (() -> Void)?
    var documentApplications = DocumentApplications.system
    let pinnedEditor: PinnedEditor
    private weak var fileMenu: NSMenu?
    private weak var pinnedFileMenuItem: NSMenuItem?

    init(defaults: UserDefaults = .standard, storage: URL? = nil, testRoot: URL? = nil,
         hook: @escaping FileOperations.Hook = { _, _ in }) throws {
        self.defaults = defaults
        pinnedEditor = PinnedEditor(defaults: defaults)
        self.testRoot = testRoot
        access = AccessStore(defaults: defaults)
        let base = storage ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Проводник", isDirectory: true)
        let permissions = access
        files = try FileOperations(storage: base, holdingRoot: { permissions.root(for: $0) }, hook: hook)
        favorites = (defaults.stringArray(forKey: "favorites") ?? []).map { URL(fileURLWithPath: $0) }
        hidden = defaults.bool(forKey: "hidden")
        undoAvailable = files.canUndo
        redoAvailable = files.canRedo
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = NSWorkspace.shared.notificationCenter
        for change in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            center.addObserver(self, selector: #selector(volumesChanged), name: change, object: nil)
        }
        buildMenu()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.route(event) ? nil : event
        }
        let saved = defaults.array(forKey: "tabs") as? [String] ?? []
        let restore = saved.map { value in
            if let url = URL(string: value), FinderTrash.contains(url) { return url }
            return URL(fileURLWithPath: value)
        }
        let target = startupService
        startupService = nil
        // Without a saved session, the incoming request creates the first window
        // only after its parent has been approved. Avoid a spare fallback tab.
        if (target == nil && startupFailure == nil) || !restore.isEmpty {
            makeWindow(locations: restore, active: defaults.integer(forKey: "activeTab"))
        }
        NSApp.activate(ignoringOtherApps: true)
        started = true
        if let target {
            do { try dispatchService(target) }
            catch { reportIncomingFailure(error.localizedDescription) }
        } else if let primary = front ?? windows.first {
            if access.locations.isEmpty && testRoot == nil {
                welcomePanel = primary.chooseInitialAccess()
            } else {
                checkIncomingRecovery(in: primary)
            }
        }
        if let startupFailure {
            self.startupFailure = nil
            reportIncomingFailure(startupFailure)
        }
    }

    func checkIncomingRecovery(in view: BrowserWindow) {
        if files.hasExtractionRecovery && !busy { recover(in: view, completeMove: false) }
        else { checkRecovery(in: view) }
    }

    @objc private func volumesChanged() {
        DispatchQueue.main.async { self.windows.forEach { $0.rebuildTree() } }
    }

    var front: BrowserWindow? {
        // Services run while the sending application may still own keyboard focus.
        // Prefer the actual window order to the order in which the user created them.
        for candidate in [NSApp.keyWindow, NSApp.mainWindow].compactMap({ $0 }) + NSApp.orderedWindows {
            if let browser = windows.first(where: { $0.window === candidate && candidate.isVisible }) {
                return browser
            }
        }
        return windows.last { $0.window?.isVisible == true }
    }

    @discardableResult
    func makeWindow(locations: [URL] = [], active: Int = 0) -> BrowserWindow {
        let fallback = testRoot ?? access.locations.first ?? FileManager.default.homeDirectoryForCurrentUser
        let controller = BrowserWindow(explorer: self, locations: locations.isEmpty ? [fallback] : locations, active: active)
        windows.append(controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        controller.start()
        return controller
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if started && !hasVisibleWindows && windows.isEmpty && servicePanel == nil { makeWindow() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) { front?.persist() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if busy { return .terminateCancel }
        (front ?? windows.first)?.persist()
        return .terminateNow
    }

    func permits(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        if let testRoot {
            return (resolved.path == testRoot.path || resolved.path.hasPrefix(testRoot.path + "/"))
                && (testingAccess?(resolved) ?? true)
        }
        return access.root(for: resolved) != nil
    }

    func writeClipboard(_ urls: [URL], cut: Bool) {
        let board = NSPasteboard.general
        board.clearContents()
        if !cut { board.writeObjects(urls as [NSURL]) }
        else { board.setString(UUID().uuidString, forType: .init("dev.rockot.provodnik.cut")) }
        cutURLs = cut ? urls : []
        cutCount = cut ? board.changeCount : -1
        windows.forEach { $0.updateMarks() }
    }

    var pendingCut: [URL] { NSPasteboard.general.changeCount == cutCount ? cutURLs : [] }
    func clearCut() { cutURLs = []; cutCount = -1; windows.forEach { $0.updateMarks() } }
    var clipboardURLs: [URL] {
        NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    func run(in view: BrowserWindow, initial: String, onCompletion: ((OperationResult) -> Void)? = nil,
             operation: @escaping (StopToken) -> OperationResult) {
        guard !busy else { NSSound.beep(); return }
        let token = StopToken()
        self.token = token
        busy = true
        view.setProgress(label: initial)
        queue.async { [self, weak view] in
            let result = operation(token)
            let canUndo = files.canUndo
            let canRedo = files.canRedo
            let recovery = files.needsRecovery
            DispatchQueue.main.async {
                self.token = nil
                self.busy = false
                self.undoAvailable = canUndo
                self.redoAvailable = canRedo
                onCompletion?(result)
                let changed = result.changedDirectories.union(result.removedDirectories.map { $0.deletingLastPathComponent() })
                self.windows.forEach {
                    $0.relocateDeletedTabs(result.removedDirectories)
                    $0.refreshTabs()
                    for directory in changed { $0.refreshTreeBranch(at: directory) }
                }
                view?.finish(result)
                if recovery, let view { self.checkRecovery(in: view) }
            }
        }
    }

    func checkRecovery(in view: BrowserWindow) {
        guard !busy, view.window?.attachedSheet == nil, files.needsRecovery else { return }
        let alert = NSAlert()
        alert.messageText = "Незавершённая файловая операция"
        alert.informativeText = "Проводник сверит файлы с журналом перед завершением переноса. Можно сохранить обе копии."
        alert.addButton(withTitle: "Завершить")
        alert.addButton(withTitle: "Сохранить копии")
        view.showAlert(alert) { [weak self, weak view] response in
            guard let self, let view else { return }
            self.recover(in: view, completeMove: response == .alertFirstButtonReturn)
        }
    }

    private func recover(in view: BrowserWindow, completeMove: Bool) {
        run(in: view, initial: "Восстановление…") { [files] _ in
            do { try files.recover(completeMove: completeMove); return OperationResult() }
            catch { return OperationResult(errors: [error]) }
        }
    }

    func route(_ event: NSEvent) -> Bool {
        guard let eventWindow = event.window else { return false }
        if let sheetOwner = windows.first(where: {
            guard let sheet = $0.window?.attachedSheet else { return false }
            return sheet === eventWindow || $0.window === eventWindow
        }) {
            return sheetOwner.cancelDeletionOnKey(event)
        }
        guard let view = windows.first(where: { $0.window === eventWindow }) else { return false }
        if event.keyCode == 53 {
            if view.handleEscape() { return true }
            return false
        }
        guard let command = Command.key(event) else { return false }
        if view.isEditingText && ![.undo, .redo, .selectAll, .copy, .cut, .paste, .close, .quit].contains(command) {
            return false
        }
        if (command == .trash || command == .delete) && !view.hasDeletionFocus { return false }
        if view.enabled(command) { view.perform(command) }
        return true
    }

    func buildMenu() {
        let bar = NSMenu()
        func section(_ title: String, commands: [Command?]) {
            let item = NSMenuItem()
            let menu = NSMenu(title: title)
            if commands.contains(.openWith) {
                fileMenu = menu
                menu.delegate = self
            }
            item.submenu = menu
            for command in commands {
                if let command { menu.addItem(menuItem(command)) }
                else { menu.addItem(.separator()) }
            }
            bar.addItem(item)
        }
        section("Проводник", commands: [.quit])
        section("Файл", commands: [.newWindow, .newTab, .close, nil, .choose, nil, .open, .openWith, .openInNewTab,
                                   .createZIP, .addToZIP, .extractZIP, .newFolder, .newFile, .rename, .trash, .delete,
                                   nil, .share, .configureShare, .properties])
        section("Правка", commands: [.undo, .redo, nil, .cut, .copy, .copyPath, .paste, .movePaste, .duplicate,
                                     nil, .selectAll, .deselect])
        section("Переход", commands: [.back, .forward, .up, .address, .search, nil, .nextTab, .prevTab])
        section("Вид", commands: [.quickLook, .refresh, .hidden, .pin])
        NSApp.mainMenu = bar
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === fileMenu else { return }
        let window = front
        if let item = pinnedFileMenuItem, item.menu === menu { menu.removeItem(item) }
        for (command, replacement) in [(Command.openWith, window?.openWithMenuItem()),
                                       (.share, window?.shareMenuItem())] {
            guard let item = menu.item(withTitle: command.title) else { continue }
            let index = menu.index(of: item)
            menu.removeItem(at: index)
            menu.insertItem(replacement ?? menuItem(command), at: index)
        }
        if let quick = window?.pinnedOpenMenuItem(), let openWith = menu.item(withTitle: Command.openWith.title) {
            menu.insertItem(quick, at: menu.index(of: openWith))
            pinnedFileMenuItem = quick
        }
    }

    func menuItem(_ command: Command) -> NSMenuItem {
        let item = NSMenuItem(title: command.title, action: #selector(menuCommand(_:)), keyEquivalent: command.shortcut.0)
        item.keyEquivalentModifierMask = command.shortcut.1
        item.target = self
        item.representedObject = command.rawValue
        return item
    }

    @objc private func menuCommand(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let command = Command(rawValue: raw) else { return }
        if let front, front.window?.attachedSheet == nil {
            if front.enabled(command) { front.perform(command) }
        }
        else if command == .newWindow { makeWindow() }
        else if command == .quit { NSApp.terminate(nil) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let raw = item.representedObject as? String, let command = Command(rawValue: raw) else { return true }
        if command == .hidden { item.state = hidden ? .on : .off }
        if let front, front.window?.attachedSheet == nil { return front.enabled(command) }
        return command == .newWindow || command == .quit
    }
}
