import AppKit

extension Trial {
    func folderViews() throws {
        let table = view.table
        func column(_ key: String) throws -> NSTableColumn {
            guard let column = table.tableColumns.first(where: { $0.identifier.rawValue == key }) else {
                throw Expectation("missing column " + key)
            }
            return column
        }
        let size = try column("size")
        let kind = try column("kind")
        let initial = size.width
        let wide: CGFloat = 219
        func setWidth(_ value: CGFloat) throws {
            size.width = value
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            try require(abs(size.width - value) < 1, "setup could not change width")
        }
        func sortBySize() {
            table.sortDescriptors = [NSSortDescriptor(key: "size", ascending: false)]
        }
        func sizeDescending() -> Bool {
            let rule = table.sortDescriptors.first
            let values = view.tab.items.filter { !$0.folder }.map(\.size)
            return rule?.key == "size" && rule?.ascending == false && !values.isEmpty
                && values == values.sorted(by: >)
        }
        func menu() throws -> NSMenu {
            guard let header = table.headerView else { throw Expectation("no header") }
            return try context(header)
        }
        switch id {
        case "VIEW-01":
            try setWidth(wide)
            try visit(b)
            try require(abs(size.width - initial) < 1, "B inherited width from A")
            try setWidth(157)
            try visit(a)
            try require(abs(size.width - wide) < 1, "A width was lost")
        case "VIEW-02":
            sortBySize()
            try require(sizeDescending(), "setup could not sort by size")
            try visit(b)
            try require(table.sortDescriptors.first?.key == "name" && table.sortDescriptors.first?.ascending == true,
                        "B inherited sort from A")
            try visit(a)
            try require(sizeDescending(), "lost descending size sort or incorrect rows")
        case "VIEW-03":
            try require(table.allowsColumnReordering, "column reordering disabled")
            table.moveColumn(table.column(withIdentifier: size.identifier), toColumn: 1)
            try invoke("Тип", in: menu())
            try require(kind.isHidden, "Type still visible")
            try visit(b)
            try require(!kind.isHidden && table.tableColumns.last === size, "layout leaked to B")
            try visit(a)
            try require(kind.isHidden && table.tableColumns[1] === size, "order or visibility lost")
        case "VIEW-04":
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            let selected = view.selected.map(\.path)
            try activate(1, b)
            try visit(a)
            table.selectRowIndexes(IndexSet(integer: 74), byExtendingSelection: false)
            table.scrollRowToVisible(74)
            let second = view.selected.map(\.path)
            try setWidth(wide)
            sortBySize()
            try activate(0, a)
            try require(!selected.isEmpty && !second.isEmpty && selected != second && view.selected.map(\.path) == selected,
                        "selection leaked across tabs")
            try require(abs(size.width - wide) < 1 && sizeDescending(), "tabs disagree on the same folder")
            try activate(1, a)
            try require(view.selected.map(\.path) == second, "second selection lost")
        case "VIEW-05":
            if phase == "save" {
                try setWidth(wide)
                sortBySize()
                try require(sizeDescending(), "first process could not set sort")
            } else {
                try require(abs(size.width - wide) < 1 && sizeDescending(), "width or sort lost after restart")
            }
        case "VIEW-06":
            let header = try menu()
            for title in ["Имя", "Дата изменения", "Тип", "Размер", "Подобрать ширину столбца",
                          "Подобрать ширину всех столбцов", "Сохранить текущий вид как стандартный",
                          "Применить вид ко всем подпапкам…", "Сбросить настройки этой папки",
                          "Сбросить настройки всех папок…"] {
                try require(header.item(withTitle: title)?.isHidden == false, "missing " + title)
            }
            try require(header.item(withTitle: "Тип")?.state == .on, "visible column is not checked")
            try invoke("Тип", in: header)
            try require(kind.isHidden && menu().item(withTitle: "Тип")?.state == .off, "toggle not reflected")
        case "VIEW-07":
            try setWidth(410)
            try invoke("Подобрать ширину всех столбцов", in: menu())
            try require(size.width < 410 && size.width >= size.minWidth, "size column not fitted")
            let row = table.selectedRowIndexes
            try invoke("Подобрать ширину столбца", in: menu())
            try require(row == table.selectedRowIndexes, "fit changed selection")
        case "VIEW-08":
            try setWidth(wide)
            try invoke("Сохранить текущий вид как стандартный", in: menu())
            try visit(root.appendingPathComponent("Новая пустая", isDirectory: true))
            try require(abs(size.width - wide) < 1, "new default missing")
            try setWidth(161)
            try invoke("Сбросить настройки этой папки", in: menu())
            try require(abs(size.width - wide) < 1, "did not return to saved default")
        default: throw Expectation("unknown VIEW case")
        }
    }
}
