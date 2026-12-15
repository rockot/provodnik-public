import AppKit

extension Checks {
    private func settleLayout(_ controller: BrowserWindow) {
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
    }

    private func splitView() throws -> NSSplitView {
        guard let split = view.tableScroll.superview as? NSSplitView else {
            throw NSError(domain: "Missing browser split view", code: 1)
        }
        return split
    }

    private func firstRowVisible(_ controller: BrowserWindow) -> Bool {
        guard controller.table.numberOfRows > 0, let header = controller.table.headerView else { return false }
        let row = controller.table.rect(ofRow: 0)
        let visible = controller.table.visibleRect
        let windowRow = controller.table.convert(row, to: nil)
        let windowHeader = header.convert(header.bounds, to: nil)
        return row.minY >= visible.minY - 0.5 && row.maxY <= visible.maxY + 0.5
            && windowRow.maxY <= windowHeader.minY + 0.5
    }

    func checkLayout() throws {
        try wait("initial browser window") { explorer.windows.first?.window?.isVisible == true }
        let folder = root.appendingPathComponent("00 Длинная папка")
        let nested = folder.appendingPathComponent("00 Организационное совещание")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        for index in 1...80 {
            let name = String(format: "%03d Длинное имя документа.txt", index)
            try Data("\(index)".utf8).write(to: folder.appendingPathComponent(name))
            try Data("\(index)".utf8).write(to: nested.appendingPathComponent(name))
        }
        let start = explorer.makeWindow(locations: [folder])
        try wait("NAV-01 loaded") { start.tab.items.count == 81 }
        settleLayout(start)
        try expect(start.tab.items[0].folder && firstRowVisible(start), "NAV-01 whole folder row below header")
        let files = explorer.makeWindow(locations: [nested])
        try wait("NAV-01 file fixture") { files.tab.items.count == 80 }
        settleLayout(files)
        try expect(!files.tab.items[0].folder && firstRowVisible(files), "NAV-01 whole file row below header")
        files.window?.close()
        print("PASS · NAV-01 folder and file fully visible below native header at startup")

        func checkTop(_ location: URL, _ route: String) throws {
            try wait("NAV-02 \(route)") { start.tab.location.path == location.path && start.tab.loaded }
            settleLayout(start)
            try expect(firstRowVisible(start), "NAV-02 whole first row after \(route)")
        }
        start.window?.makeKeyAndOrderFront(nil)
        start.table.scrollRowToVisible(70)
        try expect(!firstRowVisible(start), "NAV-02 fixture scrolled away from top")
        start.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        try expect(app.sendAction(start.table.doubleAction!, to: start.table.target, from: start.table), "NAV-02 table double action")
        try checkTop(nested, "table double action")
        start.table.scrollRowToVisible(70)
        start.perform(.up)
        try checkTop(folder, "Up")
        start.table.scrollRowToVisible(70)
        start.perform(.back)
        try checkTop(nested, "Back")
        start.table.scrollRowToVisible(70)
        start.perform(.forward)
        try checkTop(folder, "Forward")
        start.table.scrollRowToVisible(70)
        start.focusPath()
        (start.path.currentEditor() as? NSTextView)?.string = nested.path
        key(36, "\r", window: start.window)
        try checkTop(nested, "address")
        start.table.scrollRowToVisible(70)
        guard let parentRow = (0..<start.tree.numberOfRows).first(where: {
            (start.tree.item(atRow: $0) as? TreeNode)?.url?.path == folder.path
        }), let menu = start.treeContext(parentRow), let open = menu.item(withTitle: Command.open.title) else {
            throw NSError(domain: "NAV-02 folder not available in tree", code: 1)
        }
        try expect(app.sendAction(open.action!, to: open.target, from: open), "NAV-02 tree open action")
        try checkTop(folder, "tree")
        try Data().write(to: folder.appendingPathComponent("000 Обновление.txt"))
        try wait("NAV-02 directory watcher") { start.tab.items.contains { $0.name == "000 Обновление.txt" } }
        try expect(firstRowVisible(start), "NAV-02 watcher keeps top")
        print("PASS · NAV-02 table, tree, address, Up, Back, Forward and watcher preserve visibility")

        start.table.scrollRowToVisible(62)
        let first = start.tableScroll.contentView.bounds.origin.y
        start.perform(.newTab)
        start.navigate(nested)
        try checkTop(nested, "second tab")
        start.table.scrollRowToVisible(45)
        let second = start.tableScroll.contentView.bounds.origin.y
        start.activateTab(0)
        try expect(abs(start.tableScroll.contentView.bounds.origin.y - first) < 1, "NAV-03 first tab scroll restored")
        start.activateTab(1)
        try expect(abs(start.tableScroll.contentView.bounds.origin.y - second) < 1, "NAV-03 second tab scroll restored")
        start.perform(.up)
        start.search.stringValue = "Длинное имя"
        start.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: start.search))
        try wait("NAV-03 search loaded") { start.tab.items.count == 160 }
        let wanted = start.tab.items[145].url
        start.table.selectRowIndexes(IndexSet(integer: 145), byExtendingSelection: false)
        start.perform(.revealLocation)
        try wait("NAV-03 target revealed") { start.tab.loaded && start.selected == [wanted] }
        try expect(start.table.visibleRect.contains(start.table.rect(ofRow: start.table.selectedRow)), "NAV-03 target below initial viewport visible")
        print("PASS · NAV-03 restores separate scroll positions and reveals exact lower search result")
        start.window?.close()

        let split = try splitView()
        let left = split.arrangedSubviews[0]
        let right = split.arrangedSubviews[1]
        settleLayout(view)
        func resize(_ width: CGFloat, height: CGFloat = 650) {
            view.window?.setFrame(NSRect(x: 0, y: 0, width: width, height: height), display: true)
            settleLayout(view)
        }
        func move(_ width: CGFloat) {
            split.setPosition(width, ofDividerAt: 0)
            settleLayout(view)
        }
        view.navigate(folder)
        try wait("layout fixture loaded") { view.tab.loaded }
        view.table.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
        let selected = view.selected
        let expanded = view.tab.expanded
        let initialWidth = left.frame.width
        let tableWidth = right.frame.width
        move(initialWidth + 40)
        try expect(abs(left.frame.width - initialWidth - 40) < 1 && abs(right.frame.width - tableWidth + 40) < 1,
                   "LAYOUT-01 +40 pt moves both panes")
        move(initialWidth)
        try expect(abs(left.frame.width - initialWidth) < 1 && view.selected == selected && view.tab.expanded == expanded
                    && view.tab.location.path == folder.path, "LAYOUT-01 -40 pt and stable contents")
        print("PASS · LAYOUT-01 pane geometry and selection at both divider positions")

        for width: CGFloat in [1050, 725] {
            resize(width, height: width == 725 ? 380 : 650)
            for position: CGFloat in [0, width] {
                move(position)
                try expect(left.frame.width >= 150 && right.frame.width >= 325 && left.frame.maxX < right.frame.minX
                            && abs(right.frame.maxX - split.bounds.width) < 1, "LAYOUT-02 usable limits at \(width) pt")
                view.table.scrollColumnToVisible(3)
                let last = view.table.rect(ofColumn: 3)
                try expect(last.maxX <= view.table.visibleRect.maxX + 1, "LAYOUT-02 last column reachable")
            }
        }
        let narrowMaximum = left.frame.width
        print("PASS · LAYOUT-02 neither panel collapses and last column reachable at both widths")

        resize(1050)
        move(narrowMaximum + 100)
        let preferred = left.frame.width
        for _ in 1...2 {
            resize(725, height: 380)
            try expect(abs(left.frame.width - narrowMaximum) < 1, "LAYOUT-03 narrow clamp \(left.frame.width)/\(narrowMaximum)")
            resize(1050)
            try expect(abs(left.frame.width - preferred) < 1, "LAYOUT-03 preferred width recovered \(left.frame.width)/\(preferred)")
        }
        move(355)
        resize(725)
        try expect(abs(left.frame.width - 355) < 1, "LAYOUT-03 fitting width unchanged")
        print("PASS · LAYOUT-03 fitting width unchanged and clamped width restored twice")

        resize(1050)
        try checkNameWidths(folder: folder, nested: nested, move: move, resize: resize)
        move(355)
        view.navigate(nested)
        view.perform(.newTab)
        view.activateTab(0)
        try expect(abs(left.frame.width - 355) < 1, "LAYOUT-04 width survives navigation and tab switch")
        try expect(explorer.defaults.synchronize(), "LAYOUT-04 saved isolated preferences")

        try checkColumns()
        try checkNarrowLayout(folder: folder, nested: nested, resize: resize, move: move)
        resize(1050)
        move(355)
        try expect(explorer.defaults.synchronize(), "LAYOUT-04 saved width after all gestures")
    }

    private func checkNameWidths(folder: URL, nested: URL, move: (CGFloat) -> Void,
                                 resize: (CGFloat, CGFloat) -> Void) throws {
        let tree = view.tree
        let table = view.table
        func treeRow(_ url: URL) -> Int? {
            (0..<tree.numberOfRows).first { (tree.item(atRow: $0) as? TreeNode)?.url?.path == url.path }
        }
        move(170)
        try wait("LAYOUT-07 parent in tree") { treeRow(folder) != nil }
        tree.expandItem(tree.item(atRow: treeRow(folder)!))
        try wait("LAYOUT-07 expanded branch") { treeRow(nested) != nil }
        let row = treeRow(nested)!
        tree.scrollRowToVisible(row)
        settleLayout(view)

        var failures: [String] = []
        @discardableResult
        func checkName(_ list: NSTableView, _ index: Int, _ name: String, fits: Bool) throws -> CGFloat {
            guard let cell = list.view(atColumn: 0, row: index, makeIfNecessary: false),
                  let label = cell.subviews.compactMap({ $0 as? NSTextField }).first,
                  let font = label.font else { throw NSError(domain: "Missing name field for \(name)", code: 1) }
            let reference = NSTextField(labelWithString: name)
            reference.font = font
            let required = reference.fittingSize.width
            let frame = label.convert(label.bounds, to: cell)
            let available = cell.bounds.maxX - frame.minX
            let measurement = "\(name) · field \(frame.width), available \(available), full name \(required)"
            print(measurement)
            try expect(label.stringValue == name && label.lineBreakMode == .byTruncatingMiddle,
                       "Keep the original name and truncate the middle on overflow")
            if (frame.width >= required) != fits || abs(frame.width - available) > 2 {
                failures.append(measurement)
            }
            return required - available
        }
        try checkName(tree, row, nested.lastPathComponent, fits: false)
        move(440)
        try checkName(tree, row, nested.lastPathComponent, fits: true)

        let column = table.tableColumns[0]
        let original = column.width
        column.width = column.minWidth
        table.scrollColumnToVisible(0)
        table.scrollRowToVisible(0)
        let file = "001 Длинное имя документа.txt"
        try select([file])
        settleLayout(view)
        let selected = view.selected
        let shortfall = try checkName(table, 0, nested.lastPathComponent, fits: false)
        try checkName(table, table.selectedRow, file, fits: false)
        column.width += ceil(shortfall) + 2
        settleLayout(view)
        try checkName(table, 0, nested.lastPathComponent, fits: true)
        column.width = 380
        settleLayout(view)
        try checkName(table, 0, nested.lastPathComponent, fits: true)
        try checkName(table, table.selectedRow, file, fits: true)
        column.width = original
        move(215)
        resize(725, 540)
        try checkName(table, table.selectedRow, file, fits: false)
        resize(1050, 650)
        try checkName(table, table.selectedRow, file, fits: true)
        try expect(view.selected == selected && view.tab.location.path == folder.path, "LAYOUT-09 selection and path")
        try expect(failures.isEmpty, "LAYOUT-07–09 incorrect field widths\n" + failures.joined(separator: "\n"))
        print("PASS · LAYOUT-07–09 names follow the sidebar, name column and window widths")
    }

    func checkLayoutResume() throws {
        try wait("resumed layout window") { explorer.windows.first?.window?.isVisible == true }
        let split = try splitView()
        settleLayout(view)
        let actual = split.arrangedSubviews[0].frame.width
        try expect(abs(actual - 355) < 1, "LAYOUT-04 restore 355 pt in a new process, actual \(actual)")
        print("PASS · LAYOUT-04 split width restored after process restart")
    }

    private func checkColumns() throws {
        let table = view.table
        let sorting = table.sortDescriptors.map(\.key)
        for (index, column) in table.tableColumns.enumerated() {
            try expect(column.resizingMask.contains(.userResizingMask), "LAYOUT-05 \(column.title) resizable")
            column.width += 20
            settleLayout(view)
            try expect(abs(table.headerView!.headerRect(ofColumn: index).width - table.rect(ofColumn: index).width) < 1
                        && sorting == table.sortDescriptors.map(\.key), "LAYOUT-05 header/cells and unchanged sort")
        }
        guard let header = table.headerView, let last = table.tableColumns.last, let window = view.window else {
            throw NSError(domain: "LAYOUT-05 missing last header", code: 1)
        }
        table.scrollColumnToVisible(table.numberOfColumns - 1)
        let rect = header.headerRect(ofColumn: table.numberOfColumns - 1)
        let point = header.convert(NSPoint(x: rect.maxX - 2, y: rect.midY), to: nil)
        func mouse(_ type: NSEvent.EventType, offset: CGFloat) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: point.x + offset, y: point.y), modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let priorWidth = last.width
        header.mouseDown(with: mouse(.leftMouseDown, offset: 0))
        header.mouseDragged(with: mouse(.leftMouseDragged, offset: -18))
        header.mouseUp(with: mouse(.leftMouseUp, offset: -18))
        try expect(abs(last.width - priorWidth + 18) < 1 && sorting == table.sortDescriptors.map(\.key),
                   "LAYOUT-05 trailing edge resizes last column without changing sort")
        table.sortDescriptors = [NSSortDescriptor(key: "size", ascending: false)]
        try expect(view.tab.sorting.first?.key == "size" && view.tab.sorting.first?.ascending == false,
                   "LAYOUT-05 normal header sort action")
        print("PASS · LAYOUT-05 every column resizable, header alignment and sort dispatch")
    }

    private func checkNarrowLayout(folder: URL, nested: URL, resize: (CGFloat, CGFloat) -> Void,
                                   move: (CGFloat) -> Void) throws {
        for index in 1...25 {
            let directory = folder.appendingPathComponent(String(format: "%03d Длинное название папки", index))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        }
        view.navigate(folder)
        for _ in view.tabs.count..<12 { view.perform(.newTab) }
        resize(725, 380)
        move(220)
        func folderNode() -> TreeNode? {
            (0..<view.tree.numberOfRows).lazy.compactMap { view.tree.item(atRow: $0) as? TreeNode }
                .first { $0.url?.path == folder.path }
        }
        try wait("LAYOUT-06 tree folder available") { folderNode() != nil }
        view.tree.expandItem(folderNode()!)
        try wait("LAYOUT-06 long fixture") { view.tab.loaded && view.tree.numberOfRows > 25 }
        guard let active = view.tabBar.arrangedSubviews[view.active] as? FolderTabView,
              let treeScroll = view.tree.enclosingScrollView else {
            throw NSError(domain: "LAYOUT-06 missing active tab or tree", code: 1)
        }
        let activeRect = active.convert(active.bounds, to: view.tabScroll.documentView)
        let visible = view.tabScroll.documentVisibleRect
        try expect(activeRect.minX >= visible.minX - 0.5 && activeRect.maxX <= visible.maxX + 0.5
                    && !view.addTabButton.isHidden && !view.search.isHidden && !view.overflowButton.isHidden,
                   "LAYOUT-06 top controls, tab \(activeRect) in \(visible)")
        let beforeFiles = view.tableScroll.contentView.bounds.origin.y
        view.tree.scrollRowToVisible(view.tree.numberOfRows - 1)
        let afterTree = treeScroll.contentView.bounds.origin.y
        try expect(afterTree > 0 && abs(view.tableScroll.contentView.bounds.origin.y - beforeFiles) < 1,
                   "LAYOUT-06 scrolling tree leaves table fixed")
        let name = "025 Длинное название папки"
        guard let index = (0..<view.tree.numberOfRows).first(where: {
            (view.tree.item(atRow: $0) as? TreeNode)?.title == name
        }) else { throw NSError(domain: "LAYOUT-10 missing nested folder", code: 1) }
        move(383)
        guard let cell = view.tree.view(atColumn: 0, row: index, makeIfNecessary: false),
              let label = cell.subviews.compactMap({ $0 as? NSTextField }).first else {
            throw NSError(domain: "LAYOUT-10 missing visible name", code: 1)
        }
        let clip = treeScroll.contentView
        let field = label.convert(label.bounds, to: clip)
        let gap = clip.bounds.maxX - field.maxX
        try expect(label.stringValue == name && field.width >= NSTextField(labelWithString: name).fittingSize.width
                   && gap >= -2 && gap < 32, "LAYOUT-10 scrolled tree \(clip.bounds), text \(field), gap \(gap)")
        print("PASS · LAYOUT-10 scrolled tree after widening · field \(field.width), gap \(gap)")
        move(220)
        view.table.scrollRowToVisible(view.table.numberOfRows - 1)
        try expect(abs(treeScroll.contentView.bounds.origin.y - afterTree) < 1, "LAYOUT-06 scrolling table leaves tree fixed")
        guard let row = (0..<view.tree.numberOfRows).first(where: {
            (view.tree.item(atRow: $0) as? TreeNode)?.url?.path == nested.path
        }), let open = view.treeContext(row)?.item(withTitle: Command.open.title) else {
            throw NSError(domain: "LAYOUT-06 missing target in tree", code: 1)
        }
        try expect(app.sendAction(open.action!, to: open.target, from: open), "LAYOUT-06 tree action")
        try wait("LAYOUT-06 new location") { view.tab.location.path == nested.path && view.tab.loaded }
        settleLayout(view)
        try expect(firstRowVisible(view), "LAYOUT-06 whole first row after navigation")
        print("PASS · LAYOUT-06 narrow tabs and controls, independent scroll, whole first row")
    }
}
