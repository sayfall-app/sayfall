import Foundation

struct AppRule: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    var mode: InputMode
}

struct Profiles: Codable, Equatable {
    static let terminals = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "dev.warp.Warp",
        "com.mitchellh.ghostty", "org.alacritty", "net.kovidgoyal.kitty", "com.github.wez.wezterm",
        "co.zeit.hyper", "com.termius-dmg.mac", "com.termius.mac"
    ]
    var corrections = Corrections()
    // Absent in settings from version 1.2.
    private var savedPolish: PolishOptions?
    var polish: PolishOptions {
        get { savedPolish ?? PolishOptions() }
        set { savedPolish = newValue }
    }
    // Absent in settings from before 1.13.6. Asking is on unless the user turned it off.
    private var savedOffers: Bool?
    var offersEntries: Bool {
        get { savedOffers ?? true }
        set { savedOffers = newValue }
    }
    var fixedMode: InputMode?
    var fallback: InputMode = .daily
    /// Only apps the user has set. Everything else uses the fallback mode.
    var apps = [AppRule]()

    static func terminal(_ id: String) -> Bool {
        terminals.contains { $0.caseInsensitiveCompare(id) == .orderedSame }
    }

    func ownMode(for id: String) -> InputMode? {
        apps.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }?.mode
    }

    /// Without a mode the app goes back to the fallback.
    mutating func set(_ mode: InputMode?, for id: String, name: String) {
        let index = apps.firstIndex { $0.id.caseInsensitiveCompare(id) == .orderedSame }
        switch (mode, index) {
        case (let mode?, let index?): apps[index].mode = mode
        case (let mode?, nil): if !Self.terminal(id) { apps.append(AppRule(id: id, name: name, mode: mode)) }
        case (nil, let index?): apps.remove(at: index)
        case (nil, nil): break
        }
    }

    func mode(for bundleID: String?, terminalField: Bool = false) -> InputMode {
        guard let id = bundleID, !id.isEmpty, !terminalField, !Self.terminal(id) else { return .raw }
        return fixedMode ?? ownMode(for: id) ?? fallback
    }

    func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try data.write(to: url, options: .atomic)
    }

    static func load(from url: URL) throws -> Profiles {
        guard FileManager.default.fileExists(atPath: url.path) else { return Profiles() }
        let result = try JSONDecoder().decode(Profiles.self, from: Data(contentsOf: url))
        guard Set(result.apps.map(\.id)).count == result.apps.count,
              Set(result.corrections.phrases.map(\.id)).count == result.corrections.phrases.count,
              result.corrections.sound else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return result
    }
}
