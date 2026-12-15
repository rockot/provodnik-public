import AppKit

final class PatternRenameSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private let targets: [DeletionTarget]
    private let alert = NSAlert()
    private let pattern = NSTextField(string: "{name}-{n}")
    private let preview = NSTableView()
    private let problem = NSTextField(wrappingLabelWithString: "")
    private var names: [String] = []

    init(targets: [DeletionTarget]) { self.targets = targets }

    func present(in window: NSWindow, apply: @escaping (String) -> Void) {
        alert.messageText = "Переименовать по шаблону"
        alert.informativeText = "{name} — исходное имя, {n} — номер, {n:3} — номер из трёх цифр. Расширения файлов сохраняются."
        pattern.identifier = .init("rename.pattern")
        pattern.delegate = self
        preview.identifier = .init("rename.preview")
        for (id, title) in [("old", "Исходное имя"), ("new", "Новое имя")] {
            let column = NSTableColumn(identifier: .init(id))
            column.title = title
            column.width = 215
            preview.addTableColumn(column)
        }
        preview.dataSource = self
        preview.delegate = self
        preview.usesAlternatingRowBackgroundColors = true
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.documentView = preview
        scroll.borderType = .bezelBorder
        problem.textColor = .secondaryLabelColor
        problem.maximumNumberOfLines = 2
        let stack = NSStackView(views: [pattern, scroll, problem])
        stack.orientation = .vertical
        stack.alignment = .leading
        // NSAlert sizes its accessory by frame. Give the stack a stable parent for Auto Layout.
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 460, height: 245))
        stack.translatesAutoresizingMaskIntoConstraints = false
        accessory.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: accessory.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: accessory.trailingAnchor),
            stack.topAnchor.constraint(equalTo: accessory.topAnchor),
            stack.bottomAnchor.constraint(equalTo: accessory.bottomAnchor),
            pattern.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            problem.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 145)
        ])
        alert.accessoryView = accessory
        let ok = alert.addButton(withTitle: "Применить")
        ok.identifier = .init("rename.apply")
        alert.addButton(withTitle: "Отмена").keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = pattern
        update()
        alert.beginSheetModal(for: window) { [self] response in
            if response == .alertFirstButtonReturn { apply(pattern.stringValue) }
        }
    }

    private func update() {
        do {
            let rows = try PatternRename.plan(pattern.stringValue, for: targets)
            names = rows.map { $0.destination.lastPathComponent }
            problem.stringValue = ""
            alert.buttons[0].isEnabled = true
        } catch {
            names = []
            problem.stringValue = error.localizedDescription
            alert.buttons[0].isEnabled = false
        }
        preview.reloadData()
    }

    func controlTextDidChange(_ notification: Notification) { update() }
    func numberOfRows(in tableView: NSTableView) -> Int { targets.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let old = tableColumn?.identifier.rawValue == "old"
        let label = NSTextField(labelWithString: old ? targets[row].url.lastPathComponent : (names.indices.contains(row) ? names[row] : ""))
        label.lineBreakMode = .byTruncatingMiddle
        label.toolTip = old ? targets[row].url.path : label.stringValue
        return label
    }
}
