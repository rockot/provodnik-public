import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let arguments = Array(CommandLine.arguments.dropFirst())
let narrowLayout = arguments == ["--package-layout-minimum"]
let checkingLayout = narrowLayout || arguments == ["--package-layout"]
let checkingPackage = checkingLayout || arguments == ["--package-smoke"]
let advancedFixture = arguments.count == 3 && arguments.first == "--package-pinned-open" && arguments.last == "--advanced-fixture"
let pinSession = (arguments.count == 2 || advancedFixture) && arguments[0] == "--package-pinned-open" ? UUID(uuidString: arguments[1]) : nil
do {
    let check = checkingPackage ? try PackageSmoke() : nil
    let delegate = try pinSession.map { try PackageSmoke.pinnedOpenFixture(session: $0) } ?? check?.makeExplorer() ?? ExplorerApplication()
    app.delegate = delegate
    if advancedFixture, let root = delegate.testRoot {
        try PackageSmoke(advancedRoot: root).scheduleAdvanced(in: app, explorer: delegate)
    } else if checkingLayout { try check?.scheduleLayout(in: app, explorer: delegate, narrow: narrowLayout) }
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
