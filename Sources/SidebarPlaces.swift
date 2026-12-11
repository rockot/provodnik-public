import AppKit

struct SidebarVolume {
    let url: URL
    let name: String
    let local: Bool

    static func mounted() -> [SidebarVolume] {
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeIsLocalKey]
        var urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                         options: .skipHiddenVolumes) ?? []
        if !urls.contains(where: { $0.path == "/" }) { urls.insert(URL(fileURLWithPath: "/"), at: 0) }
        return urls.map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            let name = values?.volumeLocalizedName ?? FileManager.default.displayName(atPath: url.path)
            return SidebarVolume(url: url, name: name, local: values?.volumeIsLocal != false)
        }
    }

    func node(inNetwork: Bool = false) -> TreeNode {
        let icon = local ? (url.path == "/" ? "internaldrive" : "externaldrive") : "externaldrive.connected.to.line.below"
        return TreeNode(title: name, key: (inNetwork ? "network:" : "volume:") + url.path,
                        url: url, kind: .root, symbol: icon)
    }
}

enum SidebarPlaces {
    // Foundation's home and user directories can be redirected into the app container.
    static var home: URL {
        if let path = getpwuid(getuid())?.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: path), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static func quickFolders() -> [TreeNode] {
        let fm = FileManager.default
        let directories: [(FileManager.SearchPathDirectory, String, String, String)] = [
            (.downloadsDirectory, "Downloads", "Загрузки", "arrow.down.circle"),
            (.documentDirectory, "Documents", "Документы", "doc.on.doc"),
            (.desktopDirectory, "Desktop", "Рабочий стол", "menubar.dock.rectangle")
        ]
        let foundationHome = fm.homeDirectoryForCurrentUser
        return directories.map { type, leaf, title, symbol in
            let systemURL = fm.urls(for: type, in: .userDomainMask).first
            let url: URL
            if let systemURL, foundationHome.path == home.path || !systemURL.path.hasPrefix(foundationHome.path + "/") {
                url = systemURL
            } else { url = home.appendingPathComponent(leaf, isDirectory: true) }
            return TreeNode(title: title, key: "quick:" + leaf, url: url, kind: .root, symbol: symbol)
        }
    }

    static func providers(home: URL, grants: [URL]) -> [TreeNode] {
        let fm = FileManager.default
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let cloud = library.appendingPathComponent("CloudStorage", isDirectory: true)
        let iCloud = library.appendingPathComponent("Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        var nodes: [TreeNode] = []
        func isDirectory(_ url: URL) -> Bool {
            var directory: ObjCBool = false
            return fm.fileExists(atPath: url.path, isDirectory: &directory) && directory.boolValue
        }
        if isDirectory(iCloud) {
            nodes.append(TreeNode(title: "iCloud Drive", key: "icloud", url: iCloud, kind: .root, symbol: "icloud"))
        }
        // A bookmark for a provider can be readable even when its parent is outside the sandbox grant.
        let children = (try? fm.contentsOfDirectory(at: cloud, includingPropertiesForKeys: nil)) ?? []
        var seen = Set<String>()
        for url in (children + grants).sorted(by: { $0.path < $1.path }) {
            guard url.deletingLastPathComponent().path == cloud.path, url.lastPathComponent.hasPrefix("GoogleDrive-"),
                  seen.insert(url.path).inserted, isDirectory(url) else { continue }
            nodes.append(TreeNode(title: "Google Drive", key: "google:" + url.path, url: url, kind: .root, symbol: "externaldrive",
                                  iconURL: NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.drivefs") ?? url))
        }
        return nodes
    }

    static func roots(favorites: [URL], grants: [URL], missing: [String], volumes: [SidebarVolume],
                      providerHome: URL) -> [TreeNode] {
        let quick = quickFolders()
        let quickPaths = Set(quick.compactMap { $0.url?.standardizedFileURL.path })
        let pins = favorites.filter { !quickPaths.contains($0.standardizedFileURL.path) }.map {
            TreeNode(title: $0.lastPathComponent, key: "pin:" + $0.path, url: $0, kind: .favorite)
        }
        let providers = providers(home: providerHome, grants: grants)
        let listed = quickPaths.union([home.path]).union(volumes.map { $0.url.path }).union(providers.compactMap { $0.url?.path })
        let otherRoots = grants.filter { !listed.contains($0.path) }.map {
            TreeNode(title: FileManager.default.displayName(atPath: $0.path), key: $0.path, url: $0, kind: .root)
        }
        let unavailable = missing.map {
            TreeNode(title: $0 + " · недоступна", key: "missing:" + $0, url: URL(fileURLWithPath: $0),
                     kind: .missing, symbol: "folder.badge.questionmark", children: [])
        }
        let computer = TreeNode(title: "Этот компьютер", key: "computer", kind: .computer, symbol: "desktopcomputer",
                                children: volumes.map { $0.node() } + otherRoots + unavailable)
        let mounted = volumes.filter { !$0.local }.map { $0.node(inNetwork: true) }
        let empty = TreeNode(title: "Нет подключённых сетевых томов", key: "network-empty", kind: .message, children: [])
        let network = TreeNode(title: "Сеть", key: "network", kind: .network, symbol: "network",
                               children: mounted.isEmpty ? [empty] : mounted)
        let user = TreeNode(title: "Домашняя папка", key: "home", url: home, kind: .root, symbol: "house")
        let trash = TreeNode(title: "Корзина", key: "trash", kind: .trash, symbol: "trash", children: [])
        return [TreeNode(title: "Быстрый доступ", key: "favorites", kind: .group, children: quick + pins),
                TreeNode(title: "Места", key: "places", kind: .group, children: [user, computer] + providers + [network, trash])]
    }
}
