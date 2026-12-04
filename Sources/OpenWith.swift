import AppKit
import CoreServices
import UniformTypeIdentifiers

final class PinnedEditor {
    private let defaults: UserDefaults
    private let key = "openWith.pinnedApplication"
    private var scopedURL: URL?
    private(set) var url: URL?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        guard let record = defaults.dictionary(forKey: key), let path = record["path"] as? String else { return }
        url = URL(fileURLWithPath: path, isDirectory: true)
        var stale = false
        if let bookmark = record["bookmark"] as? Data,
           let restored = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                   relativeTo: nil, bookmarkDataIsStale: &stale) {
            use(restored)
            if stale || restored.path != path { save(restored) }
        }
    }

    func set(_ application: URL?) {
        use(application)
        if let application { save(application) }
        else { defaults.removeObject(forKey: key) }
    }

    private func use(_ application: URL?) {
        let previous = scopedURL
        scopedURL = application?.startAccessingSecurityScopedResource() == true ? application : nil
        previous?.stopAccessingSecurityScopedResource()
        url = application
    }

    private func save(_ application: URL) {
        var record: [String: Any] = ["path": application.path]
        record["bookmark"] = try? application.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
        defaults.set(record, forKey: key)
    }

    deinit { scopedURL?.stopAccessingSecurityScopedResource() }
}

struct DocumentApplications {
    let candidates: (URL) -> [URL]
    let accepts: (URL, URL) -> Bool
    let launch: ([URL], URL, @escaping (Error?) -> Void) -> Void

    static let system = DocumentApplications(
        candidates: { NSWorkspace.shared.urlsForApplications(toOpen: $0) },
        accepts: { file, application in
            var accepts: DarwinBoolean = false
            let result = LSCanURLAcceptURL(file as CFURL, application as CFURL, .all, .acceptDefault, &accepts)
            return result == noErr && accepts.boolValue
        },
        launch: { files, application, completion in
            NSWorkspace.shared.open(files, withApplicationAt: application, configuration: NSWorkspace.OpenConfiguration()) {
                _, error in completion(error)
            }
        }
    )

    func common(for files: [URL]) -> [URL] {
        guard let first = files.first else { return [] }
        func normalized(_ file: URL) -> Set<URL> {
            Set(candidates(file).map { $0.resolvingSymlinksInPath().standardizedFileURL })
        }
        let matching = files.dropFirst().reduce(normalized(first)) { common, file in
            common.isEmpty ? common : common.intersection(normalized(file))
        }
        return matching.sorted {
            let order = Self.title($0).localizedStandardCompare(Self.title($1))
            return order == .orderedSame ? $0.path < $1.path : order == .orderedAscending
        }
    }

    static func title(_ application: URL) -> String {
        let fallback = application.deletingPathExtension().lastPathComponent
        let localized = Bundle(url: application)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        return localized ?? fallback
    }
}

enum OpenWithError: LocalizedError {
    case missing(URL)
    case incompatible(URL, URL)
    case launch(URL, [URL], Error)

    var errorDescription: String? {
        switch self {
        case .missing(let app):
            return "Приложение «\(DocumentApplications.title(app))» недоступно: \(app.path)"
        case .incompatible(let app, let file):
            return "Приложение «\(DocumentApplications.title(app))» не поддерживает файл: \(file.path)"
        case .launch(let app, let files, let error):
            return "Не удалось открыть в «\(DocumentApplications.title(app))»:\n"
                + files.map(\.path).joined(separator: "\n") + "\n" + error.localizedDescription
        }
    }
}
