import AppKit

struct InitialFocusFailure: Error {
    let reason: String
}

struct Expectation: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
}

func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw Expectation(message) }
}

func waitFor(_ message: String, _ predicate: () -> Bool) throws {
    let deadline = Date().addingTimeInterval(4)
    while !predicate() {
        try require(Date() < deadline, message)
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
    }
}

struct Trial {
    let explorer: ExplorerApplication
    let root: URL
    let id: String
    let phase: String
    let plist: String
    var a: URL { root.appendingPathComponent("Север/Общие файлы", isDirectory: true) }
    var b: URL { root.appendingPathComponent("Юг/Общие файлы", isDirectory: true) }
    var empty: URL { root.appendingPathComponent("Пустая", isDirectory: true) }
    var view: BrowserWindow { explorer.windows[0] }

    func ready(_ location: URL) throws {
        try waitFor("expected loaded folder " + location.lastPathComponent) {
            view.tab.location.path == location.path && view.tab.loaded && view.tab.failure == nil
        }
        view.window?.contentView?.layoutSubtreeIfNeeded()
    }

    func visit(_ location: URL) throws {
        view.navigate(location)
        try ready(location)
    }

    func activate(_ index: Int, _ location: URL) throws {
        try require(view.tabs.indices.contains(index), "missing tab")
        view.activateTab(index)
        try ready(location)
    }

    func context(_ control: NSView) throws -> NSMenu {
        guard let window = control.window else { throw Expectation("missing window") }
        let point = control.convert(NSPoint(x: min(30, control.bounds.midX), y: control.bounds.midY), to: nil)
        guard let click = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [],
                                            timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil,
                                            eventNumber: 1, clickCount: 1, pressure: 1) else {
            throw Expectation("could not create secondary click")
        }
        guard let menu = control.menu(for: click) ?? control.superview?.menu(for: click) else {
            throw Expectation("missing context menu on \(type(of: control))")
        }
        menu.update()
        return menu
    }

    func invoke(_ title: String, in menu: NSMenu) throws {
        guard let item = menu.item(withTitle: title), item.isEnabled, !item.isHidden,
              let action = item.action else { throw Expectation("missing or unavailable " + title) }
        try require(NSApp.sendAction(action, to: item.target, from: item), "not dispatched " + title)
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))
    }

    func run() throws {
        try waitFor("window did not open") { explorer.windows.first?.window?.isVisible == true }
        if id.hasPrefix("OPENIN-") {
            try openIn()
            return
        }
        if id == "SVC-02" || id == "SVC-04" {
            try ready(b)
            // Check the final viewport, including the status bar and both scrollers.
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            try require(explorer.windows.count == 1 && view.tab.items.count == 77 &&
                        view.tab.items.contains { $0.name == "Вложенная" }, "wrong cold-start folder or extra window")
            if id == "SVC-02" {
                let row = view.table.selectedRow
                try require(view.selected.map(\.lastPathComponent) == ["Я архив.zip"] && row == 76 &&
                            view.table.visibleRect.maxY >= view.table.rect(ofRow: row).maxY, "last ZIP row clipped")
            }
            return
        }
        try ready(a)
        try require(view.tab.items.count == 76 && view.table.numberOfRows == 76, "fixture did not load")
        switch id {
        case "CONTROL":
            try require(view.tabs.map { $0.location.path } == [a.path, b.path, empty.path], "wrong initial tabs")
            try activate(1, b)
            try require(view.tab.items.count == 77, "second folder not distinguishable")
            try activate(2, empty)
            try require(view.table.numberOfRows == 0, "empty folder has rows")
            try activate(0, a)
            try require(view.table.tableColumns.count == 4 && view.tabBar.arrangedSubviews.count == 3,
                        "missing header columns or tab controls")
        case _ where id.hasPrefix("SVC-"): try services()
        case _ where id.hasPrefix("CLICK-"): try clickRename()
        case _ where id.hasPrefix("VIEW-"): try folderViews()
        case _ where id.hasPrefix("TABMENU-"): try tabMenu()
        default: throw Expectation("unknown scenario")
        }
    }
}

@main
struct PlannedChecks {
    static func main() throws {
        let args = CommandLine.arguments
        let root = URL(fileURLWithPath: args[1], isDirectory: true).resolvingSymlinksInPath()
        let domain = args[2]
        guard domain.hasPrefix("dev.rockot.provodnik.planned."), let defaults = UserDefaults(suiteName: domain) else {
            throw Expectation("missing isolated defaults")
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let explorer = try ExplorerApplication(defaults: defaults,
            storage: root.deletingLastPathComponent().appendingPathComponent("Journal"), testRoot: root)
        let trial = Trial(explorer: explorer, root: root, id: args[3], phase: args[4], plist: args[5])
        if trial.id == "SVC-02" || trial.id == "SVC-04" {
            // Deliver before didFinishLaunching, as on a Finder cold launch.
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            var error: NSString?
            if trial.id == "SVC-02" {
                board.setString(trial.b.appendingPathComponent("Я архив.zip").absoluteString, forType: .fileURL)
                explorer.showFileInProvodnik(board, userData: nil, error: &error)
            } else {
                board.setString(trial.b.absoluteString, forType: .fileURL)
                explorer.openFolderInProvodnik(board, userData: nil, error: &error)
            }
            try require(error == nil && explorer.windows.isEmpty, "window created before normal restoration")
        } else if trial.phase != "resume" && trial.phase != "clean" {
            defaults.set([trial.a.path, trial.b.path, trial.empty.path], forKey: "tabs")
            defaults.set(0, forKey: "activeTab")
        }
        app.delegate = explorer
        let coldRequest = Result<Void, Error> {
            if trial.id == "OPENIN-03" && trial.phase != "save" {
                try trial.deliverDocuments([trial.b.appendingPathComponent("Я архив.zip")])
                try require(explorer.windows.isEmpty, "created a window before session restore")
            }
        }
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { _ in
            var status: Int32 = 0
            do {
                try coldRequest.get()
                try trial.run()
                if trial.phase == "save" {
                    _ = explorer.applicationShouldTerminate(app)
                    explorer.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
                }
            } catch let failure as InitialFocusFailure {
                fputs("SETUP \(trial.id) \(failure.reason)\n", stderr)
                status = 75 // EX_TEMPFAIL: no test events have been sent yet
            } catch {
                fputs("FAIL \(trial.id) \(error)\n", stderr)
                status = 1
            }
            if trial.phase != "save" || status != 0 { defaults.removePersistentDomain(forName: domain) }
            defaults.synchronize()
            exit(status)
        }
        app.run()
    }
}
