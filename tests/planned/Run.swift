import AppKit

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
        if trial.phase != "resume" {
            defaults.set([trial.a.path, trial.b.path, trial.empty.path], forKey: "tabs")
            defaults.set(0, forKey: "activeTab")
        }
        app.delegate = explorer
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { _ in
            var status: Int32 = 0
            do {
                try trial.run()
                if trial.phase == "save" {
                    _ = explorer.applicationShouldTerminate(app)
                    explorer.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
                }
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
