import AppKit

extension Checks {
    func checkZIPCreation(_ fault: ContextChecksFault) throws {
        let fm = FileManager.default
        let base = root.appendingPathComponent("Создание ZIP", isDirectory: true)
        let journal = root.appendingPathComponent("Journal/operations.json")
        var result: OperationResult?
        var message = ""
        var pickers = 0
        var namePrompts = 0
        var chooseName: (NSAlert) -> NSApplication.ModalResponse = { _ in .alertFirstButtonReturn }
        view.testingResult = { result = $0 }
        view.testingAlert = {
            if $0.messageText == "Создать ZIP" {
                namePrompts += 1
                return chooseName($0)
            }
            message = $0.informativeText
            return .alertFirstButtonReturn
        }
        view.testingFilePicker = { _, complete in pickers += 1; complete(nil) }
        defer { view.testingResult = nil; view.testingAlert = nil; view.testingFilePicker = nil; fault.hook = nil }

        func folder(_ name: String) throws -> URL {
            let url = base.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        func file(_ name: String, in folder: URL, body: String) throws -> URL {
            let url = folder.appendingPathComponent(name)
            try Data(body.utf8).write(to: url)
            return url
        }
        func list(_ folder: URL) throws -> Set<String> { Set(try fm.contentsOfDirectory(atPath: folder.path)) }
        func open(_ location: URL) throws {
            view.navigate(location)
            try waitForFiles("ZIP listing " + location.lastPathComponent)
        }
        func rightMenu(at file: URL) throws -> NSMenu {
            let row = try contextRow(at: file)
            view.table.scrollRowToVisible(row)
            let rect = view.table.rect(ofRow: row)
            let point = view.table.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
            guard let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [],
                                                timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: view.window!.windowNumber, context: nil,
                                                eventNumber: 0, clickCount: 1, pressure: 1),
                  let menu = view.table.menu(for: event)
            else { throw NSError(domain: "No AppKit context menu for " + file.path, code: 1) }
            return menu
        }
        func contextCommand(at item: URL) throws -> NSMenuItem? { contextItem(.createZIP, in: try rightMenu(at: item)) }
        func run(_ item: NSMenuItem?) throws {
            result = nil
            message = ""
            try dispatchContextItem(item)
        }
        func finished(_ label: String) throws {
            try wait(label, timeout: 40) { result != nil && !explorer.busy }
        }
        func success(_ archive: URL) throws {
            try finished("Create " + archive.path)
            try expect(result?.completed.map(\.path) == [archive.path] && result?.errors.isEmpty == true
                       && view.window?.attachedSheet == nil && pickers == 0,
                       "Wrong result or opened a picker for " + archive.path + " · " + message)
        }
        func compare(_ archive: URL, with members: [String: URL]) throws {
            let json = try JSONSerialization.data(withJSONObject: members.mapValues(\.path))
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["python3", "tests/acceptance/zip_update.py", "check-created", archive.path,
                                 String(decoding: json, as: UTF8.self)]
            let pipe = Pipe()
            process.standardOutput = pipe
            try process.run()
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            try expect(process.terminationStatus == 0 && String(decoding: output, as: UTF8.self) == "PASS · ZIP manifest\n",
                       "Independent ZIP reader for " + archive.path)
        }
        func history() throws -> NSDictionary {
            guard let snapshot = try JSONSerialization.jsonObject(with: Data(contentsOf: journal)) as? NSDictionary
            else { throw NSError(domain: "No operation history", code: 1) }
            return snapshot
        }

        let single = try folder("Один файл")
        let report = try file("Отчёт за ноябрь.txt", in: single, body: "Кириллица и контрольные байты")
        let singleZIP = single.appendingPathComponent("Отчёт за ноябрь.zip")
        let parentBefore = try list(base)
        let neighborBefore = try list(target)
        try open(single)
        try run(contextCommand(at: report))
        try success(singleZIP)
        try expect(namePrompts == 0, "WIN-ZIP-01 single file quick compression")
        try wait("ZIP-01 new archive selected") { view.selected.map(\.lastPathComponent) == [singleZIP.lastPathComponent] }
        try expect(try list(base) == parentBefore && list(target) == neighborBefore
                   && list(single) == [report.lastPathComponent, singleZIP.lastPathComponent]
                   && content(report) == "Кириллица и контрольные байты", "ZIP-01 parent, adjacent folder and source unchanged")
        try compare(singleZIP, with: [report.lastPathComponent: report])
        print("PASS · ZIP-01 one AppKit context action, same folder, selected result, source and neighboring paths preserved")

        for fromFile in [false, true] {
            let location = try folder(fromFile ? "Меню Файл" : "Контекстное меню")
            let data = try file("Список.txt", in: location, body: "Текст вне папки")
            let package = location.appendingPathComponent("Пакет.2026", isDirectory: true)
            let nested = package.appendingPathComponent("Вложено", isDirectory: true)
            try fm.createDirectory(at: nested.appendingPathComponent("Пусто"), withIntermediateDirectories: true)
            let child = try file("Строка\nс пробелом $.txt", in: nested, body: "Имя внутри ZIP")
            try open(location)
            try select([data.lastPathComponent, package.lastPathComponent])
            let archive = location.appendingPathComponent("Архив.zip")
            try run(fromFile ? fileCommand(.createZIP) : contextCommand(at: data))
            try success(archive)
            try expect(try list(location) == [data.lastPathComponent, package.lastPathComponent, archive.lastPathComponent]
                       && content(child) == "Имя внутри ZIP" && content(data) == "Текст вне папки", "ZIP-02 sources and one ZIP")
            try compare(archive, with: [data.lastPathComponent: data, package.lastPathComponent: package])
            if fromFile {
                try select([package.lastPathComponent])
                let folderZIP = location.appendingPathComponent("Пакет.2026.zip")
                try run(fileCommand(.createZIP))
                try success(folderZIP)
                try compare(folderZIP, with: [package.lastPathComponent: package])
            }
        }
        print("PASS · ZIP-02 both menus archive the full group, including an empty folder and literal names; a single folder keeps its full name")
        try expect(namePrompts == 2, "WIN-ZIP-01 each group prompts once; a single folder stays quick")

        let named = try folder("Имя архива")
        let namedFirst = try file("Первый.txt", in: named, body: "Первый")
        let namedSecond = try file("Второй.txt", in: named, body: "Второй")
        let namedDisk = try list(named)
        let namedHistory = try history()
        try open(named)
        try select([namedFirst.lastPathComponent, namedSecond.lastPathComponent])
        var defaultName: String?
        chooseName = { alert in
            defaultName = (alert.accessoryView as? NSTextField)?.stringValue
            return .alertSecondButtonReturn
        }
        try run(contextCommand(at: namedFirst))
        try expect(try defaultName == "Архив" && result == nil && !explorer.busy && history() == namedHistory
                   && list(named) == namedDisk, "WIN-ZIP-01 cancelling name prompt preserves disk and history")
        let alertInterceptor = view.testingAlert
        view.testingAlert = nil
        try run(contextCommand(at: namedFirst))
        try wait("WIN-ZIP-01 native name sheet") { view.window?.attachedSheet != nil }
        try expect(try result == nil && !explorer.busy && list(named) == namedDisk, "WIN-ZIP-01 native sheet precedes all writes")
        key(53, "\u{1b}", window: view.window?.attachedSheet)
        try wait("WIN-ZIP-01 Escape cancels native name sheet") { view.window?.attachedSheet == nil }
        view.testingAlert = alertInterceptor
        try expect(try result == nil && history() == namedHistory && list(named) == namedDisk, "WIN-ZIP-01 Escape preserves history")
        print("PASS · WIN-ZIP-01 quick single file/folder, group name in both menus and cancel without writing")

        let existingName = try file("Встреча.ZIP", in: named, body: "Существующий архив")
        var attemptsToName = 0
        var noWriteOnInvalid = false
        chooseName = { alert in
            attemptsToName += 1
            if attemptsToName == 2 {
                noWriteOnInvalid = (try? list(named)) == namedDisk.union([existingName.lastPathComponent])
                    && (try? history()) == namedHistory && alert.informativeText.contains("/")
            }
            (alert.accessoryView as? NSTextField)?.stringValue = attemptsToName == 1 ? "../посторонний" : "Встреча.ZIP"
            return .alertFirstButtonReturn
        }
        try run(fileCommand(.createZIP))
        let renamedGroup = named.appendingPathComponent("Встреча (2).ZIP")
        try success(renamedGroup)
        try expect(attemptsToName == 2 && noWriteOnInvalid && content(existingName) == "Существующий архив",
                   "WIN-ZIP-02 retry invalid name, extension and suffix on collision")
        try compare(renamedGroup, with: [namedFirst.lastPathComponent: namedFirst, namedSecond.lastPathComponent: namedSecond])
        chooseName = { _ in .alertFirstButtonReturn }
        print("PASS · WIN-ZIP-02 invalid name can be corrected; entered ZIP extension is preserved and collision gets numbered")

        let selection = try folder("Граница выделения")
        let a = try file("А.txt", in: selection, body: "A")
        let b = try file("Б.txt", in: selection, body: "B")
        let unselected = try file("Отдельно.txt", in: selection, body: "C")
        let selectionBefore = try list(selection)
        let selectionHistory = try history()
        try open(selection)
        try select([a.lastPathComponent, b.lastPathComponent])
        let cancelled = try rightMenu(at: unselected)
        try expect(view.selected.map(\.lastPathComponent) == [unselected.lastPathComponent], "ZIP-03 click outside selection")
        cancelled.cancelTracking()
        try expect(try list(selection) == selectionBefore && history() == selectionHistory && !explorer.busy,
                   "ZIP-03 dismiss menu preserves all files and history")
        view.table.deselectAll(nil)
        try expect(fileCommand(.createZIP)?.isEnabled != true && contextItem(.createZIP, in: view.context(-1))?.isEnabled != true,
                   "ZIP-03 empty selection")
        try select([a.lastPathComponent])
        explorer.busy = true
        let busyDisabled = try fileCommand(.createZIP)?.isEnabled != true && contextCommand(at: a)?.isEnabled != true
        explorer.busy = false
        try expect(busyDisabled, "ZIP-03 both menus disabled during file operations")
        view.perform(.search)
        try expect(view.isEditingText && fileCommand(.createZIP)?.isEnabled != true, "ZIP-03 editor excludes file action")
        _ = view.handleEscape()
        try select([a.lastPathComponent, b.lastPathComponent])
        let separateZIP = selection.appendingPathComponent("Отдельно.zip")
        try run(contextCommand(at: unselected))
        try success(separateZIP)
        try compare(separateZIP, with: [unselected.lastPathComponent: unselected])
        print("PASS · ZIP-03 click outside the group archives that row only, dismissal changes nothing, empty/busy/editor states disabled")

        let collision = try folder("Коллизии")
        let original = try file("Архив.zip", in: collision, body: "Существующий объект")
        let x = try file("Первый.txt", in: collision, body: "Первая запись")
        let y = try file("Второй.txt", in: collision, body: "Вторая запись")
        let occupied = collision.appendingPathComponent("Архив (2).zip")
        let collisionZIP = collision.appendingPathComponent("Архив (3).zip")
        var attempts: [String] = []
        fault.hook = { phase, target in
            guard phase == .beforeArchivePublish else { return }
            attempts.append(target.lastPathComponent)
            if target.path == occupied.path {
                try Data("Внешний объект".utf8).write(to: occupied, options: .withoutOverwriting)
            }
        }
        try open(collision)
        try select([x.lastPathComponent, y.lastPathComponent])
        try run(fileCommand(.createZIP))
        try success(collisionZIP)
        fault.hook = nil
        try expect(attempts == [occupied.lastPathComponent, collisionZIP.lastPathComponent]
                   && content(original) == "Существующий объект" && content(occupied) == "Внешний объект"
                   && (try list(collision)).count == 5, "ZIP-04 both existing bytes and exclusive rename retry")
        try compare(collisionZIP, with: [x.lastPathComponent: x, y.lastPathComponent: y])
        print("PASS · ZIP-04 existing name and late EEXIST after the journaled check preserve both occupants; retry publishes under (3)")

        let captured = try folder("Исходная вкладка")
        let capturedFile = try file("Зафиксирован.txt", in: captured, body: "Первая вкладка")
        let capturedZIP = captured.appendingPathComponent("Зафиксирован.zip")
        try open(captured)
        let sourceTab = view.tab
        let sourceIndex = view.active
        view.perform(.newTab)
        try open(target)
        try select(["Договор.txt"])
        let activeTab = view.tab
        view.activateTab(sourceIndex)
        let capturedCommand = try contextCommand(at: capturedFile)
        view.activateTab(view.tabs.firstIndex { $0 === activeTab }!)
        try run(capturedCommand)
        try success(capturedZIP)
        try expect(try view.tab === activeTab && view.selected.map(\.lastPathComponent) == ["Договор.txt"]
                   && list(target) == neighborBefore, "ZIP-05 unrelated active tab untouched")
        view.activateTab(sourceIndex)
        try wait("ZIP-05 old tab selects produced ZIP") { view.tab === sourceTab && view.selected.map(\.lastPathComponent) == [capturedZIP.lastPathComponent] }
        try compare(capturedZIP, with: [capturedFile.lastPathComponent: capturedFile])

        let failures = try folder("Отказы")
        let missing = try file("Исчезнет.txt", in: failures, body: "Временный")
        let f1 = try file("Не менять 1.txt", in: failures, body: "Первая версия")
        let f2 = try file("Не менять 2.txt", in: failures, body: "Вторая версия")
        try open(failures)
        let stale = try contextCommand(at: missing)
        try fm.removeItem(at: missing)
        let beforeFailure = try history()
        try run(stale)
        try finished("ZIP-05 missing source")
        try expect(result?.completed.isEmpty == true && message.contains(missing.path), "ZIP-05 missing path · " + message)
        var writes = 0
        fault.hook = { phase, url in
            if phase == .wroteArchiveEntry { writes += 1 }
            if phase == .beforeArchiveEntry, writes == 1 {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC), userInfo: [NSFilePathErrorKey: url.path])
            }
        }
        try select([f1.lastPathComponent, f2.lastPathComponent])
        try run(fileCommand(.createZIP))
        try finished("ZIP-05 refused second entry")
        fault.hook = nil
        try expect(try writes == 1 && result?.completed.isEmpty == true && message.contains(failures.path)
                   && list(failures) == [f1.lastPathComponent, f2.lastPathComponent] && history() == beforeFailure
                   && !explorer.files.needsRecovery && content(f1) == "Первая версия" && content(f2) == "Вторая версия",
                   "ZIP-05 failed write after staged entry · " + message)
        print("PASS · ZIP-05 original selection and tab after a switch, missing source and injected write failure preserve disk and history")

        let searchPath = try folder("Имена в поиске")
        let left = try folder("Имена в поиске/А")
        let right = try folder("Имена в поиске/Б")
        let leftFile = try file("Совпадение.txt", in: left, body: "слева")
        let rightFile = try file("Совпадение.txt", in: right, body: "справа")
        let searchZIP = searchPath.appendingPathComponent("Архив.zip")
        try open(searchPath)
        view.search.stringValue = "Совпадение"
        view.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: view.search))
        try wait("ZIP-06 two search results") { view.tab.items.count == 2 && view.tab.items.allSatisfy { $0.name == "Совпадение.txt" } }
        view.table.selectAll(nil)
        let order = view.selected.map { $0.deletingLastPathComponent().lastPathComponent == left.lastPathComponent ? leftFile : rightFile }
        try run(fileCommand(.createZIP))
        try success(searchZIP)
        try compare(searchZIP, with: ["Совпадение.txt": order[0], "Совпадение (2).txt": order[1]])
        try wait("ZIP-06 filtered archive shown") { view.search.stringValue.isEmpty && view.selected.map(\.lastPathComponent) == ["Архив.zip"] }

        let extra = try folder("Ссылки и большие файлы")
        let outside = root.deletingLastPathComponent().appendingPathComponent("external-" + UUID().uuidString)
        try Data("Внешний контрольный файл".utf8).write(to: outside)
        defer { try? fm.removeItem(at: outside) }
        let link = extra.appendingPathComponent("Внешняя ссылка")
        try fm.createSymbolicLink(at: link, withDestinationURL: outside)
        let large = try file("Большой.bin", in: extra, body: "")
        let size: UInt64 = 48 * 1024 * 1024
        let writer = try FileHandle(forWritingTo: large)
        try writer.seek(toOffset: size - 4)
        try writer.write(contentsOf: Data([0, 0x7f, 0x80, 0xff]))
        try writer.close()
        try expect(!explorer.permits(outside), "ZIP-06 symlink target outside app grants")
        try open(extra)
        try select([link.lastPathComponent, large.lastPathComponent])
        let largeZIP = extra.appendingPathComponent("Архив.zip")
        try run(fileCommand(.createZIP))
        try success(largeZIP)
        try compare(largeZIP, with: [link.lastPathComponent: link, large.lastPathComponent: large])
        try expect(content(outside) == "Внешний контрольный файл", "ZIP-06 external file stays unchanged")

        let stopped = try folder("Остановка")
        let stopFile = try file("Стоп.txt", in: stopped, body: "Данные сохраняются")
        let stoppedHistory = try history()
        let reached = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        fault.hook = { phase, _ in
            guard phase == .wroteArchiveEntry else { return }
            reached.signal()
            guard resume.wait(timeout: .now() + 10) == .success else { throw POSIXError(.ETIMEDOUT) }
        }
        try open(stopped)
        try run(contextCommand(at: stopFile))
        do {
            try wait("ZIP-06 write to temporary archive") { reached.wait(timeout: .now()) == .success }
            try expect(try list(stopped).contains { $0.hasPrefix(".Проводник-") } && !view.stopButton.isHidden,
                       "ZIP-06 actual stage and Stop button")
            view.stopButton.performClick(nil)
        } catch { resume.signal(); throw error }
        resume.signal()
        try finished("ZIP-06 cancelled")
        fault.hook = nil
        try expect(try result?.stopped == true && list(stopped) == [stopFile.lastPathComponent]
                   && history() == stoppedHistory && content(stopFile) == "Данные сохраняются", "ZIP-06 cancelled safely")
        print("PASS · ZIP-06 duplicate search names, symbolic link recorded without target bytes, streamed 48 MiB, Stop removes staging")

        let undoPath = try folder("Отмена")
        let undoFile = try file("Образец.txt", in: undoPath, body: "Содержимое образца")
        let undoZIP = undoPath.appendingPathComponent("Образец.zip")
        try open(undoPath)
        try run(contextCommand(at: undoFile))
        try success(undoZIP)
        let published = try Data(contentsOf: undoZIP)
        key(6, "z", .command)
        try wait("ZIP-07 one undo removes archive") { !explorer.busy && !FileOperations.exists(undoZIP) }
        try expect(try list(undoPath) == [undoFile.lastPathComponent] && content(undoFile) == "Содержимое образца",
                   "ZIP-07 undo changes only new archive")
        key(6, "z", [.command, .shift])
        try wait("ZIP-07 redo restores own archive") { !explorer.busy && FileOperations.exists(undoZIP) }
        try expect(try Data(contentsOf: undoZIP) == published, "ZIP-07 byte-identical redo")
        key(6, "z", .command)
        try wait("ZIP-07 clean for next archive") { !explorer.busy && !FileOperations.exists(undoZIP) }
        try wait("ZIP-07 source refreshed") { (try? contextRow(at: undoFile)) != nil }
        try run(contextCommand(at: undoFile))
        try success(undoZIP)
        let edit = Process()
        edit.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        edit.arguments = ["python3", "-c", "import sys, zipfile; z=zipfile.ZipFile(sys.argv[1], 'a'); z.comment=b'external edit'; z.close()", undoZIP.path]
        try edit.run()
        edit.waitUntilExit()
        try expect(edit.terminationStatus == 0, "ZIP-07 valid external edit")
        let edited = try Data(contentsOf: undoZIP)
        let editedHistory = try history()
        message = ""
        key(6, "z", .command)
        try wait("ZIP-07 conflict on external edit") { !explorer.busy && message.contains(undoZIP.path) }
        try expect(try Data(contentsOf: undoZIP) == edited && history() == editedHistory && content(undoFile) == "Содержимое образца",
                   "ZIP-07 preserve externally edited archive and history")
        try compare(undoZIP, with: [undoFile.lastPathComponent: undoFile])
        print("PASS · ZIP-07 one undo and byte-identical redo; externally edited ZIP is preserved and the error shows its path")
    }
}
