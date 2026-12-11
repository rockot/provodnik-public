import Foundation

struct PatternRename {
    let source: DeletionTarget
    let destination: URL
    let caseOnly: Bool

    var changesName: Bool {
        !source.url.lastPathComponent.utf8.elementsEqual(destination.lastPathComponent.utf8)
    }

    static func supports(_ targets: [DeletionTarget], permits: (URL) -> Bool) -> Bool {
        guard targets.count >= 2 else { return false }
        let folders = Set(targets.filter(\.isDirectory).map { $0.url.path })
        for target in targets {
            guard permits(target.parent), FileManager.default.isWritableFile(atPath: target.parent.path),
                  access(target.parent.path, X_OK) == 0,
                  target.isRegularFile || target.isDirectory,
                  (try? target.url.resourceValues(forKeys: [.isPackageKey]).isPackage) == false
            else { return false }
            var parent = target.parent
            while parent.path != "/" {
                if folders.contains(parent.path) { return false }
                parent.deleteLastPathComponent()
            }
        }
        return true
    }

    static func key(_ url: URL) -> String {
        let path = url.standardizedFileURL.path.precomposedStringWithCanonicalMapping
        if (try? url.deletingLastPathComponent().resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            .volumeSupportsCaseSensitiveNames) == false {
            return path.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        }
        return path
    }

    static func plan(_ pattern: String, for targets: [DeletionTarget]) throws -> [PatternRename] {
        let tokens = try RenameTemplate(pattern)
        var used = Set<String>()
        return try targets.enumerated().map { index, target in
            let original = target.url.lastPathComponent
            let ext = target.isRegularFile ? (original as NSString).pathExtension : ""
            let stem = ext.isEmpty ? original : (original as NSString).deletingPathExtension
            let result = tokens.name(stem, number: index + 1) + (ext.isEmpty ? "" : "." + ext)
            try FileOperations.validate(result, at: target.url)
            let destination = target.parent.appendingPathComponent(result, isDirectory: target.isDirectory)
            let limit = pathconf(target.parent.path, _PC_NAME_MAX)
            guard !result.contains(":"), limit < 0 || result.utf8.count <= limit else {
                throw OperationError.invalid(destination)
            }
            let key = key(destination)
            let own = key == Self.key(target.url)
            guard used.insert(key).inserted, own || !FileOperations.exists(destination) else {
                throw OperationError.collision(destination)
            }
            return PatternRename(source: target, destination: destination, caseOnly: own)
        }
    }
}

private struct RenameTemplate {
    enum Token { case literal(String), name, number(Int) }
    var tokens: [Token] = []

    init(_ pattern: String) throws {
        struct Invalid: LocalizedError {
            var errorDescription: String? { "Введите шаблон с обычным текстом, {name}, {n} или {n:1}…{n:9}." }
        }
        guard !pattern.isEmpty, !pattern.contains("/"), !pattern.contains("\0") else { throw Invalid() }
        var rest = pattern[...]
        while !rest.isEmpty {
            let text = rest.prefix { $0 != "{" && $0 != "}" }
            if !text.isEmpty {
                tokens.append(.literal(String(text)))
                rest = rest.dropFirst(text.count)
                continue
            }
            guard rest.first == "{", let end = rest.firstIndex(of: "}") else { throw Invalid() }
            let token = rest[rest.index(after: rest.startIndex)..<end]
            switch token {
            case "name": tokens.append(.name)
            case "n": tokens.append(.number(1))
            default:
                guard token.count == 3, token.hasPrefix("n:"), let digit = token.utf8.last,
                      (49...57).contains(digit) else { throw Invalid() }
                tokens.append(.number(Int(digit) - 48))
            }
            rest = rest[rest.index(after: end)...]
        }
    }

    func name(_ stem: String, number: Int) -> String {
        tokens.map {
            switch $0 {
            case .literal(let text): return text
            case .name: return stem
            case .number(let width): return String(format: "%0*d", width, number)
            }
        }.joined()
    }
}
