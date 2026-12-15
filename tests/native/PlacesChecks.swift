import AppKit

enum PlacesCase: String {
    case control = "PLACES-CONTROL"
    case quickAccess = "PLACES-01"
    case places = "PLACES-02"
    case computerIcon = "PLACES-03"
    case roleIcons = "PLACES-04"
    case folderDrop = "PLACES-05"
    case rejectedDrop = "PLACES-06"
    case cancelTrash = "PLACES-07"
    case undoTrash = "PLACES-08"
}

private func uniquePlace(_ nodes: [TreeNode], _ description: String,
                         matching: (TreeNode) -> Bool) throws -> TreeNode {
    let found = nodes.filter(matching)
    guard found.count == 1, let node = found.first else {
        throw NSError(domain: "PlacesChecks", code: 1, userInfo: [NSLocalizedDescriptionKey:
            "Ожидалась одна строка «\(description)», найдено \(found.count). Строки: \(nodes.map(\.title))"])
    }
    return node
}

extension Checks {
    private func section(_ title: String) throws -> TreeNode {
        let group = try uniquePlace(view.roots, title) { $0.title == title }
        view.tree.expandItem(group)
        return group
    }

    private func member(_ title: String, of group: TreeNode) throws -> TreeNode {
        try uniquePlace(group.children ?? [], title) { $0.title == title }
    }

    private func pinProject() throws -> TreeNode {
        explorer.favorites = [target]
        view.rebuildTree()
        let quick = try section("Быстрый доступ")
        return try uniquePlace(quick.children ?? [], target.path) { $0.url?.path == target.path }
    }

    private func quickFolders() throws -> [TreeNode] {
        let quick = try section("Быстрый доступ")
        let standard: [(String, FileManager.SearchPathDirectory)] = [
            ("Загрузки", .downloadsDirectory), ("Документы", .documentDirectory), ("Рабочий стол", .desktopDirectory)
        ]
        return try standard.map { title, directory in
            let node = try member(title, of: quick)
            let url = try FileManager.default.url(for: directory, in: .userDomainMask, appropriateFor: nil, create: false)
            try expect(node.url?.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().path,
                       "\(title) должна указывать на \(url.path)")
            return node
        }
    }

    private func placesHome(_ group: TreeNode) throws -> TreeNode {
        let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath()
        return try uniquePlace(group.children ?? [], home.path) { $0.url?.resolvingSymlinksInPath().path == home.path }
    }

    // Inspect the image actually installed in the outline row, independent of symbol names.
    private func rowIcon(_ node: TreeNode) throws -> Data {
        func image(in view: NSView) -> NSImage? {
            guard !view.isHidden, view.alphaValue > 0 else { return nil }
            if let icon = view as? NSImageView, icon.bounds.width > 0, icon.bounds.height > 0 { return icon.image }
            return view.subviews.lazy.compactMap { image(in: $0) }.first
        }
        let row = view.tree.row(forItem: node)
        try expect(row >= 0, "Строка не раскрыта: " + node.title)
        view.tree.scrollRowToVisible(row)
        view.tree.layoutSubtreeIfNeeded()
        guard let cell = view.tree.view(atColumn: 0, row: row, makeIfNecessary: true),
              let icon = image(in: cell) else {
            throw NSError(domain: "PlacesChecks", code: 2, userInfo: [NSLocalizedDescriptionKey:
                "В строке «\(node.title)» нет видимого изображения"])
        }
        // Compare pixels at the same size, ignoring image names, scale and TIFF metadata.
        let side = 32
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: side * 4, bitsPerPixel: 32),
              let pixels = bitmap.bitmapData, let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            throw CocoaError(.coderInvalidValue)
        }
        let length = bitmap.bytesPerRow * side
        memset(pixels, 0, length)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        icon.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        try expect(stride(from: 3, to: length, by: 4).contains { pixels[$0] != 0 }, "Пустая иконка «" + node.title + "»")
        return Data(bytes: pixels, count: length)
    }

    func checkPlaces(_ scenario: PlacesCase) throws {
        try waitForFiles("PLACES initial window")
        view.testingDragModifiers = []
        defer { view.testingDragModifiers = nil }
        switch scenario {
        case .control:
            let pinned = try pinProject()
            _ = try rowIcon(pinned)
            view.tree.open(pinned)
            try wait("переход в закреплённый Проект") { view.tab.loaded && view.tab.location.path == target.path }
            try verifyDisk("baseline")
            try expect(!explorer.undoAvailable, "навигация записала Undo")
        case .quickAccess:
            try expect(explorer.favorites.isEmpty, "ожидался чистый профиль")
            _ = try quickFolders()
            _ = try pinProject()
            _ = try quickFolders()
        case .places:
            let group = try section("Места")
            _ = try placesHome(group)
            for title in ["Этот компьютер", "Сеть", "Корзина"] { _ = try member(title, of: group) }
            try expect(!view.roots.contains { $0.title == "Этот компьютер" }, "Этот компьютер продублирован вне Мест")
            try checkNetworkContents()
        case .computerIcon:
            let pinned = try pinProject()
            // Check the existing computer row even before it moves into the new Places section.
            if let places = view.roots.first(where: { $0.title == "Места" }) { view.tree.expandItem(places) }
            let rows = (0..<view.tree.numberOfRows).compactMap { view.tree.item(atRow: $0) as? TreeNode }
            let computer = try uniquePlace(rows, "Этот компьютер") { $0.title == "Этот компьютер" }
            try expect(try rowIcon(computer) != rowIcon(pinned), "компьютер и обычная папка показаны одной иконкой")
        case .roleIcons:
            let pinned = try pinProject()
            let quick = try quickFolders()
            let group = try section("Места")
            let special = try ["Этот компьютер", "Сеть", "Корзина"].map { try member($0, of: group) }
            let rows = try [pinned, placesHome(group)] + quick + special
            var seen = [Data: String]()
            for node in rows {
                let icon = try rowIcon(node)
                try expect(seen[icon] == nil, "Одинаковые иконки «\(seen[icon] ?? "")» и «\(node.title)»")
                seen[icon] = node.title
            }
        case .folderDrop:
            let pinned = try pinProject()
            view.tree.open(pinned)
            try wait("переход в Проект") { view.tab.loaded && view.tab.location.path == target.path }
            view.tree.expandItem(pinned)
            let destination = target.appendingPathComponent("Материалы")
            try wait("раскрытие Проекта") { pinned.children?.contains { $0.url?.path == destination.path } == true }
            let folder = try uniquePlace(pinned.children ?? [], destination.path) { $0.url?.path == destination.path }
            _ = try rowIcon(folder)
            view.navigate(source)
            try waitForFiles("исходный файл")
            try dropOnTree(dragFromTable(["Смета.csv"]), folder, as: .move)
            try wait("перенос") { !explorer.busy }
            try verifyDisk("drag-to-tree")
            key(6, "z", .command)
            try wait("возврат файла") { !explorer.busy }
            try verifyDisk("baseline")
        case .rejectedDrop:
            view.navigate(source)
            try waitForFiles("исходный файл")
            let info = try dragFromTable(["Смета.csv"])
            let places = try section("Места")
            for node in try [section("Быстрый доступ"), places, member("Сеть", of: places)] {
                try dropOnTree(info, node, as: [])
            }
            try expect(view.window?.attachedSheet == nil && !explorer.busy && !explorer.undoAvailable,
                       "недопустимый сброс вызвал действие")
            try verifyDisk("baseline")
        case .cancelTrash, .undoTrash:
            try checkPlacesTrash(confirm: scenario == .undoTrash)
        }
        print("PASS · " + scenario.rawValue)
    }

    private func checkNetworkContents() throws {
        let system = explorer.mountedVolumes
        defer { explorer.mountedVolumes = system; view.rebuildTree() }
        for mounted in [false, true] {
            explorer.mountedVolumes = { mounted ? [SidebarVolume(url: self.target, name: "Тестовый сетевой том", local: false)] : [] }
            view.rebuildTree()
            let places = try section("Места")
            try expect(places.children?.contains { $0.title == "Google Drive" || $0.title == "iCloud Drive" } == false,
                       "фиктивный облачный провайдер на чистом стенде")
            let network = try member("Сеть", of: places)
            view.tree.open(network)
            try expect(view.tree.isItemExpanded(network) && network.children?.count == 1, "открытие списка сетевых томов")
            if mounted {
                let item = try member("Тестовый сетевой том", of: network)
                _ = try rowIcon(item)
                view.tree.open(item)
                try wait("файл на подключённом сетевом томе") {
                    view.tab.location.path == target.path && view.tab.loaded && view.tab.items.contains { $0.name == "Договор.txt" }
                }
            } else {
                let empty = try member("Нет подключённых сетевых томов", of: network)
                try expect(empty.url == nil && view.tree.row(forItem: empty) >= 0, "пустая Сеть")
            }
            if view.tree.isItemExpanded(network) { view.tree.collapseItem(network) }
        }
        print("PASS · empty provider profile, empty Network, injected mounted network volume, its icon and exact navigation")
    }

    private func checkPlacesTrash(confirm: Bool) throws {
        let trash = try member("Корзина", of: section("Места"))
        let urls = (1...2).map { source.appendingPathComponent("Места-\(UUID().uuidString)-\($0).bin") }
        let bytes = [Data([0, 0xff, 1]), Data([2, 0, 0x80])]
        for (url, data) in zip(urls, bytes) { try data.write(to: url, options: .withoutOverwriting) }
        view.navigate(source)
        try waitForFiles("PLACES файлы для Корзины")
        let drag = try dragFromTable(urls.map(\.lastPathComponent))
        try select(["Договор.txt"]) // The drag owns its payload even when the selection changes.
        var result: OperationResult?
        var prompts = [String]()
        view.testingResult = { result = $0 }
        if confirm {
            view.testingAlert = { alert in
                guard alert.messageText == "Переместить в Корзину?" else { return .alertFirstButtonReturn }
                prompts.append(alert.informativeText)
                return .alertSecondButtonReturn
            }
        }
        defer { view.testingResult = nil; view.testingAlert = nil }
        pointDrag(drag, at: trash)
        let index = NSOutlineViewDropOnItemIndex
        let feedback = view.outlineView(view.tree, validateDrop: drag, proposedItem: trash, proposedChildIndex: index)
        try expect(!feedback.isEmpty, "Корзина отклонила тестовое перетаскивание")
        try expect(view.outlineView(view.tree, acceptDrop: drag, item: trash, childIndex: index), "сброс не принят")
        if confirm {
            try wait("два объекта в системной Корзине") { !explorer.busy && result != nil }
            let moved = result?.trashLocations ?? [:]
            try expect(prompts.count == 1 && prompts[0].contains("2") && moved.count == 2, "нет одного подтверждения для двух объектов")
            for (url, data) in zip(urls, bytes) {
                guard let location = moved[url] else { throw CocoaError(.fileNoSuchFile) }
                try expect(!FileOperations.exists(url) && (try? Data(contentsOf: location)) == data, "байты в Корзине: " + url.path)
            }
            key(6, "z", .command)
            try wait("один Undo для группы") { !explorer.busy && urls.allSatisfy(FileOperations.exists) }
            try expect(moved.values.allSatisfy { !FileOperations.exists($0) }, "копия осталась в Корзине")
        } else {
            try wait("настоящая панель подтверждения") { view.window?.attachedSheet != nil }
            try expect(result == nil && urls.allSatisfy(FileOperations.exists), "изменение диска до подтверждения")
            key(53, "\u{1b}", window: view.window?.attachedSheet)
            try wait("отмена панели") { view.window?.attachedSheet == nil }
            try expect(result == nil && !explorer.redoAvailable, "после Esc появилась операция")
        }
        for (url, data) in zip(urls, bytes) {
            try expect(try Data(contentsOf: url) == data, "путь и байты после операции: " + url.path)
        }
        try expect(!explorer.undoAvailable && content(source.appendingPathComponent("Договор.txt")) == "Новая редакция договора.\n",
                   "изменились история или постороннее выделение")
    }
}
