import AppKit
import Darwin
import UniformTypeIdentifiers

struct FileProperties {
    struct Item {
        let url: URL
        let kind: mode_t
        let created: Date?
        let modified: Date
        let link: String?

        var type: String {
            switch kind {
            case S_IFDIR: "Папка"
            case S_IFLNK: "Символьная ссылка"
            case S_IFREG: UTType(filenameExtension: url.pathExtension)?.localizedDescription ?? "Файл"
            default: "Специальный объект"
            }
        }
    }

    var item: Item?
    var bytes: UInt64 = 0
    var issues: [String] = []
    var stopped = false

    static func read(_ urls: [URL], token: StopToken, permits: (URL) -> Bool,
                     beforeRead: (URL) throws -> Void) -> Self {
        let fm = FileManager.default
        var result = Self()
        var pending = Array(urls.reversed())
        var seen = Set<String>()
        while let url = pending.popLast() {
            guard seen.insert(url.standardizedFileURL.path.precomposedStringWithCanonicalMapping).inserted else { continue }
            do {
                try token.check()
                try beforeRead(url)
                try token.check()
                var info = stat()
                guard lstat(url.path, &info) == 0 else {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
                let kind = info.st_mode & S_IFMT
                let permitted = kind == S_IFLNK ? url.deletingLastPathComponent() : url
                guard permits(permitted) else { throw OperationError.unavailable(url) }
                if urls.count == 1, url == urls[0] {
                    let link = kind == S_IFLNK ? (try? fm.destinationOfSymbolicLink(atPath: url.path)) : nil
                    let born = info.st_birthtimespec
                    result.item = Item(url: url, kind: kind, created: born.tv_sec == 0 ? nil : date(born),
                                       modified: date(info.st_mtimespec), link: link)
                }
                if kind == S_IFDIR {
                    let contents = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
                    pending.append(contentsOf: contents.reversed())
                } else if kind == S_IFREG {
                    let (total, overflow) = result.bytes.addingReportingOverflow(UInt64(max(info.st_size, 0)))
                    if overflow { throw OperationError.invalid(url) }
                    result.bytes = total
                }
            } catch OperationError.cancelled {
                result.stopped = true
                break
            } catch {
                result.issues.append("\(url.path) — \(error.localizedDescription)")
            }
        }
        return result
    }

    private static func date(_ value: timespec) -> Date {
        Date(timeIntervalSince1970: Double(value.tv_sec) + Double(value.tv_nsec) / 1_000_000_000)
    }
}

final class FilePropertiesPanel: NSWindowController, NSWindowDelegate {
    private static let readers = DispatchQueue(label: "dev.rockot.provodnik.properties", qos: .userInitiated,
                                                attributes: .concurrent)

    let urls: [URL]
    private let token = StopToken()
    let facts = NSTextField(wrappingLabelWithString: "")
    let size = NSTextField(labelWithString: "Подсчёт размера…")
    let issues = NSTextField(wrappingLabelWithString: "")
    let stop = NSButton(title: "Остановить", target: nil, action: nil)
    private(set) var result: FileProperties?

    init(urls: [URL]) {
        self.urls = urls
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 510, height: 325),
                            styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        super.init(window: panel)
        panel.title = "Свойства"
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.minSize = NSSize(width: 350, height: 220)
        let text = NSStackView(views: [facts, size, issues, stop])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 12
        text.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        let document = NSView()
        scroll.documentView = document
        panel.contentView = scroll
        document.translatesAutoresizingMaskIntoConstraints = false
        text.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(text)
        NSLayoutConstraint.activate([
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            text.topAnchor.constraint(equalTo: document.topAnchor), text.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            text.leadingAnchor.constraint(equalTo: document.leadingAnchor), text.trailingAnchor.constraint(equalTo: document.trailingAnchor)
        ])
        facts.setAccessibilityIdentifier("properties-details")
        size.setAccessibilityIdentifier("properties-size")
        issues.setAccessibilityIdentifier("properties-issues")
        facts.isSelectable = true
        issues.isSelectable = true
        facts.maximumNumberOfLines = 0
        issues.maximumNumberOfLines = 0
        facts.stringValue = urls.count == 1 ? "\(urls[0].lastPathComponent)\n\(urls[0].path)" : "Выбрано объектов: \(urls.count)"
        stop.target = self
        stop.action = #selector(stopReading)
        panel.center()
    }

    required init?(coder: NSCoder) { nil }

    func start(permits: @escaping (URL) -> Bool, beforeRead: @escaping (URL) throws -> Void) {
        window?.orderFront(nil)
        Self.readers.async { [weak self, urls, token] in
            let result = FileProperties.read(urls, token: token, permits: permits, beforeRead: beforeRead)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window?.isVisible == true else { return }
                self.display(result)
            }
        }
    }

    @objc private func stopReading() {
        token.stop()
        stop.isEnabled = false
        size.stringValue = "Подсчёт остановлен"
    }

    func windowWillClose(_ notification: Notification) { token.stop() }

    private func display(_ result: FileProperties) {
        self.result = result
        if let item = result.item {
            var lines = [item.url.lastPathComponent, item.url.path, "Тип: \(item.type)"]
            if let date = item.created { lines.append("Создан: \(date.formatted(date: .numeric, time: .standard))") }
            lines.append("Изменён: \(item.modified.formatted(date: .numeric, time: .standard))")
            if item.kind == S_IFLNK { lines.append("Цель: \(item.link ?? "недоступна")") }
            facts.stringValue = lines.joined(separator: "\n")
        }
        let bytes = "\(result.bytes.formatted()) байт"
        if result.stopped { size.stringValue = "Подсчёт остановлен · Неполный размер: \(bytes)" }
        else if !result.issues.isEmpty { size.stringValue = "Неполный размер: \(bytes)" }
        else { size.stringValue = "Размер: \(bytes)" }
        issues.stringValue = result.issues.joined(separator: "\n")
        stop.isEnabled = false
    }
}
