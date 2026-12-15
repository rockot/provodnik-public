import AppKit
import ObjectiveC

// Scoped to one window-test process. The ZIP checks use the real workspace.
final class AdvancedWorkspaceProbe {
    var reveals: [[URL]] = []
    var launches: [(files: [URL], app: URL)] = []
    fileprivate static var current: AdvancedWorkspaceProbe?

    func observing(_ body: () throws -> Void) throws {
        let pairs = [
            (#selector(NSWorkspace.activateFileViewerSelecting(_:)), #selector(NSWorkspace.provodnikTestReveal(_:))),
            (#selector(NSWorkspace.open(_:withApplicationAt:configuration:completionHandler:)),
             #selector(NSWorkspace.provodnikTestOpen(_:app:configuration:completion:)))
        ]
        let methods = try pairs.map { a, b -> (Method, Method) in
            guard let real = class_getInstanceMethod(NSWorkspace.self, a),
                  let probe = class_getInstanceMethod(NSWorkspace.self, b) else {
                throw NSError(domain: "Cannot intercept the Workspace call \(a)", code: 1)
            }
            return (real, probe)
        }
        Self.current = self
        for (real, probe) in methods { method_exchangeImplementations(real, probe) }
        defer {
            for (real, probe) in methods.reversed() { method_exchangeImplementations(real, probe) }
            Self.current = nil
        }
        try body()
    }
}

private extension NSWorkspace {
    @objc func provodnikTestReveal(_ urls: [URL]) {
        AdvancedWorkspaceProbe.current?.reveals.append(urls)
    }

    @objc func provodnikTestOpen(_ urls: [URL], app: URL, configuration: NSWorkspace.OpenConfiguration,
                                 completion: ((NSRunningApplication?, Error?) -> Void)?) {
        AdvancedWorkspaceProbe.current?.launches.append((urls, app))
        completion?(NSRunningApplication.current, nil)
    }
}
