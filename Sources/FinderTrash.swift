import AppKit

// Tab history uses a distinct URL scheme so ordinary file operations cannot target a Trash view.
// The query distinguishes identically named entries from the Trash on different volumes.
enum FinderTrash {
    static let root = URL(string: "provodnik-trash:/")!
    static func contains(_ url: URL) -> Bool { url.scheme == root.scheme }

    static func parent(of url: URL) -> URL {
        url.pathComponents.count <= 2 ? root : url.deletingLastPathComponent()
    }

    static func title(_ url: URL) -> String {
        url == root ? "Корзина" : url.lastPathComponent
    }

    static func address(_ url: URL) -> String {
        url == root ? "Корзина" : "Корзина" + url.path
    }

    private typealias Descriptor = NSAppleEventDescriptor
    private static func code(_ string: String) -> UInt32 {
        string.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }
    private static func object(_ kind: String, _ form: String, _ selector: Descriptor, in container: Descriptor) -> Descriptor {
        let record = Descriptor.record()
        record.setDescriptor(Descriptor(typeCode: code(kind)), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(Descriptor(enumCode: code(form)), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(selector, forKeyword: AEKeyword(keyAEKeyData))
        record.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        return record.coerce(toDescriptorType: typeObjectSpecifier)!
    }

    private static func property(_ name: String, of container: Descriptor) -> Descriptor {
        object("prop", "prop", Descriptor(typeCode: code(name)), in: container)
    }

    // Only the read-only Finder "get data" event is sent. No window is opened or activated.
    private static func get(_ reference: Descriptor) throws -> Descriptor {
        let event = Descriptor(eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEGetData),
                               targetDescriptor: Descriptor(bundleIdentifier: "com.apple.finder"),
                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(reference, forKeyword: AEKeyword(keyDirectObject))
        do {
            let reply = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: 60)
            if let error = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)), error.int32Value != 0 {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(error.int32Value))
            }
            guard let result = reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)) else { throw failure("Finder не вернул содержимое Корзины.") }
            return result
        } catch let error as NSError where error.code == Int(errAEEventNotPermitted) {
            throw failure("Чтобы показать Корзину, разрешите «Проводнику» управлять Finder в Системных настройках → Конфиденциальность и безопасность → Автоматизация.")
        }
    }

    private static func failure(_ text: String) -> NSError {
        NSError(domain: "Provodnik.Trash", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
    }

    private static func every(_ kind: String, in container: Descriptor) -> Descriptor {
        var all = UInt32(kAEAll)
        let ordinal = Descriptor(descriptorType: typeAbsoluteOrdinal, bytes: &all, length: 4)!
        return object(kind, "indx", ordinal, in: container)
    }

    private static func urls(of objects: Descriptor) throws -> [URL] {
        let reply = try get(property("pURL", of: objects))
        return try (0..<reply.numberOfItems).map { index in
            guard let value = reply.atIndex(index + 1)?.stringValue, let url = URL(string: value), url.isFileURL
            else { throw failure("Finder вернул недоступный адрес объекта Корзины.") }
            return url
        }
    }

    private static func container(for location: URL) throws -> Descriptor {
        let trash = property("trsh", of: .null())
        guard location != root else { return trash }
        let components = location.pathComponents.dropFirst()
        guard let first = components.first,
              let base = URLComponents(url: location, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "source" })?.value
        else { throw failure("Недоступная папка Корзины.") }
        // Resolve only folders actually enumerated inside Finder's Trash.
        let expected = URL(fileURLWithPath: base).appendingPathComponent(first)
        let folders = try urls(of: every("cfol", in: trash))
        guard let index = folders.firstIndex(where: { $0.path == expected.path }) else { throw failure("Папка уже перемещена из Корзины.") }
        var parent = try get(object("cfol", "indx", Descriptor(int32: Int32(index + 1)), in: trash))
        guard let actual = try get(property("pURL", of: parent)).stringValue,
              URL(string: actual)?.path == expected.path else { throw ListingError.changed }
        for name in components.dropFirst() { parent = object("cfol", "name", Descriptor(string: name), in: parent) }
        return parent
    }

    private enum ListingError: LocalizedError {
        case changed
        var errorDescription: String? { "Список Корзины изменился. Обновите вкладку." }
    }

    static func contents(_ location: URL, query: String, hidden: Bool, token: StopToken) throws -> [Entry] {
        do { return try read(location, query: query, hidden: hidden, token: token) }
        catch ListingError.changed { return try read(location, query: query, hidden: hidden, token: token) }
    }

    private static func read(_ location: URL, query: String, hidden: Bool, token: StopToken) throws -> [Entry] {
        try token.check()
        let container = try container(for: location)
        var entries: [Entry] = []
        for (kind, folder) in [("cfol", true), ("file", false)] {
            try token.check()
            let objects = every(kind, in: container)
            let paths = try urls(of: objects)
            if paths.isEmpty { continue }
            let dates = try get(property("asmo", of: objects))
            let sizes = folder ? nil : try get(property("ptsz", of: objects))
            try token.check()
            guard dates.numberOfItems == paths.count, sizes == nil || sizes?.numberOfItems == paths.count,
                  try urls(of: objects) == paths else { throw ListingError.changed }
            for (index, path) in paths.enumerated() {
                let name = path.lastPathComponent
                if !hidden && name.hasPrefix(".") || !query.isEmpty && !name.localizedStandardContains(query) { continue }
                var item = URLComponents(url: location.appendingPathComponent(name, isDirectory: folder), resolvingAgainstBaseURL: false)!
                if location == root { item.queryItems = [URLQueryItem(name: "source", value: path.deletingLastPathComponent().path)] }
                guard let url = item.url else { continue }
                let size = sizes?.atIndex(index + 1)
                entries.append(Entry(trashURL: url, folder: folder, date: dates.atIndex(index + 1)?.dateValue,
                                     size: size?.coerce(toDescriptorType: typeIEEE64BitFloatingPoint).map { Int64($0.doubleValue) } ?? -1))
            }
        }
        return entries
    }
}
