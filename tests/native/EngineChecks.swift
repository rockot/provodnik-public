import Foundation
import Darwin

struct CheckFailure: LocalizedError {
    let reason: String
    var errorDescription: String? { reason }
}

func expect(_ condition: @autoclosure () throws -> Bool, _ description: String) throws {
    guard try condition() else { throw CheckFailure(reason: description) }
}

struct Fixture {
    let root: URL
    let source: URL
    let target: URL
    let storage: URL
    let contract: URL
    let estimate: URL
    let planSource: URL
    let planDestination: URL

    init(base: URL, targetVolume: URL? = nil) throws {
        root = base.appendingPathComponent(UUID().uuidString, isDirectory: true)
        source = root.appendingPathComponent("Загрузки", isDirectory: true)
        target = (targetVolume ?? root).appendingPathComponent("Проект-" + root.lastPathComponent, isDirectory: true)
        storage = root.appendingPathComponent("State", isDirectory: true)
        contract = source.appendingPathComponent("Договор.txt")
        estimate = source.appendingPathComponent("Смета.csv")
        planSource = source.appendingPathComponent("Материалы", isDirectory: true)
        planDestination = target.appendingPathComponent("Материалы", isDirectory: true)
        for path in [planSource, planDestination] {
            try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        }
        try write("Новая редакция", contract)
        try write("Подписанный договор", target.appendingPathComponent(contract.lastPathComponent))
        try write("Статья,Сумма\nРаботы,4200\n", estimate)
        try write("Новый план", planSource.appendingPathComponent("План.txt"))
        try write("Рисунок", planSource.appendingPathComponent("Эскиз.txt"))
        try write("Прошлый план", planDestination.appendingPathComponent("План.txt"))
        try write("Архив", planDestination.appendingPathComponent("Архив.txt"))
        try FileManager.default.createSymbolicLink(atPath: source.appendingPathComponent("К материалам").path,
                                                   withDestinationPath: "Материалы")
    }
}

private func write(_ content: String, _ url: URL) throws { try Data(content.utf8).write(to: url) }
private func content(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

@main
struct EngineChecks {
    static func main() throws {
        let args = CommandLine.arguments
        if args[1] == "--crash" {
            let file = URL(fileURLWithPath: args[2])
            let destination = URL(fileURLWithPath: args[3])
            let storage = URL(fileURLWithPath: args[4])
            let operations = try FileOperations(storage: storage, hook: { phase, _ in
                if phase == .committedDestination { _exit(86) }
            })
            _ = operations.transfer([file], into: destination, mode: .move)
            throw CheckFailure(reason: "child did not arrive at crash point")
        }
        let base = URL(fileURLWithPath: args[1], isDirectory: true).resolvingSymlinksInPath()
        let mount = args.count > 2 ? URL(fileURLWithPath: args[2], isDirectory: true).resolvingSymlinksInPath() : nil
        try conflicts(base)
        try merge(base)
        try linkAndCycle(base)
        try history(base)
        try localDrag(base)
        try errors(base)
        try deletion(base)
        if let mount { try crossVolume(base, mount: mount); try protectedMount(mount, base: base) }
        else { print("F01/F04/F05: pass a second writable volume to run this group") }
    }

    static func deletion(_ base: URL) throws {
        let fm = FileManager.default
        for (phase, occupied) in [(OperationPhase.beforeDelete, false), (.beforeDeleteClaim, false),
                                  (.beforeDeleteClaim, true)] {
            let fixture = try Fixture(base: base)
            let original = fixture.source.appendingPathComponent("Исходный")
            let files = try FileOperations(storage: fixture.storage, hook: { current, url in
                if current == phase {
                    try fm.moveItem(at: url, to: original)
                    try write("Замена", url)
                }
                if occupied, current == .beforeDeleteRestore { try write("Занято", url) }
            })
            let target = try FileOperations.deletionTarget(fixture.contract)
            let result = files.deletePermanently([target], token: StopToken())
            try expect(result.completed.isEmpty && result.errors.count == 1, "DELETE-05: rejected replacement")
            try expect(content(original) == "Новая редакция", "DELETE-05: moved original remains")
            try expect(content(fixture.contract) == (occupied ? "Занято" : "Замена"), "DELETE-05: replacement preserved")
            if occupied {
                guard case OperationError.retainedDeletion(_, let retained, _, false) = result.errors[0] else {
                    throw CheckFailure(reason: "DELETE-05: occupied return must identify retained location")
                }
                try expect(content(retained) == "Замена", "DELETE-05: retained replacement bytes")
            }
        }

        let fixture = try Fixture(base: base)
        let link = fixture.source.appendingPathComponent("Контрольная ссылка")
        let control = fixture.target.appendingPathComponent(fixture.contract.lastPathComponent)
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: control.path)
        let files = try FileOperations(storage: fixture.storage, hook: { phase, url in
            if phase == .beforeTrash || (phase == .beforeDelete && url == fixture.estimate)
                || (phase == .beforeDeleteChild && url.lastPathComponent == "Эскиз.txt") {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
            }
        })
        let originalURL = try files.renameItem(fixture.contract, name: "Отменяемый")
        let trash = files.trash([try FileOperations.deletionTarget(fixture.estimate)])
        try expect(trash.completed.isEmpty && trash.errors.count == 1 && trash.trashLocations.isEmpty,
                   "DELETE-06: no simulated Trash success on error")
        try expect(content(fixture.estimate).contains("4200"), "DELETE-06: refused Trash retained source bytes")

        let third = fixture.source.appendingPathComponent("Третий")
        try write("Третий", third)
        let targets = try [link, fixture.estimate, third].map(FileOperations.deletionTarget)
        let group = files.deletePermanently(targets, token: StopToken())
        try expect(group.completed == [link, third] && group.errors.count == 1
                   && group.errors[0].localizedDescription.contains(fixture.estimate.path), "DELETE-06: exact partial group")
        try expect(!FileOperations.exists(link) && !FileOperations.exists(third) && content(control) == "Подписанный договор",
                   "DELETE-05: link unlinked and unrelated file retained")
        try expect(files.changeHistory(redo: false), "DELETE-03: undo earlier operation")
        try expect(content(fixture.contract) == "Новая редакция" && !FileOperations.exists(originalURL)
                   && !FileOperations.exists(link) && !FileOperations.exists(third), "DELETE-03: no permanent deletion in undo")

        let folder = try FileOperations.deletionTarget(fixture.planSource)
        let partial = files.deletePermanently([folder], token: StopToken())
        guard partial.completed.isEmpty, partial.errors.count == 1,
              case OperationError.retainedDeletion(_, let retained, _, true) = partial.errors[0] else {
            throw CheckFailure(reason: "DELETE-06: partial recursion must report retained directory")
        }
        try expect(!FileOperations.exists(fixture.planSource) && !FileOperations.exists(retained.appendingPathComponent("План.txt"))
                   && content(retained.appendingPathComponent("Эскиз.txt")) == "Рисунок", "DELETE-06: exact retained contents")
        _ = try FileOperations(storage: fixture.storage)
        try expect(content(retained.appendingPathComponent("Эскиз.txt")) == "Рисунок", "DELETE-06: retained across restart")
        print("DELETE-03/05/06 engine: history, late replacement and occupied return, link identity, partial group and retained data")
    }

    static func protectedMount(_ mount: URL, base: URL) throws {
        let sentinel = mount.appendingPathComponent("Сохранить")
        try write("Отдельный том", sentinel)
        let outer = mount.deletingLastPathComponent()
        let adjacent = outer.appendingPathComponent("До точки монтирования")
        try write("Рядом", adjacent)
        let fixture = try Fixture(base: base)
        let files = try FileOperations(storage: fixture.storage)
        let result = files.deletePermanently([try FileOperations.deletionTarget(outer)], token: StopToken())
        try expect(result.completed.isEmpty && result.errors.count == 1 && result.errors[0].localizedDescription.contains(mount.path),
                   "DELETE-07: explains nested volume")
        try expect(content(sentinel) == "Отдельный том" && content(adjacent) == "Рядом", "DELETE-07: no partial write on nested mount")
        print("DELETE-07 engine: nested mounted APFS volume and enclosing folder preserved")
    }

    static func conflicts(_ base: URL) throws {
        for (choice, name) in [(ConflictChoice.keepBoth, "Договор (2).txt"),
                               (.skip, "Договор.txt"), (.replace, "Договор.txt")] {
            let bench = try Fixture(base: base)
            let files = try FileOperations(storage: bench.storage)
            let old = bench.target.appendingPathComponent(bench.contract.lastPathComponent)
            let result = files.transfer([bench.contract, bench.estimate], into: bench.target, mode: .move,
                                        conflict: { conflict in
                precondition(conflict.alternative.lastPathComponent == "Договор (2).txt")
                return choice
            })
            try expect(result.errors.isEmpty, "B04/R05/R06: \(result.errors)")
            let current = try content(bench.target.appendingPathComponent(name))
            try expect(current == (choice == .skip ? "Подписанный договор" : "Новая редакция"), "conflict result")
            try expect(FileOperations.exists(bench.contract) == (choice == .skip), "source after move")
            try expect(!FileOperations.exists(bench.estimate), "estimate moved")
            try expect(files.changeHistory(redo: false), "undo group")
            try expect(content(old) == "Подписанный договор" && content(bench.contract) == "Новая редакция", "both versions restored")
            try expect(FileOperations.exists(bench.estimate), "estimate restored")
            print("B04/R05/R06 engine: \(choice)")
        }
        let bench = try Fixture(base: base)
        try write("Оставить", bench.target.appendingPathComponent("Договор (2).txt"))
        let files = try FileOperations(storage: bench.storage)
        let result = files.transfer([bench.contract], into: bench.target, mode: .move, conflict: { conflict in
            precondition(conflict.alternative.lastPathComponent == "Договор (3).txt")
            return .keepBoth
        })
        try expect(result.errors.isEmpty, "second name collision")
        try expect(content(bench.target.appendingPathComponent("Договор (2).txt")) == "Оставить", "untouched alternative")
        try expect(content(bench.target.appendingPathComponent("Договор (3).txt")) == "Новая редакция", "second alternative")
        print("R07 engine: existing alternate name")
    }

    static func merge(_ base: URL) throws {
        let b = try Fixture(base: base)
        let files = try FileOperations(storage: b.storage)
        let incoming = b.planSource.appendingPathComponent("План.txt")
        let old = b.planDestination.appendingPathComponent("План.txt")
        let result = files.transfer([b.planSource], into: b.target, mode: .move, conflict: { $0.canMerge ? .merge : .replace })
        try expect(result.errors.isEmpty, "merge: \(result.errors)")
        try expect(content(old) == "Новый план", "merged plan")
        try expect(content(b.planDestination.appendingPathComponent("Архив.txt")) == "Архив", "preserved archive")
        try expect(files.changeHistory(redo: false), "undo merged group")
        try expect(content(old) == "Прошлый план" && content(incoming) == "Новый план", "merge restored")
        try expect(files.changeHistory(redo: true), "redo merged group")
        try expect(content(old) == "Новый план" && !FileOperations.exists(b.planSource), "merge repeated")
        print("R08 engine: merge, undo and redo")
    }

    static func linkAndCycle(_ base: URL) throws {
        let b = try Fixture(base: base)
        let files = try FileOperations(storage: b.storage)
        let link = b.source.appendingPathComponent("К материалам")
        let impossible = files.transfer([b.planSource], into: link, mode: .move)
        try expect(impossible.errors.count == 1 && FileOperations.exists(b.planSource), "cycle")
        let result = files.transfer([link], into: b.target, mode: .copy)
        try expect(result.errors.isEmpty, "link copy: \(result.errors)")
        let copied = b.target.appendingPathComponent(link.lastPathComponent)
        try expect(FileManager.default.destinationOfSymbolicLink(atPath: copied.path) == "Материалы", "link preserved")
        let tag = "com.apple.metadata:_kMDItemUserTags"
        let tagData = try PropertyListSerialization.data(fromPropertyList: ["Тест\n6"], format: .binary, options: 0)
        try expect(tagData.withUnsafeBytes { setxattr(b.estimate.path, tag, $0.baseAddress, $0.count, 0, 0) } == 0, "set actual tag")
        let tagged = files.transfer([b.estimate], into: b.target, mode: .copy)
        try expect(tagged.errors.isEmpty, "tagged copy: \(tagged.errors)")
        let dst = b.target.appendingPathComponent(b.estimate.lastPathComponent)
        var read = Data(count: tagData.count)
        let count = read.withUnsafeMutableBytes { getxattr(dst.path, tag, $0.baseAddress, $0.count, 0, 0) }
        try expect(count == tagData.count && read == tagData, "copied actual tag")
        print("R10/R15 engine: cycle protection, link object and tag")
    }

    static func history(_ base: URL) throws {
        let b = try Fixture(base: base)
        let files = try FileOperations(storage: b.storage)
        let destination = b.target.appendingPathComponent(b.estimate.lastPathComponent)
        let copied = files.transfer([b.estimate], into: b.target, mode: .copy)
        try expect(copied.errors.isEmpty && FileOperations.exists(b.estimate), "copy")
        try expect(files.changeHistory(redo: false), "undo copy")
        try expect(!FileOperations.exists(destination), "copy absent")
        try expect(files.changeHistory(redo: true), "redo copy")
        try expect(content(destination) == content(b.estimate), "redo contents")
        try expect(files.changeHistory(redo: false), "remove copy")
        let moved = files.transfer([b.estimate], into: b.target, mode: .move)
        try expect(moved.errors.isEmpty && !files.canRedo, "new operation clears redo")
        try write("Правка", destination)
        do {
            try files.changeHistory(redo: false)
            throw CheckFailure(reason: "external edit should conflict")
        } catch OperationError.changed { }
        try expect(content(destination) == "Правка" && !FileOperations.exists(b.estimate), "external edit retained")
        let second = try Fixture(base: base)
        let other = try FileOperations(storage: second.storage)
        let transfer = other.transfer([second.estimate], into: second.target, mode: .move)
        try expect(transfer.errors.isEmpty, "move for occupied undo")
        try write("Внешний файл", second.estimate)
        do {
            try other.changeHistory(redo: false)
            throw CheckFailure(reason: "occupied original name should conflict")
        } catch OperationError.collision { }
        try expect(content(second.estimate) == "Внешний файл", "occupied original retained")
        print("B06/K03/R11 engine: copy, redo, changed file, occupied original name")
    }

    static func localDrag(_ base: URL) throws {
        for (copy, move, link, expected) in [(false, false, false, Transfer.move), (true, false, false, .copy),
                                              (false, true, false, .move), (false, false, true, .link)] {
            let b = try Fixture(base: base)
            try expect(FileOperations.sameVolume(b.estimate, b.target), "same-volume test")
            let files = try FileOperations(storage: b.storage)
            let target = b.target.appendingPathComponent(b.estimate.lastPathComponent)
            let mode = FileOperations.dropMode(source: b.estimate, target: b.target, copy: copy, move: move, link: link)
            try expect(mode == expected, "correct drag modifier")
            let before = try content(b.estimate)
            try expect(files.transfer([b.estimate], into: b.target, mode: mode).errors.isEmpty, "drop data")
            try expect(content(target) == before, "drop preserves bytes")
            try expect(FileOperations.exists(b.estimate) == (mode != .move), "drop source effect")
            if mode == .link {
                try expect(FileManager.default.destinationOfSymbolicLink(atPath: target.path) == b.estimate.path,
                           "drop created a link to the source")
            }
            try expect(files.changeHistory(redo: false), "undo drop")
            try expect(!FileOperations.exists(target) && content(b.estimate) == before, "undo preserves source")
        }
        print("R09 engine: all four same-volume drag modes and undo")
    }

    static func errors(_ base: URL) throws {
        let b = try Fixture(base: base)
        let token = StopToken()
        let newer = b.source.appendingPathComponent("Ещё.txt")
        try write("следующий файл", newer)
        let files = try FileOperations(storage: b.storage, hook: { phase, url in
            if phase == .copyingData && url == newer { token.stop() }
        })
        let result = files.transfer([b.estimate, newer], into: b.target, mode: .copy, token: token)
        try expect(result.stopped && result.completed.count == 1, "stop in group: \(result)")
        try expect(!FileOperations.exists(b.target.appendingPathComponent(newer.lastPathComponent)), "stopped target absent")
        try expect(files.changeHistory(redo: false), "undo completed part")
        for (code, at) in [(EACCES, OperationPhase.beforeCopy), (ENOSPC, .copyingData)] {
            let next = try Fixture(base: base)
            var inject = true
            let operations = try FileOperations(storage: next.storage, hook: { phase, _ in
                if phase == at && inject { throw NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
            })
            let failure = operations.transfer([next.estimate], into: next.target, mode: .copy)
            try expect((failure.errors.first as NSError?)?.code == Int(code), "reported errno")
            try expect(FileOperations.exists(next.estimate), "source after errno")
            let children = try FileManager.default.contentsOfDirectory(atPath: next.target.path)
            try expect(!children.contains(where: { $0.hasPrefix(".Проводник-") || $0 == next.estimate.lastPathComponent }), "no partial copy")
            inject = false
            try expect(operations.transfer([next.estimate], into: next.target, mode: .copy).errors.isEmpty, "retry")
        }
        print("F02/F03 engine: cancellation and POSIX failures")
    }

    static func crossVolume(_ base: URL, mount: URL) throws {
        for (copy, move, mode) in [(false, false, Transfer.copy), (true, false, .copy), (false, true, .move)] {
            let b = try Fixture(base: base, targetVolume: mount)
            try expect(!FileOperations.sameVolume(b.estimate, b.target), "test volumes must differ")
            let files = try FileOperations(storage: b.storage)
            let selected = FileOperations.dropMode(source: b.estimate, target: b.target, copy: copy, move: move, link: false)
            try expect(selected == mode, "cross-volume modifier")
            let expected = try content(b.estimate)
            let result = files.transfer([b.estimate], into: b.target, mode: selected)
            try expect(result.errors.isEmpty, "cross-volume transfer: \(result.errors)")
            let delivered = b.target.appendingPathComponent(b.estimate.lastPathComponent)
            try expect(content(delivered) == expected, "cross-volume bytes")
            try expect(FileOperations.exists(b.estimate) == (mode == .copy), "source effect")
            try expect(files.changeHistory(redo: false), "cross-volume undo")
            try expect(FileOperations.exists(b.estimate), "cross-volume source restored")
        }
        let outage = try Fixture(base: base, targetVolume: mount)
        var unavailable = true
        let timed = try FileOperations(storage: outage.storage, hook: { phase, _ in
            if phase == .copyingData && unavailable { throw NSError(domain: NSPOSIXErrorDomain, code: Int(ENXIO)) }
        })
        let failed = timed.transfer([outage.estimate], into: outage.target, mode: .move)
        try expect(failed.errors.count == 1 && FileOperations.exists(outage.estimate), "ejected destination preserves source")
        unavailable = false
        try expect(timed.transfer([outage.estimate], into: outage.target, mode: .move).errors.isEmpty, "retry across volumes")
        let crash = try Fixture(base: base, targetVolume: mount)
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        child.arguments = ["--crash", crash.estimate.path, crash.target.path, crash.storage.path]
        try child.run()
        child.waitUntilExit()
        try expect(child.terminationStatus == 86, "child terminated at the persisted commit point")
        let relaunched = try FileOperations(storage: crash.storage)
        let destination = crash.target.appendingPathComponent(crash.estimate.lastPathComponent)
        try expect(relaunched.needsRecovery && content(destination) == content(crash.estimate), "two full copies after fault")
        try relaunched.recover(completeMove: true)
        try expect(!relaunched.needsRecovery && !FileOperations.exists(crash.estimate), "recovery completed")
        let reopened = try FileOperations(storage: crash.storage)
        try expect(!reopened.needsRecovery, "recovery idempotent")
        print("F01/F04/F05 engine: real differing volumes, fault, retry and persisted recovery")
    }
}
