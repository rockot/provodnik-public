import AppKit
import Darwin

extension Checks {
    private func archive(_ name: String, extension suffix: String = "zip", in parent: URL? = nil) -> URL {
        (parent ?? root).appendingPathComponent(name).appendingPathExtension(suffix)
    }

    private func menuForExtraction(_ source: URL, fromFile: Bool = false) throws -> NSMenuItem? {
        let menu = try contextMenu(at: source)
        guard fromFile else { return contextItem(.extractZIP, in: menu) }
        let file = app.mainMenu?.items.compactMap(\.submenu).first { $0.title == "Файл" }
        guard let item = contextItem(.extractZIP, in: file) else { throw NSError(domain: "Missing File menu extraction", code: 1) }
        item.isEnabled = explorer.validateMenuItem(item)
        return item
    }

    private func verifyExtraction(_ source: URL, _ destination: URL) throws {
        let verifier = Process()
        verifier.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        verifier.arguments = ["python3", "tests/acceptance/extraction.py", "verify", source.path, destination.path]
        try verifier.run()
        verifier.waitUntilExit()
        try expect(verifier.terminationStatus == 0, "independent ZIP reader / disk comparison \(destination.path)")
    }

    private func temporaryExtractions(_ folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(".Проводник-извлечение-") }
    }

    func checkExtraction(_ fault: ContextChecksFault) throws {
        try waitForFiles("extraction initial window")
        let fm = FileManager.default
        var result: OperationResult?
        var alerts: [String] = []
        var confirm: ((NSAlert) -> NSApplication.ModalResponse)?
        func monitor() {
            view.testingAlert = { alert in
                alerts.append(alert.messageText + "\n" + alert.informativeText)
                if alert.messageText == Command.extractZIP.title { return confirm?(alert) ?? .alertFirstButtonReturn }
                return .alertFirstButtonReturn
            }
        }
        monitor()
        view.testingResult = { result = $0 }
        defer { view.testingAlert = nil; view.testingResult = nil; view.testingFilePicker = nil; fault.hook = nil }
        func start(_ item: URL, fromFile: Bool = false) throws {
            result = nil
            alerts = []
            try dispatchContextItem(menuForExtraction(item, fromFile: fromFile))
        }
        func finished(_ label: String) throws -> OperationResult {
            try wait(label, timeout: 15) { result != nil && !explorer.busy }
            return result!
        }
        func checkSuccess(_ label: String, _ source: URL, _ destination: URL) throws {
            let finished = try finished(label)
            try expect(finished.completed.map(\.path) == [destination.path] && finished.errors.isEmpty,
                       "\(label) exact successful destination, \(finished.errors.map(\.localizedDescription))")
            try verifyExtraction(source, destination)
        }
        func checkFailure(_ label: String, archive source: URL, under directory: URL? = nil, reason: String? = nil) throws {
            let folder = directory ?? source.deletingLastPathComponent()
            let rejected = try finished(label)
            let residues = try temporaryExtractions(folder)
            try expect(rejected.errors.count == 1 && rejected.completed.isEmpty && residues.isEmpty
                        && !FileOperations.exists(folder.appendingPathComponent(source.deletingPathExtension().lastPathComponent)),
                       "\(label) refusal with no final or staging folder: \(rejected.errors.map(\.localizedDescription))")
            if let reason {
                try expect(alerts.dropFirst().joined().localizedCaseInsensitiveContains(reason), "\(label) message includes \(reason): \(alerts)")
            }
        }
        func normalizedJournal() throws -> Data? {
            let file = root.appendingPathComponent("Journal/operations.json")
            guard FileOperations.exists(file) else { return nil }
            let encoded = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
            return try JSONSerialization.data(withJSONObject: encoded, options: [.sortedKeys])
        }
        let primary = archive("Отчёт №3")
        let uppercase = archive("Пример", extension: "ZIP")
        let ordinary = root.appendingPathComponent("Не ZIP.txt")
        confirm = { _ in .alertThirdButtonReturn }
        for item in [primary, uppercase] {
            for fromFile in [false, true] {
                try start(item, fromFile: fromFile)
                try expect(alerts.count == 1 && alerts[0].contains(item.path) && result == nil, "EXT-01 both menus show confirmation")
            }
        }
        for name in ["Не ZIP.txt", "Папка.zip", "Ссылка.zip"] {
            try select([name])
            try expect(!view.enabled(.extractZIP) && contextItem(.extractZIP, in: view.context(view.table.selectedRow)) == nil,
                       "EXT-01 unsupported \(name)")
        }
        try select([primary.lastPathComponent, uppercase.lastPathComponent])
        try expect(!view.enabled(.extractZIP) && contextItem(.extractZIP, in: view.context(view.table.selectedRow)) == nil,
                   "EXT-01 multiple archives unavailable")
        try expect(contextItem(.extractZIP, in: view.context(-1)) == nil && !view.enabled(.extractZIP), "EXT-01 empty selection")
        print("PASS · EXT-01 both menus, both extensions and unsupported selection variants")

        let original = try Data(contentsOf: primary)
        confirm = nil
        try start(primary)
        try checkSuccess("EXT-02", primary, root.appendingPathComponent("Отчёт №3"))
        let after = try Data(contentsOf: primary)
        try expect(after == original, "EXT-02 archive unchanged")
        print("PASS · EXT-02 path types, UTF-8 names, zero bytes and independent SHA-256, source preserved")

        for name in ["Пусто", "Широкий"] {
            let input = archive(name)
            try start(input, fromFile: true)
            try checkSuccess("EXT-03 \(name)", input, root.appendingPathComponent(name))
        }
        let stream = archive("Поток")
        let ready = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        defer { resume.signal() }
        fault.hook = { phase, _ in
            if phase == .wroteExtractedEntry { ready.signal(); _ = resume.wait(timeout: .now() + 10) }
        }
        try start(stream)
        try wait("EXT-03 worker done with streamed file") { ready.wait(timeout: .now()) == .success }
        let tabs = view.tabs.count
        view.perform(.newTab)
        try expect(view.tabs.count == tabs + 1 && explorer.busy, "EXT-03 UI remains interactive")
        resume.signal()
        try checkSuccess("EXT-03 stream", stream, root.appendingPathComponent("Поток"))
        fault.hook = nil
        print("PASS · EXT-03 empty ZIP, ZIP64 central directory, streamed 48 MiB and responsive tab UI")

        view.search.stringValue = "Совпадение"
        view.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: view.search))
        try wait("EXT-04 same-name search results") { view.tab.items.count == 2 }
        let a = root.appendingPathComponent("А")
        let b = root.appendingPathComponent("Б")
        let aZIP = archive("Совпадение", in: a)
        let bZIP = archive("Совпадение", in: b)
        let sourceTab = view.active
        confirm = { _ in self.view.activateTab(sourceTab == 0 ? 1 : 0); return .alertFirstButtonReturn }
        try start(aZIP)
        try checkSuccess("EXT-04 changed tab", aZIP, a.appendingPathComponent("Совпадение"))
        try expect(alerts.first?.contains(a.appendingPathComponent("Совпадение").path) == true
                    && !FileOperations.exists(b.appendingPathComponent("Совпадение")), "EXT-04 original archive and adjacent placement")
        view.activateTab(sourceTab)
        let alternate = root.appendingPathComponent("Назначение")
        var correctPanel = false
        view.testingFilePicker = { panel, selected in
            correctPanel = panel.canChooseDirectories && !panel.canChooseFiles && panel.directoryURL?.path == b.path
            selected(alternate)
        }
        confirm = { _ in .alertSecondButtonReturn }
        try start(bZIP, fromFile: true)
        try checkSuccess("EXT-04 selected directory", bZIP, alternate.appendingPathComponent("Совпадение"))
        try expect(correctPanel, "EXT-04 native destination picker")
        view.testingFilePicker = nil
        confirm = nil
        view.navigate(a)
        view.navigate(root)
        try waitForFiles("EXT-04 return to root")
        print("PASS · EXT-04 exact duplicate search archive after tab switch; alternate native directory picker")

        let beforeCollision = root.appendingPathComponent("Отчёт №3/Данные.txt")
        let beforeCollisionData = try Data(contentsOf: beforeCollision)
        let late = root.appendingPathComponent("Отчёт №3 (2)")
        let occupant = late.appendingPathComponent("Рядом.txt")
        fault.hook = { phase, url in
            if phase == .beforeArchivePublish, url.lastPathComponent == late.lastPathComponent {
                try fm.createDirectory(at: late, withIntermediateDirectories: false)
                try Data("занято".utf8).write(to: occupant)
            }
        }
        try start(primary)
        try checkSuccess("EXT-05", primary, root.appendingPathComponent("Отчёт №3 (3)"))
        fault.hook = nil
        let collisionAfter = try Data(contentsOf: beforeCollision)
        try expect(alerts.first?.contains(late.path) == true && collisionAfter == beforeCollisionData && content(occupant) == "занято",
                   "EXT-05 both earlier and late occupied folders preserved")
        print("PASS · EXT-05 occupied result and concurrent name reservation preserved, (3) published")

        let cancelZIP = archive("Остановить")
        let cancelOriginal = try Data(contentsOf: cancelZIP)
        let beforeCancel = try normalizedJournal()
        view.testingAlert = nil
        try start(cancelZIP)
        try wait("EXT-06 actual confirmation sheet") { view.window?.attachedSheet != nil }
        key(53, "\u{1b}", window: view.window?.attachedSheet)
        try wait("EXT-06 Esc dismissed sheet") { view.window?.attachedSheet == nil }
        try expect(!explorer.busy && !FileOperations.exists(root.appendingPathComponent("Остановить")), "EXT-06 no writes before confirmation")
        monitor()
        fault.hook = { phase, _ in
            if phase == .wroteExtractedEntry { ready.signal(); _ = resume.wait(timeout: .now() + 10) }
        }
        try start(cancelZIP)
        try wait("EXT-06 first file written") { ready.wait(timeout: .now()) == .success }
        view.stopButton.performClick(nil)
        resume.signal()
        let stopped = try finished("EXT-06 stopped")
        fault.hook = nil
        let cancelStages = try temporaryExtractions(root)
        let cancelJournal = try normalizedJournal()
        let cancelBytes = try Data(contentsOf: cancelZIP)
        try expect(stopped.stopped && cancelStages.isEmpty && cancelJournal == beforeCancel && cancelBytes == cancelOriginal
                    && !FileOperations.exists(root.appendingPathComponent("Остановить")), "EXT-06 stop removes staging and keeps journal")
        print("PASS · EXT-06 native Esc and Stop after the first written file")

        let denied = root.appendingPathComponent("Занятая папка")
        let rejectedZIP = archive("Ошибка записи")
        let rejectedBefore = try Data(contentsOf: rejectedZIP)
        let previous = try normalizedJournal()
        explorer.testingAccess = { $0.path != denied.path }
        view.testingFilePicker = { _, selected in selected(denied) }
        confirm = { _ in .alertSecondButtonReturn }
        try start(rejectedZIP)
        try checkFailure("EXT-07 denied destination", archive: rejectedZIP, under: denied, reason: denied.path)
        confirm = nil
        explorer.testingAccess = nil
        view.testingFilePicker = nil
        for code in [EACCES, ENOSPC] {
            fault.hook = { phase, url in
                if phase == .wroteExtractedEntry {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: url.path])
                }
            }
            try start(rejectedZIP)
            let reason = code == ENOSPC ? "недостаточно места" : "Нет разрешения на запись"
            try checkFailure("EXT-07 write \(code)", archive: rejectedZIP, reason: reason)
            try expect(alerts.dropFirst().joined().contains("first.txt"), "EXT-07 failure names the affected file")
        }
        fault.hook = nil
        let afterFailure = try normalizedJournal()
        let rejectedAfter = try Data(contentsOf: rejectedZIP)
        try expect(afterFailure == previous && rejectedBefore == rejectedAfter && content(denied.appendingPathComponent("Рядом.txt")) == "Сохранить\n",
                   "EXT-07 source, journal and neighbor snapshots")
        print("PASS · EXT-07 denied destination, access and full-disk errors after first write")

        for name in ["Другое", "Обрезан", "Контрольная сумма", "Пароль"] {
            let input = archive(name)
            try start(input)
            try checkFailure("EXT-08 \(name)", archive: input, reason: name == "Пароль" ? "паролем" : "повреждён")
        }
        let afterCorrupt = try normalizedJournal()
        try expect(afterCorrupt == previous, "EXT-08 corrupt samples never enter history")
        print("PASS · EXT-08 different format, truncated and damaged ZIP, encrypted archive")

        for name in ["Источник удалён", "Источник заменён"] {
            let input = archive(name)
            let holding = input.appendingPathExtension("retained")
            confirm = { _ in
                try! fm.moveItem(at: input, to: holding)
                if name == "Источник заменён" { try! Data("замена".utf8).write(to: input) }
                return .alertFirstButtonReturn
            }
            try start(input)
            try checkFailure("EXT-09 \(name)", archive: input, reason: input.path)
            try expect(FileOperations.exists(holding) && (name != "Источник заменён" || content(input) == "замена"),
                       "EXT-09 displaced original and replacement preserved")
        }
        let swapped = archive("Смена назначения")
        let destination = root.appendingPathComponent("Замена")
        let moved = root.appendingPathComponent("Прежнее назначение")
        view.testingFilePicker = { _, choice in choice(destination) }
        confirm = { _ in .alertSecondButtonReturn }
        fault.hook = { phase, _ in
            if phase == .wroteExtractedEntry && !FileOperations.exists(moved) {
                try fm.moveItem(at: destination, to: moved)
                try fm.createDirectory(at: destination, withIntermediateDirectories: false)
                try Data("новое".utf8).write(to: destination.appendingPathComponent("Новый.txt"))
            }
        }
        try start(swapped)
        try checkFailure("EXT-09 destination substituted", archive: swapped, under: destination, reason: destination.path)
        let movedStages = try temporaryExtractions(moved)
        try expect(movedStages.isEmpty && content(moved.appendingPathComponent("Рядом.txt")) == "Сохранить\n"
                    && content(destination.appendingPathComponent("Новый.txt")) == "новое", "EXT-09 original and replacement destination intact")
        fault.hook = nil
        view.testingFilePicker = nil
        confirm = nil
        print("PASS · EXT-09 revoked and replaced sources, swapped destination and anchored cleanup")

        let fixtures = root.appendingPathComponent("Локальные проверки")
        view.navigate(fixtures)
        try waitForFiles("validation archive fixtures")
        for name in ["Абсолютный", "Родитель", "Windows", "Разделитель Windows"] {
            let input = archive(name, in: fixtures)
            try start(input)
            try checkFailure("EXT-10 \(name)", archive: input, reason: "Недопустимый путь")
        }
        try expect(content(root.appendingPathComponent("Сторож.txt")) == "Сохранить\n", "EXT-10 sentinel outside destination unchanged")
        print("PASS · EXT-10 independent invalid path variants and unchanged external sentinel")

        let safe = archive("Внутренняя ссылка", in: fixtures)
        try start(safe)
        try checkSuccess("EXT-11 internal relative compressed link", safe, fixtures.appendingPathComponent("Внутренняя ссылка"))
        for name in ["Внешняя ссылка", "Цикл ссылок", "Цикл каталогов", "Путь через ссылку"] {
            let input = archive(name, in: fixtures)
            try start(input)
            try checkFailure("EXT-11 \(name)", archive: input, reason: "Недопустимый путь")
        }
        try expect(content(root.appendingPathComponent("Сторож.txt")) == "Сохранить\n", "EXT-11 external sentinel unchanged")
        print("PASS · EXT-11 relative symlink preserved; external, cyclic and linked ancestor rejected")

        for name in ["Две записи", "Регистр", "Unicode", "Файл или папка"] {
            let input = archive(name, in: fixtures)
            try start(input)
            let sensitive = try fixtures.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames == true
            if name == "Регистр", sensitive {
                try checkSuccess("EXT-12 case-sensitive volume", input, fixtures.appendingPathComponent(name))
            } else {
                try checkFailure("EXT-12 \(name)", archive: input, reason: "Недопустимый путь")
            }
        }
        print("PASS · EXT-12 duplicate, case and canonical spelling according to volume, and file-directory conflict")

        view.navigate(root)
        try waitForFiles("EXT-13 root")
        let history = archive("Отмена повтора")
        let unpacked = root.appendingPathComponent("Отмена повтора")
        let originalArchive = try Data(contentsOf: history)
        try start(history)
        try checkSuccess("EXT-13 create", history, unpacked)
        key(6, "z", .command)
        try wait("EXT-13 one undo") { !explorer.busy && !FileOperations.exists(unpacked) && explorer.redoAvailable }
        key(6, "Z", [.command, .shift])
        try wait("EXT-13 one redo") { !explorer.busy && FileOperations.exists(unpacked) && explorer.undoAvailable }
        try verifyExtraction(history, unpacked)
        let outsideEdit = unpacked.appendingPathComponent("first.txt")
        try Data("внешнее изменение".utf8).write(to: outsideEdit)
        alerts = []
        key(6, "z", .command)
        try wait("EXT-13 outside edit conflict") { !explorer.busy && alerts.contains { $0.contains(unpacked.path) } }
        let archiveAfter = try Data(contentsOf: history)
        try expect(content(outsideEdit) == "внешнее изменение" && archiveAfter == originalArchive,
                   "EXT-13 external change survives and original archive unchanged")
        print("PASS · EXT-13 native Undo and Redo verified independently, outside edit protected")

        try select([primary.lastPathComponent])
        let zipMenu = view.context(view.table.selectedRow)
        try expect([.open, .openWith, .createZIP, .addToZIP, .extractZIP, .trash, .properties].allSatisfy {
            contextItem($0, in: zipMenu)?.isEnabled == true
        }, "REG-01 archive menu commands")
        for names in [[ordinary.lastPathComponent], ["Папка.zip"], [primary.lastPathComponent, ordinary.lastPathComponent]] {
            try select(names)
            let menu = view.context(view.table.selectedRow)
            try expect(contextItem(.extractZIP, in: menu) == nil && contextItem(.properties, in: menu)?.isEnabled == true
                        && contextItem(.open, in: menu)?.isEnabled == true && contextItem(.trash, in: menu)?.isEnabled == true,
                       "REG-01 correct availability in \(names)")
        }
        print("PASS · REG-01 existing actions and new command availability in all menu contexts")

        try checkParallelRead(fault, start: start, finished: finished)
    }

    private func checkParallelRead(_ fault: ContextChecksFault, start: (URL, Bool) throws -> Void,
                                   finished: (String) throws -> OperationResult) throws {
        let work = archive("Параллельная работа")
        let second = archive("Остановить свойства")
        let propertyTarget = root.appendingPathComponent("Сторож.txt")
        let archiveReady = DispatchSemaphore(value: 0)
        let releaseArchive = DispatchSemaphore(value: 0)
        let propertyReady = DispatchSemaphore(value: 0)
        let releaseProperty = DispatchSemaphore(value: 0)
        defer { releaseArchive.signal(); releaseProperty.signal(); view.testingPropertiesRead = nil; fault.hook = nil }
        fault.hook = { phase, _ in
            if phase == .wroteExtractedEntry { archiveReady.signal(); _ = releaseArchive.wait(timeout: .now() + 10) }
        }
        view.testingPropertiesRead = { _ in propertyReady.signal(); _ = releaseProperty.wait(timeout: .now() + 10) }
        for (index, input) in [work, second].enumerated() {
            try start(input, false)
            try wait("REG-02 writing and background synchronization") { archiveReady.wait(timeout: .now()) == .success }
            try select([propertyTarget.lastPathComponent])
            key(34, "i", .command)
            try wait("REG-02 properties reader started") { propertyReady.wait(timeout: .now()) == .success }
            let panel = view.propertiesPanel!
            view.perform(.newTab)
            try expect(view.context(-1)?.numberOfItems ?? 0 > 0 && explorer.busy && panel.result == nil, "REG-02 another tab menu works")
            if index == 0 {
                view.stopButton.performClick(nil)
                releaseArchive.signal()
                let result = try finished("REG-02 stop extraction")
                try expect(result.stopped && panel.result == nil, "REG-02 extraction stop does not stop properties")
                releaseProperty.signal()
                try wait("REG-02 properties complete") { panel.result != nil }
                try expect(panel.result?.stopped == false && panel.urls.map(\.lastPathComponent) == [propertyTarget.lastPathComponent],
                           "REG-02 properties uses exact independent path")
            } else {
                panel.stop.performClick(nil)
                releaseProperty.signal()
                try wait("REG-02 properties stopped") { panel.result?.stopped == true }
                try expect(explorer.busy, "REG-02 properties stop does not stop extraction")
                releaseArchive.signal()
                try wait("REG-02 second extracted file") { archiveReady.wait(timeout: .now()) == .success }
                releaseArchive.signal()
                let result = try finished("REG-02 complete extraction")
                try expect(result.errors.isEmpty && result.completed.first?.lastPathComponent == "Остановить свойства", "REG-02 archive uses exact input")
                try verifyExtraction(second, root.appendingPathComponent("Остановить свойства"))
            }
            try waitForFiles("REG-02 root rows after tab switch")
        }
        print("PASS · REG-02 responsive menus, independent jobs, exact sources and stop in both directions")
    }

    func interruptExtraction(_ fault: ContextChecksFault) throws {
        try waitForFiles("EXT-14 initial app window")
        let input = archive("Прерывание")
        try Data(contentsOf: input).write(to: root.appendingPathComponent("Прерывание-эталон"))
        fault.hook = { phase, url in
            if phase == .wroteExtractedEntry {
                try Data(url.path.utf8).write(to: self.root.appendingPathComponent("Прерывание-маркер"))
                kill(getpid(), SIGKILL)
            }
        }
        view.testingAlert = { _ in .alertFirstButtonReturn }
        try dispatchContextItem(menuForExtraction(input))
        try wait("EXT-14 process should be killed") { false }
    }

    func resumeExtraction() throws {
        try waitForFiles("EXT-14 fresh process recovered")
        let input = archive("Прерывание")
        let marker = root.appendingPathComponent("Прерывание-маркер")
        let staged = try String(contentsOf: marker, encoding: .utf8)
        let sourceBytes = try Data(contentsOf: input)
        let before = try Data(contentsOf: root.appendingPathComponent("Прерывание-эталон"))
        let stages = try temporaryExtractions(root)
        try expect(staged.contains(".Проводник-извлечение-") && staged.hasSuffix("first.txt") && stages.isEmpty
                    && !FileOperations.exists(root.appendingPathComponent("Прерывание")) && sourceBytes == before
                    && !explorer.files.needsRecovery && !explorer.undoAvailable
                    && content(root.appendingPathComponent("Сторож.txt")) == "Сохранить\n", "EXT-14 clean journal and destination after restart")
        print("PASS · EXT-14 killed test process after partial write and verified cleanup in a fresh process")
    }
}
