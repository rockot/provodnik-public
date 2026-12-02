import AppKit

enum DragRoute: String {
    case withinTable = "DND-01"
    case tableToTree = "DND-02"
    case treeToTable = "DND-03"
    case withinTree = "DND-04"
    case oneFile = "DND-05"
    case wholeFolder = "DND-06"
    case treeToFolderRow = "DND-07"
    case hover = "DND-08"
    case invalid = "DND-09-10"
    case cancellation = "DND-11"
    case modifiers = "DND-12"
    case conflicts = "DND-CONFLICT"
    case volume = "DND-VOLUME"
}

extension Checks {
    private func dragNode(at url: URL, kind: TreeNode.Kind = .folder) throws -> TreeNode {
        try wait("visible tree row " + url.path) { treeRow(url, kind: kind) != nil }
        return view.tree.item(atRow: treeRow(url, kind: kind)!) as! TreeNode
    }

    private func dragFromTable(_ names: [String]) throws -> DropInfo {
        try select(names)
        let writers = view.table.selectedRowIndexes.compactMap {
            view.table.dataSource?.tableView?(view.table, pasteboardWriterForRow: $0)
        }
        try expect(writers.count == names.count, "selected rows each supply a pasteboard item")
        return DropInfo(window: view.window, writers: writers)
    }

    private func dragFromTree(_ item: TreeNode) throws -> DropInfo {
        view.window?.makeFirstResponder(view.tree)
        view.tree.selectRowIndexes(IndexSet(integer: view.tree.row(forItem: item)), byExtendingSelection: false)
        guard let writer = view.tree.dataSource?.outlineView?(view.tree, pasteboardWriterForItem: item) else {
            throw NSError(domain: "DragRoute", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "Дерево не передало папку в сеанс перетаскивания"])
        }
        return DropInfo(window: view.window, writers: [writer])
    }

    private func pointDrag(_ info: DropInfo, at item: TreeNode, nearEdge: Bool = false) {
        let row = view.tree.row(forItem: item)
        guard row >= 0 else {
            info.draggingLocation = .zero
            return
        }
        view.tree.scrollRowToVisible(row)
        let rect = view.tree.rect(ofRow: row)
        let point = NSPoint(x: rect.midX, y: nearEdge ? rect.minY + 2 : rect.midY)
        info.draggingLocation = view.tree.convert(point, to: nil)
    }

    private func dropOnTree(_ info: DropInfo, _ item: TreeNode, as expected: NSDragOperation) throws {
        let index = NSOutlineViewDropOnItemIndex
        pointDrag(info, at: item)
        try expect(view.outlineView(view.tree, validateDrop: info, proposedItem: item,
                                    proposedChildIndex: index) == expected, "tree drop feedback")
        try expect(view.outlineView(view.tree, acceptDrop: info, item: item, childIndex: index) == !expected.isEmpty,
                   "tree drop acceptance")
    }

    private func finishDrag(_ route: DragRoute, state: String) throws {
        try wait("drop finished") { !explorer.busy }
        try verifyDisk(state)
        key(6, "z", .command)
        try wait("Undo finished") { !explorer.busy }
        try verifyDisk("baseline")
        print("PASS · \(route.rawValue) AppKit source, destination, disk and one Undo")
    }

    func checkDragRoute(_ route: DragRoute) throws {
        view.testingDragModifiers = []
        let sourceFolder = source.appendingPathComponent("Материалы")
        let targetFolder = target.appendingPathComponent("Материалы")
        switch route {
        case .hover: try checkDragHover()
        case .invalid: try checkInvalidDrags()
        case .cancellation:
            for cancelled in [DragRoute.withinTable, .tableToTree, .treeToTable, .withinTree] {
                try checkDragTransfer(cancelled, sourceFolder: sourceFolder, targetFolder: targetFolder, cancel: true)
            }
        case .modifiers: try checkDragModifiers()
        case .conflicts: try checkDragConflicts()
        case .volume: try checkDragVolume()
        default: try checkDragTransfer(route, sourceFolder: sourceFolder, targetFolder: targetFolder)
        }
    }

    private func checkDragTransfer(_ route: DragRoute, sourceFolder: URL, targetFolder: URL, cancel: Bool = false) throws {
        let startsInTree = [.treeToTable, .withinTree, .treeToFolderRow].contains(route)
        let endsInTree = [.tableToTree, .withinTree].contains(route)
        let openFolder: URL
        let destination: URL
        switch route {
        case .withinTable, .oneFile: (openFolder, destination) = (source, sourceFolder)
        case .wholeFolder: (openFolder, destination) = (root, target)
        case .treeToFolderRow: (openFolder, destination) = (target, targetFolder)
        case .treeToTable: (openFolder, destination) = (targetFolder, targetFolder)
        default: (openFolder, destination) = (source, targetFolder)
        }
        view.navigate(openFolder)
        try waitForFiles("open drag fixture")
        try verifyDisk("baseline")
        if startsInTree { view.tree.expandItem(try dragNode(at: source)) }
        if endsInTree { view.tree.expandItem(try dragNode(at: target)) }

        let info: DropInfo
        let state: String
        if startsInTree {
            info = try dragFromTree(dragNode(at: sourceFolder))
            state = "drag-folder-between-branches"
        } else {
            switch route {
            case .withinTable:
                info = try dragFromTable(["Смета.csv", "Заметки.txt"])
                state = "drag-in-folder"
            case .wholeFolder:
                info = try dragFromTable(["Загрузки"])
                state = "drag-top-folder"
            default:
                info = try dragFromTable(["Смета.csv"])
                state = route == .oneFile ? "drag-one-in-folder" : "drag-to-tree"
            }
        }

        var destinationNode: TreeNode?
        let movedDirectory = destination.appendingPathComponent(sourceFolder.lastPathComponent)
        if route == .withinTree {
            let item = try dragNode(at: destination)
            view.tree.expandItem(item)
            try wait("target already loaded before transfer") { item.children != nil }
            destinationNode = item
        }
        let earlierNotice = view.notice.stringValue
        let feedback: NSDragOperation
        let drop: () -> Bool
        if endsInTree {
            let item = try dragNode(at: destination)
            pointDrag(info, at: item, nearEdge: route == .tableToTree)
            if route == .tableToTree {
                let parent = try dragNode(at: target)
                let edgeFeedback = view.outlineView(view.tree, validateDrop: info, proposedItem: parent,
                                                    proposedChildIndex: 0)
                try expect(edgeFeedback == .move && view.notice.stringValue.contains(item.title),
                           "a pointer on the child row must not highlight its proposed parent")
                try expect(!view.outlineView(view.tree, acceptDrop: info, item: parent,
                                             childIndex: NSOutlineViewDropOnItemIndex),
                           "a stale parent item must not receive the transfer")
                try verifyDisk("baseline")

                let landedPoint = info.draggingLocation
                info.draggingLocation = view.tree.convert(NSPoint(x: -10, y: -10), to: nil)
                try expect(view.outlineView(view.tree, validateDrop: info, proposedItem: parent,
                                            proposedChildIndex: 0).isEmpty,
                           "a gap outside the tree must not highlight a folder")
                try expect(!view.outlineView(view.tree, acceptDrop: info, item: parent,
                                             childIndex: NSOutlineViewDropOnItemIndex),
                           "a pointer outside the tree must not transfer a file")
                info.draggingLocation = landedPoint
            }
            feedback = view.outlineView(view.tree, validateDrop: info, proposedItem: item,
                                        proposedChildIndex: NSOutlineViewDropOnItemIndex)
            drop = { view.outlineView(view.tree, acceptDrop: info, item: item, childIndex: NSOutlineViewDropOnItemIndex) }
        } else {
            let row = route == .treeToTable ? -1 : try contextRow(at: destination)
            feedback = view.tableView(view.table, validateDrop: info, proposedRow: row, proposedDropOperation: .on)
            drop = { view.tableView(view.table, acceptDrop: info, row: row, dropOperation: .on) }
        }
        try expect(feedback == .move && view.notice.stringValue.contains(destination.lastPathComponent),
                   "hover must advertise a move to the destination")
        if cancel {
            // This is the destination message AppKit delivers when a drag leaves or is cancelled.
            if endsInTree { view.tree.draggingExited(info) }
            else { view.table.draggingExited(info) }
            try expect(view.notice.stringValue == earlierNotice, "DND-11 \(route.rawValue) must clear its drop hint")
            try expect(!explorer.busy && !explorer.undoAvailable, "DND-11 \(route.rawValue) must not add an undo entry")
            try verifyDisk("baseline")
            print("PASS · DND-11 \(route.rawValue) AppKit destination exit, restored hint, unchanged disk and Undo")
            return
        }
        try expect(drop(), "destination must accept the drag")
        if let destinationNode {
            try wait("both branches reflect the move") {
                self.treeRow(sourceFolder) == nil
                    && destinationNode.children?.contains(where: { $0.url?.path == movedDirectory.path }) == true
            }
        }
        try finishDrag(route, state: state)
        if let destinationNode {
            try wait("both branches reflect Undo") {
                self.treeRow(sourceFolder) != nil
                    && destinationNode.children?.contains(where: { $0.url?.path == movedDirectory.path }) == false
            }
        }
    }

    private func checkDragHover() throws {
        view.navigate(source)
        try waitForFiles("hover fixture")
        let branch = try dragNode(at: target)
        view.tree.collapseItem(branch)
        let info = try dragFromTable(["Смета.csv"])
        let index = NSOutlineViewDropOnItemIndex
        pointDrag(info, at: branch)
        try expect(view.outlineView(view.tree, validateDrop: info, proposedItem: branch,
                                    proposedChildIndex: index) == .move, "hovering over a collapsed branch")
        try expect(!view.tree.isItemExpanded(branch), "hover must wait before expanding")
        view.tree.draggingExited(info)
        RunLoop.current.run(until: Date().addingTimeInterval(0.7))
        try expect(!view.tree.isItemExpanded(branch), "leaving before the hover timeout cancels expansion")
        try expect(view.outlineView(view.tree, validateDrop: info, proposedItem: branch,
                                    proposedChildIndex: index) == .move, "hover can be started again")
        try wait("hover opens the branch") { view.tree.isItemExpanded(branch) }
        try verifyDisk("baseline")
        try dropOnTree(info, dragNode(at: target.appendingPathComponent("Материалы")), as: .move)
        try finishDrag(.hover, state: "drag-to-tree")
    }

    private func checkInvalidDrags() throws {
        view.navigate(source)
        try waitForFiles("invalid drop fixture")
        let estimate = try dragFromTable(["Смета.csv"])
        let group = view.roots[1]
        try expect(!explorer.undoAvailable, "fresh history before invalid drops")
        try expect(view.tableView(view.table, validateDrop: estimate, proposedRow: -1,
                                  proposedDropOperation: .on).isEmpty
                   && !view.tableView(view.table, acceptDrop: estimate, row: -1, dropOperation: .on), "same parent")
        let rootNode = try dragNode(at: root, kind: .root)
        try expect(view.outlineView(view.tree, pasteboardWriterForItem: group) == nil
                   && view.outlineView(view.tree, pasteboardWriterForItem: rootNode) == nil,
                   "a group or root cannot be a drag source")
        explorer.favorites = [source]
        view.rebuildTree()
        try expect(view.outlineView(view.tree, pasteboardWriterForItem: try dragNode(at: source, kind: .favorite)) == nil,
                   "a pinned shortcut cannot be a drag source")
        let currentSource = try dragNode(at: source)
        view.tree.expandItem(currentSource)
        let folder = try dragFromTree(currentSource)
        try dropOnTree(folder, currentSource, as: [])
        try dropOnTree(folder, dragNode(at: source.appendingPathComponent("Материалы")), as: [])
        try dropOnTree(estimate, group, as: [])
        let targetNode = try dragNode(at: target)
        explorer.testingAccess = { $0.path != self.target.path }
        try dropOnTree(estimate, targetNode, as: [])
        explorer.testingAccess = nil
        let staleURL = root.appendingPathComponent("Исчезла")
        try dropOnTree(estimate, TreeNode(title: "Исчезла", key: staleURL.path, url: staleURL), as: [])
        try expect(!explorer.undoAvailable && !explorer.busy, "invalid drops have no history and do not start an operation")
        try verifyDisk("baseline")
        print("PASS · DND-09/10 same parent, cycles, protected sources, section target, inaccessible and stale folder")
    }

    private func checkDragModifiers() throws {
        view.navigate(source)
        try waitForFiles("modifier fixture")
        let targetNode = try dragNode(at: target)
        let estimate = try dragFromTable(["Смета.csv"])
        view.testingDragModifiers = .option
        try dropOnTree(estimate, targetNode, as: .copy)
        try finishDrag(.modifiers, state: "copied")

        view.testingDragModifiers = .control
        try dropOnTree(estimate, targetNode, as: .link)
        let link = target.appendingPathComponent("Смета.csv")
        try wait("linked file") { !explorer.busy && FileOperations.exists(link) }
        _ = try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
        let input = source.appendingPathComponent("Смета.csv").resolvingSymlinksInPath().standardizedFileURL
        let resolved = link.resolvingSymlinksInPath().standardizedFileURL
        try expect(resolved.path == input.path, "link resolves to source file")
        key(6, "z", .command)
        try wait("link Undo") { !explorer.busy }
        try verifyDisk("baseline")
        print("PASS · Control-drag link and Undo")

        view.testingDragModifiers = []
        estimate.draggingSourceOperationMask = .copy
        try dropOnTree(estimate, targetNode, as: .copy)
        try finishDrag(.modifiers, state: "copied")
    }

    private func checkDragConflicts() throws {
        view.navigate(source)
        try waitForFiles("conflict fixture")
        let estimateAndContract = try dragFromTable(["Смета.csv", "Договор.txt"])
        let targetNode = try dragNode(at: target)
        for (choice, state) in [("Сохранить оба", "kept-both"), ("Пропустить", "skipped")] {
            var presented = false
            view.testingAlert = { alert in
                presented = alert.messageText.contains("Договор.txt")
                let index = alert.buttons.firstIndex { $0.title == choice } ?? alert.buttons.count - 1
                return NSApplication.ModalResponse(rawValue: NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + index)
            }
            try dropOnTree(estimateAndContract, targetNode, as: .move)
            try finishDrag(.conflicts, state: state)
            try expect(presented, "the expected drop conflict was presented")
        }
    }

    private func checkDragVolume() throws {
        view.navigate(source)
        try waitForFiles("volume fixture")
        let volume = root.appendingPathComponent("Тестовый том")
        let input = source.appendingPathComponent("Смета.csv")
        let output = volume.appendingPathComponent(input.lastPathComponent)
        let expected = try Data(contentsOf: input)
        try expect(!FileOperations.sameVolume(input, volume), "physical devices differ")
        let volumeNode = try dragNode(at: volume)
        let info = try dragFromTable(["Смета.csv"])
        let variants: [(NSEvent.ModifierFlags, NSDragOperation)] = [([], .copy), (.command, .move)]
        for (modifiers, operation) in variants {
            view.testingDragModifiers = modifiers
            try dropOnTree(info, volumeNode, as: operation)
            try wait("cross-volume drop finished") { !explorer.busy }
            let bytes = try Data(contentsOf: output)
            try expect(bytes == expected && FileOperations.exists(input) == (operation == .copy),
                       "cross-volume contents and source effect")
            key(6, "z", .command)
            try wait("cross-volume Undo finished") { !explorer.busy }
            try expect(!FileOperations.exists(output), "cross-volume Undo removes destination")
            try verifyDisk("baseline")
            print("PASS · DND-VOLUME \(operation == .copy ? "default copy" : "Command move") and one Undo")
        }
    }
}
