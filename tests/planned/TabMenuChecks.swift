import AppKit

extension Trial {
    func tabMenu() throws {
        let initial = view.tabs
        let target = initial[1]
        func menu(_ subject: BrowserTab) throws -> NSMenu {
            let controls = view.tabBar.arrangedSubviews.compactMap { $0 as? FolderTabView }
            guard let index = view.tabs.firstIndex(where: { $0 === subject }), controls.indices.contains(index)
            else { throw Expectation("no matching tab control") }
            let previous = view.tab
            let result = try context(controls[index].button)
            try require(view.tab === previous, "opening a context menu selected another tab")
            return result
        }
        let actions = ["Новая вкладка", "Дублировать вкладку", "Открыть в новом окне",
                       "Переместить в новое окно", "Обновить", "Копировать путь", "Добавить в быстрый доступ",
                       "Показать в Finder", "Открыть в Терминале", "Закрыть вкладку", "Закрыть другие вкладки",
                       "Закрыть все вкладки", "Восстановить закрытую вкладку"]
        let personal = ["Закрепить вкладку", "Заблокировать переходы", "Переименовать вкладку…", "Цвет вкладки"]
        let ordered = Array(actions.prefix(4)) + personal + Array(actions.dropFirst(4))
        func titles(_ menu: NSMenu) -> [String] {
            menu.items.filter { !$0.isSeparatorItem && !$0.isHidden }.map(\.title)
        }
        func click(_ title: String, on subject: BrowserTab) throws {
            try invoke(title, in: menu(subject))
        }
        switch id {
        case "TABMENU-01":
            let options = titles(try menu(target))
            try require(options == actions || options == ordered, "unexpected tab menu \(options)")
            try require(view.tabs.count == 3 && view.tab === initial[0], "changed active tab")
        case "TABMENU-02":
            try click("Новая вкладка", on: target)
            try require(view.tabs.count == 4 && view.tabs[0] === initial[0] && view.tabs[1] === target
                        && view.tabs[3] === initial[2], "expected insertion after the clicked tab")
        case "TABMENU-03":
            try activate(1, b)
            try visit(a)
            view.table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
            let selection = view.selected.map(\.path)
            try activate(0, a)
            try click("Дублировать вкладку", on: target)
            try require(view.tabs.count == 4 && view.tabs[1] === target, "missing duplicate")
            let copy = view.tabs[2]
            try require(copy !== target && copy.history == target.history && copy.cursor == target.cursor,
                        "duplicate has no independent history")
            try activate(2, a)
            try require(!selection.isEmpty && view.selected.map(\.path) == selection, "selection lost")
            try visit(empty)
            try require(target.location.path == a.path, "navigating the copy changed the original")
        case "TABMENU-04", "TABMENU-05":
            let move = id == "TABMENU-05"
            try click(move ? "Переместить в новое окно" : "Открыть в новом окне", on: target)
            try waitFor("no second window at B") {
                explorer.windows.count == 2 && explorer.windows[1].tab.location.path == b.path
                    && explorer.windows[1].tab.loaded
            }
            try require(view.tabs.count == (move ? 2 : 3) && view.tabs.contains { $0 === target } == !move,
                        "incorrect source window after copy or move")
        case "TABMENU-06":
            try click("Добавить в быстрый доступ", on: target)
            try require(explorer.favorites.map(\.path).contains(b.path) && !explorer.favorites.map(\.path).contains(a.path),
                        "wrong favorite")
        case "TABMENU-07":
            try click("Закрыть вкладку", on: target)
            try require(view.tabs.map { $0.location.path } == [a.path, empty.path] && view.tab === initial[0],
                        "closed the wrong tab")
            try click("Восстановить закрытую вкладку", on: initial[0])
            try require(view.tabs.count == 3 && view.tabs[1].location.path == b.path, "wrong restored tab or position")
        case "TABMENU-08":
            try click("Закрыть другие вкладки", on: target)
            try require(view.tabs.count == 1 && view.tab === target, "wrong surviving tab")
            let last = try menu(target)
            try require(last.item(withTitle: "Закрыть другие вкладки")?.isEnabled == false,
                        "close others must be disabled")
        case "TABMENU-09":
            let paths = (0..<21).map { root.appendingPathComponent("История/\($0)", isDirectory: true) }
            for path in paths {
                view.perform(.newTab)
                try visit(path)
                view.perform(.close)
            }
            try require(view.tabs.count == 3, "setup close failed")
            for path in paths.reversed().prefix(20) {
                let existing = Set(view.tabs.map(ObjectIdentifier.init))
                try click("Восстановить закрытую вкладку", on: target)
                let added = view.tabs.filter { !existing.contains(ObjectIdentifier($0)) }
                try require(added.count == 1 && added[0].location.path == path.path, "wrong restore order")
            }
            let command = try menu(target).item(withTitle: "Восстановить закрытую вкладку")
            try require(view.tabs.count == 23 && command?.isEnabled == false, "expected exactly 20 records")
        case "TABMENU-12":
            try require(titles(menu(target)) == ordered, "missing personalization or unexpected commands")
            try click("Закрепить вкладку", on: target)
            try require(view.tabs.first === target && explorer.favorites.isEmpty, "pinning must only affect tabs")
            try click("Закрыть все вкладки", on: initial[0])
            try require(view.tabs.count == 1 && view.tab === target, "mass close lost pinned tab")
            try click("Открепить вкладку", on: target)
        case "TABMENU-13":
            try activate(1, b)
            try click("Заблокировать переходы", on: target)
            guard let row = target.items.firstIndex(where: { $0.name == "Вложенная" }) else {
                throw Expectation("missing child")
            }
            view.table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            view.perform(.open)
            try waitFor("locked tab did not open a new tab") {
                view.tabs.count == 4 && view.tabs.contains { $0.location.path == b.appendingPathComponent("Вложенная").path }
            }
            try require(target.location.path == b.path, "locked tab navigated away")
            try click("Разблокировать переходы", on: target)
        case "TABMENU-15":
            guard let palette = try menu(target).item(withTitle: "Цвет вкладки")?.submenu else {
                throw Expectation("missing palette")
            }
            let colors = ["Без цвета", "Красный", "Оранжевый", "Жёлтый", "Зелёный", "Синий", "Фиолетовый", "Серый"]
            try require(titles(palette) == colors, "palette differs from the plan")
            try invoke("Синий", in: palette)
            guard let updated = try menu(target).item(withTitle: "Цвет вкладки")?.submenu else {
                throw Expectation("lost palette")
            }
            try require(updated.item(withTitle: "Синий")?.state == .on, "color not checked")
            try invoke("Без цвета", in: updated)
        default: throw Expectation("unknown TABMENU case")
        }
    }
}
