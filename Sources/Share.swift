import AppKit

enum SharingDestination: String, CaseIterable {
    case telegramDesktop = "com.tdesktop.Telegram"

    var title: String {
        switch self {
        case .telegramDesktop: "Telegram Desktop"
        }
    }

    var preferenceKey: String { "sharing.application." + rawValue }

    func matches(_ application: URL) -> Bool {
        guard application.pathExtension.lowercased() == "app", let bundle = Bundle(url: application),
              bundle.bundleIdentifier == rawValue, let executable = bundle.executableURL else { return false }
        return (try? executable.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    func arguments(for files: [URL]) -> [String] {
        switch self {
        case .telegramDesktop: ["-sendpath"] + files.map(\.path)
        }
    }
}

final class SharingMenu: NSMenu, NSMenuDelegate {
    let files: [URL]
    let systemItem: NSMenuItem
    private let picker: NSSharingServicePicker
    private let sourceIsCurrent: () -> Bool

    init(files: [URL], sourceIsCurrent: @escaping () -> Bool) {
        self.files = files
        self.sourceIsCurrent = sourceIsCurrent
        let picker = NSSharingServicePicker(items: files)
        self.picker = picker
        systemItem = picker.standardShareMenuItem
        super.init(title: Command.share.title)
        systemItem.title = "Системное меню macOS"
        autoenablesItems = false
        delegate = self
        addItem(systemItem)
    }

    required init(coder: NSCoder) { fatalError("SharingMenu is created from a file selection.") }

    func menuNeedsUpdate(_ menu: NSMenu) {
        systemItem.isEnabled = sourceIsCurrent()
        for item in items where item.target is BrowserWindow {
            item.isEnabled = (item.target as? BrowserWindow)?.validateMenuItem(item) == true
        }
    }
}

enum SharingError: LocalizedError {
    case unsupported(URL)
    case missing(URL)
    case launch(SharingDestination, Error)

    var errorDescription: String? {
        switch self {
        case .unsupported(let app):
            "«\(DocumentApplications.title(app))» не поддерживает настроенную отправку. Для первого варианта можно добавить Telegram Desktop."
        case .missing(let app):
            "Не удалось найти программу отправки: \(app.path). Добавьте её заново в настройках."
        case .launch(let destination, let error):
            "Не удалось передать файлы в «\(destination.title)». \(error.localizedDescription)"
        }
    }
}
