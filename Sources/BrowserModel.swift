import AppKit
import UniformTypeIdentifiers

struct Entry: Equatable {
    let url: URL
    let name: String
    let folder: Bool
    let symbolic: Bool
    let date: Date?
    let size: Int64
    let kind: String

    init(_ url: URL) {
        self.url = url
        let resource = try? url.resourceValues(forKeys: Self.keys)
        name = url.lastPathComponent
        folder = resource?.isDirectory == true && resource?.isPackage != true
        symbolic = resource?.isSymbolicLink == true
        date = resource?.contentModificationDate
        size = Int64(resource?.fileSize ?? 0)
        kind = symbolic ? "Ссылка" : folder ? "Папка" :
            (UTType(filenameExtension: url.pathExtension)?.localizedDescription ?? "Файл")
    }

    init(trashURL: URL, folder: Bool, date: Date?, size: Int64) {
        self.url = trashURL
        self.name = trashURL.lastPathComponent
        self.folder = folder
        self.symbolic = false
        self.date = date
        self.size = size
        self.kind = folder ? "Папка" : (UTType(filenameExtension: trashURL.pathExtension)?.localizedDescription ?? "Файл")
    }

    static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey
    ]

    static func contents(_ root: URL, query: String, hidden: Bool, cancelled: () -> Bool) throws -> [Entry] {
        let fm = FileManager.default
        let options: FileManager.DirectoryEnumerationOptions = hidden ? [] : [.skipsHiddenFiles]
        func isInternal(_ url: URL) -> Bool { url.lastPathComponent.hasPrefix(".Проводник-") }
        if query.isEmpty {
            let items = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys), options: options)
            return items.lazy.filter { !isInternal($0) }.map { Entry($0) }
        }
        var error: Error?
        let iterator = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys),
                                    options: options.union(.skipsPackageDescendants)) { url, failure in
            if url.standardizedFileURL == root.standardizedFileURL { error = failure }
            return true
        }
        var matches: [Entry] = []
        while let url = iterator?.nextObject() as? URL, !cancelled() {
            if isInternal(url) { iterator?.skipDescendants(); continue }
            if url.lastPathComponent.localizedStandardContains(query) { matches.append(Entry(url)) }
        }
        if let error { throw error }
        return matches
    }
}

final class DirectoryMonitor {
    private var source: DispatchSourceFileSystemObject?
    init?(_ url: URL, changed: @escaping () -> Void) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let monitor = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .delete, .rename, .extend, .attrib, .revoke], queue: .main)
        monitor.setEventHandler(handler: changed)
        monitor.setCancelHandler { close(fd) }
        monitor.activate()
        source = monitor
    }

    deinit { source?.cancel() }
}

final class BrowserTab {
    var history: [URL]
    var cursor = 0
    var location: URL { history[cursor] }
    var items: [Entry] = []
    var selected: Set<String> = []
    var revealSelection = false
    var serviceFile: URL?
    var scroll: NSPoint?
    var query = ""
    var expanded: Set<String> = ["computer"]
    var monitor: DirectoryMonitor?
    var refresh: DispatchWorkItem?
    var loading: StopToken?
    var loaded = false
    var failure: String?
    var sorting = [NSSortDescriptor(key: "name", ascending: true)]

    init(_ url: URL) { history = [url] }

    func visit(_ url: URL) {
        guard url != location else { return }
        history.removeSubrange((cursor + 1)..<history.count)
        history.append(url)
        cursor += 1
        reset()
    }

    func historyStep(_ amount: Int) -> Bool {
        guard history.indices.contains(cursor + amount) else { return false }
        cursor += amount
        reset()
        return true
    }

    private func reset() {
        loading?.stop()
        loaded = false
        items = []
        selected = []
        revealSelection = false
        serviceFile = nil
        query = ""
        scroll = nil
    }

    func sorted(_ entries: [Entry]) -> [Entry] {
        let descriptor = sorting.first
        let ascending = descriptor?.ascending ?? true
        return entries.sorted { a, b in
            if a.folder != b.folder { return a.folder }
            let ordering: ComparisonResult
            switch descriptor?.key {
            case "date": ordering = (a.date ?? .distantPast).compare(b.date ?? .distantPast)
            case "size": ordering = a.size == b.size ? .orderedSame : a.size < b.size ? .orderedAscending : .orderedDescending
            case "kind": ordering = a.kind.localizedStandardCompare(b.kind)
            default: ordering = .orderedSame
            }
            let order = ordering == .orderedSame ? a.name.localizedStandardCompare(b.name) : ordering
            if order == .orderedSame { return a.url.path < b.url.path }
            return ascending ? order == .orderedAscending : order == .orderedDescending
        }
    }
}

final class AccessStore {
    struct Grant: Codable {
        var displayPath: String
        var bookmark: Data
    }
    private let defaults: UserDefaults
    private(set) var locations: [URL] = []
    private(set) var missing: [String] = []
    private var scoped: [URL] = []
    private var records: [Grant]
    private let lock = NSLock()

    init(defaults: UserDefaults) {
        self.defaults = defaults
        records = defaults.data(forKey: "permissions").flatMap { try? JSONDecoder().decode([Grant].self, from: $0) } ?? []
        for index in records.indices {
            var stale = false
            do {
                let url = try URL(resolvingBookmarkData: records[index].bookmark,
                                  options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                  relativeTo: nil, bookmarkDataIsStale: &stale)
                guard url.startAccessingSecurityScopedResource() else {
                    missing.append(records[index].displayPath)
                    continue
                }
                scoped.append(url)
                if FileOperations.exists(url) {
                    locations.append(url.standardizedFileURL)
                    if stale, let bookmark = try? url.bookmarkData(options: .withSecurityScope) {
                        records[index].bookmark = bookmark
                    }
                    records[index].displayPath = url.path
                } else { missing.append(records[index].displayPath) }
            } catch { missing.append(records[index].displayPath) }
        }
        save()
    }

    func add(_ url: URL) throws {
        let real = url.resolvingSymlinksInPath().standardizedFileURL
        let active = url.startAccessingSecurityScopedResource()
        if active { scoped.append(url) }
        let bookmark = try url.bookmarkData(options: .withSecurityScope)
        records.removeAll { $0.displayPath == real.path || $0.displayPath == url.path }
        records.append(Grant(displayPath: real.path, bookmark: bookmark))
        missing.removeAll { $0 == real.path || $0 == url.path }
        lock.lock()
        if !locations.contains(real) { locations.append(real) }
        lock.unlock()
        save()
    }

    func root(for url: URL) -> URL? {
        let path = url.standardizedFileURL.path
        lock.lock()
        defer { lock.unlock() }
        return locations.filter { path == $0.path || path.hasPrefix($0.path == "/" ? "/" : $0.path + "/") }
            .max { $0.path.count < $1.path.count }
    }

    private func save() { defaults.set(try? JSONEncoder().encode(records), forKey: "permissions") }
    deinit { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
}

final class TreeNode {
    enum Kind { case group, computer, network, trash, message, root, folder, favorite, missing }

    let title: String
    let key: String
    let url: URL?
    let kind: Kind
    let symbol: String
    let iconURL: URL?
    var group: Bool { kind == .group }
    var children: [TreeNode]?
    var loading = false

    init(title: String, key: String, url: URL? = nil, kind: Kind = .folder, symbol: String = "folder", iconURL: URL? = nil, children: [TreeNode]? = nil) {
        self.title = title
        self.key = key
        self.url = url
        self.children = children
        self.kind = kind
        self.symbol = symbol
        self.iconURL = iconURL
    }
}
