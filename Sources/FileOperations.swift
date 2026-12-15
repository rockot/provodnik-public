import Foundation
import CryptoKit
import Darwin

enum Transfer: String { case copy, move, link, duplicate }
enum ConflictChoice { case skip, keepBoth, replace, merge, stop }
enum OperationPhase {
    case beforeCopy, copyingData, afterCopy, committedDestination, finishedItem
    case beforeTrash, beforeDelete, beforeDeleteClaim, beforeDeleteRestore, beforeDeleteChild
    case beforeGroupMove
    case beforeArchiveStage, beforeArchiveEntry, wroteArchiveEntry, beforeArchiveClaim
    case beforeArchivePublish
    case wroteExtractedEntry
}

struct FileConflict {
    let incoming: URL
    let existing: URL
    let alternative: URL
    let canMerge: Bool
}

enum OperationError: LocalizedError {
    case cancelled, collision(URL), changed(URL), invalid(URL), recovery
    case unavailable(URL), mountedVolume(URL), deletionFailed(URL, Error), retainedDeletion(URL, URL, Error, Bool)
    case retainedGroup([URL], Error, Error)
    case archiveUpdate(URL, Error)
    case archiveExtraction(URL, Error)
    case archiveContainsSource(URL)
    case archiveClaimRetained(URL, URL)
    var errorDescription: String? {
        switch self {
        case .cancelled: return "Операция остановлена."
        case .collision(let url): return "Имя уже занято: \(url.path)"
        case .changed(let url): return "Объект изменился: \(url.path)"
        case .invalid(let url): return "Недопустимое назначение: \(url.path)"
        case .recovery: return "Для продолжения нужно завершить восстановление предыдущей операции."
        case .unavailable(let url): return "Объект недоступен: \(url.path)"
        case .mountedVolume(let url): return "Папка содержит точку монтирования: \(url.path)"
        case .deletionFailed(let url, let error):
            return "Не удалено: \(url.path)\n\(error.localizedDescription)"
        case .retainedDeletion(let url, let retained, let error, let partial):
            let description = partial ? "Папка удалена частично" : "Объект сохранён"
            return "\(description): \(url.path)\nДанные находятся здесь: \(retained.path)\n\(error.localizedDescription)"
        case .retainedGroup(let locations, let cause, let rollback):
            return "\(cause.localizedDescription)\nВозврат остановлен: \(rollback.localizedDescription)\n"
                + "Данные сохранены здесь:\n" + locations.map(\.path).joined(separator: "\n")
        case .archiveUpdate(let archive, let cause):
            return "Архив «\(archive.lastPathComponent)» — \(archive.path)\n\(cause.localizedDescription)"
        case .archiveExtraction(let archive, let cause):
            let error = cause as NSError
            let path = (error.userInfo[NSFilePathErrorKey] as? String).map { "\($0)\n" } ?? ""
            let reason: String
            switch (error.domain, Int32(clamping: error.code)) {
            case (NSPOSIXErrorDomain, EACCES), (NSPOSIXErrorDomain, EPERM): reason = "Нет разрешения на запись."
            case (NSPOSIXErrorDomain, ENOSPC), (NSCocoaErrorDomain, Int32(NSFileWriteOutOfSpaceError)):
                reason = "На диске недостаточно места."
            default: reason = error.localizedDescription
            }
            return "Архив «\(archive.lastPathComponent)» — \(archive.path)\n\(path)\(reason)"
        case .archiveContainsSource(let archive):
            return "В выделение входит сам архив: \(archive.path)"
        case .archiveClaimRetained(let archive, let holding):
            return "Архив изменился. Текущий путь сохранён: \(archive.path)\nЗахваченная версия находится здесь: \(holding.path)"
        }
    }
}

struct OperationResult {
    var completed: [URL] = []
    var skipped: [URL] = []
    var errors: [Error] = []
    var stopped = false
    var trashLocations: [URL: URL] = [:]
    var removedDirectories: [URL] = []
    var changedDirectories: Set<URL> = []
    var isDeletion = false
    var selectCompleted = true
}

struct DeletionTarget {
    let url: URL
    var isRegularFile: Bool { identity.kind == S_IFREG }
    var isDirectory: Bool { identity.kind == S_IFDIR }
    func matches(_ info: stat) -> Bool { identity == ObjectIdentity(info) }
    let parent: URL
    fileprivate let parentIdentity: ObjectIdentity
    fileprivate let identity: ObjectIdentity
}

private struct ObjectIdentity: Equatable, Codable {
    let device: Int32
    let inode: UInt64
    let kind: mode_t
    let birthSeconds: Int
    let birthNanoseconds: Int

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
        kind = info.st_mode & S_IFMT
        birthSeconds = info.st_birthtimespec.tv_sec
        birthNanoseconds = info.st_birthtimespec.tv_nsec
    }
}

final class StopToken: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    func stop() { lock.lock(); stopped = true; lock.unlock() }
    func check() throws {
        lock.lock()
        defer { lock.unlock() }
        if stopped { throw OperationError.cancelled }
    }
}

private final class CopyStatus {
    let token: StopToken
    let firstChunk: () throws -> Void
    var reachedFirstChunk = false
    var failure: Error?

    init(token: StopToken, firstChunk: @escaping () throws -> Void) {
        self.token = token
        self.firstChunk = firstChunk
    }
}

private struct FileStamp: Codable, Equatable {
    let volume: Int32
    let inode: UInt64
    let digest: String
}

private struct RenameStep: Codable {
    let from: URL
    let to: URL
    let stamp: FileStamp
    var historySource: URL? = nil

    var recorded: RenameStep {
        RenameStep(from: historySource ?? from, to: to, stamp: stamp)
    }
}

private struct CrossMove: Codable {
    let from: URL
    let to: URL
    let savedSource: URL
    let sourceStamp: FileStamp
    let destinationStamp: FileStamp
}

private struct ExtractionStage: Codable {
    let url: URL
    let parent: ObjectIdentity
    let item: ObjectIdentity
}

private struct OperationJournal: Codable {
    var undo: [[RenameStep]] = []
    var redo: [[RenameStep]] = []
    var active: [RenameStep] = []
    var pending: RenameStep?
    var temporary: [URL] = []
    var crossMove: CrossMove?
    var history: String?
    var renamingGroup: Bool?
    var grouping: Bool?
    var updatingArchive: Bool?
    var claimingArchive: Bool?
    var extraction: ExtractionStage?
    var restoringGroup: Bool? // The on-disk key also records rollback of an archive update.
}

final class FileOperations {
    typealias ConflictHandler = (FileConflict) -> ConflictChoice
    typealias Hook = (OperationPhase, URL) throws -> Void
    private let fm = FileManager.default
    private let journalURL: URL
    private let storage: URL
    private let hook: Hook
    private let holdingRoot: (URL) -> URL?
    private var journal: OperationJournal
    private let encoder = JSONEncoder()

    init(storage: URL, holdingRoot: @escaping (URL) -> URL? = { _ in nil },
         hook: @escaping Hook = { _, _ in }) throws {
        self.storage = storage
        self.journalURL = storage.appendingPathComponent("operations.json")
        self.holdingRoot = holdingRoot
        self.hook = hook
        try fm.createDirectory(at: storage, withIntermediateDirectories: true)
        if fm.fileExists(atPath: journalURL.path) {
            journal = try JSONDecoder().decode(OperationJournal.self, from: Data(contentsOf: journalURL))
        } else {
            journal = OperationJournal()
        }
    }

    var canUndo: Bool { !journal.undo.isEmpty }
    var canRedo: Bool { !journal.redo.isEmpty }
    var hasExtractionRecovery: Bool { journal.extraction != nil }
    var needsRecovery: Bool {
        journal.pending != nil || journal.crossMove != nil || journal.history != nil
            || journal.grouping == true || journal.renamingGroup == true || journal.updatingArchive == true
            || journal.extraction != nil || !journal.active.isEmpty || !journal.temporary.isEmpty
    }

    static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    static func sameVolume(_ first: URL, _ second: URL) -> Bool {
        var a = stat()
        var b = stat()
        return lstat(first.path, &a) == 0 && stat(second.path, &b) == 0 && a.st_dev == b.st_dev
    }

    static func dropMode(source: URL, target: URL, copy: Bool, move: Bool, link: Bool) -> Transfer {
        if link { return .link }
        if copy { return .copy }
        if move { return .move }
        return sameVolume(source, target) ? .move : .copy
    }

    private func save() throws { try encoder.encode(journal).write(to: journalURL, options: .atomic) }

    private func stamp(_ url: URL, token: StopToken? = nil) throws -> FileStamp {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw posixError(url) }
        var hash = SHA256()
        try hashItem(url, into: &hash, token: token)
        return FileStamp(volume: info.st_dev, inode: info.st_ino,
                         digest: hash.finalize().map { String(format: "%02x", $0) }.joined())
    }

    private func hashItem(_ url: URL, into hash: inout SHA256, token: StopToken?) throws {
        try token?.check()
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw posixError(url) }
        switch info.st_mode & S_IFMT {
        case S_IFLNK:
            let target = try fm.destinationOfSymbolicLink(atPath: url.path)
            hash.update(data: Data("link:\(target.utf8.count):\(target)".utf8))
        case S_IFDIR:
            hash.update(data: Data("directory{".utf8))
            let children = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let name = child.lastPathComponent
                hash.update(data: Data("\(name.utf8.count):\(name)".utf8))
                try hashItem(child, into: &hash, token: token)
            }
            hash.update(data: Data("}".utf8))
        case S_IFREG:
            hash.update(data: Data("file:\(info.st_size):".utf8))
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            while let bytes = try file.read(upToCount: 1024 * 1024), !bytes.isEmpty {
                try token?.check()
                hash.update(data: bytes)
            }
        default:
            throw OperationError.invalid(url)
        }
    }

    private func posixError(_ url: URL) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
    }

    private func rename(_ from: URL, _ to: URL) throws {
        guard renamex_np(from.path, to.path, UInt32(RENAME_EXCL)) == 0 else {
            throw posixError(to)
        }
    }

    private func apply(_ step: RenameStep, token: StopToken? = nil, beforeRename: () throws -> Void = {},
                       renameItem: (() throws -> Void)? = nil) throws {
        guard try stamp(step.from, token: token) == step.stamp else { throw OperationError.changed(step.from) }
        guard !Self.exists(step.to) else { throw OperationError.collision(step.to) }
        journal.pending = step
        try save()
        do {
            try beforeRename()
            try token?.check()
            if let renameItem { try renameItem() }
            else { try rename(step.from, step.to) }
        } catch {
            journal.pending = nil
            try save()
            throw error
        }
        journal.active.append(step.recorded)
        journal.pending = nil
        try save()
    }

    private func move(_ from: URL, _ to: URL, token: StopToken? = nil) throws {
        let original = try stamp(from, token: token)
        try apply(RenameStep(from: from, to: to, stamp: original))
    }

    private func stash(for item: URL) throws -> URL {
        let base: URL
        if Self.sameVolume(item, storage) {
            base = storage.appendingPathComponent("Retained", isDirectory: true)
        } else {
            let location = holdingRoot(item) ?? item.deletingLastPathComponent()
            base = location.appendingPathComponent(".Проводник-резерв", isDirectory: true)
        }
        var info = stat()
        if lstat(base.path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFDIR else { throw OperationError.invalid(base) }
        } else {
            try fm.createDirectory(at: base, withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
        }
        return base.appendingPathComponent(UUID().uuidString)
    }

    private func begin() throws {
        guard !needsRecovery else { throw OperationError.recovery }
    }

    private func finish() throws {
        if !journal.active.isEmpty {
            journal.undo.append(journal.active)
            journal.redo.removeAll()
            journal.active.removeAll()
        }
        try save()
    }

    func newItem(at url: URL, directory: Bool) throws {
        try begin()
        guard !Self.exists(url) else { throw OperationError.collision(url) }
        let temp = try stage(near: url)
        do {
            if directory {
                try fm.createDirectory(at: temp, withIntermediateDirectories: false)
            } else {
                try Data().write(to: temp, options: .withoutOverwriting)
            }
            try publish(temp, to: url)
            try finish()
        } catch {
            try? clean(temp)
            throw error
        }
    }

    func group(_ targets: [DeletionTarget], in folder: URL, token: StopToken,
               permitsParent: (URL) -> Bool) -> OperationResult {
        do {
            try begin()
            let parent = folder.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
            guard !targets.isEmpty, permitsParent(parent),
                  targets.allSatisfy({ $0.parent.path == parent.path }) else { throw OperationError.invalid(folder) }
            guard !Self.exists(folder) else { throw OperationError.collision(folder) }
            journal.grouping = true
            try save()
            do {
                let temp = try stage(near: folder)
                try fm.createDirectory(at: temp, withIntermediateDirectories: false)
                try publish(temp, to: folder)
                for target in targets {
                    try token.check()
                    try hook(.beforeGroupMove, target.url)
                    guard permitsParent(parent), Self.isCurrent(target) else { throw OperationError.changed(target.url) }
                    let destination = folder.appendingPathComponent(target.url.lastPathComponent,
                                                                    isDirectory: target.url.hasDirectoryPath)
                    try move(target.url, destination, token: token)
                }
                try token.check()
            } catch {
                let cause = error
                do {
                    guard journal.pending == nil else { throw OperationError.recovery }
                    try rollbackTransaction()
                } catch OperationError.retainedGroup(let remaining, _, let rollback) {
                    return OperationResult(errors: [OperationError.retainedGroup(remaining, cause, rollback)])
                } catch {
                    let remaining = Array(journal.active.dropFirst().map(\.to))
                    return OperationResult(errors: [OperationError.retainedGroup(remaining, cause, error)])
                }
                if case OperationError.cancelled = cause { return OperationResult(stopped: true) }
                return OperationResult(errors: [cause])
            }
            journal.grouping = nil
            try finish()
            return OperationResult(completed: [folder])
        } catch { return OperationResult(errors: [error]) }
    }

    private func rollbackTransaction() throws {
        for temp in journal.temporary { try clean(temp) }
        while let last = journal.active.last {
            let step = RenameStep(from: last.to, to: last.from, stamp: last.stamp)
            let removingFolder = journal.grouping == true && journal.active.count == 1
            do {
                guard try stamp(step.from) == step.stamp else { throw OperationError.changed(step.from) }
                guard !Self.exists(step.to) else { throw OperationError.collision(step.to) }
                journal.pending = step
                journal.restoringGroup = true
                try save()
                do { try rename(step.from, step.to) }
                catch {
                    journal.pending = nil
                    journal.restoringGroup = nil
                    throw error
                }
            } catch {
                // A failed exclusive rename leaves both paths intact. Keep the remaining files where they are.
                if journal.pending == nil {
                    let remaining = Array(journal.active.dropFirst(journal.grouping == true ? 1 : 0).map(\.to))
                    journal.active.removeAll()
                    journal.grouping = nil
                    journal.renamingGroup = nil
                    journal.updatingArchive = nil
                    try save()
                    throw OperationError.retainedGroup(remaining, OperationError.invalid(step.to), error)
                }
                throw error
            }
            journal.active.removeLast()
            journal.pending = nil
            journal.restoringGroup = nil
            try save()
            if removingFolder { _ = rmdir(step.to.path) }
        }
        journal.grouping = nil
        journal.renamingGroup = nil
        journal.updatingArchive = nil
        try save()
    }

    func updateArchive(_ archive: URL, sources: [DeletionTarget], token: StopToken,
                       permits: (URL) -> Bool,
                       write: (URL, [URL], Hook) throws -> [URL]) -> OperationResult {
        do {
            try begin()
            let parent = archive.deletingLastPathComponent()
            let original = try Self.deletionTarget(archive)
            guard permits(parent), original.identity.kind == S_IFREG else { throw OperationError.unavailable(archive) }
            guard fm.isWritableFile(atPath: archive.path), fm.isWritableFile(atPath: parent.path) else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES),
                              userInfo: [NSFilePathErrorKey: archive.path])
            }
            guard !sources.isEmpty else { throw OperationError.invalid(archive) }
            for source in sources {
                guard Self.isCurrent(source), permits(source.url) else { throw OperationError.unavailable(source.url) }
                if source.identity == original.identity || (source.identity.kind == S_IFDIR
                    && original.url.path.hasPrefix(source.url.path + "/")) {
                    throw OperationError.archiveContainsSource(archive)
                }
            }
            let version = try stamp(original.url, token: token)
            try hook(.beforeArchiveStage, archive)
            let temp = try stage(near: original.url)
            do {
                try copy(original.url, to: temp, token: token)
                guard try stamp(temp, token: token).digest == version.digest else { throw OperationError.changed(archive) }
                let urls = sources.map(\.url)
                let skipped = try write(temp, urls, hook)
                try token.check()
                if skipped.count == sources.count {
                    try clean(temp)
                    return OperationResult(skipped: skipped, selectCompleted: false)
                }
                guard permits(parent), try stamp(original.url, token: token) == version else { throw OperationError.changed(archive) }
                let holding = try stash(for: original.url)
                let claim = RenameStep(from: original.url, to: holding, stamp: version)
                try claimArchive(claim)
                try publish(temp, to: original.url)
                journal.updatingArchive = nil
                try finish()
                return OperationResult(completed: [original.url], skipped: skipped, selectCompleted: false)
            } catch {
                let cause = error
                do {
                    guard journal.pending == nil else { throw OperationError.recovery }
                    try rollbackTransaction()
                } catch {
                    return OperationResult(errors: [OperationError.archiveUpdate(archive, error)], selectCompleted: false)
                }
                throw cause
            }
        } catch OperationError.cancelled {
            return OperationResult(stopped: true, selectCompleted: false)
        } catch {
            return OperationResult(errors: [OperationError.archiveUpdate(archive, error)], selectCompleted: false)
        }
    }

    static func canArchive(_ source: DeletionTarget, permits: (URL) -> Bool) -> Bool {
        permits(source.parent) && (source.identity.kind == S_IFLNK
            || (permits(source.url) && FileManager.default.isReadableFile(atPath: source.url.path)))
    }

    static func extractionSource(_ url: URL) -> DeletionTarget? {
        guard url.pathExtension.lowercased() == "zip", let item = try? deletionTarget(url),
              item.identity.kind == S_IFREG else { return nil }
        return item
    }

    func extractionDestination(_ source: URL, in directory: URL) -> URL {
        let proposed = directory.appendingPathComponent(source.deletingPathExtension().lastPathComponent)
        return Self.exists(proposed) ? alternative(proposed, directory: true) : proposed
    }

    func extractArchive(_ source: DeletionTarget, into destination: URL, token: StopToken, permits: @escaping (URL) -> Bool,
                        write: (Int32, URL, Hook) throws -> Void) -> OperationResult {
        do {
            try begin()
            try token.check()
            let directory = destination.resolvingSymlinksInPath().standardizedFileURL
            let proposed = directory.appendingPathComponent(source.url.deletingPathExtension().lastPathComponent)
            try Self.validate(proposed.lastPathComponent, at: directory)
            guard permits(directory) else { throw OperationError.unavailable(directory) }
            let parent = try Self.openDirectory(directory)
            defer { close(parent) }
            let parentIdentity = try Self.identity(parent, at: directory)
            func checkSource() throws {
                guard Self.isCurrent(source), permits(source.url) else { throw OperationError.unavailable(source.url) }
            }
            func checkDestination() throws {
                guard permits(directory), directory.resolvingSymlinksInPath() == directory,
                      (try? Self.identity(in: AT_FDCWD, name: directory.path, at: directory)) == parentIdentity else {
                    throw OperationError.changed(directory)
                }
            }
            try checkSource()
            try checkDestination()
            try hook(.beforeArchiveStage, proposed)
            let name = ".Проводник-извлечение-" + UUID().uuidString
            let staging = directory.appendingPathComponent(name)
            guard mkdirat(parent, name, 0o700) == 0 else { throw posixError(directory) }
            let descriptor: Int32
            do {
                descriptor = try Self.openDirectory(staging, in: parent, name: name)
            } catch {
                _ = unlinkat(parent, name, AT_REMOVEDIR)
                throw error
            }
            defer { close(descriptor) }
            let reference = ExtractionStage(url: staging, parent: parentIdentity,
                                            item: try Self.identity(descriptor, at: staging))
            journal.extraction = reference
            do {
                try save()
                try write(descriptor, staging) { phase, url in
                    try self.hook(phase, url)
                    try checkDestination()
                }
                try token.check()
                try checkSource()
                try checkDestination()
                let signature = try stamp(staging, token: token)
                let holding = try stash(for: staging)
                var target = Self.exists(proposed) ? alternative(proposed, directory: true) : proposed
                while true {
                    do {
                        let step = RenameStep(from: staging, to: target, stamp: signature, historySource: holding)
                        try apply(step, token: token, beforeRename: {
                            try self.hook(.beforeArchivePublish, target)
                            try checkSource()
                            try checkDestination()
                            guard try Self.identity(in: parent, name: name, at: staging) == reference.item else {
                                throw OperationError.changed(staging)
                            }
                        }, renameItem: {
                            guard renameatx_np(parent, name, parent, target.lastPathComponent, UInt32(RENAME_EXCL)) == 0 else {
                                throw self.posixError(target)
                            }
                        })
                        journal.extraction = nil
                        try finish()
                        return OperationResult(completed: [target], selectCompleted: false)
                    } catch OperationError.collision {
                        target = alternative(proposed, directory: true)
                    } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(EEXIST) {
                        try checkDestination()
                        target = alternative(proposed, directory: true)
                    }
                }
            } catch {
                if journal.pending == nil { try removeExtraction(reference, in: parent) }
                throw error
            }
        } catch OperationError.cancelled {
            return OperationResult(stopped: true, selectCompleted: false)
        } catch {
            return OperationResult(errors: [OperationError.archiveExtraction(source.url, error)], selectCompleted: false)
        }
    }

    private func removeExtraction(_ reference: ExtractionStage, in parent: Int32) throws {
        let url = reference.url
        let name = url.lastPathComponent
        var info = stat()
        if fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW) == 0 {
            let identity = ObjectIdentity(info)
            guard identity == reference.item else { throw OperationError.changed(url) }
            let descriptor = try Self.openDirectory(url, in: parent, name: name)
            defer { close(descriptor) }
            guard try Self.identity(descriptor, at: url) == identity else { throw OperationError.changed(url) }
            var removed = 0
            try visitDeletionDirectory(descriptor, at: url, device: identity.device, token: StopToken(),
                                       remove: true, removed: &removed)
            guard try Self.identity(in: parent, name: name, at: url) == identity else { throw OperationError.changed(url) }
            guard unlinkat(parent, name, AT_REMOVEDIR) == 0 else { throw posixError(url) }
        } else if errno != ENOENT { throw posixError(url) }
        journal.extraction = nil
        try save()
    }

    func createArchive(in folder: URL, sources: [DeletionTarget], name requestedName: String?,
                       token: StopToken, permits: (URL) -> Bool,
                       write: (URL, [URL], Hook) throws -> Void) -> OperationResult {
        do {
            try begin()
            let directory = folder.standardizedFileURL
            var originalDirectory = stat()
            guard lstat(directory.path, &originalDirectory) == 0,
                  originalDirectory.st_mode & S_IFMT == S_IFDIR else { throw OperationError.unavailable(folder) }
            let destinationIdentity = ObjectIdentity(originalDirectory)
            func checkDestination() throws {
                var current = stat()
                guard permits(directory), lstat(directory.path, &current) == 0,
                      ObjectIdentity(current) == destinationIdentity,
                      fm.isWritableFile(atPath: directory.path) else { throw OperationError.unavailable(folder) }
            }
            try checkDestination()
            let source = sources.count == 1 ? sources.first : nil
            var name = source?.url.lastPathComponent ?? "Архив"
            if source?.identity.kind != S_IFDIR {
                name = (name as NSString).deletingPathExtension
            }
            let archiveName = requestedName ?? name + ".zip"
            try Self.validate(archiveName, at: directory)
            let proposed = directory.appendingPathComponent(archiveName)
            guard !sources.isEmpty else { throw OperationError.invalid(proposed) }
            func checkSources() throws {
                for source in sources {
                    try token.check()
                    guard Self.isCurrent(source), Self.canArchive(source, permits: permits)
                    else { throw OperationError.unavailable(source.url) }
                    if source.identity.kind == S_IFDIR, directory.path == source.url.path
                        || directory.path.hasPrefix(source.url.path + "/") {
                        throw OperationError.invalid(source.url)
                    }
                }
            }
            try checkSources()
            try hook(.beforeArchiveStage, proposed)
            let temp = try stage(near: proposed)
            do {
                try write(temp, sources.map(\.url), hook)
                try checkSources()
                try checkDestination()
                var target = Self.exists(proposed) ? alternative(proposed, directory: false) : proposed
                while true {
                    do {
                        try publish(temp, to: target, token: token) {
                            try self.hook(.beforeArchivePublish, target)
                            try checkDestination()
                        }
                        try finish()
                        return OperationResult(completed: [target], selectCompleted: false)
                    } catch OperationError.collision {
                        target = alternative(proposed, directory: false)
                    } catch let error as NSError where error.domain == NSPOSIXErrorDomain
                        && error.code == Int(EEXIST) && Self.exists(target) && Self.exists(temp) {
                        target = alternative(proposed, directory: false)
                    }
                }
            } catch {
                if journal.pending == nil { try clean(temp) }
                throw error
            }
        } catch OperationError.cancelled {
            return OperationResult(stopped: true, selectCompleted: false)
        } catch {
            return OperationResult(errors: [error], selectCompleted: false)
        }
    }

    private func claimArchive(_ step: RenameStep) throws {
        journal.updatingArchive = true
        journal.claimingArchive = true
        journal.pending = step
        try save()
        do {
            // Validate after the exclusive rename. A substitute at the old name is returned intact.
            try hook(.beforeArchiveClaim, step.from)
            try rename(step.from, step.to)
        } catch {
            journal.pending = nil
            journal.claimingArchive = nil
            try save()
            throw error
        }
        try resolveArchiveClaim(step)
    }

    private func resolveArchiveClaim(_ step: RenameStep) throws {
        var claimError: Error?
        if Self.exists(step.to) {
            if (try? stamp(step.to)) == step.stamp {
                journal.active.append(step)
            } else {
                do {
                    try rename(step.to, step.from)
                    claimError = OperationError.changed(step.from)
                } catch {
                    claimError = OperationError.archiveClaimRetained(step.from, step.to)
                }
            }
        }
        journal.pending = nil
        journal.claimingArchive = nil
        try save()
        if let claimError { throw claimError }
    }

    func renameGroup(_ targets: [DeletionTarget], pattern: String, token: StopToken,
                     permits: (URL) -> Bool) -> OperationResult {
        do {
            try begin()
            for target in targets {
                guard permits(target.url), permits(target.parent), Self.isCurrent(target) else {
                    throw OperationError.changed(target.url)
                }
            }
            guard !targets.isEmpty else { return OperationResult() }
            guard PatternRename.supports(targets, permits: permits) else { throw OperationError.invalid(targets[0].url) }
            let changes = try PatternRename.plan(pattern, for: targets).filter(\.changesName)
            guard !changes.isEmpty else { return OperationResult() }
            journal.renamingGroup = true
            try save()
            do {
                for change in changes {
                    let target = change.source
                    let parent = try Self.openDirectory(target.parent)
                    defer { close(parent) }
                    let signature = try stamp(target.url, token: token)
                    func moveWithinParent(_ from: URL, to: URL, notify: Bool) throws {
                        try apply(RenameStep(from: from, to: to, stamp: signature), token: token, beforeRename: {
                            if notify {
                                do { try hook(.beforeGroupMove, target.url) }
                                catch { throw NSError(domain: (error as NSError).domain, code: (error as NSError).code,
                                                      userInfo: [NSFilePathErrorKey: target.url.path,
                                                                 NSLocalizedDescriptionKey: error.localizedDescription]) }
                            }
                            guard permits(target.parent), permits(from),
                                  try Self.identity(parent, at: target.parent) == target.parentIdentity,
                                  try Self.identity(in: parent, name: from.lastPathComponent, at: from) == target.identity,
                                  let current = try? Self.contextTarget(from),
                                  current.parentIdentity == target.parentIdentity, current.identity == target.identity else { throw OperationError.changed(from) }
                        }, renameItem: {
                            guard renameatx_np(parent, from.lastPathComponent, parent, to.lastPathComponent,
                                               UInt32(RENAME_EXCL)) == 0 else { throw self.posixError(to) }
                        })
                    }
                    if change.caseOnly {
                        let temp = target.parent.appendingPathComponent(".Проводник-" + UUID().uuidString)
                        try moveWithinParent(target.url, to: temp, notify: true)
                        try moveWithinParent(temp, to: change.destination, notify: false)
                    } else {
                        try moveWithinParent(target.url, to: change.destination, notify: true)
                    }
                }
                try token.check()
            } catch {
                let cause = error
                guard journal.pending == nil else { throw OperationError.recovery }
                do { try rollbackTransaction() }
                catch OperationError.retainedGroup(let locations, _, let rollback) {
                    throw OperationError.retainedGroup(locations, cause, rollback)
                }
                if case OperationError.cancelled = cause { return OperationResult(stopped: true) }
                throw cause
            }
            journal.renamingGroup = nil
            try finish()
            return OperationResult(completed: changes.map(\.destination),
                                   changedDirectories: Set(changes.map { $0.source.parent }))
        } catch { return OperationResult(errors: [error]) }
    }

    func renameItem(_ url: URL, name: String) throws -> URL {
        try begin()
        try Self.validate(name, at: url)
        let destination = url.deletingLastPathComponent().appendingPathComponent(name)
        if url.path == destination.path { return url }
        if Self.exists(destination), try stamp(url) == stamp(destination) {
            let temp = try stash(for: url)
            try move(url, temp)
            do { try move(temp, destination) }
            catch {
                if !Self.exists(url), Self.exists(temp) { try? rename(temp, url) }
                journal.active.removeAll()
                try save()
                throw error
            }
        } else {
            try move(url, destination)
        }
        try finish()
        return destination
    }

    static func validate(_ name: String, at url: URL) throws {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0")
        else { throw OperationError.invalid(url) }
    }

    func trash(_ targets: [DeletionTarget], token: StopToken = StopToken(),
               permitsParent: (URL) -> Bool = { _ in true }) -> OperationResult {
        var result = OperationResult(isDeletion: true)
        do { try begin() } catch { result.errors.append(error); return result }
        for target in targets {
            let url = target.url
            do {
                try token.check()
                try hook(.beforeTrash, url)
                guard permitsParent(target.parent) else { throw OperationError.unavailable(url) }
                guard Self.isCurrent(target) else { throw OperationError.changed(url) }
                let original = try stamp(url)
                guard Self.isCurrent(target) else { throw OperationError.changed(url) }
                let directory = target.identity.kind == S_IFDIR
                var target: NSURL?
                try fm.trashItem(at: url, resultingItemURL: &target)
                if let target = target as URL? {
                    result.trashLocations[url] = target
                    journal.active.append(RenameStep(from: url, to: target, stamp: original))
                    try save()
                }
                result.completed.append(url)
                if directory { result.removedDirectories.append(url) }
            } catch OperationError.cancelled {
                result.stopped = true
                break
            } catch { result.errors.append(OperationError.deletionFailed(url, error)) }
        }
        do { try finish() } catch { result.errors.append(error) }
        return result
    }

    static func deletionTarget(_ url: URL) throws -> DeletionTarget {
        let target = try contextTarget(url)
        guard target.url.path != "/", target.identity.device == target.parentIdentity.device,
              target.identity != target.parentIdentity else { throw OperationError.invalid(url) }
        return target
    }

    static func contextTarget(_ url: URL) throws -> DeletionTarget {
        let path = url.standardizedFileURL
        let parent = path.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let source = path.path == "/" ? path : parent.appendingPathComponent(path.lastPathComponent, isDirectory: path.hasDirectoryPath)
        let fd = try openDirectory(parent)
        defer { close(fd) }
        let parentIdentity = try identity(fd, at: parent)
        let identity = source.path == "/" ? parentIdentity : try identity(in: fd, name: source.lastPathComponent, at: source)
        guard [S_IFREG, S_IFDIR, S_IFLNK].contains(identity.kind) else {
            throw OperationError.invalid(source)
        }
        return DeletionTarget(url: source, parent: parent, parentIdentity: parentIdentity, identity: identity)
    }

    static func isCurrent(_ target: DeletionTarget) -> Bool {
        guard let current = try? contextTarget(target.url) else { return false }
        return current.parent == target.parent && current.parentIdentity == target.parentIdentity
            && current.identity == target.identity
    }

    func deletePermanently(_ targets: [DeletionTarget], token: StopToken,
                           permitsParent: (URL) -> Bool = { _ in true }) -> OperationResult {
        var result = OperationResult(isDeletion: true)
        do { try begin() } catch { result.errors.append(error); return result }
        for target in targets {
            do {
                try token.check()
                try hook(.beforeDelete, target.url)
                try delete(target, token: token, permitsParent: permitsParent)
                result.completed.append(target.url)
                if target.identity.kind == S_IFDIR { result.removedDirectories.append(target.url) }
            } catch OperationError.cancelled {
                result.stopped = true
                break
            } catch let error as OperationError {
                if case .retainedDeletion = error {
                    result.errors.append(error)
                    if target.identity.kind == S_IFDIR && !Self.exists(target.url) {
                        result.removedDirectories.append(target.url)
                    }
                } else { result.errors.append(OperationError.deletionFailed(target.url, error)) }
            } catch {
                result.errors.append(OperationError.deletionFailed(target.url, error))
            }
        }
        return result
    }

    private static func openDirectory(_ url: URL, in parent: Int32 = AT_FDCWD, name: String? = nil) throws -> Int32 {
        let fd = openat(parent, name ?? url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw deletionPOSIXError(url) }
        return fd
    }

    private static func deletionPOSIXError(_ url: URL) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
    }

    private static func identity(_ descriptor: Int32, at url: URL) throws -> ObjectIdentity {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw deletionPOSIXError(url) }
        return ObjectIdentity(info)
    }

    private static func identity(in directory: Int32, name: String, at url: URL) throws -> ObjectIdentity {
        var info = stat()
        guard fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw deletionPOSIXError(url) }
        return ObjectIdentity(info)
    }

    private func delete(_ target: DeletionTarget, token: StopToken, permitsParent: (URL) -> Bool) throws {
        let source = target.url
        let name = source.lastPathComponent
        guard permitsParent(target.parent), source.deletingLastPathComponent().resolvingSymlinksInPath() == target.parent else {
            throw OperationError.unavailable(source)
        }
        let parent = try Self.openDirectory(target.parent)
        defer { close(parent) }
        guard try Self.identity(parent, at: target.parent) == target.parentIdentity,
              try Self.identity(in: parent, name: name, at: source) == target.identity else {
            throw OperationError.changed(source)
        }

        var removed = 0
        if target.identity.kind == S_IFDIR {
            let directory = try Self.openDirectory(source, in: parent, name: name)
            defer { close(directory) }
            guard try Self.identity(directory, at: source) == target.identity else {
                throw OperationError.changed(source)
            }
            try visitDeletionDirectory(directory, at: source, device: target.identity.device,
                                       token: token, remove: false, removed: &removed)
        }

        let base = Self.sameVolume(source, storage) ? storage : (holdingRoot(target.parent) ?? target.parent)
        let baseFD = try Self.openDirectory(base.resolvingSymlinksInPath())
        defer { close(baseFD) }
        guard try Self.identity(baseFD, at: base).device == target.identity.device else {
            throw OperationError.unavailable(source)
        }
        let stageName = ".Проводник-удаление-" + UUID().uuidString
        let stage = base.appendingPathComponent(stageName, isDirectory: true)
        let staged = stage.appendingPathComponent(name)
        guard mkdirat(baseFD, stageName, 0o700) == 0 else { throw posixError(stage) }
        // An empty holding directory can be discarded. Anything inside remains recoverable even on restart.
        defer { _ = unlinkat(baseFD, stageName, AT_REMOVEDIR) }
        let stageFD = try Self.openDirectory(stage, in: baseFD, name: stageName)
        defer { close(stageFD) }
        try token.check()
        guard permitsParent(target.parent), Self.isCurrent(target) else { throw OperationError.changed(source) }
        try hook(.beforeDeleteClaim, source)
        guard renameatx_np(parent, name, stageFD, name, UInt32(RENAME_EXCL)) == 0 else { throw posixError(source) }

        do {
            guard permitsParent(target.parent),
                  source.deletingLastPathComponent().resolvingSymlinksInPath() == target.parent,
                  let currentParent = try? Self.openDirectory(target.parent) else {
                throw OperationError.unavailable(source)
            }
            defer { close(currentParent) }
            guard try Self.identity(currentParent, at: target.parent) == target.parentIdentity else {
                throw OperationError.changed(source)
            }
            guard try Self.identity(in: stageFD, name: name, at: staged) == target.identity else {
                throw OperationError.changed(source)
            }
            if target.identity.kind == S_IFDIR {
                let directory = try Self.openDirectory(staged, in: stageFD, name: name)
                defer { close(directory) }
                guard try Self.identity(directory, at: staged) == target.identity else {
                    throw OperationError.changed(source)
                }
                try visitDeletionDirectory(directory, at: source, device: target.identity.device,
                                           token: token, remove: false, removed: &removed)
                try visitDeletionDirectory(directory, at: source, device: target.identity.device,
                                           token: token, remove: true, removed: &removed)
            }
            try token.check()
            guard try Self.identity(in: stageFD, name: name, at: staged) == target.identity else {
                throw OperationError.changed(source)
            }
            guard unlinkat(stageFD, name, target.identity.kind == S_IFDIR ? AT_REMOVEDIR : 0) == 0 else {
                throw posixError(staged)
            }
        } catch {
            if removed == 0 {
                try? hook(.beforeDeleteRestore, source)
                if renameatx_np(stageFD, name, parent, name, UInt32(RENAME_EXCL)) == 0 { throw error }
            }
            throw OperationError.retainedDeletion(source, staged, error, removed > 0)
        }
    }

    private func visitDeletionDirectory(_ fd: Int32, at url: URL, device: Int32, token: StopToken,
                                        remove: Bool, removed: inout Int) throws {
        let listing = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard listing >= 0 else { throw posixError(url) }
        guard let directory = fdopendir(listing) else {
            let error = posixError(url)
            close(listing)
            throw error
        }
        defer { closedir(directory) }
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(directory) else {
                if errno != 0 { throw posixError(url) }
                break
            }
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(validatingUTF8: $0) }
            }
            guard let name else { throw OperationError.invalid(url) }
            if name != "." && name != ".." { names.append(name) }
        }
        for name in names.sorted() {
            try token.check()
            let child = url.appendingPathComponent(name)
            let identity = try Self.identity(in: fd, name: name, at: child)
            guard identity.device == device else { throw OperationError.mountedVolume(child) }
            if identity.kind == S_IFDIR {
                let nested = try Self.openDirectory(child, in: fd, name: name)
                defer { close(nested) }
                guard try Self.identity(nested, at: child) == identity else { throw OperationError.changed(child) }
                try visitDeletionDirectory(nested, at: child, device: device, token: token, remove: remove, removed: &removed)
            }
            if remove {
                try hook(.beforeDeleteChild, child)
                guard try Self.identity(in: fd, name: name, at: child) == identity else { throw OperationError.changed(child) }
                guard unlinkat(fd, name, identity.kind == S_IFDIR ? AT_REMOVEDIR : 0) == 0 else {
                    throw posixError(child)
                }
                removed += 1
            }
        }
    }

    func transfer(_ sources: [URL], into directory: URL, mode: Transfer, token: StopToken = StopToken(),
                  onProgress: (Int, Int, URL) -> Void = { _, _, _ in },
                  conflict: ConflictHandler = { _ in .skip }) -> OperationResult {
        var result = OperationResult()
        do { try begin() } catch { result.errors.append(error); return result }
        for (index, source) in sources.enumerated() {
            let dest = directory.appendingPathComponent(source.lastPathComponent)
            onProgress(index, sources.count, source)
            do {
                try token.check()
                let movingDirectory = mode == .move && self.directory(source)
                if let written = try place(source, at: dest, mode: mode, token: token, conflict: conflict) {
                    result.completed.append(written)
                    result.changedDirectories.insert(written.deletingLastPathComponent())
                    if mode == .move {
                        result.changedDirectories.insert(source.deletingLastPathComponent())
                        if movingDirectory, !Self.exists(source) { result.removedDirectories.append(source) }
                    }
                } else {
                    result.skipped.append(source)
                }
                try hook(.finishedItem, source)
            } catch OperationError.cancelled {
                result.stopped = true
                break
            } catch {
                result.errors.append(error)
                if journal.crossMove != nil || journal.pending != nil { break }
            }
        }
        if journal.crossMove == nil && journal.pending == nil {
            do { try finish() } catch { result.errors.append(error) }
        }
        return result
    }

    private func directory(_ item: URL) -> Bool {
        var info = stat()
        return lstat(item.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    private func alternative(_ url: URL, directory: Bool) -> URL {
        let ext = directory ? "" : url.pathExtension
        let name = ext.isEmpty ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
        var number = 2
        while true {
            let suffix = ext.isEmpty ? "" : "." + ext
            let candidate = url.deletingLastPathComponent().appendingPathComponent("\(name) (\(number))\(suffix)")
            if !Self.exists(candidate) { return candidate }
            number += 1
        }
    }

    private func place(_ source: URL, at proposed: URL, mode: Transfer, token: StopToken,
                       conflict: ConflictHandler) throws -> URL? {
        try token.check()
        let sourceFolder = directory(source)
        let targetFolder = proposed.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let sourcePath = source.resolvingSymlinksInPath().standardizedFileURL.path
        let proposed = targetFolder.appendingPathComponent(proposed.lastPathComponent)
        if sourceFolder, mode != .link,
           targetFolder.path == sourcePath || targetFolder.path.hasPrefix(sourcePath + "/") {
            throw OperationError.invalid(proposed)
        }
        let collision = Self.exists(proposed)
        let otherName = alternative(proposed, directory: sourceFolder)
        var destination = proposed
        var replaceStamp: FileStamp?
        if collision {
            if mode == .duplicate || (mode != .move && proposed.path == source.standardizedFileURL.path) {
                destination = otherName
            } else {
                guard proposed.path != source.standardizedFileURL.path else { return nil }
                let existing = try stamp(proposed, token: token)
                let merge = sourceFolder && directory(proposed) && mode != .link
                switch conflict(FileConflict(incoming: source, existing: proposed,
                                             alternative: otherName, canMerge: merge)) {
                case .skip: return nil
                case .stop: throw OperationError.cancelled
                case .keepBoth: destination = otherName
                case .replace: replaceStamp = existing
                case .merge:
                    guard merge, try stamp(proposed, token: token) == existing else {
                        throw OperationError.changed(proposed)
                    }
                    let children = try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
                    for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                        _ = try place(child, at: proposed.appendingPathComponent(child.lastPathComponent),
                                      mode: mode, token: token, conflict: conflict)
                    }
                    if mode == .move, try fm.contentsOfDirectory(atPath: source.path).isEmpty {
                        try move(source, stash(for: source))
                    }
                    return proposed
                }
            }
        }
        let sameVolume = Self.sameVolume(source, targetFolder)
        if mode == .move && sameVolume {
            try replaceIfNeeded(destination, expected: replaceStamp) {
                try move(source, destination, token: token)
            }
            return destination
        }

        let temp = try stage(near: destination)
        do {
            if mode == .link {
                try fm.createSymbolicLink(atPath: temp.path, withDestinationPath: source.path)
            } else {
                try hook(.beforeCopy, source)
                try copy(source, to: temp, token: token)
                try hook(.afterCopy, source)
            }
            try token.check()
            if mode == .move {
                let original = try stamp(source, token: token)
                let staged = try stamp(temp, token: token)
                guard original.digest == staged.digest else { throw OperationError.changed(source) }
                journal.crossMove = CrossMove(from: source, to: destination, savedSource: try stash(for: source),
                                              sourceStamp: original, destinationStamp: staged)
                try save()
            }
            try replaceIfNeeded(destination, expected: replaceStamp) {
                try publish(temp, to: destination)
            }
            if let relocate = journal.crossMove {
                try hook(.committedDestination, source)
                try commitSource(relocate)
                journal.crossMove = nil
                try save()
            }
            return destination
        } catch {
            if let relocate = journal.crossMove, Self.exists(relocate.to.deletingLastPathComponent()),
               !Self.exists(relocate.to) || Self.exists(temp) {
                journal.crossMove = nil
            }
            try? clean(temp)
            throw error
        }
    }

    private func replaceIfNeeded(_ target: URL, expected: FileStamp?, action: () throws -> Void) throws {
        guard let expected else { try action(); return }
        let backup = try stash(for: target)
        let step = RenameStep(from: target, to: backup, stamp: expected)
        try apply(step)
        do { try action() }
        catch {
            if !Self.exists(target), journal.pending == nil, try stamp(backup) == expected {
                // Record the compensating rename. Undo can replay the two steps safely if interrupted.
                try move(backup, target)
            }
            throw error
        }
    }

    private func stage(near url: URL) throws -> URL {
        let item = url.deletingLastPathComponent().appendingPathComponent(".Проводник-\(UUID().uuidString).tmp")
        journal.temporary.append(item)
        try save()
        return item
    }

    private func clean(_ url: URL) throws {
        if Self.exists(url) {
            try fm.removeItem(at: url)
        } else if !Self.exists(url.deletingLastPathComponent()) {
            throw OperationError.recovery
        }
        journal.temporary.removeAll { $0 == url }
        try save()
    }

    private func publish(_ temp: URL, to url: URL, token: StopToken? = nil, beforeRename: () throws -> Void = {}) throws {
        let copyStamp = try stamp(temp, token: token)
        let holding = try stash(for: temp)
        try apply(RenameStep(from: temp, to: url, stamp: copyStamp, historySource: holding),
                  token: token, beforeRename: beforeRename)
        try clean(temp)
    }

    private func copy(_ source: URL, to target: URL, token: StopToken) throws {
        let context = CopyStatus(token: token) { try self.hook(.copyingData, source) }
        let reference = Unmanaged.passUnretained(context).toOpaque()
        guard let state = copyfile_state_alloc() else { throw posixError(target) }
        defer { copyfile_state_free(state) }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), reference)
        let callback: copyfile_callback_t = { event, stage, _, _, _, data in
            guard let data else { return COPYFILE_CONTINUE }
            let status = Unmanaged<CopyStatus>.fromOpaque(data).takeUnretainedValue()
            do {
                if event == COPYFILE_COPY_DATA, stage == COPYFILE_PROGRESS, !status.reachedFirstChunk {
                    status.reachedFirstChunk = true
                    try status.firstChunk()
                }
                try status.token.check()
                return COPYFILE_CONTINUE
            } catch {
                status.failure = error
                return COPYFILE_QUIT
            }
        }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(callback, to: UnsafeRawPointer.self))
        let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_NOFOLLOW_SRC | COPYFILE_EXCL)
        let status = copyfile(source.path, target.path, state, flags)
        let failure = status == 0 ? nil : posixError(target)
        try token.check()
        if let error = context.failure { throw error }
        if let failure { throw failure }
    }

    private func commitSource(_ item: CrossMove) throws {
        guard try stamp(item.to) == item.destinationStamp else { throw OperationError.changed(item.to) }
        if !Self.exists(item.from), try stamp(item.savedSource) == item.sourceStamp { return }
        try apply(RenameStep(from: item.from, to: item.savedSource, stamp: item.sourceStamp))
    }

    func recover(completeMove: Bool) throws {
        var archiveConflict: Error?
        if journal.claimingArchive == true, let pending = journal.pending {
            do { try resolveArchiveClaim(pending) }
            catch { archiveConflict = error }
        }
        if let pending = journal.pending {
            if !Self.exists(pending.from), try stamp(pending.to) == pending.stamp {
                if journal.restoringGroup == true { journal.active.removeLast() }
                else { journal.active.append(pending.recorded) }
            } else if !Self.exists(pending.to) || (pending.historySource != nil &&
                        (journal.temporary.contains(pending.from) || journal.extraction?.url == pending.from)),
                      try stamp(pending.from) == pending.stamp {
                // The exclusive rename did not run.
            } else { throw OperationError.changed(pending.to) }
            journal.pending = nil
            journal.restoringGroup = nil
            try save()
        }
        if journal.grouping == true || journal.renamingGroup == true || journal.updatingArchive == true {
            try rollbackTransaction()
            if let archiveConflict { throw archiveConflict }
            return
        }
        if let item = journal.crossMove {
            guard Self.exists(item.to.deletingLastPathComponent()) else { throw OperationError.recovery }
            if completeMove, Self.exists(item.to) { try commitSource(item) }
            journal.crossMove = nil
            try save()
        }
        if let reference = journal.extraction {
            let directory = reference.url.deletingLastPathComponent()
            let descriptor = try Self.openDirectory(directory)
            defer { close(descriptor) }
            guard try Self.identity(descriptor, at: directory) == reference.parent else { throw OperationError.changed(directory) }
            try removeExtraction(reference, in: descriptor)
        }
        for temp in journal.temporary {
            if Self.exists(temp) { try clean(temp) }
            else if Self.exists(temp.deletingLastPathComponent()) { try clean(temp) }
        }
        if journal.history != nil {
            try resumeHistory()
        } else if journal.temporary.isEmpty {
            try finish()
        }
    }

    func historyDirectories(redo: Bool) -> Set<URL> {
        let group = redo ? journal.redo.last : journal.undo.last
        return Set((group ?? []).flatMap { [$0.from.deletingLastPathComponent(), $0.to.deletingLastPathComponent()] })
    }

    @discardableResult
    func changeHistory(redo: Bool, skipConflicts: Bool = false) throws -> Bool {
        try begin()
        let group = redo ? journal.redo.last : journal.undo.last
        guard let group else { return false }
        let plan = redo ? group : group.reversed().map {
            RenameStep(from: $0.to, to: $0.from, stamp: $0.stamp)
        }
        let ready = try validateHistory(plan, allowSkip: skipConflicts)
        if ready.isEmpty { return false }
        if redo { journal.redo[journal.redo.count - 1] = ready }
        else {
            journal.undo[journal.undo.count - 1] = ready.reversed().map {
                RenameStep(from: $0.to, to: $0.from, stamp: $0.stamp)
            }
        }
        journal.history = redo ? "redo" : "undo"
        try save()
        try resumeHistory()
        return true
    }

    private func validateHistory(_ plan: [RenameStep], allowSkip: Bool) throws -> [RenameStep] {
        var current: [String: FileStamp] = [:]
        var empty: Set<String> = []
        var ready: [RenameStep] = []
        func key(_ url: URL) -> String {
            let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
            return PatternRename.key(parent.appendingPathComponent(url.lastPathComponent))
        }
        func find(_ url: URL, key: String) throws -> FileStamp? {
            if empty.contains(key) { return nil }
            if let known = current[key] { return known }
            return Self.exists(url) ? try stamp(url) : nil
        }
        for step in plan {
            let from = key(step.from)
            let to = key(step.to)
            var value = try find(step.from, key: from)
            if let stamp = value, stamp != step.stamp, stamp.volume == step.stamp.volume,
               stamp.inode == step.stamp.inode, directory(step.from),
               let children = try? fm.contentsOfDirectory(at: step.from, includingPropertiesForKeys: nil),
               children.allSatisfy({ empty.contains(key($0)) }),
               step.stamp.digest == SHA256.hash(data: Data("directory{}".utf8)).map({ String(format: "%02x", $0) }).joined() {
                value = step.stamp
            }
            let target = try find(step.to, key: to)
            // A merged source directory is restored before its children. Its fingerprint changes as they return.
            if value != step.stamp || target != nil {
                if !allowSkip { throw target != nil ? OperationError.collision(step.to) : OperationError.changed(step.from) }
                continue
            }
            current[to] = value
            empty.remove(to)
            current.removeValue(forKey: from)
            empty.insert(from)
            ready.append(step)
        }
        return ready
    }

    private func resumeHistory() throws {
        let redo = journal.history == "redo"
        guard let group = redo ? journal.redo.last : journal.undo.last else { throw OperationError.recovery }
        let plan = redo ? group : group.reversed().map {
            RenameStep(from: $0.to, to: $0.from, stamp: $0.stamp)
        }
        for step in plan.dropFirst(journal.active.count) { try apply(step) }
        if redo {
            journal.redo.removeLast()
            journal.undo.append(group)
        } else {
            journal.undo.removeLast()
            journal.redo.append(group)
        }
        journal.active.removeAll()
        journal.history = nil
        try save()
    }
}
