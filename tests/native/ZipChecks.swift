import AppKit
import UniformTypeIdentifiers

private struct ZIPStand {
    let root: URL
    var sources: URL { root.appendingPathComponent("Источники", isDirectory: true) }
    var archives: URL { root.appendingPathComponent("Архивы", isDirectory: true) }
    var archive: URL { archives.appendingPathComponent("Готовый архив.zip") }
    var csv: String { "Таблица.csv" }
    var folder: String { "Пакет" }
    var conflict: String { "Договор.txt" }

    func diskState() throws -> [String: Data] {
        let fm = FileManager.default
        var state: [String: Data] = [:]
        func visit(_ folder: URL) throws {
            for entry in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) {
                let key = entry.resolvingSymlinksInPath().standardizedFileURL.path.precomposedStringWithCanonicalMapping
                let directory = try entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
                state[key] = directory ? Data() : try Data(contentsOf: entry)
                if directory { try visit(entry) }
            }
        }
        try visit(root)
        return state
    }
}

extension Checks {
    func checkZIPAppend(_ fault: ContextChecksFault) throws {
        let fm = FileManager.default
        let journal = root.appendingPathComponent("Journal/operations.json")
        let fixture = "tests/acceptance/zip_update.py"
        func python(_ arguments: [String]) throws -> String {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["python3"] + arguments
            process.environment = ProcessInfo.processInfo.environment.merging(["TMPDIR": root.path]) { _, fixture in fixture }
            let pipe = Pipe()
            process.standardOutput = pipe
            try process.run()
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            try expect(process.terminationStatus == 0, "ZIP verification with Python: \(arguments)")
            return String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func make(_ selected: [String]? = nil) throws -> ZIPStand {
            let path = try python([fixture, "new"])
            let stand = ZIPStand(root: URL(fileURLWithPath: path, isDirectory: true))
            try load(stand, selection: selected ?? [stand.csv])
            return stand
        }
        func load(_ stand: ZIPStand, selection: [String]) throws {
            view.window?.makeKeyAndOrderFront(nil)
            view.navigate(stand.sources)
            try waitForFiles("ZIP fixture table")
            try select(selection)
        }
        func verify(_ stand: ZIPStand, _ state: String) throws {
            let result = try python([fixture, "check", stand.root.path, state])
            try expect(result == "PASS · ADD · " + state, "no independent ZIP manifest verification for " + state)
        }
        func journalState() throws -> NSDictionary {
            guard FileOperations.exists(journal) else { return [:] }
            guard let state = try JSONSerialization.jsonObject(with: Data(contentsOf: journal)) as? NSDictionary else {
                throw NSError(domain: "No file operations journal", code: 1)
            }
            return state
        }
        func validateState(_ stand: ZIPStand, disk: [String: Data], history: NSDictionary, _ tag: String) throws {
            try expect(try stand.diskState() == disk && journalState() == history && !explorer.files.needsRecovery, tag)
        }
        func command(_ fromFile: Bool) -> NSMenuItem? {
            fromFile ? fileCommand(.addToZIP) : contextItem(.addToZIP, in: view.context(view.table.selectedRow))
        }
        var result: OperationResult?
        var message = ""
        var collision: NSApplication.ModalResponse = .alertFirstButtonReturn
        var conflictButtons: [String] = []
        view.testingResult = { result = $0 }
        view.testingAlert = { alert in
            message = alert.informativeText
            if alert.buttons.count == 3 {
                conflictButtons = alert.buttons.map(\.title)
                return collision
            }
            return .alertFirstButtonReturn
        }
        defer {
            view.testingResult = nil
            view.testingAlert = nil
            view.testingFilePicker = nil
            fault.hook = nil
        }
        func begin(_ fromFile: Bool, choosing target: URL?) throws {
            result = nil
            message = ""
            view.testingFilePicker = { _, complete in complete(target) }
            try dispatchContextItem(command(fromFile))
        }
        func waitResult(_ label: String) throws {
            try wait(label, timeout: 14) { result != nil && !explorer.busy }
        }
        func succeeded(_ archive: URL, _ label: String) throws {
            try waitResult(label)
            try expect(result?.completed.map(\.path) == [archive.path] && result?.errors.isEmpty == true,
                       label + " · " + message)
        }
        func assertFailure(_ reason: String, _ archive: URL, _ label: String) throws {
            try waitResult(label)
            try expect(result?.completed.isEmpty == true && result?.errors.count == 1
                       && message.contains(archive.lastPathComponent) && message.localizedCaseInsensitiveContains(reason),
                       label + " · " + message)
        }

        for fromFile in [false, true] {
            for group in [false, true] {
                let stand = try make(group ? ["Таблица.csv", "Пакет"] : nil)
                try begin(fromFile, choosing: stand.archive)
                try succeeded(stand.archive, "ADD-01 append \(group) via File menu \(fromFile)")
                try verify(stand, group ? "group" : "single")
            }
        }
        print("PASS · ADD-01 one file and nested folder group from both menus; independent CRC, names, types, empty folder and SHA-256")

        let frozen = try make(["Таблица.csv", "Пакет"])
        result = nil
        var finish: ((URL?) -> Void)?
        var panelValid = false
        view.testingFilePicker = { panel, complete in
            panelValid = panel.canChooseFiles && !panel.canChooseDirectories && !panel.allowsMultipleSelection
                && panel.allowedContentTypes == [.zip] && panel.directoryURL?.path == frozen.sources.path
            finish = complete
        }
        try dispatchContextItem(command(true))
        try expect(finish != nil && panelValid, "ADD-02 native ZIP picker configuration")
        try select([frozen.conflict])
        let other = explorer.makeWindow(locations: [frozen.archives])
        try wait("ADD-02 make another window active") { explorer.front === other && other.tab.loaded }
        finish?(frozen.archive)
        try succeeded(frozen.archive, "ADD-02 frozen selected files")
        try verify(frozen, "group")
        other.window?.close()
        let cancelled = try make()
        let cancelDisk = try cancelled.diskState()
        let cancelHistory = try journalState()
        try begin(false, choosing: nil)
        try expect(result == nil && !explorer.busy, "ADD-02 cancel launches no operation")
        try validateState(cancelled, disk: cancelDisk, history: cancelHistory, "ADD-02 cancel byte-for-byte")
        var requests = 0
        view.testingFilePicker = { _, complete in requests += 1; complete(nil) }
        view.table.deselectAll(nil)
        try expect(command(true)?.isEnabled != true && command(false)?.isEnabled != true, "ADD-02 empty selection")
        try select([cancelled.csv])
        view.perform(.search)
        try expect(view.isEditingText && command(true)?.isEnabled != true, "ADD-02 text editor in File menu")
        _ = view.handleEscape()
        try select([cancelled.csv])
        explorer.busy = true
        let disabledWhileBusy = command(true)?.isEnabled != true && command(false)?.isEnabled != true
        explorer.busy = false
        try expect(disabledWhileBusy && requests == 0, "ADD-02 busy queue prevents choosing a ZIP")
        try validateState(cancelled, disk: cancelDisk, history: cancelHistory, "ADD-02 disabled contexts preserve files")
        print("PASS · ADD-02 picker uses opening window selection, native ZIP-only settings, cancellation and disabled states")

        for (choice, wanted) in [(NSApplication.ModalResponse.alertFirstButtonReturn, "keep-both"),
                                 (.alertSecondButtonReturn, "original"), (.alertThirdButtonReturn, "original")] {
            let stand = try make(["Договор.txt"])
            let disk = try stand.diskState()
            let history = try journalState()
            collision = choice
            conflictButtons.removeAll()
            try begin(false, choosing: stand.archive)
            try waitResult("ADD-03 conflict \(choice.rawValue)")
            try expect(conflictButtons == ["Сохранить оба", "Пропустить", "Отмена"], "ADD-03 supported choices in correct order")
            if choice == .alertFirstButtonReturn {
                try expect(result?.completed.count == 1 && result?.errors.isEmpty == true, "ADD-03 keep both · " + message)
            } else {
                try expect(result?.completed.isEmpty == true && result?.errors.isEmpty == true
                           && result?.stopped == (choice == .alertThirdButtonReturn), "ADD-03 skip or cancel")
                try validateState(stand, disk: disk, history: history, "ADD-03 cancel and all skipped leave bytes and journal")
            }
            try verify(stand, wanted)
        }
        let partial = try make(["Договор.txt", "Таблица.csv"])
        collision = .alertSecondButtonReturn
        try begin(true, choosing: partial.archive)
        try succeeded(partial.archive, "ADD-03 partial skip")
        try expect(result?.skipped.map(\.lastPathComponent) == [partial.conflict], "ADD-03 skipped precisely the collision")
        try verify(partial, "single")
        print("PASS · ADD-03 keep both, skip all, cancel, and skip only the duplicate; history and SHA-256 checked")

        let rejected = try make()
        let rejectedDisk = try rejected.diskState()
        let rejectedHistory = try journalState()
        view.navigate(rejected.archives)
        try waitForFiles("ADD-04 archive selected")
        try select([rejected.archive.lastPathComponent])
        try begin(true, choosing: rejected.archive)
        try assertFailure("сам архив", rejected.archive, "ADD-04 archive in selection")
        try load(rejected, selection: [rejected.csv])
        for (name, reason) in [("Повреждён.zip", "повреждён"), ("Защищён.zip", "защищён паролем")] {
            let archive = rejected.archives.appendingPathComponent(name)
            try begin(false, choosing: archive)
            try assertFailure(reason, archive, "ADD-04 " + name)
            try validateState(rejected, disk: rejectedDisk, history: rejectedHistory, "ADD-04 invalid ZIP and sources preserved")
        }
        fault.hook = { phase, url in
            if phase == .beforeArchiveStage {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES),
                              userInfo: [NSLocalizedDescriptionKey: "Контрольный отказ создания временного файла", NSFilePathErrorKey: url.path])
            }
        }
        try begin(false, choosing: rejected.archive)
        try assertFailure("отказ создания временного файла", rejected.archive, "ADD-04 staging not writable")
        fault.hook = nil
        try validateState(rejected, disk: rejectedDisk, history: rejectedHistory, "ADD-04 self, damaged, encrypted and stage refusal change nothing")
        print("PASS · ADD-04 separate self-inclusion, readable central directory with bad CRC, password and staging denial; raw snapshots unchanged")

        for stop in [true, false] {
            let stand = try make(["Таблица.csv", "Пакет"])
            let original = try Data(contentsOf: stand.archive)
            let disk = try stand.diskState()
            let history = try journalState()
            let reached = DispatchSemaphore(value: 0)
            let resume = DispatchSemaphore(value: 0)
            var wrote = 0
            fault.hook = { phase, url in
                if phase == .wroteArchiveEntry {
                    wrote += 1
                    if stop {
                        reached.signal()
                        guard resume.wait(timeout: .now() + 8) == .success else { throw POSIXError(.ETIMEDOUT) }
                    }
                }
                if !stop, phase == .beforeArchiveEntry, wrote == 1 {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC),
                                  userInfo: [NSLocalizedDescriptionKey: "Контрольный отказ после первой записи", NSFilePathErrorKey: url.path])
                }
            }
            try begin(false, choosing: stand.archive)
            if stop {
                do {
                    try wait("ADD-05 first staged record written") { reached.wait(timeout: .now()) == .success }
                    let entries = try fm.contentsOfDirectory(atPath: stand.archives.path)
                    try expect(entries.contains { $0.hasPrefix(".Проводник-") } && Data(contentsOf: stand.archive) == original,
                               "ADD-05 temporary copy exists and original is byte-identical while paused")
                    view.stopButton.performClick(nil)
                } catch {
                    resume.signal()
                    throw error
                }
                resume.signal()
                try waitResult("ADD-05 stop during staged write")
                try expect(wrote == 1 && result?.stopped == true, "ADD-05 stop after first write")
            } else {
                try assertFailure("отказ после первой записи", stand.archive, "ADD-05 fault while writing")
                try expect(wrote == 1, "ADD-05 exactly one entry was written before refusal")
            }
            fault.hook = nil
            try validateState(stand, disk: disk, history: history, "ADD-05 clean staged files and untouched histories")
            try verify(stand, "original")
        }
        print("PASS · ADD-05 actual stop button or second-entry fault after first write; no staged residue or journal entry")

        let raced = try make()
        let replacement = raced.archives.appendingPathComponent("Замена.zip")
        let moved = raced.root.appendingPathComponent("Вынесен оригинал.zip")
        let beforeRace = try raced.diskState()
        let raceHistory = try journalState()
        var injected = false
        fault.hook = { phase, attempted in
            guard phase == .beforeArchiveClaim else { return }
            try fm.moveItem(at: attempted, to: moved)
            try fm.moveItem(at: replacement, to: attempted)
            injected = true
        }
        try begin(false, choosing: raced.archive)
        try assertFailure("изменился", raced.archive, "ADD-06 delayed replacement after last pre-claim check")
        fault.hook = nil
        let pathKey = { (url: URL) in url.resolvingSymlinksInPath().standardizedFileURL.path.precomposedStringWithCanonicalMapping }
        var raceExpected = beforeRace
        raceExpected[pathKey(moved)] = raceExpected[pathKey(raced.archive)]
        raceExpected[pathKey(raced.archive)] = raceExpected.removeValue(forKey: pathKey(replacement))
        try expect(injected, "ADD-06 replacement was injected")
        try validateState(raced, disk: raceExpected, history: raceHistory, "ADD-06 both original and substitution preserved, no staging")
        print("PASS · ADD-06 late path substitution restored byte-for-byte; displaced original, sources and journal preserved")

        for externalChange in [false, true] {
            let stand = try make()
            try begin(true, choosing: stand.archive)
            try succeeded(stand.archive, "ADD-07 successful appending")
            try verify(stand, "single")
            var external: Data?
            if externalChange {
                _ = try python(["-c", "import sys, zipfile; z=zipfile.ZipFile(sys.argv[1], 'a'); z.comment=b'external comment'; z.close()",
                                stand.archive.path])
                external = try Data(contentsOf: stand.archive)
                try verify(stand, "single")
            }
            result = nil
            message = ""
            key(6, "z", .command)
            if let external {
                try wait("ADD-07 undo reports externally changed archive") {
                    !explorer.busy && message.contains(stand.archive.path)
                }
                try expect(try Data(contentsOf: stand.archive) == external, "ADD-07 metadata-only change retained")
                try verify(stand, "single")
            } else {
                try waitResult("ADD-07 one undo")
                try verify(stand, "original")
            }
        }
        print("PASS · ADD-07 one undo restores original bytes; changed ZIP comment alone blocks replacement without losing any data")

        let dropStand = try make()
        let dropFiles = [dropStand.sources.appendingPathComponent(dropStand.csv),
                         dropStand.sources.appendingPathComponent(dropStand.folder, isDirectory: true)]
        view.navigate(dropStand.archives)
        try waitForFiles("WIN-ADD drop targets")
        let targetRow = try contextRow(at: dropStand.archive)
        var pickerCalls = 0
        view.testingFilePicker = { _, finish in pickerCalls += 1; finish(nil) }
        let drag = DropInfo(window: view.window, files: dropFiles)
        result = nil
        try expect(view.tableView(view.table, validateDrop: drag, proposedRow: targetRow, proposedDropOperation: .on) == .copy
                   && view.notice.stringValue.contains(dropStand.archive.lastPathComponent), "WIN-ADD-01 exact target and append feedback")
        try expect(view.tableView(view.table, acceptDrop: drag, row: targetRow, dropOperation: .on), "WIN-ADD-01 AppKit drop")
        try succeeded(dropStand.archive, "WIN-ADD-01 direct drop")
        try verify(dropStand, "group")
        try expect(pickerCalls == 0 && !dropFiles.contains(where: {
            FileOperations.exists(dropStand.archives.appendingPathComponent($0.lastPathComponent))
        }), "WIN-ADD-01 no chooser or unrelated folder copies")
        key(6, "z", .command)
        try wait("WIN-ADD-01 undo byte-identical target") { !explorer.busy }
        try verify(dropStand, "original")
        print("PASS · WIN-ADD-01 drag group onto existing ZIP adds directly and Undo restores all original bytes")

        let diskBeforeDrop = try dropStand.diskState()
        let historyBeforeDrop = try journalState()
        for invalidSource in [dropStand.archive, dropStand.root] {
            let invalidDrag = DropInfo(window: view.window, file: invalidSource)
            let row = try contextRow(at: dropStand.archive)
            try expect(view.tableView(view.table, validateDrop: invalidDrag, proposedRow: row, proposedDropOperation: .on).isEmpty
                       && !view.tableView(view.table, acceptDrop: invalidDrag, row: row, dropOperation: .on),
                       "WIN-ADD-02 reject archive itself and folders that contain it")
        }
        drag.draggingSourceOperationMask = .move
        try expect(!view.tableView(view.table, acceptDrop: drag, row: try contextRow(at: dropStand.archive), dropOperation: .on),
                   "WIN-ADD-02 reject move-only drop")
        drag.draggingSourceOperationMask = .copy
        let damaged = dropStand.archives.appendingPathComponent("Повреждён.zip")
        let damagedRow = try contextRow(at: damaged)
        result = nil
        message = ""
        try expect(view.tableView(view.table, acceptDrop: drag, row: damagedRow, dropOperation: .on), "WIN-ADD-02 archive checked on queue")
        try assertFailure("повреждён", damaged, "WIN-ADD-02 bad ZIP refused")
        try validateState(dropStand, disk: diskBeforeDrop, history: historyBeforeDrop, "WIN-ADD-02 no destination fallback on error")
        let alias = dropStand.archives.appendingPathComponent("Ссылка.zip")
        try fm.createSymbolicLink(at: alias, withDestinationURL: dropStand.archive)
        view.refreshTabs()
        try wait("WIN-ADD-02 symbolic ZIP row") { view.tab.items.contains { $0.name == alias.lastPathComponent } }
        let aliasRow = view.tab.items.firstIndex { $0.name == alias.lastPathComponent }!
        try expect(view.tableView(view.table, validateDrop: drag, proposedRow: aliasRow, proposedDropOperation: .on).isEmpty
                   && !view.tableView(view.table, acceptDrop: drag, row: aliasRow, dropOperation: .on),
                   "WIN-ADD-02 symbolic target cannot fall back to folder")
        try fm.removeItem(at: alias)
        try validateState(dropStand, disk: diskBeforeDrop, history: historyBeforeDrop, "WIN-ADD-02 stable after alias rejection")
        try expect(pickerCalls == 0, "WIN-ADD-02 no picker")
        print("PASS · WIN-ADD-02 refuse the target itself, ancestor and move-only sources; damaged ZIP never falls back to folder")
    }
}
