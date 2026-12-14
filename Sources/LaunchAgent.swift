import Foundation

/// The per-user LaunchAgent that keeps the watcher running, written by the app itself so the
/// app can be distributed on its own. It points at the app's executable, so replacing the app
/// in place and restarting the agent picks up the new build.
enum LaunchAgent {
    static let label = "com.alxhill.DMGAutoInstaller"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var logURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/DMGAutoInstaller.log")
    }

    private static var service: String { "gui/\(getuid())/\(label)" }

    /// The executable the installed plist launches, if one is installed.
    static var installedProgram: String? {
        let plist = NSDictionary(contentsOf: plistURL)
        return (plist?["ProgramArguments"] as? [String])?.first
    }

    static func install(program: String) async throws {
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [program],
            "AssociatedBundleIdentifiers": [label],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false],
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
            "StandardOutPath": logURL.path,
            "StandardErrorPath": logURL.path,
        ]
        _ = try? await run("/bin/launchctl", ["bootout", service])
        try FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: plistURL, options: .atomic)

        // bootout returns before the old job is fully gone, which makes an immediate bootstrap fail.
        for attempt in 1... {
            do {
                try await run("/bin/launchctl", ["bootstrap", "gui/\(getuid())", plistURL.path])
                return
            } catch where attempt < 5 {
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    /// Removes the plist before booting the job out, since the caller may be the agent itself.
    static func uninstall() async {
        try? FileManager.default.removeItem(at: plistURL)
        _ = try? await run("/bin/launchctl", ["bootout", service])
    }
}
