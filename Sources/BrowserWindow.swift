import AppKit
import UniformTypeIdentifiers
import QuickLookUI

final class ExplorerTable: NSTableView {
    var prefix: (String) -> Bool = { _ in false }
    var context: (Int) -> NSMenu? = { _ in nil }
    var onDragExit: ((NSView) -> Void)?

    override func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        super.draggingExited(sender)
        onDragExit?(self)
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
           let text = event.characters, text.allSatisfy({ $0.isLetter || $0.isNumber }),
           !text.isEmpty, prefix(text) { return }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = context(row(at: convert(event.locationInWindow, from: nil)))
        (menu as? AdvancedMenu)?.setOption(event.modifierFlags.contains(.option))
        return menu
    }
}

final class ExplorerTree: NSOutlineView {
    var context: (Int) -> NSMenu? = { _ in nil }
    var open: (TreeNode) -> Void = { _ in }
    var testingContextPresentation: ((NSMenu, NSEvent) -> Void)?
    var startedDrag = false
    var onDragExit: ((NSView) -> Void)?
    private weak var hoverTarget: TreeNode?
    private var hoverWork: DispatchWorkItem?

    override func resize(withOldSuperviewSize oldSize: NSSize) {
        super.resize(withOldSuperviewSize: oldSize)
        if superview?.bounds.width != oldSize.width { sizeLastColumnToFit() }
    }

    override func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    func hover(on node: TreeNode?) {
        guard node !== hoverTarget else { return }
        hoverWork?.cancel()
        hoverTarget = node
        guard let node, isExpandable(node), !isItemExpanded(node) else { return }
        let work = DispatchWorkItem { [weak self, weak node] in
            guard let self, let node, self.row(forItem: node) >= 0 else { return }
            self.expandItem(node)
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        hover(on: nil)
        super.draggingExited(sender)
        onDragExit?(self)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = context(row(at: convert(event.locationInWindow, from: nil)))
        (menu as? AdvancedMenu)?.setOption(event.modifierFlags.contains(.option))
        return menu
    }

    override func rightMouseDown(with event: NSEvent) { showContext(event) }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { showContext(event); return }
        let point = convert(event.locationInWindow, from: nil)
        let index = row(at: point)
        let node = index >= 0 && !frameOfOutlineCell(atRow: index).contains(point)
            ? item(atRow: index) as? TreeNode : nil
        startedDrag = false
        super.mouseDown(with: event)
        if !startedDrag, let node { open(node) }
    }

    private func showContext(_ event: NSEvent) {
        guard let menu = menu(for: event) else { return }
        if let testingContextPresentation { testingContextPresentation(menu, event) }
        else { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
}

private final class ExplorerTableHeader: NSTableHeaderView {
    private var trailingDrag: (column: NSTableColumn, start: CGFloat, width: CGFloat)?

    private var trailingDivider: NSRect {
        guard let tableView, tableView.allowsColumnResizing, let last = tableView.tableColumns.last,
              last.resizingMask.contains(.userResizingMask) else { return .zero }
        let edge = headerRect(ofColumn: tableView.numberOfColumns - 1).maxX
        return NSRect(x: edge - 5, y: bounds.minY, width: 10, height: bounds.height)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        let divider = trailingDivider.intersection(visibleRect)
        if !divider.isEmpty { addCursorRect(divider, cursor: .resizeLeftRight) }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard trailingDivider.contains(point), let column = tableView?.tableColumns.last else {
            super.mouseDown(with: event)
            return
        }
        trailingDrag = (column, event.locationInWindow.x, column.width)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag = trailingDrag else { super.mouseDragged(with: event); return }
        let proposed = drag.width + event.locationInWindow.x - drag.start
        drag.column.width = min(max(proposed, drag.column.minWidth), drag.column.maxWidth)
    }

    override func mouseUp(with event: NSEvent) {
        guard trailingDrag != nil else { super.mouseUp(with: event); return }
        trailingDrag = nil
        window?.invalidateCursorRects(for: self)
    }
}

private final class WindowMenuAction {
    let command: Command?
    let enabled: () -> Bool
    let perform: () -> Void

    init(_ command: Command?, enabled: @escaping () -> Bool, perform: @escaping () -> Void) {
        self.command = command
        self.enabled = enabled
        self.perform = perform
    }
}

final class FolderTabButton: NSButton {
    var onSelect: (() -> Void)?
    var onHover: (() -> Void)?
    var onDrop: ((NSDraggingInfo) -> Bool)?
    var onFeedback: ((NSDraggingInfo) -> NSDragOperation)?
    var onDragExit: ((NSView) -> Void)?
    var hoverWork: DispatchWorkItem?

    @objc func selectTab() { onSelect?() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let feedback = onFeedback?(sender) ?? []
        hoverWork?.cancel()
        guard !feedback.isEmpty else { return [] }
        let work = DispatchWorkItem { [weak self] in self?.onHover?() }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        return feedback
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        onFeedback?(sender) ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        hoverWork?.cancel()
        onDragExit?(self)
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hoverWork?.cancel()
        defer { onDragExit?(self) }
        return onDrop?(sender) ?? false
    }
}

final class FolderTabView: NSStackView {
    let button = FolderTabButton()
    let closeButton = NSButton()
    var onClose: (() -> Void)?
    lazy var tabHeight = heightAnchor.constraint(equalToConstant: 27)
    var selected = false {
        didSet {
            tabHeight.constant = selected ? 33 : 27
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let x = bounds.minX + 0.5
        let right = bounds.maxX - 0.5
        let bottom = bounds.minY + (selected ? -0.5 : 0.5)
        let top = bounds.maxY - 0.5
        let radius: CGFloat = 7
        let shape = NSBezierPath()
        shape.move(to: NSPoint(x: x, y: bottom))
        shape.line(to: NSPoint(x: x, y: top - radius))
        shape.curve(to: NSPoint(x: x + radius, y: top),
                    controlPoint1: NSPoint(x: x, y: top - radius / 2),
                    controlPoint2: NSPoint(x: x + radius / 2, y: top))
        shape.line(to: NSPoint(x: right - radius, y: top))
        shape.curve(to: NSPoint(x: right, y: top - radius),
                    controlPoint1: NSPoint(x: right - radius / 2, y: top),
                    controlPoint2: NSPoint(x: right, y: top - radius / 2))
        shape.line(to: NSPoint(x: right, y: bottom))
        if !selected { shape.close() }
        (selected ? NSColor.windowBackgroundColor : .controlBackgroundColor).setFill()
        shape.fill()
        NSColor.separatorColor.setStroke()
        shape.lineWidth = 1
        shape.stroke()
        if selected {
            NSColor.controlAccentColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: x + radius + 1, y: top - 2,
                                             width: right - x - 2 * (radius + 1), height: 2),
                         xRadius: 1, yRadius: 1).fill()
        }
    }

    @objc func closeTab() { onClose?() }
}

private final class FolderTabHeader: NSView {
    let scroll: NSScrollView
    let add: NSButton

    init(scroll: NSScrollView, add: NSButton) {
        self.scroll = scroll
        self.add = add
        super.init(frame: .zero)
        addSubview(scroll)
        addSubview(add)
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 37) }

    override func layout() {
        super.layout()
        let inset: CGFloat = 10
        let gap: CGFloat = 8
        let buttonWidth: CGFloat = 33
        let available = max(0, bounds.width - inset * 2 - gap - buttonWidth)
        let width = min(available, scroll.documentView?.frame.width ?? 0)
        scroll.frame = NSRect(x: inset, y: 0, width: width, height: 34)
        add.frame = NSRect(x: scroll.frame.maxX + gap, y: 4, width: buttonWidth, height: 26)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: 1).fill()
        super.draw(dirtyRect)
    }
}

final class BrowserWindow: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate,
                           NSOutlineViewDataSource, NSOutlineViewDelegate, NSTextFieldDelegate, NSSearchFieldDelegate,
                           QLPreviewPanelDataSource, QLPreviewPanelDelegate, NSMenuItemValidation {
    unowned let explorer: ExplorerApplication
    var tabs: [BrowserTab]
    var active: Int
    var tab: BrowserTab { tabs[active] }
    let table = ExplorerTable()
    let tree = ExplorerTree()
    let path = NSTextField()
    let crumbs = NSStackView()
    let search = NSSearchField()
    let tabBar = NSStackView()
    let tabScroll = NSScrollView()
    let addTabButton = NSButton()
    let overflowButton = NSButton()
    private lazy var tabHeader = FolderTabHeader(scroll: tabScroll, add: addTabButton)
    private var tabViews: [ObjectIdentifier: FolderTabView] = [:]
    let status = NSTextField(labelWithString: "")
    let notice = NSTextField(labelWithString: "")
    let stopButton = NSButton(title: "Остановить", target: nil, action: nil)
    let folderButton = NSButton(title: "Выбрать папку…", target: nil, action: nil)
    let tableScroll = NSScrollView()
    let addressRow = NSStackView()
    var roots: [TreeNode] = []
    var buttons: [Command: NSButton] = [:]
    var rendering = false
    var restoringTree = false
    var prefixBuffer = ""
    var prefixDate = Date.distantPast
    var previewURLs: [URL] = []
    var renameField: NSTextField?
    var renameURL: URL?
    private var refreshAfterRename = false
    private var clipboardEdit: TextClipboardEdit?
    private var editingClipboard = false
    var finishSelection: (BrowserTab, Set<String>)?
    var testingAlert: ((NSAlert) -> NSApplication.ModalResponse)?
    var testingResult: ((OperationResult) -> Void)?
    var testingDragModifiers: NSEvent.ModifierFlags?
    private weak var dragNoticeSurface: NSView?
    private var dragNotice: (previous: String, displayed: String)?
    var testingFilePicker: ((NSOpenPanel, @escaping (URL?) -> Void) -> Void)?
    var testingComparisonBlock: (() throws -> Void)?
    var testingPropertiesRead: ((URL) throws -> Void)?
    private(set) var propertiesPanel: FilePropertiesPanel?
    private weak var deleteCancelButton: NSButton?
    private let readers = DispatchQueue(label: "dev.rockot.provodnik.read", qos: .userInitiated, attributes: .concurrent)
    private let dates: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM.yyyy HH:mm"
        return formatter
    }()

    init(explorer: ExplorerApplication, locations: [URL], active: Int) {
        self.explorer = explorer
        tabs = locations.map(BrowserTab.init)
        self.active = max(0, min(active, tabs.count - 1))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1050, height: 650),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.title = "Проводник"
        window.minSize = NSSize(width: 725, height: 380)
        window.center()
        window.delegate = self
        window.tabbingMode = .disallowed
        build(window)
    }

    required init?(coder: NSCoder) { nil }

    func start() { renderTabs(); rebuildTree(); displayLocation() }
    func persist() {
        explorer.defaults.set(tabs.map { FinderTrash.contains($0.location) ? $0.location.absoluteString : $0.location.path }, forKey: "tabs")
        explorer.defaults.set(active, forKey: "activeTab")
    }

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        if explorer.windows.count == 1 { persist() }
        propertiesPanel?.close()
        explorer.windows.removeAll { $0 === self }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if notification.object as? NSWindow === window { updateControls() }
    }

    func windowDidResize(_ notification: Notification) {
        if notification.object as? NSWindow === window { revealActiveTab() }
    }

    private func button(_ command: Command, label: String? = nil, icon: String? = nil) -> NSButton {
        let result = NSButton(title: label ?? command.title, target: self, action: #selector(clicked(_:)))
        result.identifier = NSUserInterfaceItemIdentifier(command.rawValue)
        result.bezelStyle = .rounded
        result.toolTip = command.title
        result.setAccessibilityLabel(command.title)
        if let icon {
            result.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            result.imagePosition = label == "" ? .imageOnly : .imageLeading
        }
        buttons[command] = result
        return result
    }

    private func row(_ views: [NSView], spacing: CGFloat = 7) -> NSStackView {
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = spacing
        return row
    }

    private func nameRow(icon: NSImageView, label: NSTextField, spacing: CGFloat) -> NSStackView {
        label.maximumNumberOfLines = 1
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let line = row([icon, label], spacing: spacing)
        line.distribution = .fill
        return line
    }

    private func stretch() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    private func build(_ window: NSWindow) {
        let content = NSView()
        window.contentView = content
        let layout = NSStackView()
        layout.orientation = .vertical
        layout.alignment = .leading
        layout.spacing = 0
        layout.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(layout)
        NSLayoutConstraint.activate([
            layout.topAnchor.constraint(equalTo: content.topAnchor),
            layout.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            layout.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            layout.trailingAnchor.constraint(equalTo: content.trailingAnchor)
        ])
        func add(_ view: NSView) {
            layout.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: layout.widthAnchor).isActive = true
        }
        tabBar.spacing = 4
        tabBar.orientation = .horizontal
        tabBar.alignment = .bottom
        tabBar.edgeInsets = NSEdgeInsets(top: 0, left: 1, bottom: 0, right: 1)
        tabScroll.hasHorizontalScroller = true
        tabScroll.autohidesScrollers = true
        tabScroll.scrollerStyle = .overlay
        tabScroll.drawsBackground = false
        tabScroll.documentView = tabBar
        addTabButton.title = "+"
        addTabButton.target = self
        addTabButton.action = #selector(newTabButton)
        addTabButton.bezelStyle = .rounded
        addTabButton.setAccessibilityLabel("Новая вкладка")
        add(tabHeader)

        path.placeholderString = "Путь к папке"
        path.delegate = self
        path.target = self
        path.action = #selector(commitPath)
        path.isHidden = true
        path.setAccessibilityIdentifier("path")
        crumbs.orientation = .horizontal
        crumbs.alignment = .centerY
        crumbs.spacing = 2
        let pathBox = NSView()
        for item in [crumbs, path] {
            item.translatesAutoresizingMaskIntoConstraints = false
            pathBox.addSubview(item)
            NSLayoutConstraint.activate([
                item.leadingAnchor.constraint(equalTo: pathBox.leadingAnchor, constant: 3),
                item.trailingAnchor.constraint(lessThanOrEqualTo: pathBox.trailingAnchor, constant: -3),
                item.centerYAnchor.constraint(equalTo: pathBox.centerYAnchor)
            ])
        }
        path.trailingAnchor.constraint(equalTo: pathBox.trailingAnchor, constant: -3).isActive = true
        pathBox.heightAnchor.constraint(equalToConstant: 31).isActive = true
        pathBox.widthAnchor.constraint(greaterThanOrEqualToConstant: 140).isActive = true
        let pathClick = NSClickGestureRecognizer(target: self, action: #selector(pathAreaClick))
        pathClick.numberOfClicksRequired = 2
        pathBox.addGestureRecognizer(pathClick)
        search.placeholderString = "Поиск в папке"
        search.delegate = self
        search.sendsSearchStringImmediately = true
        search.setAccessibilityIdentifier("search")
        search.widthAnchor.constraint(equalToConstant: 206).isActive = true
        overflowButton.title = "⋯"
        overflowButton.target = self
        overflowButton.action = #selector(showOverflow)
        overflowButton.bezelStyle = .rounded
        overflowButton.setAccessibilityLabel("Другие команды")
        overflowButton.widthAnchor.constraint(equalToConstant: 36).isActive = true
        addressRow.orientation = .horizontal
        addressRow.alignment = .centerY
        // Older AppKit includes wider alignment insets in rounded button frames.
        addressRow.spacing = 16
        addressRow.edgeInsets = NSEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        [button(.back, label: "", icon: "arrow.left"), button(.forward, label: "", icon: "arrow.right"),
         button(.up, label: "", icon: "arrow.up"), button(.address, label: "", icon: "point.topleft.down.to.point.bottomright.curvepath"),
         pathBox, search, overflowButton].forEach { addressRow.addArrangedSubview($0) }
        add(addressRow)

        let wrap = BrowserSplitView(defaults: explorer.defaults)
        let treeColumn = NSTableColumn(identifier: .init("tree"))
        treeColumn.resizingMask = .autoresizingMask
        tree.addTableColumn(treeColumn)
        tree.outlineTableColumn = treeColumn
        // The single column follows the viewport, including after expanding a deep branch.
        tree.autoresizesOutlineColumn = false
        tree.autoresizingMask = [.width]
        tree.headerView = nil
        tree.rowHeight = 24
        tree.indentationPerLevel = 14
        tree.backgroundColor = .controlBackgroundColor
        tree.delegate = self
        tree.dataSource = self
        tree.context = { [weak self] index in self?.treeContext(index) }
        tree.open = { [weak self] node in self?.openTreeNode(node) }
        tree.setAccessibilityIdentifier("folders")
        tree.registerForDraggedTypes([.fileURL])
        tree.onDragExit = { [weak self] in self?.clearDragNotice(on: $0) }
        tree.setDraggingSourceOperationMask([.copy, .move, .link], forLocal: true)
        tree.setDraggingSourceOperationMask(.copy, forLocal: false)
        let treeScroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 215, height: 500))
        treeScroll.hasVerticalScroller = true
        treeScroll.documentView = tree
        tree.sizeLastColumnToFit()
        wrap.addArrangedSubview(treeScroll)

        let columns: [(String, String, CGFloat)] = [
            ("name", "Имя", 300), ("date", "Дата изменения", 157), ("kind", "Тип", 133), ("size", "Размер", 92)
        ]
        for (key, title, width) in columns {
            let column = NSTableColumn(identifier: .init(key))
            column.title = title
            column.minWidth = key == "name" ? 145 : 75
            column.width = width
            column.resizingMask = key == "name" ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            column.sortDescriptorPrototype = NSSortDescriptor(key: key, ascending: true)
            table.addTableColumn(column)
        }
        table.rowHeight = 25
        if let header = table.headerView { table.headerView = ExplorerTableHeader(frame: header.frame) }
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.doubleAction = #selector(openSelection)
        table.prefix = { [weak self] text in self?.selectPrefix(text) ?? false }
        table.context = { [weak self] index in self?.context(index) }
        table.setAccessibilityIdentifier("files")
        table.registerForDraggedTypes([.fileURL])
        table.onDragExit = { [weak self] in self?.clearDragNotice(on: $0) }
        table.setDraggingSourceOperationMask([.copy, .move, .link, .generic], forLocal: true)
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        tableScroll.frame = NSRect(x: 215, y: 0, width: 835, height: 500)
        tableScroll.hasVerticalScroller = true
        tableScroll.hasHorizontalScroller = true
        tableScroll.documentView = table
        let clip = tableScroll.contentView
        clip.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(tableViewportChanged),
                                               name: NSView.frameDidChangeNotification, object: clip)
        wrap.addArrangedSubview(tableScroll)
        add(wrap)
        wrap.setContentHuggingPriority(.defaultLow - 1, for: .vertical)
        wrap.heightAnchor.constraint(greaterThanOrEqualToConstant: 170).isActive = true

        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        status.setAccessibilityIdentifier("file-count")
        notice.textColor = .secondaryLabelColor
        notice.font = status.font
        notice.lineBreakMode = .byTruncatingMiddle
        notice.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        stopButton.target = self
        stopButton.action = #selector(stopOperation)
        stopButton.isHidden = true
        folderButton.target = self
        folderButton.action = #selector(chooseAccess)
        folderButton.isHidden = true
        let footer = row([status, stretch(), notice, folderButton, stopButton])
        footer.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 7, right: 12)
        add(footer)
    }

    @objc private func clicked(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let command = Command(rawValue: raw) else { return }
        if [.cut, .copy, .paste, .rename, .trash].contains(command), isEditingText {
            cancelRename()
            window?.makeFirstResponder(table)
        }
        perform(command)
    }

    @objc private func newTabButton() { perform(.newTab) }
    @objc private func pathAreaClick() { focusPath() }

    func renderTabs() {
        let ids = Set(tabs.map(ObjectIdentifier.init))
        for key in Array(tabViews.keys) where !ids.contains(key) {
            guard let view = tabViews.removeValue(forKey: key) else { continue }
            tabBar.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for (index, item) in tabs.enumerated() {
            let id = ObjectIdentifier(item)
            let view: FolderTabView
            if let saved = tabViews[id] { view = saved }
            else {
                view = makeTabView(item)
                tabViews[id] = view
                tabBar.insertArrangedSubview(view, at: index)
            }
            let name = FinderTrash.contains(item.location) ? FinderTrash.title(item.location) :
                (item.location.lastPathComponent.isEmpty ? item.location.path : item.location.lastPathComponent)
            view.button.title = name
            view.button.toolTip = FinderTrash.contains(item.location) ? FinderTrash.address(item.location) : item.location.path
            view.button.setAccessibilityIdentifier("tab-\(index)")
            view.closeButton.setAccessibilityLabel("Закрыть вкладку «\(name)»")
        }
        let tabWidth: Int = tabs.count * 162
        let gaps: Int = max(0, tabs.count - 1)
        let gapWidth: Int = gaps * 4
        let width = CGFloat(tabWidth + gapWidth + 2)
        tabBar.frame = NSRect(x: 0, y: 0, width: width, height: 34)
        tabHeader.needsLayout = true
        updateTabAppearance()
    }

    private func makeTabView(_ item: BrowserTab) -> FolderTabView {
        let view = FolderTabView()
        view.orientation = .horizontal
        view.alignment = .centerY
        view.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 4)
        view.spacing = 3
        let control = view.button
        control.target = control
        control.action = #selector(FolderTabButton.selectTab)
        control.isBordered = false
        control.alignment = .left
        control.lineBreakMode = .byTruncatingMiddle
        control.setAccessibilityRole(.radioButton)
        control.registerForDraggedTypes([.fileURL])
        control.onSelect = { [weak self, weak item] in
            if let self, let item, let index = self.tabIndex(item) { self.activateTab(index) }
        }
        control.onHover = control.onSelect
        control.onDragExit = { [weak self] in self?.clearDragNotice(on: $0) }
        control.onFeedback = { [weak self, weak item, weak control] info in
            guard let self, let control else { return [] }
            guard let item, self.tabIndex(item) != nil else {
                self.clearDragNotice(on: control)
                return []
            }
            return self.dragFeedback(info, target: item.location, on: control)
        }
        control.onDrop = { [weak self, weak item] info in
            guard let self, let item, let index = self.tabIndex(item) else { return false }
            self.activateTab(index)
            return self.acceptDrop(info, at: item.location)
        }
        let close = view.closeButton
        close.title = "×"
        close.target = view
        close.action = #selector(FolderTabView.closeTab)
        close.isBordered = false
        close.toolTip = "Закрыть вкладку"
        view.onClose = { [weak self, weak item] in
            if let self, let item, let index = self.tabIndex(item) { self.closeTab(index) }
        }
        view.addArrangedSubview(control)
        view.addArrangedSubview(close)
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: 162), view.tabHeight,
            control.widthAnchor.constraint(equalToConstant: 124),
            close.widthAnchor.constraint(equalToConstant: 23), close.heightAnchor.constraint(equalToConstant: 24)
        ])
        return view
    }

    private func tabIndex(_ subject: BrowserTab) -> Int? {
        guard explorer.windows.contains(where: { $0 === self }) else { return nil }
        return tabs.firstIndex { $0 === subject }
    }

    private func updateTabAppearance() {
        for (index, subject) in tabs.enumerated() {
            guard let view = tabViews[ObjectIdentifier(subject)] else { continue }
            let current = index == active
            view.selected = current
            view.button.font = .systemFont(ofSize: 13, weight: current ? .semibold : .regular)
            view.button.setAccessibilitySelected(current)
        }
        revealActiveTab()
    }

    private func revealActiveTab() {
        window?.contentView?.layoutSubtreeIfNeeded()
        if let view = tabViews[ObjectIdentifier(tab)] {
            revealTabs(in: view.frame)
        }
    }

    private func revealTabs(in rect: NSRect) {
        let clip = tabScroll.contentView
        let visible = tabScroll.documentVisibleRect
        guard rect.minX < visible.minX || rect.maxX > visible.maxX else { return }
        let x = rect.minX < visible.minX ? rect.minX : rect.maxX - visible.width
        clip.scroll(to: NSPoint(x: x, y: clip.bounds.origin.y))
        tabScroll.reflectScrolledClipView(clip)
    }

    func activateTab(_ index: Int) {
        guard tabs.indices.contains(index), active != index else { return }
        tab.scroll = tab.loaded ? tableScroll.contentView.bounds.origin : nil
        cancelRename()
        active = index
        rebuildTree()
        displayLocation()
        updateTabAppearance()
        persist()
    }

    private func closeTab(_ index: Int) {
        guard tabs.indices.contains(index) else { return }
        if tabs.count == 1 { window?.performClose(nil); return }
        let wasActive = index == active
        let closing = tabs[index]
        closing.loading?.stop()
        closing.refresh?.cancel()
        tabs.remove(at: index)
        if index < active { active -= 1 }
        active = min(active, tabs.count - 1)
        if wasActive {
            cancelRename()
            rebuildTree()
            displayLocation()
        }
        renderTabs()
        persist()
    }

    private func openBackgroundTab(_ url: URL) {
        let subject = BrowserTab(url.resolvingSymlinksInPath().standardizedFileURL)
        tabs.insert(subject, at: active + 1)
        renderTabs()
        if let sourceView = tabViews[ObjectIdentifier(tab)], let newView = tabViews[ObjectIdentifier(subject)] {
            revealTabs(in: sourceView.frame.union(newView.frame))
        }
        read(subject)
        persist()
    }

    func navigate(_ location: URL, selecting selection: URL? = nil) {
        let location = FinderTrash.contains(location) ? location : location.resolvingSymlinksInPath().standardizedFileURL
        if !FinderTrash.contains(location) {
            guard explorer.permits(location) else {
                notice.stringValue = "Откройте доступ к «\(location.path)»."
                folderButton.isHidden = false
                return
            }
            var folder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: location.path, isDirectory: &folder), folder.boolValue else {
                notice.stringValue = "Папка недоступна: \(location.path)"
                return
            }
        }
        tab.visit(location)
        if let selection { tab.selected = [selectionKey(selection)] }
        displayLocation()
        renderTabs()
        persist()
    }

    private func displayLocation() {
        path.isHidden = true
        crumbs.isHidden = false
        path.stringValue = FinderTrash.contains(tab.location) ? FinderTrash.address(tab.location) : tab.location.path
        search.stringValue = tab.query
        let title = FinderTrash.contains(tab.location) ? FinderTrash.title(tab.location) : tab.location.lastPathComponent
        search.placeholderString = "Поиск в «\(title)»"
        updateCrumbs()
        applyTable(restoreScroll: true)
        followTree()
        if !tab.loaded { read(tab) }
        watch(tab)
        if !table.isHidden { window?.makeFirstResponder(table) }
        updateControls()
    }

    private func updateCrumbs() {
        for child in crumbs.arrangedSubviews { crumbs.removeArrangedSubview(child); child.removeFromSuperview() }
        if FinderTrash.contains(tab.location) {
            var trail = [tab.location]
            while let child = trail.last, child != FinderTrash.root { trail.append(FinderTrash.parent(of: child)) }
            for url in trail.reversed() {
                if url != FinderTrash.root { crumbs.addArrangedSubview(NSTextField(labelWithString: "›")) }
                let button = NSButton(title: FinderTrash.title(url), target: self, action: #selector(goCrumb(_:)))
                button.identifier = NSUserInterfaceItemIdentifier(url.absoluteString)
                button.toolTip = FinderTrash.address(url)
                button.isBordered = false
                crumbs.addArrangedSubview(button)
            }
            return
        }
        let root = explorer.access.root(for: tab.location) ?? explorer.testRoot ?? tab.location
        let components = tab.location.pathComponents
        let start = min(root.pathComponents.count - 1, components.count - 1)
        let indexes = Array(max(start, components.count - 4)..<components.count)
        if indexes.first != start { crumbs.addArrangedSubview(NSTextField(labelWithString: "…")) }
        for index in indexes {
            let target = URL(fileURLWithPath: NSString.path(withComponents: Array(components.prefix(index + 1))))
            if index != indexes.first { crumbs.addArrangedSubview(NSTextField(labelWithString: "›")) }
            let b = NSButton(title: components[index], target: self, action: #selector(goCrumb(_:)))
            b.isBordered = false
            b.identifier = NSUserInterfaceItemIdentifier(target.path)
            b.lineBreakMode = .byTruncatingMiddle
            b.toolTip = target.path
            b.widthAnchor.constraint(lessThanOrEqualToConstant: 130).isActive = true
            crumbs.addArrangedSubview(b)
        }
    }

    @objc private func goCrumb(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        if let url = URL(string: id), FinderTrash.contains(url) { navigate(url) }
        else { navigate(URL(fileURLWithPath: id)) }
    }

    private func watch(_ subject: BrowserTab) {
        guard subject.location.isFileURL else { subject.monitor = nil; return }
        subject.monitor = DirectoryMonitor(subject.location) { [weak self, weak subject] in
            guard let self, let subject else { return }
            self.scheduleRead(subject)
            self.refreshTreeBranch(at: subject.location)
        }
    }

    private func scheduleRead(_ subject: BrowserTab, delay: TimeInterval = 0.12) {
        subject.refresh?.cancel()
        let work = DispatchWorkItem { [weak self, weak subject] in
            guard let self, let subject else { return }
            self.read(subject)
        }
        subject.refresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func refreshTabs() {
        for subject in tabs { read(subject) }
        refreshTreeBranch(at: tab.location)
    }

    func read(_ subject: BrowserTab) {
        subject.loading?.stop()
        let token = StopToken()
        subject.loading = token
        let url = subject.location
        let query = subject.query
        let hidden = explorer.hidden
        let revealed = subject.serviceFile
        let trash = FinderTrash.contains(url)
        let permitted = trash || explorer.permits(url)
        if !subject.loaded && tab === subject { notice.stringValue = permitted ? "Чтение папки…" : "Выберите папку для доступа" }
        readers.async { [weak self, weak subject] in
            let fetched = Result { () -> [Entry] in
                if trash { return try FinderTrash.contents(url, query: query, hidden: hidden, token: token) }
                guard permitted else { throw OperationError.invalid(url) }
                var entries = try Entry.contents(url, query: query, hidden: hidden, cancelled: { (try? token.check()) == nil })
                // Reveal one explicitly requested hidden file without changing the global filter.
                if !hidden, query.isEmpty, let revealed,
                   !entries.contains(where: { $0.name == revealed.lastPathComponent }),
                   FileManager.default.fileExists(atPath: revealed.path) {
                    entries.append(Entry(revealed))
                }
                return entries
            }
            DispatchQueue.main.async { [weak self, weak subject] in
                guard let self, let subject, subject.loading === token, subject.location == url else { return }
                let firstLoad = !subject.loaded
                subject.loaded = true
                switch fetched {
                case .success(let entries):
                    subject.items = subject.sorted(entries)
                    subject.failure = nil
                case .failure(let error):
                    subject.items = []
                    subject.failure = permitted ? error.localizedDescription : "Папка недоступна. Выберите папку для доступа."
                }
                if let (wanted, selection) = self.finishSelection, wanted === subject {
                    subject.selected = selection
                    self.finishSelection = nil
                }
                if self.tab === subject {
                    self.applyTable(restoreScroll: firstLoad)
                    if !self.explorer.busy, self.notice.stringValue == "Чтение папки…" ||
                        self.notice.stringValue == "Выберите папку для доступа" ||
                        subject.failure != nil {
                        self.notice.stringValue = subject.failure ?? ""
                    }
                    self.folderButton.isHidden = trash || subject.failure == nil
                    self.followTree()
                }
            }
        }
    }

    // macOS may add the scrollers after the first layout pass, clipping the last
    // row. Correct only a partially visible service selection, never a scrolled-away row.
    @objc private func tableViewportChanged() {
        guard let file = tab.serviceFile, tab.loaded, !rendering else { return }
        let current = tab
        DispatchQueue.main.async { [weak self, weak current] in
            guard let self, self.tab === current, self.tab.serviceFile == file else { return }
            let row = self.table.selectedRow
            guard self.tab.items.indices.contains(row) else { return }
            let rect = self.table.rect(ofRow: row)
            let visible = self.table.visibleRect
            if visible.intersects(rect) && (rect.maxY > visible.maxY || rect.minY < visible.minY) {
                self.table.scrollRowToVisible(row)
            }
        }
    }

    func revealServiceFile(_ file: URL) {
        tab.serviceFile = file
        tab.selected = [selectionKey(file)]
        tab.revealSelection = true
        read(tab)
    }

    private func selectionKey(_ item: URL) -> String {
        if FinderTrash.contains(item) { return item.absoluteString }
        let parent = item.deletingLastPathComponent().resolvingSymlinksInPath()
        let directory = parent.withUnsafeFileSystemRepresentation { path -> String in
            guard let path, let resolved = realpath(path, nil) else { return parent.path }
            defer { free(resolved) }
            return String(cString: resolved)
        }
        return (directory + "/" + item.lastPathComponent).precomposedStringWithCanonicalMapping
    }

    func applyTable(restoreScroll: Bool) {
        if renameField != nil {
            refreshAfterRename = true
            return
        }
        refreshAfterRename = false
        rendering = true
        let clip = tableScroll.contentView
        let previous = restoreScroll ? tab.scroll : clip.bounds.origin
        table.sortDescriptors = tab.sorting
        table.reloadData()
        let indexes = tab.selected.isEmpty ? IndexSet() : IndexSet(tab.items.indices.filter {
            tab.selected.contains(selectionKey(tab.items[$0].url))
        })
        table.selectRowIndexes(indexes, byExtendingSelection: false)
        tableScroll.layoutSubtreeIfNeeded()
        let topInset = max(clip.contentInsets.top, table.headerView?.bounds.height ?? 0)
        let origin = previous ?? NSPoint(x: 0, y: table.frame.minY - topInset)
        let constrained = clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size))
        clip.scroll(to: constrained.origin)
        tableScroll.reflectScrolledClipView(clip)
        if tab.loaded && tab.revealSelection {
            if let row = indexes.first { table.scrollRowToVisible(row) }
            tab.revealSelection = false
        }
        rendering = false
        updateControls()
    }

    func updateMarks() { table.enumerateAvailableRowViews { _, index in self.table.view(atColumn: 0, row: index, makeIfNecessary: false)?.alphaValue = self.alpha(for: index) }; updateControls() }
    private func alpha(for index: Int) -> CGFloat {
        tab.items.indices.contains(index) && explorer.pendingCut.contains(tab.items[index].url) ? 0.43 : 1
    }

    func updateControls() {
        status.stringValue = "Элементов: \(tab.items.count)   ·   Выбрано: \(table.selectedRowIndexes.count)"
        for (command, button) in buttons { button.isEnabled = enabled(command, ignoreEditor: true) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { tab.items.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard tab.items.indices.contains(row) else { return nil }
        let entry = tab.items[row]
        let key = column?.identifier.rawValue ?? "name"
        if key == "name" {
            let label = NSTextField(labelWithString: entry.name)
            label.lineBreakMode = .byTruncatingMiddle
            let symbol = NSImageView(image: NSImage(systemSymbolName: entry.folder ? "folder.fill" :
                                                    entry.symbolic ? "arrow.up.right.square" : "doc", accessibilityDescription: nil) ?? NSImage())
            symbol.contentTintColor = entry.folder ? .systemOrange : .secondaryLabelColor
            symbol.widthAnchor.constraint(equalToConstant: 16).isActive = true
            let line = nameRow(icon: symbol, label: label, spacing: 8)
            line.alphaValue = alpha(for: row)
            return line
        }
        let label: NSTextField
        switch key {
        case "date": label = NSTextField(labelWithString: entry.date.map { dates.string(from: $0) } ?? "—")
        case "size":
            label = NSTextField(labelWithString: entry.folder || entry.size < 0 ? "—" : entry.size < 1024 ?
                                "\(entry.size) Б" : ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file))
            label.alignment = .right
        default: label = NSTextField(labelWithString: entry.kind)
        }
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !rendering else { return }
        tab.selected = Set(selected.map(selectionKey))
        if let file = tab.serviceFile, !tab.selected.contains(selectionKey(file)) { tab.serviceFile = nil }
        updateControls()
        if let panel = QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared() : nil, panel.isVisible {
            previewURLs = selected
            panel.reloadData()
        }
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard !rendering else { return }
        tab.sorting = tableView.sortDescriptors
        tab.items = tab.sorted(tab.items)
        applyTable(restoreScroll: false)
    }

    var selected: [URL] { table.selectedRowIndexes.compactMap { tab.items.indices.contains($0) ? tab.items[$0].url : nil } }

    private func selectPrefix(_ text: String) -> Bool {
        if Date().timeIntervalSince(prefixDate) > 0.9 { prefixBuffer = "" }
        prefixDate = Date()
        prefixBuffer += text
        let range = prefixBuffer.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        if let index = tab.items.firstIndex(where: { $0.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).hasPrefix(range) }) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            table.scrollRowToVisible(index)
        }
        return true
    }

    func context(_ index: Int) -> NSMenu? {
        if index >= 0, !table.selectedRowIndexes.contains(index) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
        if index < 0 { table.deselectAll(nil) }
        window?.makeFirstResponder(table)
        if FinderTrash.contains(tab.location) {
            let menu = NSMenu()
            if index >= 0 { menu.addItem(windowMenuItem(.open)) }
            menu.addItem(windowMenuItem(.refresh))
            menu.addItem(windowMenuItem(.undo))
            return menu
        }
        let menu = AdvancedMenu()
        let commands: [Command] = index < 0 ? [.newFolder, .newFile, .paste, .refresh, .pin] :
            [.open, .quickLook, .cut, .copy, .copyPath, .paste, .rename, .duplicate, .trash, .delete, .pin]
        for command in commands { menu.addItem(windowMenuItem(command)) }
        if index >= 0 {
            menu.insertItem(openWithMenuItem(), at: 1)
            if let url = selectedFolder {
                menu.insertItem(windowMenuItem(.openInNewTab, action: { [weak self] in
                    guard let self else { return }
                    if self.availableDirectory(url) { self.openBackgroundTab(url) }
                    else { self.showError(OperationError.unavailable(url)) }
                }), at: 2)
            } else {
                menu.insertItem(windowMenuItem(.openInNewTab, enabled: { false }), at: 2)
            }
            if tab.items.indices.contains(index), tab.items[index].folder,
               let paste = pasteIntoFolderItem(tab.items[index].url) {
                menu.insertItem(paste, at: 2)
            }
            if !tab.query.isEmpty {
                let sourceTab = tab
                let url = revealableLocation
                menu.insertItem(windowMenuItem(.revealLocation, enabled: { url != nil }, action: { [weak self] in
                    if let url { self?.revealLocation(url, from: sourceTab) }
                }), at: 2)
            }
            let grouping = groupSelection
            menu.insertItem(windowMenuItem(.groupInFolder, enabled: { [weak self] in
                grouping != nil && self?.explorer.busy == false
            }, action: { [weak self] in
                if let grouping { self?.promptForGroup(in: grouping.parent, selection: grouping.items) }
            }), at: min(8, menu.numberOfItems))
            let archiveSources = zipSelection
            let location = tab.location
            let archiveDestination = location.resolvingSymlinksInPath().standardizedFileURL
            let sourceTab = tab
            let sourcesToArchive = zipCreationSelection
            let create = windowMenuItem(.createZIP, enabled: { [weak self] in
                !sourcesToArchive.isEmpty && self?.explorer.busy == false
            }, action: { [weak self, weak sourceTab] in
                if let sourceTab { self?.createArchive(for: sourcesToArchive, in: archiveDestination, sourceTab: sourceTab) }
            })
            let add = windowMenuItem(.addToZIP, enabled: { [weak self] in
                !archiveSources.isEmpty && self?.explorer.busy == false
            }, action: { [weak self] in
                self?.chooseArchive(for: archiveSources, startingAt: location)
            })
            let archiveIndex = menu.items.firstIndex { $0.title == Command.quickLook.title }.map { $0 + 1 } ?? menu.numberOfItems
            menu.insertItem(create, at: archiveIndex)
            menu.insertItem(add, at: archiveIndex + 1)
            if let archive = extractionSelection {
                menu.insertItem(windowMenuItem(.extractZIP, enabled: { [weak self] in self?.explorer.busy == false },
                                               action: { [weak self] in self?.promptForExtraction(archive) }), at: archiveIndex + 2)
            }
            let propertyURLs = selected
            if let quick = pinnedOpenMenuItem() { menu.insertItem(quick, at: 1) }
            menu.addItem(shareMenuItem(for: propertyURLs))
            menu.addItem(windowMenuItem(.properties, enabled: { !propertyURLs.isEmpty }, action: { [weak self] in
                self?.showProperties(propertyURLs)
            }))
        }
        if index >= 0 || tab.query.isEmpty {
            addAdvancedActions(to: menu, urls: index >= 0 ? selected : [tab.location], scope: index >= 0 ? .list : .background)
        }
        return menu
    }

    static let overflowCommands: [Command] = [.newFolder, .cut, .copy, .paste, .rename, .trash, .refresh, .hidden, .choose]

    func overflowMenu() -> NSMenu {
        let menu = NSMenu()
        for command in Self.overflowCommands { menu.addItem(windowMenuItem(command)) }
        return menu
    }

    @objc private func showOverflow() {
        overflowMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: overflowButton.bounds.minY), in: overflowButton)
    }

    private func windowMenuItem(_ command: Command, enabled allowed: (() -> Bool)? = nil, action: (() -> Void)? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: command.title, action: #selector(menuAction(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = WindowMenuAction(command, enabled: allowed ?? { [weak self] in
            self?.enabled(command) ?? false
        }, perform: action ?? { [weak self] in self?.perform(command) })
        item.isEnabled = validateMenuItem(item)
        return item
    }

    func advancedItem(_ title: String, enabled: @escaping () -> Bool, action: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(menuAction(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = WindowMenuAction(nil, enabled: enabled, perform: action)
        item.isEnabled = validateMenuItem(item)
        return item
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let action = item.representedObject as? WindowMenuAction,
              window?.attachedSheet == nil, explorer.windows.contains(where: { $0 === self }) else { return false }
        if action.command == .hidden { item.state = explorer.hidden ? .on : .off }
        return action.enabled()
    }

    @objc private func menuAction(_ item: NSMenuItem) {
        guard validateMenuItem(item), let action = item.representedObject as? WindowMenuAction else { return }
        action.perform()
    }

    func openWithMenuItem() -> NSMenuItem {
        let files = openWithSelection
        let top = windowMenuItem(.openWith, enabled: { !files.isEmpty })
        guard !files.isEmpty else { return top }
        let submenu = NSMenu(title: Command.openWith.title)
        let urls = files.map(\.url)
        let applications = explorer.documentApplications.common(for: urls)
        if applications.isEmpty {
            let empty = NSMenuItem(title: "Нет общего приложения", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
        } else {
            let titles = Dictionary(grouping: applications, by: DocumentApplications.title)
            for app in applications {
                let item = windowMenuItem(.openWith, enabled: { true }, action: { [weak self] in
                    self?.launch(app, with: files)
                })
                let title = DocumentApplications.title(app)
                item.title = (titles[title]?.count ?? 0) > 1 ? "\(title) — \(app.deletingLastPathComponent().path)" : title
                item.toolTip = app.path
                submenu.addItem(item)
            }
        }
        submenu.addItem(.separator())
        let picker = windowMenuItem(.openWith, enabled: { true }, action: { [weak self] in
            self?.chooseApplication(for: files)
        })
        picker.title = "Другое приложение…"
        submenu.addItem(picker)
        if files.allSatisfy(\.isRegularFile) {
            submenu.addItem(.separator())
            let pin = windowMenuItem(.openWith, enabled: { true }) { [weak self] in
                self?.chooseApplication(for: files, pin: true)
            }
            pin.title = "Закрепить приложение…"
            submenu.addItem(pin)
            if let editor = explorer.pinnedEditor.url {
                let unpin = windowMenuItem(.openWith, enabled: { [weak self] in self?.explorer.pinnedEditor.url == editor }) { [weak self] in
                    self?.explorer.pinnedEditor.set(nil)
                }
                unpin.title = "Открепить " + DocumentApplications.title(editor)
                submenu.addItem(unpin)
            }
        }
        top.submenu = submenu
        return top
    }

    func pinnedOpenMenuItem() -> NSMenuItem? {
        guard let editor = explorer.pinnedEditor.url else { return nil }
        let files = openWithSelection
        guard !files.isEmpty, files.allSatisfy(\.isRegularFile),
              (try? validateApplication(editor, for: files)) != nil else { return nil }
        let item = windowMenuItem(.openWith, enabled: { [weak self] in self?.explorer.pinnedEditor.url == editor }) { [weak self] in
            self?.launch(editor, with: files)
        }
        item.title = "Открыть в " + DocumentApplications.title(editor)
        return item
    }

    private func shareTargets(_ urls: [URL]) -> [DeletionTarget] {
        guard urls.allSatisfy({ explorer.permits($0) && FileManager.default.isReadableFile(atPath: $0.path) }) else {
            return []
        }
        return (try? urls.map(FileOperations.deletionTarget)) ?? []
    }

    private func unavailableShareTarget(_ targets: [DeletionTarget]) -> URL? {
        targets.first { target in
            !explorer.permits(target.url) || !FileOperations.isCurrent(target)
                || !FileManager.default.isReadableFile(atPath: target.url.path)
        }?.url
    }

    func shareMenuItem(for urls: [URL]? = nil) -> NSMenuItem {
        let targets = shareTargets(urls ?? propertiesSelection)
        let current: () -> Bool = { [weak self] in
            guard let self, self.window?.isVisible == true, !targets.isEmpty else { return false }
            return self.unavailableShareTarget(targets) == nil
        }
        let top = windowMenuItem(.share, enabled: current)
        guard !targets.isEmpty else { return top }
        let files = targets.map(\.url)
        let menu = SharingMenu(files: files, sourceIsCurrent: current)
        let canSendFiles = files.allSatisfy { url in
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            return values?.isRegularFile == true && values?.isSymbolicLink != true
        }
        if canSendFiles {
            for destination in SharingDestination.allCases {
                guard let application = pinnedSharingApplication(for: destination) else { continue }
                let item = windowMenuItem(.share, enabled: { [weak self] in
                    current() && self?.pinnedSharingApplication(for: destination) == application && destination.matches(application)
                }, action: { [weak self] in
                    self?.share(targets, to: destination, application: application)
                })
                item.title = destination.title
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        menu.addItem(windowMenuItem(.configureShare))
        top.submenu = menu
        return top
    }

    private func pinnedSharingApplication(for destination: SharingDestination) -> URL? {
        explorer.defaults.string(forKey: destination.preferenceKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private func configureSharing() {
        let alert = NSAlert()
        alert.messageText = Command.configureShare.title
        alert.informativeText = "Добавьте Telegram Desktop в меню «Поделиться…». Службы macOS можно изменить в системном меню через «Изменить расширения»."
        alert.addButton(withTitle: "Добавить приложение…")
        let pinned = SharingDestination.allCases.filter { pinnedSharingApplication(for: $0) != nil }
        for destination in pinned { alert.addButton(withTitle: "Убрать «\(destination.title)»") }
        alert.addButton(withTitle: "Отмена").keyEquivalent = "\u{1b}"
        showAlert(alert) { [weak self] response in
            guard let self, self.explorer.windows.contains(where: { $0 === self }) else { return }
            let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            if index == 0 {
                DispatchQueue.main.async { [weak self] in self?.chooseSharingApplication() }
            } else if pinned.indices.contains(index - 1) {
                self.explorer.defaults.removeObject(forKey: pinned[index - 1].preferenceKey)
            }
        }
    }

    func chooseSharingApplication() {
        chooseFile(ofType: .applicationBundle, startingAt: FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first,
                   title: "Выберите приложение для меню «Поделиться…».", prompt: "Добавить") { [weak self] url in
            guard let self, let url, self.explorer.windows.contains(where: { $0 === self }) else { return }
            let application = url.resolvingSymlinksInPath().standardizedFileURL
            guard let destination = SharingDestination.allCases.first(where: { $0.matches(application) }) else {
                self.showError(SharingError.unsupported(application))
                return
            }
            self.explorer.defaults.set(application.path, forKey: destination.preferenceKey)
        }
    }

    private func share(_ targets: [DeletionTarget], to destination: SharingDestination, application: URL) {
        guard explorer.windows.contains(where: { $0 === self }),
              pinnedSharingApplication(for: destination) == application else { return }
        if let file = unavailableShareTarget(targets) {
            showError(OperationError.unavailable(file))
            return
        }
        guard destination.matches(application) else { showError(SharingError.missing(application)); return }
        // A sandboxed app cannot pass launch arguments. Telegram handles the system's open-document event.
        explorer.documentApplications.launch(targets.map(\.url), application) { [weak self] error in
            guard let error else { return }
            DispatchQueue.main.async {
                guard let self, self.explorer.windows.contains(where: { $0 === self }) else { return }
                self.showError(SharingError.launch(destination, error))
            }
        }
    }

    private var openWithSelection: [DeletionTarget] {
        let urls = selected
        guard !isEditingText, !urls.isEmpty, urls.allSatisfy({ url in
            var directory: ObjCBool = false
            return explorer.permits(url) && FileManager.default.fileExists(atPath: url.path, isDirectory: &directory)
                && !directory.boolValue && FileManager.default.isReadableFile(atPath: url.path)
        }), let files = try? urls.map(FileOperations.deletionTarget) else { return [] }
        return files
    }

    private func chooseApplication(for files: [DeletionTarget], pin: Bool = false) {
        chooseFile(ofType: .applicationBundle, startingAt: FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first,
                   title: "Выберите приложение для выделенных файлов.", prompt: pin ? "Закрепить" : "Открыть") { [weak self] app in
            guard let self, let app, self.explorer.windows.contains(where: { $0 === self }) else { return }
            if pin {
                do {
                    try self.validateApplication(app, for: files)
                    self.explorer.pinnedEditor.set(app)
                } catch { self.showError(error) }
            } else { self.launch(app, with: files) }
        }
    }

    private func validateApplication(_ application: URL, for files: [DeletionTarget]) throws {
        let fileManager = FileManager.default
        for file in files where !FileOperations.isCurrent(file) || !explorer.permits(file.url)
            || !fileManager.isReadableFile(atPath: file.url.path) {
            throw OperationError.unavailable(file.url)
        }
        var directory: ObjCBool = false
        guard application.pathExtension.lowercased() == "app",
              fileManager.fileExists(atPath: application.path, isDirectory: &directory), directory.boolValue else {
            throw OpenWithError.missing(application)
        }
        guard !DocumentApplications.isProvodnik(application) else { throw OpenWithError.ownApplication }
        if let file = files.first(where: { !explorer.documentApplications.accepts($0.url, application) }) {
            throw OpenWithError.incompatible(application, file.url)
        }
    }

    private func launch(_ application: URL, with files: [DeletionTarget]) {
        guard explorer.windows.contains(where: { $0 === self }) else { return }
        do { try validateApplication(application, for: files) }
        catch { showError(error); return }
        openExternally(files.map(\.url), with: application)
    }

    private func openExternally(_ urls: [URL], with application: URL) {
        explorer.documentApplications.launch(urls, application) { [weak self] error in
            guard let error else { return }
            DispatchQueue.main.async {
                guard let self, self.explorer.windows.contains(where: { $0 === self }) else { return }
                self.showError(OpenWithError.launch(application, urls, error))
            }
        }
    }

    private func chooseFile(ofType type: UTType, startingAt directory: URL?, title: String, prompt: String,
                            completion: @escaping (URL?) -> Void) {
        guard let window, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.message = title
        panel.prompt = prompt
        panel.directoryURL = directory
        panel.allowedContentTypes = [type]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        if let testingFilePicker { testingFilePicker(panel, completion); return }
        panel.beginSheetModal(for: window) { response in
            completion(response == .OK ? panel.url : nil)
        }
    }

    private var zipSelection: [DeletionTarget] {
        let urls = selected
        guard !isEditingText, !explorer.busy, !urls.isEmpty,
              urls.allSatisfy({ explorer.permits($0) && FileManager.default.isReadableFile(atPath: $0.path) }),
              let sources = try? urls.map(FileOperations.deletionTarget) else { return [] }
        return sources
    }

    private var zipCreationSelection: [DeletionTarget] {
        let urls = selected
        guard !isEditingText, !explorer.busy, !urls.isEmpty, availableDirectory(tab.location),
              FileManager.default.isWritableFile(atPath: tab.location.path),
              let sources = try? urls.map(FileOperations.deletionTarget),
              sources.allSatisfy({ FileOperations.canArchive($0, permits: explorer.permits) }) else { return [] }
        return sources
    }

    private var extractionSelection: DeletionTarget? {
        let urls = selected
        guard !isEditingText, !explorer.busy, urls.count == 1, explorer.permits(urls[0]) else { return nil }
        return FileOperations.extractionSource(urls[0])
    }

    private func promptForExtraction(_ source: DeletionTarget) {
        guard !explorer.busy, window?.attachedSheet == nil else { return }
        let directory = source.url.deletingLastPathComponent()
        let proposed = explorer.files.extractionDestination(source.url, in: directory)
        let alert = NSAlert()
        alert.messageText = Command.extractZIP.title
        alert.informativeText = "Архив: \(source.url.path)\n\nПапка для файлов: \(proposed.path)"
        alert.addButton(withTitle: "Извлечь")
        alert.addButton(withTitle: "Выбрать папку…")
        alert.addButton(withTitle: "Отмена").keyEquivalent = "\u{1b}"
        showAlert(alert) { [weak self] response in
            guard let self, self.explorer.windows.contains(where: { $0 === self }) else { return }
            if response == .alertFirstButtonReturn { self.runExtraction(source, in: directory) }
            else if response == .alertSecondButtonReturn { self.chooseExtractionDestination(source, startingAt: directory) }
        }
    }

    private func chooseExtractionDestination(_ source: DeletionTarget, startingAt directory: URL) {
        guard let window, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.message = "Выберите папку, где появится папка с содержимым «\(source.url.lastPathComponent)»."
        panel.prompt = "Извлечь сюда"
        panel.directoryURL = directory
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        let selected: (URL?) -> Void = { [weak self] url in
            guard let self, let url, self.explorer.windows.contains(where: { $0 === self }) else { return }
            do {
                if self.explorer.testRoot == nil && !self.explorer.permits(url) { try self.explorer.access.add(url) }
                self.runExtraction(source, in: url)
            } catch { self.showError(error) }
        }
        if let testingFilePicker { testingFilePicker(panel, selected); return }
        panel.beginSheetModal(for: window) { response in selected(response == .OK ? panel.url : nil) }
    }

    private func runExtraction(_ source: DeletionTarget, in directory: URL) {
        explorer.run(in: self, initial: "Извлечение ZIP…") { [explorer] token in
            explorer.files.extractArchive(source, into: directory, token: token, permits: explorer.permits) { descriptor, stage, hook in
                try ZIPExtraction.write(source.url, into: descriptor, at: stage, token: token, hook: hook)
            }
        }
    }

    private func createArchive(for sources: [DeletionTarget], in location: URL, sourceTab: BrowserTab) {
        guard !sources.isEmpty, !explorer.busy, tabIndex(sourceTab) != nil else { return }
        if sources.count == 1 {
            runArchiveCreation(for: sources, in: location, sourceTab: sourceTab, name: nil)
        } else {
            promptForArchiveName(for: sources, in: location, sourceTab: sourceTab, proposed: "Архив")
        }
    }

    private func promptForArchiveName(for sources: [DeletionTarget], in location: URL, sourceTab: BrowserTab,
                                      proposed: String, invalid: Bool = false) {
        guard !explorer.busy, tabIndex(sourceTab) != nil else { return }
        let alert = NSAlert()
        alert.messageText = "Создать ZIP"
        alert.informativeText = invalid
            ? "Введите имя архива без символов \"/\" и \"\\\"."
            : "Введите имя архива для выбранных объектов (\(sources.count))."
        let field = NSTextField(string: proposed)
        field.frame = NSRect(x: 0, y: 0, width: 290, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Создать")
        alert.addButton(withTitle: "Отмена").keyEquivalent = "\u{1b}"
        showAlert(alert) { [weak self, weak sourceTab] response in
            guard let self, let sourceTab, response == .alertFirstButtonReturn,
                  self.tabIndex(sourceTab) != nil, !self.explorer.busy else { return }
            let raw = field.stringValue
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasExtension = (name as NSString).pathExtension.lowercased() == "zip"
            if name.lowercased() == ".zip" || name.contains("\\")
                || (try? FileOperations.validate(name, at: location)) == nil {
                DispatchQueue.main.async { [weak self, weak sourceTab] in
                    if let sourceTab {
                        self?.promptForArchiveName(for: sources, in: location, sourceTab: sourceTab, proposed: raw, invalid: true)
                    }
                }
                return
            }
            self.runArchiveCreation(for: sources, in: location, sourceTab: sourceTab,
                                    name: hasExtension ? name : name + ".zip")
        }
    }

    private func runArchiveCreation(for sources: [DeletionTarget], in location: URL, sourceTab: BrowserTab, name: String?) {
        let query = sourceTab.query
        explorer.run(in: self, initial: "Создание ZIP…", onCompletion: { [weak self, weak sourceTab] result in
            guard let self, let sourceTab, self.tabIndex(sourceTab) != nil, sourceTab.location.path == location.path,
                  let archive = result.completed.first else { return }
            if !query.isEmpty, sourceTab.query == query, !archive.lastPathComponent.localizedStandardContains(query) {
                sourceTab.query = ""
                if self.tab === sourceTab { self.search.stringValue = "" }
            }
            sourceTab.selected = [self.selectionKey(archive)]
            sourceTab.revealSelection = true
        }) { [explorer] token in
            explorer.files.createArchive(in: location, sources: sources, name: name, token: token, permits: explorer.permits) {
                temp, urls, hook in
                try ZIPUpdate.create(urls, at: temp, token: token, hook: hook)
            }
        }
    }

    private func chooseArchive(for sources: [DeletionTarget], startingAt location: URL) {
        guard !sources.isEmpty, !isEditingText, !explorer.busy else { return }
        chooseFile(ofType: .zip, startingAt: location, title: "Выберите существующий ZIP-архив.", prompt: "Добавить") {
            [weak self] choice in
            guard let self, let choice, self.explorer.windows.contains(where: { $0 === self }) else { return }
            guard !self.explorer.busy else {
                self.showError(NSError(domain: "Проводник", code: 2,
                                       userInfo: [NSLocalizedDescriptionKey: "Дождитесь завершения текущей файловой операции."]))
                return
            }
            self.appendToArchive(for: sources, at: choice.resolvingSymlinksInPath().standardizedFileURL)
        }
    }

    private func appendToArchive(for sources: [DeletionTarget], at archive: URL) {
        let parent = archive.deletingLastPathComponent()
        guard explorer.permits(parent) else {
            showError(NSError(domain: "Проводник", code: 3,
                              userInfo: [NSLocalizedDescriptionKey: "Откройте доступ к папке архива: \(parent.path)"]))
            return
        }
        explorer.run(in: self, initial: "Добавление в ZIP…") { [weak self, explorer] token in
            explorer.files.updateArchive(archive, sources: sources, token: token, permits: explorer.permits) {
                copy, urls, hook in
                try ZIPUpdate.append(urls, to: copy, original: archive, token: token, hook: hook) { collision in
                    self?.waitForConflict(collision, archive: archive) ?? .stop
                }
            }
        }
    }

    private func pasteIntoFolderItem(_ url: URL) -> NSMenuItem? {
        let board = NSPasteboard.general
        let change = board.changeCount
        let cut = explorer.pendingCut
        let urls = cut.isEmpty ? explorer.clipboardURLs : cut
        let destination = url.resolvingSymlinksInPath().standardizedFileURL
        guard !urls.isEmpty, change == board.changeCount, availableDirectory(destination) else { return nil }
        return windowMenuItem(.pasteIntoFolder, enabled: { [weak self] in
            self?.explorer.busy == false
        }, action: { [weak self] in
            guard let self else { return }
            guard board.changeCount == change else {
                self.showError(NSError(domain: "Проводник", code: 1,
                                       userInfo: [NSLocalizedDescriptionKey: "Буфер обмена изменился. Откройте меню снова."]))
                return
            }
            guard self.availableDirectory(destination) else {
                self.showError(OperationError.unavailable(destination))
                return
            }
            self.transfer(urls, to: destination, mode: cut.isEmpty ? .copy : .move,
                          clearCut: !cut.isEmpty, selectCompleted: false)
        })
    }

    private var revealableLocation: URL? {
        let urls = selected
        return !tab.query.isEmpty && urls.count == 1 ? urls.first : nil
    }

    private func revealLocation(_ url: URL, from source: BrowserTab) {
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        guard let index = tabIndex(source), availableDirectory(parent),
              FileOperations.exists(url), explorer.permits(url) else {
            showError(OperationError.unavailable(url))
            return
        }
        let subject = BrowserTab(parent)
        subject.selected = [selectionKey(url)]
        subject.revealSelection = true
        tabs.insert(subject, at: index + 1)
        if active > index { active += 1 }
        renderTabs()
        activateTab(index + 1)
    }

    private var groupSelection: (parent: URL, items: [URL])? {
        let parent = tab.location.resolvingSymlinksInPath().standardizedFileURL
        let items = selected
        guard !items.isEmpty, availableDirectory(parent),
              items.allSatisfy({
                  $0.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path == parent.path
              }) else { return nil }
        return (parent, items)
    }

    private func promptForGroup(in parent: URL, selection: [URL]) {
        do {
            let targets = try selection.map(FileOperations.deletionTarget)
            promptForGroup(in: parent, targets: targets, proposed: "Новая папка")
        } catch { showError(error) }
    }

    private func promptForGroup(in parent: URL, targets: [DeletionTarget], proposed: String) {
        guard !explorer.busy, explorer.windows.contains(where: { $0 === self }) else { return }
        let alert = NSAlert()
        alert.messageText = Command.groupInFolder.title
        alert.informativeText = "Введите имя папки для выбранных объектов."
        let nameField = NSTextField(string: proposed)
        nameField.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        alert.accessoryView = nameField
        alert.window.initialFirstResponder = nameField
        alert.addButton(withTitle: "Создать и переместить")
        alert.addButton(withTitle: "Отмена").keyEquivalent = "\u{1b}"
        showAlert(alert) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn, !self.explorer.busy,
                  self.explorer.windows.contains(where: { $0 === self }) else { return }
            let name = nameField.stringValue
            do { try FileOperations.validate(name, at: parent) }
            catch { self.showError(error); return }
            let folder = parent.appendingPathComponent(name, isDirectory: true)
            if FileOperations.exists(folder) {
                let collision = NSAlert()
                collision.messageText = "Имя уже занято"
                collision.informativeText = OperationError.collision(folder).localizedDescription
                collision.addButton(withTitle: "Изменить имя")
                collision.addButton(withTitle: "Отмена").keyEquivalent = "\u{1b}"
                self.showAlert(collision) { [weak self] response in
                    if response == .alertFirstButtonReturn {
                        self?.promptForGroup(in: parent, targets: targets, proposed: name)
                    }
                }
                return
            }
            self.explorer.run(in: self, initial: "Перемещение в новую папку…") { [explorer = self.explorer] token in
                explorer.files.group(targets, in: folder, token: token, permitsParent: explorer.permits)
            }
        }
    }
}

extension BrowserWindow {
    @objc func chooseAccess() { presentAccessPanel(startingAt: nil) }

    func chooseInitialAccess() -> NSOpenPanel? { presentAccessPanel(startingAt: nil) }

    @discardableResult
    private func presentAccessPanel(startingAt requested: URL?) -> NSOpenPanel? {
        guard let window, window.attachedSheet == nil else { return nil }
        let panel = NSOpenPanel()
        panel.message = "Выберите папку или диск для работы в «Проводнике»."
        panel.prompt = "Открыть доступ"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.directoryURL = requested ?? explorer.access.locations.first ?? SidebarPlaces.home
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            guard response == .OK else {
                self.folderButton.isHidden = !self.explorer.access.locations.isEmpty
                return
            }
            do {
                for url in panel.urls { try self.explorer.access.add(url) }
                self.explorer.windows.forEach { $0.rebuildTree() }
                if let url = requested.flatMap({ self.explorer.permits($0) ? $0 : nil }) ?? panel.urls.first {
                    self.tab.loaded = false
                    self.navigate(url)
                    self.folderButton.isHidden = true
                }
                self.explorer.checkRecovery(in: self)
            } catch { self.showError(error) }
        }
        return panel
    }

    func rebuildTree() {
        roots = SidebarPlaces.roots(favorites: explorer.favorites,
                                   grants: explorer.testRoot.map { [$0] } ?? explorer.access.locations,
                                   missing: explorer.access.missing, volumes: explorer.mountedVolumes(),
                                   providerHome: explorer.testRoot ?? SidebarPlaces.home)
        tree.reloadData()
        followTree()
    }

    private func followTree() {
        let keepFocusedSelection = window?.firstResponder === tree && tree.selectedRow >= 0
        restoringTree = true
        defer { restoringTree = false }
        func visit(_ node: TreeNode) {
            if node.group || tab.expanded.contains(node.key) {
                tree.expandItem(node)
            }
            if FinderTrash.contains(tab.location) {
                if node.kind == .trash, !keepFocusedSelection {
                    let row = tree.row(forItem: node)
                    if row >= 0 { tree.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
                }
            } else if let url = node.url, explorer.permits(url) {
                if url.path == tab.location.path {
                    let row = tree.row(forItem: node)
                    if row >= 0, !keepFocusedSelection {
                        tree.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                    }
                } else if tab.location.path.hasPrefix(url.path == "/" ? "/" : url.path + "/") {
                    tree.expandItem(node)
                    if node.children == nil { loadChildren(node) }
                }
            }
            if tree.isItemExpanded(node) { node.children?.forEach(visit) }
        }
        roots.forEach(visit)
    }

    func refreshTreeBranch(at url: URL) {
        func visit(_ node: TreeNode) {
            if node.url?.path == url.path { loadChildren(node) }
            else { node.children?.forEach(visit) }
        }
        roots.forEach(visit)
    }

    private func loadChildren(_ node: TreeNode) {
        guard !node.loading, let url = node.url, explorer.permits(url) else { return }
        node.loading = true
        let showHidden = explorer.hidden
        readers.async { [weak self, weak node] in
            let children = (try? Entry.contents(url, query: "", hidden: showHidden, cancelled: { false })) ?? []
            DispatchQueue.main.async { [weak self, weak node] in
                guard let self, let node, self.tree.row(forItem: node) >= 0 else { return }
                node.loading = false
                let saved = Dictionary(uniqueKeysWithValues: (node.children ?? []).map { ($0.key, $0) })
                node.children = children.filter { $0.folder && !$0.symbolic }
                    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                    .map { entry in
                        let location = entry.url.resolvingSymlinksInPath().standardizedFileURL
                        return saved[location.path] ?? TreeNode(title: entry.name, key: location.path, url: location)
                    }
                self.tree.reloadItem(node, reloadChildren: true)
                self.followTree()
            }
        }
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if let node = item as? TreeNode { return node.children?.count ?? 0 }
        return roots.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        let nodes = item == nil ? roots : (item as? TreeNode)?.children ?? []
        guard nodes.indices.contains(index) else { return TreeNode(title: "", key: "stale", children: []) }
        return nodes[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? TreeNode else { return false }
        if node.group { return !(node.children ?? []).isEmpty }
        return node.children == nil || !(node.children ?? []).isEmpty
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? TreeNode else { return nil }
        let label = NSTextField(labelWithString: node.title)
        label.lineBreakMode = .byTruncatingMiddle
        if node.group { label.font = .systemFont(ofSize: 12, weight: .semibold) }
        if node.group || node.kind == .message { return label }
        let image = node.iconURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSImage(systemSymbolName: node.symbol, accessibilityDescription: node.title)
            ?? NSWorkspace.shared.icon(for: .folder)
        let icon = NSImageView(image: image)
        icon.imageScaling = .scaleProportionallyDown
        icon.setAccessibilityLabel(node.title)
        if image.isTemplate { icon.contentTintColor = .controlAccentColor }
        icon.widthAnchor.constraint(equalToConstant: 15).isActive = true
        return nameRow(icon: icon, label: label, spacing: 7)
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard let node = notification.userInfo?["NSObject"] as? TreeNode else { return }
        tab.expanded.insert(node.key)
        if node.children == nil { loadChildren(node) }
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard !restoringTree, let node = notification.userInfo?["NSObject"] as? TreeNode else { return }
        tab.expanded.remove(node.key)
    }

    private func openTreeNode(_ node: TreeNode) {
        guard !restoringTree else { return }
        if node.kind == .network || node.kind == .computer {
            if tree.isItemExpanded(node) { tree.collapseItem(node) } else { tree.expandItem(node) }
        } else if node.kind == .trash {
            navigate(FinderTrash.root)
        } else if node.kind == .missing { chooseAccess() }
        else if let url = node.url {
            if !explorer.permits(url) { presentAccessPanel(startingAt: url); return }
            navigate(url)
            window?.makeFirstResponder(tree)
        }
    }

    private func availableDirectory(_ url: URL) -> Bool {
        var directory: ObjCBool = false
        return explorer.permits(url) && FileManager.default.fileExists(atPath: url.path, isDirectory: &directory)
            && directory.boolValue
    }

    private var selectedFolder: URL? {
        let items = selected
        guard items.count == 1, let url = items.first, availableDirectory(url) else { return nil }
        return url
    }

    func treeContext(_ row: Int) -> NSMenu? {
        guard row >= 0, let node = tree.item(atRow: row) as? TreeNode, let url = node.url else { return nil }
        let menu = AdvancedMenu()
        let available = node.kind != .missing && availableDirectory(url)
        let deletionTarget = node.kind == .folder ? try? FileOperations.deletionTarget(url) : nil
        let commands: [Command]
        if !available { commands = node.kind == .favorite ? [.choose, .unpin] : [.choose] }
        else {
            let navigation: [Command] = [.open, .openInNewTab, .copyPath]
            switch node.kind {
            case .folder:
                commands = navigation + (protectedDeletionPath(url) ? [] : [.cut, .rename, .trash, .delete])
            case .favorite: commands = navigation + [.unpin]
            default: commands = navigation
            }
        }
        for command in commands {
            menu.addItem(windowMenuItem(command, enabled: { [weak self] in
                guard let self else { return false }
                return ![.cut, .rename, .trash, .delete].contains(command) || !self.explorer.busy
            }, action: { [weak self] in
                self?.performTreeCommand(command, url: url, target: deletionTarget)
            }))
        }
        if available, let paste = pasteIntoFolderItem(url) { menu.insertItem(paste, at: 2) }
        if available {
            addAdvancedActions(to: menu, urls: [url], scope: .tree)
            menu.addItem(shareMenuItem(for: [url]))
            menu.addItem(windowMenuItem(.properties, enabled: { true }, action: { [weak self] in self?.showProperties([url]) }))
        }
        return menu
    }

    private func performTreeCommand(_ command: Command, url: URL, target: DeletionTarget?) {
        if command == .choose { chooseAccess(); return }
        if command == .unpin {
            explorer.favorites.removeAll { $0 == url }
            saveFavorites()
            return
        }
        guard availableDirectory(url) else {
            showError(OperationError.unavailable(url))
            return
        }
        if let target, !FileOperations.isCurrent(target) {
            showError(OperationError.changed(url))
            return
        }
        switch command {
        case .open: navigate(url)
        case .openInNewTab: openBackgroundTab(url)
        case .copyPath: copyPaths([url])
        case .cut: explorer.writeClipboard([url], cut: true)
        case .rename:
            if let target { renameTreeFolder(target) }
            else { showError(OperationError.unavailable(url)) }
        case .trash, .delete:
            if let target { deleteItems([target], permanently: command == .delete) }
            else { showError(OperationError.unavailable(url)) }
        default: break
        }
    }

    private func renameTreeFolder(_ target: DeletionTarget) {
        let url = target.url
        let alert = NSAlert()
        alert.messageText = "Переименовать «\(url.lastPathComponent)»"
        alert.addButton(withTitle: "Переименовать")
        alert.addButton(withTitle: "Отмена").keyEquivalent = "\u{1b}"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 290, height: 24))
        field.stringValue = url.lastPathComponent
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        showAlert(alert) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn, !self.explorer.busy else { return }
            guard self.availableDirectory(url), !self.protectedDeletionPath(url) else {
                self.showError(OperationError.unavailable(url))
                return
            }
            let name = field.stringValue
            self.explorer.run(in: self, initial: "Переименование…") { [files = self.explorer.files] _ in
                do {
                    guard FileOperations.isCurrent(target) else { throw OperationError.changed(url) }
                    return OperationResult(completed: [try files.renameItem(url, name: name)])
                } catch { return OperationResult(errors: [error]) }
            }
        }
    }
    var textEditor: NSTextView? {
        guard let text = window?.firstResponder as? NSTextView else { return nil }
        return text
    }
    var isEditingText: Bool { textEditor != nil }

    private var propertiesSelection: [URL] {
        if window?.firstResponder === tree, tree.selectedRow >= 0,
           let node = tree.item(atRow: tree.selectedRow) as? TreeNode,
           node.kind != .missing, let url = node.url { return [url] }
        return window?.firstResponder === table ? selected : []
    }

    private func showProperties(_ urls: [URL]) {
        guard !urls.isEmpty, window?.isVisible == true else { return }
        propertiesPanel?.close()
        let panel = FilePropertiesPanel(urls: urls)
        propertiesPanel = panel
        panel.start(permits: { [explorer] in explorer.permits($0) }, beforeRead: testingPropertiesRead ?? { _ in })
    }

    func focusPath() {
        crumbs.isHidden = true
        path.isHidden = false
        path.stringValue = FinderTrash.contains(tab.location) ? FinderTrash.address(tab.location) : tab.location.path
        window?.makeFirstResponder(path)
        (path.currentEditor() as? NSTextView)?.allowsUndo = true
        path.currentEditor()?.selectAll(nil)
    }

    @objc func commitPath() {
        let value = path.stringValue
        if value == "Корзина" { navigate(FinderTrash.root); return }
        if FinderTrash.contains(tab.location), value == FinderTrash.address(tab.location) { displayLocation(); return }
        let expanded = (value as NSString).expandingTildeInPath
        let requested = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) :
            tab.location.appendingPathComponent(expanded)
        navigate(requested)
    }

    private struct TextClipboardEdit {
        let before: String
        let after: String
        let beforeSelection: NSRange
        let afterSelection: NSRange
        var undone = false
    }

    private func replayClipboardEdit(in editor: NSTextView, redo: Bool) -> Bool {
        guard var edit = clipboardEdit, edit.undone == redo,
              editor.string == (redo ? edit.before : edit.after) else { return false }
        editingClipboard = true
        editor.string = redo ? edit.after : edit.before
        editor.setSelectedRange(redo ? edit.afterSelection : edit.beforeSelection)
        editor.didChangeText()
        edit.undone.toggle()
        clipboardEdit = edit
        editingClipboard = false
        return true
    }

    func controlTextDidBeginEditing(_ notification: Notification) {
        if !editingClipboard { clipboardEdit = nil }
        (notification.userInfo?["NSFieldEditor"] as? NSTextView)?.allowsUndo = true
        textEditor?.allowsUndo = true
    }

    func controlTextDidEndEditing(_ notification: Notification) { clipboardEdit = nil }

    func controlTextDidChange(_ notification: Notification) {
        if !editingClipboard { clipboardEdit = nil }
        guard notification.object as? NSSearchField === search else { return }
        tab.query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        scheduleRead(tab)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) { return handleEscape() }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if control === path { commitPath(); return true }
            if control === search {
                tab.query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                read(tab)
                window?.makeFirstResponder(table)
                return true
            }
            if control === renameField { commitRename(); return true }
        }
        return false
    }

    func handleEscape() -> Bool {
        if let panel = QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared() : nil, panel.isVisible {
            panel.orderOut(nil)
            window?.makeFirstResponder(table)
            return true
        }
        if renameField != nil { cancelRename(); return true }
        if !path.isHidden {
            path.isHidden = true
            crumbs.isHidden = false
            window?.makeFirstResponder(table)
            return true
        }
        if search.currentEditor() != nil || !tab.query.isEmpty {
            search.stringValue = ""
            tab.query = ""
            read(tab)
            window?.makeFirstResponder(table)
            return true
        }
        if !explorer.pendingCut.isEmpty { explorer.clearCut(); return true }
        return false
    }

    private func renameSelection() {
        guard let url = selected.first, let index = table.selectedRowIndexes.first,
              let cell = table.view(atColumn: 0, row: index, makeIfNecessary: true) else { return }
        let field = NSTextField(string: url.lastPathComponent)
        field.delegate = self
        field.target = self
        field.action = #selector(commitRename)
        field.setAccessibilityIdentifier("rename")
        field.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(field)
        NSLayoutConstraint.activate([field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 19),
                                     field.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
                                     field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        renameField = field
        renameURL = url
        window?.makeFirstResponder(field)
        if let editor = field.currentEditor() as? NSTextView {
            editor.allowsUndo = true
            let name = url.lastPathComponent
            let base = tab.items[index].folder || url.pathExtension.isEmpty ? name : (name as NSString).deletingPathExtension
            editor.setSelectedRange(NSRange(location: 0, length: (base as NSString).length))
        }
    }

    @objc private func commitRename() {
        guard let url = renameURL, let name = renameField?.stringValue else { return }
        cancelRename()
        explorer.run(in: self, initial: "Переименование…") { [files = explorer.files] _ in
            do { return OperationResult(completed: [try files.renameItem(url, name: name)]) }
            catch { return OperationResult(errors: [error]) }
        }
    }

    private func cancelRename() {
        guard let field = renameField else { return }
        renameField = nil
        renameURL = nil
        window?.makeFirstResponder(table)
        field.removeFromSuperview()
        if refreshAfterRename { applyTable(restoreScroll: false) }
    }

    var hasDeletionFocus: Bool { window?.firstResponder === tree || window?.firstResponder === table }

    private func protectedDeletionPath(_ url: URL) -> Bool {
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath()
        let name = url.lastPathComponent
        let path = parent.appendingPathComponent(name).standardizedFileURL.path
        let grants = explorer.testRoot.map { [$0] } ?? explorer.access.locations
        let isGrant = grants.contains {
            let root = $0.resolvingSymlinksInPath().standardizedFileURL.path
            return root == path || root.hasPrefix(path == "/" ? "/" : path + "/")
        }
        let metadata = try? url.resourceValues(forKeys: [.isVolumeKey, .isSymbolicLinkKey])
        return isGrant || name.hasPrefix(".Проводник-") || path == "/"
            || (metadata?.isVolume == true && metadata?.isSymbolicLink != true)
    }

    private var deletionSelection: [URL] {
        if window?.firstResponder === tree {
            guard tree.selectedRow >= 0, let node = tree.item(atRow: tree.selectedRow) as? TreeNode,
                  node.kind == .folder, let url = node.url else { return [] }
            return [url]
        }
        return selected
    }

    private func canDelete(_ urls: [URL]) -> Bool {
        !explorer.busy && window?.attachedSheet == nil && !urls.isEmpty
            && urls.allSatisfy { explorer.permits($0.deletingLastPathComponent()) && !protectedDeletionPath($0) }
    }

    private func deleteSelection(permanently: Bool) {
        let urls = deletionSelection
        guard !isEditingText, canDelete(urls) else { return }
        do { deleteItems(try urls.map(FileOperations.deletionTarget), permanently: permanently) }
        catch { showError(error) }
    }

    private func deleteItems(_ targets: [DeletionTarget], permanently: Bool) {
        let urls = targets.map(\.url)
        guard canDelete(urls) else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = permanently ? "Удалить окончательно?" : "Переместить в Корзину?"
        if !permanently {
            alert.informativeText = "Будет перемещено объектов: \(urls.count)."
            if let first = urls.first, urls.count == 1 { alert.informativeText += "\n«\(first.lastPathComponent)»" }
            else { alert.accessoryView = scrollableText(urls.map(\.path).joined(separator: "\n")) }
        } else if let first = urls.first, urls.count == 1 {
            alert.informativeText = "«\(first.lastPathComponent)» будет удалён с диска. Это действие нельзя отменить."
        } else {
            alert.informativeText = "Будет удалено объектов: \(urls.count). Это действие нельзя отменить."
            alert.accessoryView = scrollableText(urls.map(\.path).joined(separator: "\n"))
        }
        let cancel = alert.addButton(withTitle: "Отмена")
        let delete = alert.addButton(withTitle: permanently ? "Удалить окончательно" : "Переместить")
        delete.keyEquivalent = ""
        delete.hasDestructiveAction = true
        cancel.keyEquivalent = "\r"
        alert.window.defaultButtonCell = cancel.cell as? NSButtonCell
        deleteCancelButton = cancel
        showAlert(alert) { [weak self] response in
            guard let self else { return }
            self.deleteCancelButton = nil
            guard response == .alertSecondButtonReturn,
                  self.explorer.windows.contains(where: { $0 === self }) else { return }
            self.runDeletion(targets, permanently: permanently)
        }
    }

    func cancelDeletionOnKey(_ event: NSEvent) -> Bool {
        guard [36, 53, 76].contains(event.keyCode), let cancel = deleteCancelButton else { return false }
        cancel.performClick(nil)
        return true
    }

    private func scrollableText(_ text: String) -> NSScrollView {
        let view = NSTextView()
        view.string = text
        view.isEditable = false
        view.isSelectable = true
        view.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        view.isVerticallyResizable = true
        view.textContainer?.widthTracksTextView = true
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 114))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        view.frame = scroll.contentView.bounds
        view.autoresizingMask = [.width]
        scroll.documentView = view
        return scroll
    }

    private func runDeletion(_ targets: [DeletionTarget], permanently: Bool) {
        guard !explorer.busy else { return }
        explorer.run(in: self, initial: permanently ? "Удаление…" : "Перемещение в Корзину…") { [explorer] token in
            if permanently {
                return explorer.files.deletePermanently(targets, token: token, permitsParent: explorer.permits)
            }
            return explorer.files.trash(targets, token: token, permitsParent: explorer.permits)
        }
    }

    func relocateDeletedTabs(_ directories: [URL]) {
        guard !directories.isEmpty else { return }
        var movedActive = false
        for subject in tabs where subject.location.isFileURL {
            let path = subject.location.path
            let original = directories.first { path == $0.path || path.hasPrefix($0.path + "/") }
            guard let original, !availableDirectory(subject.location) else { continue }
            var parent = original.deletingLastPathComponent()
            while !availableDirectory(parent), parent.path != "/" { parent.deleteLastPathComponent() }
            guard availableDirectory(parent) else { continue }
            subject.visit(parent)
            movedActive = movedActive || subject === tab
        }
        if movedActive {
            rebuildTree()
            displayLocation()
        }
        renderTabs()
        persist()
    }

    private func copyPaths(_ urls: [URL]) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
        explorer.clearCut()
    }

    private func saveFavorites() {
        explorer.defaults.set(explorer.favorites.map(\.path), forKey: "favorites")
        explorer.windows.forEach { $0.rebuildTree() }
    }

    func enabled(_ command: Command, ignoreEditor: Bool = false) -> Bool {
        if !ignoreEditor, let editor = textEditor {
            if command == .undo {
                return clipboardEdit.map { !$0.undone && editor.string == $0.after } == true || editor.undoManager?.canUndo == true
            }
            if command == .redo {
                return clipboardEdit.map { $0.undone && editor.string == $0.before } == true || editor.undoManager?.canRedo == true
            }
            if command == .copy || command == .cut { return editor.selectedRange().length > 0 }
            if command == .selectAll { return !editor.string.isEmpty }
            if command == .paste { return NSPasteboard.general.string(forType: .string) != nil }
            if command == .trash || command == .delete { return false }
        }
        if FinderTrash.contains(tab.location) {
            switch command {
            case .open: return selected.count == 1 && tab.items.contains { $0.url == selected.first && $0.folder }
            case .up: return tab.location != FinderTrash.root
            case .openInNewTab, .newFolder, .newFile, .paste, .movePaste, .pin, .duplicate,
                 .rename, .copy, .cut, .copyPath, .quickLook, .properties, .createZIP, .addToZIP,
                 .extractZIP, .groupInFolder, .openWith, .share, .revealLocation: return false
            default: break
            }
        }
        switch command {
        case .back: return tab.cursor > 0
        case .forward: return tab.cursor + 1 < tab.history.count
        case .up: return explorer.permits(tab.location.deletingLastPathComponent())
            && tab.location.path != tab.location.deletingLastPathComponent().path
        case .rename: return !explorer.busy && selected.count == 1
        case .copy, .cut, .open, .quickLook, .copyPath: return !selected.isEmpty
        case .paste: return !explorer.busy && explorer.permits(tab.location) && (!explorer.pendingCut.isEmpty || !explorer.clipboardURLs.isEmpty)
        case .movePaste: return !explorer.busy && explorer.permits(tab.location) && !explorer.clipboardURLs.isEmpty
        case .newFolder, .newFile: return !explorer.busy && explorer.permits(tab.location)
        case .duplicate: return !explorer.busy && !selected.isEmpty
        case .trash, .delete: return canDelete(deletionSelection)
        case .openInNewTab: return selectedFolder != nil
        case .pasteIntoFolder: return false
        case .revealLocation: return isEditingText == false && revealableLocation != nil
        case .groupInFolder: return !isEditingText && !explorer.busy && groupSelection != nil
        case .openWith: return !openWithSelection.isEmpty
        case .share: return !shareTargets(propertiesSelection).isEmpty
        case .createZIP: return !zipCreationSelection.isEmpty
        case .addToZIP: return !zipSelection.isEmpty
        case .extractZIP: return !isEditingText && window?.firstResponder === table && extractionSelection != nil
        case .properties: return !propertiesSelection.isEmpty
        case .unpin: return false
        case .undo: return !explorer.busy && explorer.undoAvailable
        case .redo: return !explorer.busy && explorer.redoAvailable
        case .selectAll: return !tab.items.isEmpty
        case .deselect: return !selected.isEmpty
        case .nextTab, .prevTab: return tabs.count > 1
        case .pin: return explorer.permits(tab.location)
        default: return true
        }
    }

    func perform(_ command: Command) {
        if let editor = textEditor {
            if let action = command.textAction {
                if command == .cut || command == .paste {
                    let before = editor.string
                    let selection = editor.selectedRange()
                    editor.breakUndoCoalescing()
                    editingClipboard = true
                    NSApp.sendAction(action, to: editor, from: nil)
                    editingClipboard = false
                    editor.breakUndoCoalescing()
                    if before != editor.string {
                        clipboardEdit = TextClipboardEdit(before: before, after: editor.string,
                                                          beforeSelection: selection, afterSelection: editor.selectedRange())
                    }
                } else {
                    NSApp.sendAction(action, to: editor, from: nil)
                }
                return
            }
            if command == .undo || command == .redo {
                let redo = command == .redo
                if !replayClipboardEdit(in: editor, redo: redo) {
                    if redo { editor.undoManager?.redo() } else { editor.undoManager?.undo() }
                }
                return
            }
        }
        switch command {
        case .choose: chooseAccess()
        case .newWindow: explorer.makeWindow(locations: [tab.location])
        case .newTab:
            tabs.append(BrowserTab(tab.location))
            renderTabs()
            activateTab(tabs.count - 1)
        case .close: closeTab(active)
        case .quit: if let quit = explorer.quitForTest { quit() } else { NSApp.terminate(nil) }
        case .open: openSelection()
        case .openInNewTab: if let url = selectedFolder { openBackgroundTab(url) }
        case .pasteIntoFolder: break
        case .revealLocation: if let url = revealableLocation { revealLocation(url, from: tab) }
        case .groupInFolder:
            if let groupSelection { promptForGroup(in: groupSelection.parent, selection: groupSelection.items) }
        case .openWith:
            let files = openWithSelection
            if !files.isEmpty { chooseApplication(for: files) }
        case .share:
            if let menu = shareMenuItem().submenu, let view = window?.firstResponder as? NSView {
                menu.popUp(positioning: nil, at: NSPoint(x: view.visibleRect.midX, y: view.visibleRect.midY), in: view)
            }
        case .configureShare: configureSharing()
        case .createZIP:
            createArchive(for: zipCreationSelection, in: tab.location.resolvingSymlinksInPath().standardizedFileURL, sourceTab: tab)
        case .addToZIP: chooseArchive(for: zipSelection, startingAt: tab.location)
        case .extractZIP: if enabled(.extractZIP), let archive = extractionSelection { promptForExtraction(archive) }
        case .properties: showProperties(propertiesSelection)
        case .rename: renameSelection()
        case .newFolder: createItem(folder: true)
        case .newFile: createItem(folder: false)
        case .trash, .delete: deleteSelection(permanently: command == .delete)
        case .copy: explorer.writeClipboard(selected, cut: false)
        case .cut: explorer.writeClipboard(selected, cut: true)
        case .paste:
            if explorer.pendingCut.isEmpty { transfer(explorer.clipboardURLs, to: tab.location, mode: .copy) }
            else { transfer(explorer.pendingCut, to: tab.location, mode: .move, clearCut: true) }
        case .movePaste: transfer(explorer.clipboardURLs, to: tab.location, mode: .move)
        case .copyPath: copyPaths(selected)
        case .duplicate: transfer(selected, to: tab.location, mode: .duplicate)
        case .undo: history(redo: false)
        case .redo: history(redo: true)
        case .selectAll: table.selectAll(nil)
        case .deselect: table.deselectAll(nil)
        case .back: if tab.historyStep(-1) { displayLocation(); renderTabs(); persist() }
        case .forward: if tab.historyStep(1) { displayLocation(); renderTabs(); persist() }
        case .up:
            let child = tab.location
            navigate(FinderTrash.contains(child) ? FinderTrash.parent(of: child) : child.deletingLastPathComponent(), selecting: child)
        case .address: focusPath()
        case .search:
            window?.makeFirstResponder(search)
            (search.currentEditor() as? NSTextView)?.allowsUndo = true
            search.currentEditor()?.selectAll(nil)
        case .refresh: rebuildTree(); refreshTabs()
        case .hidden:
            explorer.hidden.toggle()
            explorer.defaults.set(explorer.hidden, forKey: "hidden")
            explorer.windows.forEach { $0.rebuildTree(); $0.refreshTabs() }
        case .pin:
            if explorer.favorites.contains(tab.location) { explorer.favorites.removeAll { $0 == tab.location } }
            else { explorer.favorites.append(tab.location) }
            saveFavorites()
        case .unpin: break
        case .quickLook: preview()
        case .nextTab: activateTab((active + 1) % tabs.count)
        case .prevTab: activateTab((active + tabs.count - 1) % tabs.count)
        }
    }

    @objc func openSelection() {
        guard let first = selected.first else { return }
        if let entry = tab.items.first(where: { $0.url == first }), entry.folder { navigate(first); return }
        guard first.isFileURL else { return }
        var isDirectory: ObjCBool = false
        if first.resolvingSymlinksInPath() != first,
           FileManager.default.fileExists(atPath: first.resolvingSymlinksInPath().path, isDirectory: &isDirectory),
           isDirectory.boolValue { navigate(first); return }
        for item in selected where explorer.permits(item) {
            // Launch application bundles directly, never as documents passed to themselves.
            guard item.pathExtension.lowercased() != "app",
                  let application = explorer.documentApplications.defaultApplication(item) else {
                NSWorkspace.shared.open(item)
                continue
            }
            guard !DocumentApplications.isProvodnik(application) else {
                showError(OpenWithError.ownApplication)
                return
            }
            openExternally([item], with: application)
        }
    }

    private func preview() {
        guard !selected.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible { panel.orderOut(nil); return }
        previewURLs = selected
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { !selected.isEmpty }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewURLs.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        guard previewURLs.indices.contains(index) else { return nil }
        return previewURLs[index] as NSURL
    }
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        if event.type == .keyDown && (event.keyCode == 53 || event.keyCode == 49) {
            panel.orderOut(nil)
            window?.makeKeyAndOrderFront(nil)
            window?.makeFirstResponder(table)
            return true
        }
        return false
    }

    private func createItem(folder: Bool) {
        let location = tab.location
        let alert = NSAlert()
        alert.messageText = folder ? "Новая папка" : "Новый пустой файл"
        let field = NSTextField(string: folder ? "Новая папка" : "Новый файл.txt")
        field.frame.size = NSSize(width: 292, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Создать")
        alert.addButton(withTitle: "Отмена")
        showAlert(alert) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            let name = field.stringValue
            self.explorer.run(in: self, initial: "Создание…") { _ in
                do {
                    try FileOperations.validate(name, at: location)
                    let url = location.appendingPathComponent(name)
                    try self.explorer.files.newItem(at: url, directory: folder)
                    return OperationResult(completed: [url])
                } catch { return OperationResult(errors: [error]) }
            }
        }
    }
}

extension BrowserWindow {
    func showAlert(_ alert: NSAlert, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        if let testingAlert { completion(testingAlert(alert)); return }
        guard let window else { return }
        alert.beginSheetModal(for: window, completionHandler: completion)
    }

    func showError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Не удалось завершить действие"
        alert.informativeText = describe(error)
        alert.addButton(withTitle: "OK")
        showAlert(alert) { _ in }
    }

    private func describe(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSPOSIXErrorDomain {
            switch Int32(ns.code) {
            case EACCES, EPERM: return "Нет разрешения на доступ. \(ns.userInfo[NSFilePathErrorKey] ?? "")"
            case ENOSPC: return "На диске недостаточно места. \(ns.userInfo[NSFilePathErrorKey] ?? "")"
            case EIO, ENXIO, ENODEV: return "Том или файл недоступен. \(ns.userInfo[NSFilePathErrorKey] ?? "")"
            default: break
            }
        }
        return error.localizedDescription
    }

    func setProgress(label: String) { notice.stringValue = label; stopButton.isHidden = false; updateControls() }
    @objc private func stopOperation() { explorer.token?.stop(); notice.stringValue = "Остановка…" }

    func finish(_ result: OperationResult) {
        stopButton.isHidden = true
        if result.selectCompleted, !result.isDeletion, !result.completed.isEmpty, finishSelection == nil {
            finishSelection = (tab, Set(result.completed.map(selectionKey)))
        }
        let state = "Готово: \(result.completed.count)   ·   Пропущено: \(result.skipped.count)"
        notice.stringValue = result.stopped ? "Остановлено. " + state :
            result.errors.isEmpty ? (result.completed.isEmpty && result.skipped.isEmpty ? "" : state) : state + "   ·   Ошибка"
        updateControls()
        if result.isDeletion, !result.errors.isEmpty {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Удаление завершено с ошибками"
            alert.informativeText = "Обработано полностью: \(result.completed.count). Ошибок: \(result.errors.count)."
            alert.accessoryView = scrollableText(result.errors.map(describe).joined(separator: "\n\n"))
            alert.addButton(withTitle: "OK")
            showAlert(alert) { _ in }
        } else if let first = result.errors.first { showError(first) }
        testingResult?(result)
    }

    private func history(redo: Bool, skip: Bool = false) {
        explorer.run(in: self, initial: redo ? "Повтор…" : "Отмена…") { [weak self, files = explorer.files] _ in
            do {
                let parents = files.historyDirectories(redo: redo)
                let changed = try files.changeHistory(redo: redo, skipConflicts: skip)
                return OperationResult(changedDirectories: changed ? parents : [])
            } catch let error as OperationError {
                switch error {
                case .collision, .changed:
                    DispatchQueue.main.async { self?.historyConflict(error, redo: redo) }
                    return OperationResult()
                default: return OperationResult(errors: [error])
                }
            } catch { return OperationResult(errors: [error]) }
        }
    }

    private func historyConflict(_ error: Error, redo: Bool) {
        let alert = NSAlert()
        alert.messageText = "Файлы изменились вне «Проводника»"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "Отменить попытку")
        alert.addButton(withTitle: "Пропустить конфликт")
        showAlert(alert) { [weak self] response in
            if response == .alertSecondButtonReturn {
                DispatchQueue.main.async { self?.history(redo: redo, skip: true) }
            }
        }
    }

    func transfer(_ urls: [URL], to directory: URL, mode: Transfer, clearCut: Bool = false,
                  selectCompleted: Bool = true) {
        guard explorer.permits(directory), !urls.isEmpty else { return }
        let chosenTab = tab
        let clipboardVersion = NSPasteboard.general.changeCount
        let permitted = urls.filter { url in
            // Validate the source directory grant for a link so the link itself can be moved or copied.
            explorer.permits(url.deletingLastPathComponent()) || mode == .copy || mode == .move
        }
        guard !permitted.isEmpty else { return }
        explorer.run(in: self, initial: "Подготовка…") { [weak self, files = explorer.files] token in
            var result = files.transfer(permitted, into: directory, mode: mode, token: token,
                                        onProgress: { position, count, item in
                DispatchQueue.main.async { self?.notice.stringValue = "\(position + 1) из \(count) · \(item.lastPathComponent)" }
            }, conflict: { conflict in
                self?.waitForConflict(conflict) ?? .stop
            })
            result.selectCompleted = selectCompleted
            let finished = result
            DispatchQueue.main.async {
                if clearCut, !finished.stopped, finished.errors.isEmpty,
                   NSPasteboard.general.changeCount == clipboardVersion { self?.explorer.clearCut() }
                if selectCompleted, !finished.completed.isEmpty, let self {
                    self.finishSelection = (chosenTab, Set(finished.completed.map(self.selectionKey)))
                }
            }
            return result
        }
    }

    private func waitForConflict(_ collision: FileConflict, archive: URL? = nil) -> ConflictChoice {
        let signal = DispatchSemaphore(value: 0)
        let choice = ConflictResponse()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window?.isVisible == true || self.testingAlert != nil else {
                choice.value = .stop
                signal.signal()
                return
            }
            let finish: (ConflictChoice) -> Void = {
                choice.value = $0
                signal.signal()
            }
            if let archive { self.askArchiveConflict(collision, in: archive, completion: finish) }
            else { self.askConflict(collision, completion: finish) }
        }
        signal.wait()
        return choice.value
    }

    private func askArchiveConflict(_ collision: FileConflict, in archive: URL, completion: @escaping (ConflictChoice) -> Void) {
        let alert = NSAlert()
        alert.messageText = "В ZIP уже есть «\(collision.existing.lastPathComponent)»"
        alert.informativeText = "Архив «\(archive.lastPathComponent)»\nИмя второй версии: \(collision.alternative.lastPathComponent)"
        alert.addButton(withTitle: "Сохранить оба")
        alert.addButton(withTitle: "Пропустить")
        alert.addButton(withTitle: "Отмена").keyEquivalent = "\u{1b}"
        showAlert(alert) { response in
            switch response {
            case .alertFirstButtonReturn: completion(.keepBoth)
            case .alertSecondButtonReturn: completion(.skip)
            default: completion(.stop)
            }
        }
    }

    private func askConflict(_ collision: FileConflict, completion: @escaping (ConflictChoice) -> Void) {
        let alert = NSAlert()
        let name = collision.existing.lastPathComponent
        alert.messageText = "В папке назначения уже есть «\(name)»"
        let incoming = Entry(collision.incoming)
        let existing = Entry(collision.existing)
        func detail(_ entry: Entry) -> String {
            let size = entry.folder ? "Папка" : "\(entry.size) байт"
            return "\(size) · \(entry.date.map { dates.string(from: $0) } ?? "—")"
        }
        alert.informativeText = "Входящий объект: \(detail(incoming))\n"
            + "В папке назначения: \(detail(existing))\n\n"
            + "Имя второй версии: \(collision.alternative.lastPathComponent)"
        let options: [(String, ConflictChoice)] = (collision.canMerge ? [("Объединить", .merge)] : []) +
            [("Сохранить оба", .keepBoth), ("Пропустить", .skip), ("Заменить", .replace), ("Остановить", .stop)]
        for (name, _) in options { alert.addButton(withTitle: name) }
        alert.buttons.last?.keyEquivalent = "\u{1b}"
        showAlert(alert) { result in
            let index = result.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            completion(options.indices.contains(index) ? options[index].1 : .stop)
        }
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard tab.items.indices.contains(row), tab.items[row].url.isFileURL else { return nil }
        return tab.items[row].url as NSURL
    }

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        guard let node = item as? TreeNode, node.kind == .folder, let url = node.url,
              availableDirectory(url), !protectedDeletionPath(url), !explorer.busy else { return nil }
        return url as NSURL
    }

    func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession,
                     willBeginAt screenPoint: NSPoint, forItems draggedItems: [Any]) {
        tree.startedDrag = true
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession,
                   endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        tree.hover(on: nil)
        clearDragNotice()
    }

    func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession,
                     endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        tree.hover(on: nil)
        clearDragNotice()
    }

    private func dropURLs(_ sender: NSDraggingInfo) -> [URL] {
        sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    private func folderDrop(_ sender: NSDraggingInfo, target: URL)
        -> (urls: [URL], mode: Transfer, operation: NSDragOperation)? {
        guard target.isFileURL, !explorer.busy, availableDirectory(target), FileManager.default.isWritableFile(atPath: target.path) else {
            return nil
        }
        let urls = dropURLs(sender)
        let destination = target.resolvingSymlinksInPath().standardizedFileURL.path
        guard let first = urls.first, urls.allSatisfy({ url in
            guard FileOperations.exists(url) else { return false }
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values?.isDirectory == true, values?.isSymbolicLink != true else { return true }
            let source = url.resolvingSymlinksInPath().standardizedFileURL.path
            return destination != source && !destination.hasPrefix(source == "/" ? "/" : source + "/")
        }) else { return nil }

        let modifiers = testingDragModifiers ?? NSEvent.modifierFlags
        let copy = modifiers.contains(.option)
        let move = modifiers.contains(.command)
        let link = modifiers.contains(.control)
        let volumeSource = urls.first { !FileOperations.sameVolume($0, target) } ?? first
        var mode = FileOperations.dropMode(source: volumeSource, target: target, copy: copy, move: move, link: link)
        let sourceMask = sender.draggingSourceOperationMask
        // A copy-only sender can still be dropped on a same-volume folder.
        if mode == .move, !move, !sourceMask.contains(.move), sourceMask.contains(.copy) { mode = .copy }
        let operation: NSDragOperation = switch mode {
        case .copy, .duplicate: .copy
        case .move: .move
        case .link: .link
        }
        guard sourceMask.contains(operation) else { return nil }
        if mode == .move, urls.contains(where: {
            $0.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path == destination
        }) { return nil }
        return (urls, mode, operation)
    }

    private func showDragNotice(_ message: String, on surface: NSView) {
        let previous = notice.stringValue
        let original = dragNotice.flatMap { $0.displayed == previous ? $0.previous : nil } ?? previous
        dragNotice = (original, message)
        dragNoticeSurface = surface
        notice.stringValue = message
    }

    private func clearDragNotice(on surface: NSView? = nil) {
        guard let dragNotice, surface == nil || dragNoticeSurface === surface else { return }
        if notice.stringValue == dragNotice.displayed { notice.stringValue = dragNotice.previous }
        self.dragNotice = nil
        dragNoticeSurface = nil
    }

    private func dragFeedback(_ sender: NSDraggingInfo, target: URL, on surface: NSView) -> NSDragOperation {
        guard let drop = folderDrop(sender, target: target) else {
            clearDragNotice(on: surface)
            return []
        }
        let title = switch drop.mode {
        case .copy, .duplicate: "Копировать"
        case .move: "Переместить"
        case .link: "Создать ссылку"
        }
        showDragNotice("\(title) → \(target.lastPathComponent)", on: surface)
        return drop.operation
    }

    private func acceptDrop(_ sender: NSDraggingInfo, at target: URL) -> Bool {
        guard let drop = folderDrop(sender, target: target) else { return false }
        transfer(drop.urls, to: target, mode: drop.mode)
        return true
    }

    private func tableDestination(_ row: Int, operation: NSTableView.DropOperation) -> URL {
        if operation == .on, tab.items.indices.contains(row), tab.items[row].folder { return tab.items[row].url }
        return tab.location
    }

    private func archiveDropDestination(_ row: Int, operation: NSTableView.DropOperation) -> URL? {
        guard operation == .on, tab.items.indices.contains(row) else { return nil }
        let entry = tab.items[row]
        return !entry.folder && entry.url.pathExtension.lowercased() == "zip" ? entry.url : nil
    }

    private func archiveDropSources(_ info: NSDraggingInfo, target: URL) -> [DeletionTarget] {
        guard !explorer.busy, info.draggingSourceOperationMask.contains(.copy), explorer.permits(target),
              (try? target.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])).map({
                  $0.isRegularFile == true && $0.isSymbolicLink != true
              }) == true,
              FileManager.default.isWritableFile(atPath: target.path) else { return [] }
        let sources = dropURLs(info)
        let targetPath = target.resolvingSymlinksInPath().standardizedFileURL.path
        guard !sources.isEmpty, sources.allSatisfy({ source in
            let path = source.resolvingSymlinksInPath().standardizedFileURL.path
            return path != targetPath && !targetPath.hasPrefix(path + "/") && explorer.permits(source)
        }) else { return [] }
        return (try? sources.map(FileOperations.deletionTarget)) ?? []
    }

    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo,
                   proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        if let archive = archiveDropDestination(row, operation: operation) {
            guard !archiveDropSources(info, target: archive).isEmpty else {
                clearDragNotice(on: tableView)
                return []
            }
            showDragNotice("Добавить в ZIP → \(archive.lastPathComponent)", on: tableView)
            return .copy
        }
        if operation != .on || !tab.items.indices.contains(row) || !tab.items[row].folder {
            tableView.setDropRow(-1, dropOperation: .on)
        }
        return dragFeedback(info, target: tableDestination(row, operation: operation), on: tableView)
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo,
                   row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        defer { clearDragNotice(on: tableView) }
        if let archive = archiveDropDestination(row, operation: dropOperation) {
            let sources = archiveDropSources(info, target: archive)
            guard !sources.isEmpty else { return false }
            appendToArchive(for: sources, at: archive)
            return true
        }
        return acceptDrop(info, at: tableDestination(row, operation: dropOperation))
    }

    private func treeDropNode(_ outlineView: NSOutlineView, at info: any NSDraggingInfo) -> TreeNode? {
        guard outlineView.window === info.draggingDestinationWindow else { return nil }
        let point = outlineView.convert(info.draggingLocation, from: nil)
        guard outlineView.visibleRect.contains(point) else { return nil }
        let row = outlineView.row(at: point)
        guard row >= 0, let node = outlineView.item(atRow: row) as? TreeNode, node.kind != .missing else { return nil }
        return node
    }

    private func trashDropOperation(_ info: NSDraggingInfo) -> NSDragOperation {
        let mask = info.draggingSourceOperationMask
        guard mask.contains(.move) || mask.contains(.delete), canDelete(dropURLs(info)) else { return [] }
        return mask.contains(.move) ? .move : .delete
    }

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo,
                     proposedItem _: Any?, proposedChildIndex _: Int) -> NSDragOperation {
        // AppKit can propose inserting a child under the parent when the pointer is near a row edge.
        // File transfers always target the folder row under the pointer.
        let proposed = treeDropNode(outlineView, at: info)
        if let node = proposed, node.kind == .trash {
            tree.hover(on: nil)
            let operation = trashDropOperation(info)
            if operation.isEmpty { clearDragNotice(on: outlineView) }
            else {
                showDragNotice("Переместить в Корзину", on: outlineView)
                outlineView.setDropItem(node, dropChildIndex: NSOutlineViewDropOnItemIndex)
            }
            return operation
        }
        guard let node = proposed, let target = node.url else {
            tree.hover(on: nil)
            clearDragNotice(on: outlineView)
            return []
        }
        let operation = dragFeedback(info, target: target, on: outlineView)
        tree.hover(on: operation.isEmpty ? nil : node)
        if !operation.isEmpty { outlineView.setDropItem(node, dropChildIndex: NSOutlineViewDropOnItemIndex) }
        return operation
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: any NSDraggingInfo,
                     item: Any?, childIndex index: Int) -> Bool {
        tree.hover(on: nil)
        defer { clearDragNotice(on: outlineView) }
        guard index == NSOutlineViewDropOnItemIndex, let approved = item as? TreeNode,
              let node = treeDropNode(outlineView, at: info), node === approved else { return false }
        if node.kind == .trash {
            guard !trashDropOperation(info).isEmpty else { return false }
            do { deleteItems(try dropURLs(info).map(FileOperations.deletionTarget), permanently: false) }
            catch { showError(error); return false }
            return true
        }
        guard let target = node.url else { return false }
        return acceptDrop(info, at: target)
    }
}

private final class ConflictResponse: @unchecked Sendable {
    var value = ConflictChoice.stop
}
