import Foundation
import CryptoKit
import Darwin
import ZIPFoundation

enum ZIPUpdateError: LocalizedError {
    case damaged, encrypted, unsupported
    case entry(String)
    case changedContents

    var errorDescription: String? {
        switch self {
        case .damaged: return "ZIP повреждён или имеет неверный формат."
        case .encrypted: return "ZIP защищён паролем или зашифрован."
        case .unsupported: return "Этот формат или размер оглавления ZIP не поддерживается."
        case .entry(let name): return "Недопустимый путь или тип записи: \(name)"
        case .changedContents: return "Проверка подготовленного ZIP не подтвердила состав или данные записей."
        }
    }
}

enum ZIPUpdate {
    private struct Record: Equatable {
        let type: ZIPFoundation.Entry.EntryType
        let sha256: SHA256.Digest
    }

    private struct Snapshot {
        var entries: [String: Record] = [:]
        var roots: Set<String> = []
    }

    static func append(_ sources: [URL], to stagingCopy: URL, original: URL, token: StopToken,
                       hook: FileOperations.Hook, conflict: FileOperations.ConflictHandler) throws -> [URL] {
        let originalState = try snapshot(stagingCopy, token: token)
        var expected = originalState.entries
        var roots = originalState.roots
        var additions: [(URL, String)] = []
        var skipped: [URL] = []
        let fm = FileManager.default
        for source in sources {
            try token.check()
            let name = source.lastPathComponent.precomposedStringWithCanonicalMapping
            var candidate = name
            _ = try entryName(name)
            if roots.contains(name) {
                let folder = try fm.attributesOfItem(atPath: source.path)[.type] as? FileAttributeType == .typeDirectory
                candidate = alternativeName(name, directory: folder, reserved: roots)
                let reply = conflict(FileConflict(incoming: source, existing: original.appendingPathComponent(name),
                                                  alternative: original.appendingPathComponent(candidate), canMerge: false))
                switch reply {
                case .keepBoth: break
                case .skip: skipped.append(source); continue
                default: throw OperationError.cancelled
                }
            }
            roots.insert(candidate)
            additions.append((source, candidate))
        }
        guard !additions.isEmpty else { return skipped }
        try write(additions, to: stagingCopy, mode: .update, expected: &expected, token: token, hook: hook)
        guard try snapshot(stagingCopy, token: token).entries == expected else { throw ZIPUpdateError.changedContents }
        return skipped
    }

    static func create(_ sources: [URL], at temp: URL, token: StopToken, hook: FileOperations.Hook) throws {
        var reserved = Set<String>()
        var additions: [(URL, String)] = []
        for source in sources {
            try token.check()
            let name = try entryName(source.lastPathComponent)
            let folder = try FileManager.default.attributesOfItem(atPath: source.path)[.type] as? FileAttributeType == .typeDirectory
            let root = reserved.contains(name) ? alternativeName(name, directory: folder, reserved: reserved) : name
            reserved.insert(root)
            additions.append((source, root))
        }
        var expected: [String: Record] = [:]
        try write(additions, to: temp, mode: .create, expected: &expected, token: token, hook: hook)
        guard try snapshot(temp, token: token).entries == expected else { throw ZIPUpdateError.changedContents }
    }

    private static func alternativeName(_ name: String, directory: Bool, reserved: Set<String>) -> String {
        let stem = directory ? name : (name as NSString).deletingPathExtension
        let ext = directory ? "" : (name as NSString).pathExtension
        let suffix = ext.isEmpty ? "" : "." + ext
        var number = 2
        while reserved.contains("\(stem) (\(number))\(suffix)") { number += 1 }
        return "\(stem) (\(number))\(suffix)"
    }

    private static func write(_ additions: [(URL, String)], to copy: URL, mode: Archive.AccessMode,
                              expected: inout [String: Record],
                              token: StopToken, hook: FileOperations.Hook) throws {
        let archive = try Archive(url: copy, accessMode: mode)
        let fm = FileManager.default

        func add(_ url: URL, as name: String) throws {
            try token.check()
            try hook(.beforeArchiveEntry, url)
            _ = try entryName(name)
            let attributes = try fm.attributesOfItem(atPath: url.path)
            let modified = attributes[.modificationDate] as? Date ?? Date()
            let permissions = (attributes[.posixPermissions] as? NSNumber)?.uint16Value
            var type: ZIPFoundation.Entry.EntryType
            var entryPath = name
            var size: Int64 = 0
            let provider: Provider
            var handle: FileHandle?
            defer { try? handle?.close() }

            switch attributes[.type] as? FileAttributeType {
            case .typeDirectory:
                type = .directory
                entryPath += "/"
                provider = { _, _ in Data() }
            case .typeSymbolicLink:
                type = .symlink
                let bytes = Data(try fm.destinationOfSymbolicLink(atPath: url.path).utf8)
                size = Int64(bytes.count)
                provider = { _, _ in bytes }
            case .typeRegular:
                type = .file
                guard let length = attributes[.size] as? NSNumber else { throw OperationError.unavailable(url) }
                size = length.int64Value
                let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
                guard fd >= 0 else {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
                }
                let opened = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
                handle = opened
                var info = stat()
                guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size == size else {
                    throw OperationError.changed(url)
                }
                provider = { _, requested in
                    guard requested > 0 else { return Data() }
                    let data = try opened.read(upToCount: requested) ?? Data()
                    guard data.count == requested else { throw OperationError.changed(url) }
                    return data
                }
            default:
                throw ZIPUpdateError.entry(url.path)
            }

            var digest = SHA256()
            guard size >= 0, entryPath.utf8.count <= Int(UInt16.max) else { throw ZIPUpdateError.entry(name) }
            try archive.addEntry(with: entryPath, type: type, uncompressedSize: size, modificationDate: modified,
                                 permissions: permissions, compressionMethod: .deflate) { position, count in
                try token.check()
                let data = try provider(position, count)
                digest.update(data: data)
                return data
            }
            expected[name] = Record(type: type, sha256: digest.finalize())
            try hook(.wroteArchiveEntry, url)
            try token.check()
            if type == .directory {
                let children = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
                for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                    try add(child, as: name + "/" + child.lastPathComponent.precomposedStringWithCanonicalMapping)
                }
            }
        }

        for (source, name) in additions { try add(source, as: name) }
    }

    private static func snapshot(_ zip: URL, token: StopToken) throws -> Snapshot {
        let (archive, entries) = try checkedArchive(zip, token: token)
        var snapshot = Snapshot()
        for entry in entries {
            try token.check()
            let name = try entryName(entry.path)
            guard snapshot.entries[name] == nil else { throw ZIPUpdateError.entry(name) }
            var hash = SHA256()
            try read(entry, from: archive, token: token) { hash.update(data: $0) }
            snapshot.entries[name] = Record(type: entry.type, sha256: hash.finalize())
            if let root = name.split(separator: "/").first { snapshot.roots.insert(String(root)) }
            // Some macOS ZIP tools write UTF-8 bytes without setting the UTF-8 flag.
            if let alternate = try? entryName(entry.path(using: .utf8)),
               let root = alternate.split(separator: "/").first { snapshot.roots.insert(String(root)) }
        }
        for name in snapshot.entries.keys {
            var parent = name
            while let separator = parent.lastIndex(of: "/") {
                parent = String(parent[..<separator])
                if let record = snapshot.entries[parent], record.type != .directory { throw ZIPUpdateError.entry(name) }
            }
        }
        return snapshot
    }

    static func checkedArchive(_ zip: URL, token: StopToken) throws -> (Archive, [ZIPFoundation.Entry]) {
        let archive: Archive
        let entries: [ZIPFoundation.Entry]
        do {
            archive = try Archive(url: zip, accessMode: .read)
            entries = try archive.checkedEntries(beforeEntry: token.check)
        } catch ZIPInspectionError.encrypted { throw ZIPUpdateError.encrypted }
        catch ZIPInspectionError.unsupported { throw ZIPUpdateError.unsupported }
        catch OperationError.cancelled { throw OperationError.cancelled }
        catch { throw ZIPUpdateError.damaged }
        return (archive, entries)
    }

    static func read(_ entry: ZIPFoundation.Entry, from archive: Archive, token: StopToken,
                     consume: (Data) throws -> Void) throws {
        var size: UInt64 = 0
        var writeError: Error?
        do {
            let crc = try archive.extract(entry) { bytes in
                try token.check()
                let length = UInt64(bytes.count)
                guard length <= entry.uncompressedSize - size else { throw ZIPUpdateError.damaged }
                size += length
                do { try consume(bytes) }
                catch { writeError = error; throw error }
            }
            guard crc == entry.checksum, size == entry.uncompressedSize else { throw ZIPUpdateError.damaged }
        } catch OperationError.cancelled { throw OperationError.cancelled }
        catch { throw writeError ?? ZIPUpdateError.damaged }
    }

    private static func entryName(_ path: String) throws -> String {
        let normalized = path.precomposedStringWithCanonicalMapping
        let name = normalized.hasSuffix("/") ? String(normalized.dropLast()) : normalized
        guard !name.contains("\\"), !name.contains("\0"), !name.isEmpty,
              name.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
        else { throw ZIPUpdateError.entry(path) }
        return name
    }
}
