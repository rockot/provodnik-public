import Darwin
import Foundation
import ZIPFoundation

enum ZIPExtraction {
    private struct Node {
        let parts: [String]
        let entry: ZIPFoundation.Entry?
        var type: ZIPFoundation.Entry.EntryType { entry?.type ?? .directory }
        var name: String { parts.joined(separator: "/") }
    }

    private struct Contents {
        let caseSensitive: Bool
        var nodes: [String: Node] = [:]
        var links: [String: String] = [:]

        func key(_ parts: [String]) -> String {
            let name = parts.joined(separator: "/").precomposedStringWithCanonicalMapping
            return caseSensitive ? name : name.folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        }

        mutating func add(_ entry: ZIPFoundation.Entry) throws {
            let path = entry.path
            let name = entry.type == .directory && path.hasSuffix("/") ? String(path.dropLast()) : path
            let parts = try ZIPExtraction.parts(name, link: false)
            for count in 1...parts.count {
                let prefix = Array(parts.prefix(count))
                let index = key(prefix)
                let item = Node(parts: prefix, entry: count == parts.count ? entry : nil)
                if let previous = nodes[index] {
                    guard previous.parts == prefix, previous.type == .directory, item.type == .directory,
                          previous.entry == nil || item.entry == nil else { throw ZIPUpdateError.entry(name) }
                    if item.entry == nil { continue }
                }
                nodes[index] = item
            }
        }

        func validateLinks(token: StopToken) throws {
            var edges: [String: [String]] = [:]
            for (index, node) in nodes where node.type == .directory {
                edges[key(Array(node.parts.dropLast())), default: []].append(index)
            }
            for (link, target) in links {
                try token.check()
                let node = nodes[link]!
                let parent = Array(node.parts.dropLast())
                var location = parent
                var pending = ArraySlice(try ZIPExtraction.parts(target, link: true))
                var hops = 0
                while let component = pending.popFirst() {
                    try token.check()
                    switch component {
                    case ".": continue
                    case "..":
                        guard !location.isEmpty else { throw ZIPUpdateError.entry(node.name) }
                        location.removeLast()
                    default:
                        location.append(component)
                        if let next = links[key(location)] {
                            hops += 1
                            guard hops <= 40 else { throw ZIPUpdateError.entry(node.name) }
                            location.removeLast()
                            pending = ArraySlice(try ZIPExtraction.parts(next, link: true) + pending)
                        } else if nodes[key(location)]?.type == .file && !pending.isEmpty {
                            throw ZIPUpdateError.entry(node.name)
                        }
                    }
                }
                let destination = key(location)
                if location.isEmpty || nodes[destination]?.type == .directory {
                    edges[key(parent), default: []].append(destination)
                }
            }
            var active = Set<String>()
            var done = Set<String>()
            var pending = [(name: "", exiting: false)]
            while let point = pending.popLast() {
                try token.check()
                if point.exiting {
                    active.remove(point.name)
                    done.insert(point.name)
                } else if !done.contains(point.name) {
                    guard active.insert(point.name).inserted else { throw ZIPUpdateError.entry(point.name.isEmpty ? "." : point.name) }
                    pending.append((point.name, true))
                    pending.append(contentsOf: (edges[point.name] ?? []).map { ($0, false) })
                }
            }
        }
    }

    static func write(_ source: URL, into root: Int32, at stage: URL, token: StopToken, hook: FileOperations.Hook) throws {
        let (archive, entries) = try ZIPUpdate.checkedArchive(source, token: token)
        let volume = try? stage.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        var content = Contents(caseSensitive: volume?.volumeSupportsCaseSensitiveNames == true)
        for entry in entries {
            try token.check()
            try content.add(entry)
            if entry.type == .symlink {
                var bytes = Data()
                try ZIPUpdate.read(entry, from: archive, token: token) { bytes.append($0) }
                guard let target = String(data: bytes, encoding: .utf8) else { throw ZIPUpdateError.entry(entry.path) }
                content.links[content.key(try parts(entry.path, link: false))] = target
            }
        }
        try content.validateLinks(token: token)

        let directories = content.nodes.values.filter { $0.type == .directory }.sorted { $0.parts.count < $1.parts.count }
        for node in directories {
            try token.check()
            try withParent(of: node, in: root, at: stage) { parent, name, url in
                guard mkdirat(parent, name, 0o755) == 0 else { throw diskError(url) }
            }
        }
        for entry in entries where entry.type == .file {
            try token.check()
            let node = Node(parts: try parts(entry.path, link: false), entry: entry)
            try withParent(of: node, in: root, at: stage) { parent, name, url in
                let descriptor = openat(parent, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
                guard descriptor >= 0 else { throw diskError(url) }
                let output = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
                try ZIPUpdate.read(entry, from: archive, token: token) { data in
                    do { try output.write(contentsOf: data) }
                    catch {
                        let failure = error as NSError
                        throw NSError(domain: failure.domain, code: failure.code,
                                      userInfo: [NSFilePathErrorKey: url.path, NSUnderlyingErrorKey: error])
                    }
                }
                try output.close()
                try hook(.wroteExtractedEntry, url)
            }
        }
        for (link, target) in content.links {
            try token.check()
            let node = content.nodes[link]!
            try withParent(of: node, in: root, at: stage) { parent, name, url in
                guard symlinkat(target, parent, name) == 0 else { throw diskError(url) }
            }
        }
    }

    private static func parts(_ name: String, link: Bool) throws -> [String] {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let first = parts.first.map { Array($0.utf8.prefix(2)) } ?? []
        let drive = first.count == 2 && first[1] == 58 && ((65...90).contains(first[0]) || (97...122).contains(first[0]))
        guard !name.contains("\\"), !name.contains("\0"), !drive, !parts.isEmpty,
              parts.allSatisfy({ !$0.isEmpty && (link || ($0 != "." && $0 != "..")) }) else { throw ZIPUpdateError.entry(name) }
        return parts
    }

    private static func withParent(of node: Node, in root: Int32, at stage: URL,
                                   perform: (Int32, String, URL) throws -> Void) throws {
        var parent = root
        var location = stage
        defer { if parent != root { close(parent) } }
        for part in node.parts.dropLast() {
            location.appendPathComponent(part)
            let next = openat(parent, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard next >= 0 else { throw diskError(location) }
            if parent != root { close(parent) }
            parent = next
        }
        let name = node.parts.last!
        try perform(parent, name, location.appendingPathComponent(name))
    }

    private static func diskError(_ url: URL) -> Error {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
    }
}
