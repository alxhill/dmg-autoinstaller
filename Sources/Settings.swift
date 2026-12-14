import Foundation

/// Settings live in the app's user defaults, so they can be changed with
/// `defaults write com.alxhill.DMGAutoInstaller <key> <value>` or passed as `-<key> <value>` arguments.
enum Settings {
    private static let defaults = UserDefaults.standard

    static var watchDirectory: URL {
        directory("WatchDirectory") ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    }

    static var destination: URL {
        directory("Destination") ?? URL(fileURLWithPath: "/Applications")
    }

    /// When true, apps that pass Gatekeeper install without a prompt; others still ask.
    static var autoInstall: Bool {
        get { defaults.bool(forKey: "AutoInstall") }
        set { defaults.set(newValue, forKey: "AutoInstall") }
    }

    private static func directory(_ key: String) -> URL? {
        guard let path = defaults.string(forKey: key) else { return nil }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }
}
