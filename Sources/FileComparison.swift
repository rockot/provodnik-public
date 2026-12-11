import Foundation
import Darwin

/// Pin both open files and check both paths again, including when a size or byte mismatch ends the read early.
enum FileComparison {
    private struct Input {
        let target: DeletionTarget
        let handle: FileHandle
        let initial: stat

        init(_ target: DeletionTarget) throws {
            let fd = open(target.url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { throw OperationError.unavailable(target.url) }
            handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            self.target = target
            var info = stat()
            guard fstat(fd, &info) == 0, target.matches(info), target.isRegularFile,
                  FileOperations.isCurrent(target) else { throw OperationError.changed(target.url) }
            initial = info
        }

        func check() throws {
            var info = stat()
            guard fstat(handle.fileDescriptor, &info) == 0, FileOperations.isCurrent(target),
                  info.st_size == initial.st_size, info.st_mtimespec.tv_sec == initial.st_mtimespec.tv_sec,
                  info.st_mtimespec.tv_nsec == initial.st_mtimespec.tv_nsec,
                  info.st_ctimespec.tv_sec == initial.st_ctimespec.tv_sec,
                  info.st_ctimespec.tv_nsec == initial.st_ctimespec.tv_nsec else {
                throw OperationError.changed(target.url)
            }
        }

        func read(_ count: Int) throws -> Data {
            var data = Data()
            while data.count < count {
                let part: Data?
                do { part = try handle.read(upToCount: count - data.count) }
                catch { throw OperationError.unavailable(target.url) }
                guard let part, !part.isEmpty else { throw OperationError.changed(target.url) }
                data.append(part)
            }
            return data
        }
    }

    static func equal(_ first: DeletionTarget, _ second: DeletionTarget, afterFirstBlock: (() throws -> Void)? = nil) throws -> Bool {
        let left = try Input(first)
        let right = try Input(second)
        var equal = left.initial.st_size == right.initial.st_size
        var remaining = left.initial.st_size
        while equal && remaining > 0 {
            let length = min(Int(remaining), 1024 * 1024)
            equal = try autoreleasepool { try left.read(length) == right.read(length) }
            if remaining == left.initial.st_size { try afterFirstBlock?() }
            remaining -= off_t(length)
        }
        try left.check()
        try right.check()
        return equal
    }
}
