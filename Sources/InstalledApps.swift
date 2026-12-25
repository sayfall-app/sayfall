import AppKit

struct InstalledApp: Identifiable, Equatable {
    let id: String
    let name: String
    let path: String
}

/// Apps on this Mac for the application mode page. Read on demand, never saved or sent anywhere.
enum InstalledApps {
    static var folders = [
        "/Applications", "/System/Applications",
        // Safari lives here. Its entry in /Applications is a link the system adds.
        "/System/Cryptexes/App/System/Applications",
        NSHomeDirectory() + "/Applications"
    ]

    /// Regular apps in the folders and one level below, sorted by name. Background tools are left out.
    static func scan(_ folders: [String] = folders) -> [InstalledApp] {
        let files = FileManager.default
        var found = [String: InstalledApp]()
        func visit(_ folder: String, nested: Bool) {
            for entry in (try? files.contentsOfDirectory(atPath: folder)) ?? [] where !entry.hasPrefix(".") {
                let path = folder + "/" + entry
                if entry.hasSuffix(".app") {
                    guard let app = read(path, regular: true), found[app.id.lowercased()] == nil else { continue }
                    found[app.id.lowercased()] = app
                } else if !nested {
                    visit(path, nested: true)
                }
            }
        }
        for folder in folders { visit(folder, nested: false) }
        return found.values.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    static func read(_ path: String, regular: Bool = false) -> InstalledApp? {
        guard let bundle = Bundle(path: path), let id = bundle.bundleIdentifier, !id.isEmpty else { return nil }
        if regular {
            for key in ["LSUIElement", "LSBackgroundOnly"] {
                // Info.plist files hold this as a boolean, a number or text.
                switch bundle.infoDictionary?[key] {
                case let value as NSNumber where value.boolValue: return nil
                case let value as String where ["1", "yes", "true"].contains(value.lowercased()): return nil
                default: break
                }
            }
        }
        var name = FileManager.default.displayName(atPath: path)
        if name.hasSuffix(".app") { name.removeLast(4) }
        return InstalledApp(id: id, name: name, path: path)
    }

    /// Apps with their own mode, then the rest. Saved apps outside the scanned folders are looked up one by
    /// one. Those not installed are left out here but stay in the settings.
    static func groups(_ installed: [InstalledApp], rules: [AppRule],
                       locate: (String) -> InstalledApp? = locate) -> (configured: [InstalledApp], others: [InstalledApp]) {
        let known = Dictionary(installed.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        let configured = rules.filter { !Profiles.terminal($0.id) }.compactMap { known[$0.id.lowercased()] ?? locate($0.id) }
        let ids = Set(configured.map { $0.id.lowercased() })
        return (configured, installed.filter { !ids.contains($0.id.lowercased()) })
    }

    /// Names follow the system language. The saved name still matches, so 微信 finds WeChat.
    static func matches(_ app: InstalledApp, _ query: String, rules: [AppRule]) -> Bool {
        let saved = rules.first { $0.id.caseInsensitiveCompare(app.id) == .orderedSame }?.name
        return query.isEmpty || [app.name, app.id, saved ?? ""].contains { $0.localizedCaseInsensitiveContains(query) }
    }

    static func locate(_ id: String) -> InstalledApp? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).flatMap { read($0.path) }
    }
}
