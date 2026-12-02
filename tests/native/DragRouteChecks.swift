import AppKit

enum DragRoute: String {
    case withinTable = "DND-01"
    case tableToTree = "DND-02"
    case treeToTable = "DND-03"
    case withinTree = "DND-04"
}

extension Checks {
    func checkDragRoute(_ route: DragRoute) throws {
        let sourceFolder = source.appendingPathComponent("Материалы")
        let targetFolder = target.appendingPathComponent("Материалы")
        let startsInTree = route == .treeToTable || route == .withinTree
        let endsInTree = route == .tableToTree || route == .withinTree
        // Leave the destination folder open for a drop on the table background.
        let openFolder = route == .treeToTable ? targetFolder : source
        let destination = route == .withinTable ? sourceFolder : targetFolder

        view.navigate(openFolder)
        try waitForFiles("open drag fixture")
        try verifyDisk("baseline")

        func node(at url: URL) throws -> TreeNode {
            try wait("visible tree row " + url.path) { treeRow(url) != nil }
            return view.tree.item(atRow: treeRow(url)!) as! TreeNode
        }

        if startsInTree { view.tree.expandItem(try node(at: source)) }
        if endsInTree { view.tree.expandItem(try node(at: target)) }

        let writers: [NSPasteboardWriting]
        let state: String
        if startsInTree {
            let item = try node(at: sourceFolder)
            view.window?.makeFirstResponder(view.tree)
            view.tree.selectRowIndexes(IndexSet(integer: view.tree.row(forItem: item)), byExtendingSelection: false)
            guard let writer = view.tree.dataSource?.outlineView?(view.tree, pasteboardWriterForItem: item) else {
                throw NSError(domain: "DragRoute", code: 1, userInfo: [NSLocalizedDescriptionKey:
                    "\(route.rawValue) · дерево не передало папку в сеанс перетаскивания"])
            }
            writers = [writer]
            state = "drag-folder-between-branches"
        } else {
            let names = route == .withinTable ? ["Смета.csv", "Заметки.txt"] : ["Смета.csv"]
            try select(names)
            writers = view.table.selectedRowIndexes.compactMap {
                view.table.dataSource?.tableView?(view.table, pasteboardWriterForRow: $0)
            }
            try expect(writers.count == names.count, "selected rows must each supply a pasteboard item")
            state = route == .withinTable ? "drag-in-folder" : "drag-to-tree"
        }

        let info = DropInfo(window: view.window, writers: writers)
        let feedback: NSDragOperation
        let drop: () -> Bool
        if endsInTree {
            let item = try node(at: destination)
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
        try expect(drop(), "destination must accept the drag")
        try wait("drop finished") { !explorer.busy }
        try verifyDisk(state)
        key(6, "z", .command)
        try wait("Undo finished") { !explorer.busy }
        try verifyDisk("baseline")
        print("PASS · \(route.rawValue) AppKit source, destination, disk and one Undo")
    }
}
