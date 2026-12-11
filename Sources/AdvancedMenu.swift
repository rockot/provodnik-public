import AppKit

/// AppKit tracks context menus in a nested event loop, including while a submenu is highlighted.
final class AdvancedMenu: NSMenu, NSMenuDelegate {
    private var entry: NSMenuItem?
    private var direct: [NSMenuItem] = []
    private var modifierTimer: Timer?

    func install(_ actions: [NSMenuItem]) {
        guard !actions.isEmpty else { return }
        let title = "Дополнительные команды"
        let entry = addItem(withTitle: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        entry.submenu = submenu
        for item in actions {
            submenu.addItem(item)
            let copy = item.copy() as! NSMenuItem
            addItem(copy)
            direct.append(copy)
        }
        self.entry = entry
        delegate = self
        setOption(false)
    }

    func setOption(_ held: Bool) {
        entry?.isHidden = held
        for item in direct { item.isHidden = !held }
    }

    func menuWillOpen(_ menu: NSMenu) {
        modifierTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            let option = NSEvent.modifierFlags.contains(.option)
            if self.entry?.isHidden != option { self.setOption(option) }
        }
        modifierTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .eventTracking)
    }

    func menuDidClose(_ menu: NSMenu) {
        modifierTimer?.invalidate()
        modifierTimer = nil
    }
}

enum AdvancedScope { case list, tree, background }

extension BrowserWindow {
    func addAdvancedActions(to menu: AdvancedMenu, urls: [URL], scope: AdvancedScope) {
        guard !urls.isEmpty, let targets = try? urls.map(FileOperations.contextTarget),
              invalidAdvancedTarget(targets) == nil else { return }
        var actions: [NSMenuItem] = []
        func add(_ title: String, enabled: @escaping () -> Bool = { true },
                 perform: @escaping (BrowserWindow) throws -> Void) {
            actions.append(advancedItem(title, enabled: enabled) { [weak self] in
                guard let self else { return }
                do {
                    if let url = self.invalidAdvancedTarget(targets) { throw OperationError.changed(url) }
                    try perform(self)
                } catch { self.showError(error) }
            })
        }

        if scope != .background {
            add("Показать в Finder") { _ in
                for group in Dictionary(grouping: targets, by: \.parent).values {
                    NSWorkspace.shared.activateFileViewerSelecting(group.map(\.url))
                }
            }
        }
        let directories = Set(targets.map { $0.isDirectory ? $0.url : $0.parent })
        if directories.count == 1, let directory = directories.first,
           directory.isFileURL, explorer.permits(directory),
           let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
            add("Открыть в Терминале") { view in
                guard view.explorer.permits(directory) else { throw OperationError.unavailable(directory) }
                NSWorkspace.shared.open([directory], withApplicationAt: terminal,
                                        configuration: NSWorkspace.OpenConfiguration()) { [weak view] _, error in
                    if let error { DispatchQueue.main.async { view?.showError(error) } }
                }
            }
        }
        if scope == .list, PatternRename.supports(targets, permits: explorer.permits) {
            add("Переименовать по шаблону…", enabled: { [weak self] in self?.explorer.busy == false }) { view in
                guard let window = view.window else { return }
                PatternRenameSheet(targets: targets).present(in: window) { [weak view] pattern in
                    guard let view else { return }
                    let explorer = view.explorer
                    explorer.run(in: view, initial: "Переименование…") { token in
                        explorer.files.renameGroup(targets, pattern: pattern, token: token, permits: explorer.permits)
                    }
                }
            }
        }
        menu.install(actions)
    }

    func invalidAdvancedTarget(_ targets: [DeletionTarget]) -> URL? {
        targets.first { !explorer.permits($0.url) || !FileOperations.isCurrent($0)
            || !FileManager.default.isReadableFile(atPath: $0.url.path) }?.url
    }
}
