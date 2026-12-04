import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let arguments = Array(CommandLine.arguments.dropFirst())
let narrowLayout = arguments == ["--package-layout-minimum"]
let checkingLayout = narrowLayout || arguments == ["--package-layout"]
let checkingPackage = checkingLayout || arguments == ["--package-smoke"]
let pinSession = arguments.count == 2 && arguments[0] == "--package-pinned-open" ? UUID(uuidString: arguments[1]) : nil
do {
    let check = checkingPackage ? try PackageSmoke() : nil
    let delegate = try pinSession.map { try PackageSmoke.pinnedOpenFixture(session: $0) } ?? check?.makeExplorer() ?? ExplorerApplication()
    app.delegate = delegate
    if checkingLayout { try check?.scheduleLayout(in: app, explorer: delegate, narrow: narrowLayout) }
    else { check?.schedule(in: app, explorer: delegate) }
    withExtendedLifetime(delegate) { app.run() }
} catch {
    if checkingPackage {
        fputs("FAIL · package startup: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
    let alert = NSAlert(error: error)
    alert.messageText = "Не удалось открыть «Проводник»"
    alert.runModal()
    exit(1)
}
