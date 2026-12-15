import AppKit

enum Command: String, CaseIterable {
    case choose, newWindow, newTab, close, quit, open, openInNewTab, rename, newFolder, newFile, trash, delete
    case copy, cut, paste, movePaste, copyPath, duplicate, undo, redo, selectAll, deselect
    case back, forward, up, address, search, refresh, hidden, pin, unpin, quickLook, nextTab, prevTab
    case pasteIntoFolder, revealLocation, groupInFolder, openWith, createZIP, addToZIP, extractZIP, properties, share, configureShare

    var title: String {
        switch self {
        case .choose: "Выбрать доступную папку…"
        case .newWindow: "Новое окно"
        case .newTab: "Новая вкладка"
        case .close: "Закрыть"
        case .quit: "Завершить «Проводник»"
        case .open: "Открыть"
        case .openWith: "Открыть с помощью"
        case .share: "Поделиться…"
        case .configureShare: "Настроить способы отправки…"
        case .createZIP: "Создать ZIP"
        case .addToZIP: "Добавить в ZIP…"
        case .extractZIP: "Извлечь всё…"
        case .properties: "Свойства"
        case .openInNewTab: "Открыть в новой вкладке"
        case .rename: "Переименовать"
        case .newFolder: "Новая папка"
        case .newFile: "Новый пустой файл"
        case .trash: "Переместить в Корзину"
        case .delete: "Удалить окончательно…"
        case .copy: "Копировать"
        case .cut: "Вырезать"
        case .paste: "Вставить"
        case .pasteIntoFolder: "Вставить в эту папку"
        case .revealLocation: "Открыть расположение файла"
        case .groupInFolder: "Новая папка из выделенного…"
        case .movePaste: "Переместить сюда"
        case .copyPath: "Копировать путь"
        case .duplicate: "Дублировать"
        case .undo: "Отменить"
        case .redo: "Повторить"
        case .selectAll: "Выделить всё"
        case .deselect: "Снять выделение"
        case .back: "Назад"
        case .forward: "Вперёд"
        case .up: "В родительскую папку"
        case .address: "Ввести путь"
        case .search: "Поиск"
        case .refresh: "Обновить"
        case .hidden: "Показать скрытые объекты"
        case .pin: "Закрепить или открепить"
        case .unpin: "Открепить"
        case .quickLook: "Быстрый просмотр"
        case .nextTab: "Следующая вкладка"
        case .prevTab: "Предыдущая вкладка"
        }
    }

    var shortcut: (String, NSEvent.ModifierFlags) {
        let cmd: NSEvent.ModifierFlags = .command
        return switch self {
        case .choose: ("", [])
        case .newWindow: ("n", cmd)
        case .newTab: ("t", cmd)
        case .close: ("w", cmd)
        case .quit: ("q", cmd)
        case .open: ("o", cmd)
        case .properties: ("i", cmd)
        case .openInNewTab, .unpin, .pasteIntoFolder, .revealLocation, .groupInFolder, .openWith,
             .createZIP, .addToZIP, .extractZIP, .share, .configureShare: ("", [])
        case .rename: ("\r", cmd)
        case .newFolder: ("n", [.command, .shift])
        case .newFile: ("n", [.command, .option])
        case .trash: ("\u{8}", [])
        case .delete: ("\u{8}", cmd)
        case .copy: ("c", cmd)
        case .cut: ("x", cmd)
        case .paste: ("v", cmd)
        case .movePaste: ("v", [.command, .option])
        case .copyPath: ("c", [.command, .option])
        case .duplicate: ("d", cmd)
        case .undo: ("z", cmd)
        case .redo: ("z", [.command, .shift])
        case .selectAll: ("a", cmd)
        case .deselect: ("a", [.command, .option])
        case .back: ("[", cmd)
        case .forward: ("]", cmd)
        case .up: (String(UnicodeScalar(NSUpArrowFunctionKey)!), cmd)
        case .address: ("g", [.command, .shift])
        case .search: ("f", cmd)
        case .refresh: (String(UnicodeScalar(NSF5FunctionKey)!), [])
        case .hidden: (".", cmd)
        case .pin: ("t", [.command, .control])
        case .quickLook: ("", [])
        case .nextTab: ("\t", .control)
        case .prevTab: ("\t", [.control, .shift])
        }
    }

    static func key(_ event: NSEvent) -> Command? {
        let flags = event.modifierFlags.intersection([.shift, .control, .command, .option])
        let code = event.keyCode
        if flags.isEmpty {
            switch code {
            case 36, 76: return .open
            case 49: return .quickLook
            case 51, 117: return .trash
            case 120: return .rename
            case 96: return .refresh
            default: return nil
            }
        }
        if code == 36 && (flags == .shift || flags == .command) { return .rename }
        if code == 51 && flags == .command { return .delete }
        if code == 125 && flags == .command { return .open }
        if code == 126 && flags == .command { return .up }
        if code == 48 && flags == .control { return .nextTab }
        if code == 48 && flags == [.control, .shift] { return .prevTab }
        guard flags.contains(.command) else { return nil }
        let ansi: [UInt16: String] = [0:"a", 2:"d", 3:"f", 5:"g", 6:"z", 7:"x", 8:"c", 9:"v",
                                       17:"t", 31:"o", 34:"i", 12:"q", 13:"w", 30:"]", 33:"[", 45:"n", 47:"."]
        let key = ansi[code] ?? event.charactersIgnoringModifiers?.lowercased()
        return allCases.first { $0.shortcut.1 == flags && $0.shortcut.0 == key }
    }

    var textAction: Selector? {
        switch self {
        case .copy: #selector(NSText.copy(_:))
        case .cut: #selector(NSText.cut(_:))
        case .paste: #selector(NSText.paste(_:))
        case .selectAll: #selector(NSText.selectAll(_:))
        default: nil
        }
    }
}
