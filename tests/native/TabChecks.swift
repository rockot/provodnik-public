import AppKit

extension Checks {
    func checkClassicTabs() throws {
        let fm = FileManager.default
        let controller = explorer.makeWindow(locations: [target])
        guard let window = controller.window, let contentView = window.contentView else {
            throw NSError(domain: "No AppKit window for tabs", code: 1)
        }
        defer { window.close() }
        func views() -> [FolderTabView] { controller.tabBar.arrangedSubviews.compactMap { $0 as? FolderTabView } }
        func resize(_ width: CGFloat) {
            var frame = window.frame
            frame.size.width = width
            window.setFrame(frame, display: true)
            contentView.layoutSubtreeIfNeeded()
        }
        func contains(_ tab: FolderTabView) -> Bool {
            let visible = controller.tabScroll.documentVisibleRect
            return tab.frame.minX >= visible.minX - 0.5 && tab.frame.maxX <= visible.maxX + 0.5
        }
        func testControls(_ row: NSView, children: [NSView]) throws {
            let visible = children.filter { !$0.isHidden }
            for (index, control) in visible.enumerated() {
                let frame = control.frame
                // AppKit 15's rounded button frames include vertical bezel padding outside their alignment rect.
                let aligned = control.alignmentRect(forFrame: frame)
                try expect(frame.minX >= row.bounds.minX - 0.5 && frame.maxX <= row.bounds.maxX + 0.5
                           && aligned.minY >= row.bounds.minY - 0.5 && aligned.maxY <= row.bounds.maxY + 0.5,
                           "TABVIS-01 control fits \(frame), aligned \(aligned), in \(row.bounds)")
                try expect(!visible.dropFirst(index + 1).contains(where: { $0.frame.intersects(frame) }),
                           "TABVIS-01 overlapping controls")
            }
        }
        let strip = controller.tabScroll.superview!
        for count in [1, 3] {
            while controller.tabs.count < count { controller.addTabButton.performClick(nil) }
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                contentView.appearance = NSAppearance(named: appearance)
                for width in [CGFloat(725), 1050] {
                    resize(width)
                    for active in count == 1 ? [0] : [1, 2] {
                        controller.activateTab(active)
                        contentView.layoutSubtreeIfNeeded()
                        let tabs = views()
                        let selected = tabs[active]
                        let lower = selected.convert(selected.bounds, to: contentView).minY
                        let navigationTop = controller.addressRow.convert(controller.addressRow.bounds, to: contentView).maxY
                        try expect(window.frame.width == width && abs(lower - navigationTop) <= 1,
                                   "TABVIS-01 selected tab must meet navigation: tab \(lower), top \(navigationTop)")
                        try expect(tabs.count == count && selected.selected && tabs.filter(\.selected).count == 1, "TABVIS-01 active tab shape state")
                        for item in tabs {
                            try testControls(item, children: [item.button, item.closeButton])
                            if item !== selected {
                                try expect(selected.frame.maxY >= item.frame.maxY + 5 && abs(selected.frame.minY - item.frame.minY) <= 1,
                                           "TABVIS-01 top rise and common baseline: \(selected.frame), \(item.frame)")
                            }
                        }
                        for (left, right) in zip(tabs, tabs.dropFirst()) {
                            try expect(right.frame.minX - left.frame.maxX >= 3, "TABVIS-01 individually separated tabs")
                        }
                        try testControls(strip, children: [controller.tabScroll, controller.addTabButton])
                        try testControls(controller.addressRow, children: controller.addressRow.arrangedSubviews)
                        try expect(!controller.search.isHidden && !controller.overflowButton.isHidden
                                   && !controller.addTabButton.isHidden, "TABVIS-01 search, ⋯ and +")
                    }
                }
            }
        }
        contentView.appearance = nil
        print("PASS · TABVIS-01 AppKit one/three tabs at 725/1050 pt in Aqua/Dark Aqua: 6-pt rise, common baseline, navigation seam and no overlap")

        resize(725)
        let incoming = target.appendingPathComponent("Входящие", isDirectory: true)
        let contract = target.appendingPathComponent("Договор.txt")
        try wait("tab tree fixture") { controller.tab.loaded }
        func treeRow(_ url: URL) -> Int? {
            (0..<controller.tree.numberOfRows).first { (controller.tree.item(atRow: $0) as? TreeNode)?.url?.path == url.path }
        }
        func background() throws {
            try wait("TABVIS-02 parent tree row") { treeRow(target) != nil }
            let node = controller.tree.item(atRow: treeRow(target)!)
            controller.tree.expandItem(node)
            try wait("TABVIS-02 incoming tree row") { treeRow(incoming) != nil }
            let menu = controller.treeContext(treeRow(incoming)!)
            try dispatchContextItem(contextItem(.openInNewTab, in: menu))
        }
        controller.activateTab(0)
        try wait("TABVIS-02 source loaded") { controller.tab.loaded }
        if let row = controller.tab.items.firstIndex(where: { $0.name == contract.lastPathComponent }) {
            controller.table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        let retained = controller.tab
        let firstFocus = window.firstResponder
        let selected = controller.selected
        try expect(selected.count == 1, "TABVIS-02 actual selection")
        let formerRight = controller.tabs[1]
        try background()
        try expect(controller.tabs[2] === formerRight && controller.tabs[1].location.path == incoming.path
                   && controller.tab === retained && controller.selected == selected && window.firstResponder === firstFocus
                   && contains(views()[0]) && contains(views()[1]), "TABVIS-02 first background insertion")
        while controller.tabs.count < 10 { controller.addTabButton.performClick(nil) }
        controller.activateTab(9)
        let overflowSource = controller.tab
        let overflowIndex = controller.active
        let overflowFocus = window.firstResponder
        let overflowSelection = controller.selected
        let duplicateCount = controller.tabs.filter { $0.location.path == incoming.path }.count
        let viewport = controller.tabScroll.documentVisibleRect
        try expect(window.frame.width == 725 && viewport.minX > 0 && viewport.width < controller.tabBar.bounds.width,
                   "TABVIS-02 actually overflowing: window \(window.frame.width), viewport \(viewport), tabs \(controller.tabBar.bounds), "
                       + "scroll \(controller.tabScroll.frame), clip \(controller.tabScroll.contentView.frame), header \(strip.frame)")
        try background()
        let inserted = controller.tabs[overflowIndex + 1]
        try expect(controller.tab === overflowSource && inserted.location.path == incoming.path
                   && controller.tabs.filter { $0.location.path == incoming.path }.count == duplicateCount + 1
                   && controller.selected == overflowSelection && window.firstResponder === overflowFocus
                   && contains(views()[overflowIndex]) && contains(views()[overflowIndex + 1]),
                   "TABVIS-02 duplicate background insert at overflow edge")
        controller.addTabButton.performClick(nil)
        try expect(controller.active == controller.tabs.count - 1 && contains(views().last!), "TABVIS-02 + activates and reveals new tab")
        print("PASS · TABVIS-02 background tab beside source, duplicate and overflow stay visible, focus and selection retained, + activates")

        let longRoot = root.appendingPathComponent("Вкладки", isDirectory: true)
        for i in 0..<12 {
            let folder = longRoot.appendingPathComponent("Папка \(i) — достаточно длинное имя для сокращения заголовка", isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            controller.activateTab(i)
            controller.navigate(folder)
        }
        controller.activateTab(0)
        func checkActive(_ index: Int) throws {
            let tab = views()[index]
            try expect(controller.active == index && contains(tab) && tab.bounds.contains(tab.closeButton.frame)
                       && strip.bounds.contains(controller.addTabButton.frame)
                       && tab.button.toolTip == controller.tab.location.path && tab.button.lineBreakMode == .byTruncatingMiddle,
                       "TABVIS-03 overflow controls, tooltip and keyboard selection at \(index)")
        }
        key(48, "\t", [.control, .shift], window: window)
        try checkActive(11)
        key(48, "\t", .control, window: window)
        try checkActive(0)
        print("PASS · TABVIS-03 12 long names, both keyboard wraps, active tab in viewport, close, + and full path tooltip")

        controller.activateTab(5)
        let next = controller.tabs[6]
        views()[5].closeButton.performClick(nil)
        try expect(controller.tab === next && controller.tabs.count == 11, "TABVIS-04 middle close chooses right")
        controller.activateTab(10)
        let previous = controller.tabs[9]
        views()[10].closeButton.performClick(nil)
        try expect(controller.tab === previous && controller.tabs.count == 10, "TABVIS-04 far right close chooses left")
        view.window?.makeKeyAndOrderFront(nil)
        let selectedViews = views().filter { $0.button.isAccessibilitySelected() }
        try expect(selectedViews.count == 1 && selectedViews.first === views()[controller.active]
                   && views().enumerated().allSatisfy {
                       $0.element.closeButton.accessibilityLabel() == "Закрыть вкладку «\(controller.tabs[$0.offset].location.lastPathComponent)»"
                   }
                   && (view.tabBar.arrangedSubviews[view.active] as? FolderTabView)?.button.isAccessibilitySelected() == true,
                   "TABVIS-04 accessible labels and independent window selection")
        print("PASS · TABVIS-04 middle and edge close controls, accessibility labels and per-window selected state")

        window.makeKeyAndOrderFront(nil)
        controller.activateTab(1)
        controller.navigate(incoming)
        let dropButton = views()[1].button
        controller.activateTab(0)
        controller.navigate(source)
        let payload = source.appendingPathComponent("Перетащить из вкладки.txt")
        let destination = incoming.appendingPathComponent(payload.lastPathComponent)
        let body = "Файл для перетаскивания"
        try Data(body.utf8).write(to: payload)
        let drag = DropInfo(window: window, file: payload)
        try expect(dropButton.draggingEntered(drag) == .move, "TABVIS-05 move feedback")
        try wait("TABVIS-05 hover activates destination") { controller.active == 1 && controller.tab.location.path == incoming.path }
        try expect(dropButton.performDragOperation(drag), "TABVIS-05 drop handler")
        try wait("TABVIS-05 moved bytes") { !explorer.busy && !FileOperations.exists(payload) && self.content(destination) == body }
        key(6, "z", .command, window: window)
        try wait("TABVIS-05 one undo restores bytes") { !explorer.busy && self.content(payload) == body && !FileOperations.exists(destination) }
        controller.activateTab(0)
        let close = views()[1].closeButton
        try expect(dropButton.draggingEntered(drag) == .move, "TABVIS-05 valid before closure")
        close.performClick(nil)
        try expect(!dropButton.performDragOperation(drag) && !explorer.busy && self.content(payload) == body
                   && !FileOperations.exists(destination), "TABVIS-05 stale tab cannot take a drop")
        print("PASS · TABVIS-05 AppKit drag hover, exact move, one undo and refusal after target tab closes")
    }
}
