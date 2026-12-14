import AppKit
import ServiceManagement

/// Handles the app being opened by the user: moves it into Applications, installs the
/// LaunchAgent, and offers settings or turning it off.
@MainActor
final class Setup {
    private let panel = InstallPanel()
    private let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
    private var isManaging = false

    /// Called on launch when not running as the agent. The process quits afterwards.
    func start() async {
        guard await moveToApplicationsIfNeeded() else { return }
        if LaunchAgent.installedProgram == Bundle.main.executablePath && agentIsRunning {
            await manage()
        } else {
            await turnOn()
        }
    }

    func manage() async {
        guard !isManaging else { return }
        isManaging = true
        defer { isManaging = false }

        panel.show(
            "DMG AutoInstaller is on",
            "Watching \(abbreviated(Settings.watchDirectory)) for new disk images and installing apps into \(Settings.destination.path).",
            icon: icon
        )
        showAutoInstallToggle()
        if await panel.ask("Done", cancel: "Turn Off") {
            panel.close()
            return
        }
        log("Turning off")
        // When this is the agent, the process ends here.
        await LaunchAgent.uninstall()
        panel.show("DMG AutoInstaller is off", "Open it again to turn it back on.", icon: icon)
        _ = await panel.ask("Done", timeout: 10)
        panel.close()
    }

    private func turnOn() async {
        guard let program = Bundle.main.executablePath else { return }
        do {
            try await LaunchAgent.install(program: program)
        } catch {
            log("Couldn't start agent: \(error.localizedDescription)")
            panel.show(
                "Couldn't start DMG AutoInstaller",
                "If it's switched off under Login Items & Extensions in System Settings, turn it on and open the app again.",
                icon: icon
            )
            if await panel.ask("Open System Settings", cancel: "Quit") {
                SMAppService.openSystemSettingsLoginItems()
            }
            return
        }
        panel.show(
            "DMG AutoInstaller is on",
            "It runs in the background and starts at login. New apps in \(abbreviated(Settings.watchDirectory)) will be installed into \(Settings.destination.path). Open it again to change settings or turn it off.",
            icon: icon
        )
        showAutoInstallToggle()
        _ = await panel.ask("Done")
    }

    /// Returns false if the app shouldn't continue, either because the user declined or a moved copy took over.
    private func moveToApplicationsIfNeeded() async -> Bool {
        let bundle = Bundle.main.bundleURL
        let home = FileManager.default.homeDirectoryForCurrentUser
        let applicationFolders = ["/Applications", home.appendingPathComponent("Applications").path]
        guard !applicationFolders.contains(bundle.deletingLastPathComponent().resolvingSymlinksInPath().path) else {
            return true
        }

        panel.show(
            "Move to Applications?",
            "DMG AutoInstaller runs in the background, so it needs to live in your Applications folder.",
            icon: icon
        )
        guard await panel.ask("Move", cancel: "Quit") else { return false }

        let target = URL(fileURLWithPath: "/Applications").appendingPathComponent(bundle.lastPathComponent)
        do {
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.trashItem(at: target, resultingItemURL: nil)
            }
            // A quarantined app opened from Downloads runs from a read-only translocated copy,
            // which can only be copied; the original stays where it was.
            if bundle.path.contains("/AppTranslocation/") {
                try await run("/usr/bin/ditto", [bundle.path, target.path])
            } else {
                try FileManager.default.moveItem(at: bundle, to: target)
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            try await NSWorkspace.shared.openApplication(at: target, configuration: configuration)
        } catch {
            await show(error)
        }
        return false
    }

    private var agentIsRunning: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: LaunchAgent.label).contains { $0 != .current }
    }

    private func showAutoInstallToggle() {
        panel.showToggle("Install signed apps without asking", isOn: Settings.autoInstall) {
            Settings.autoInstall = $0
        }
    }

    private func show(_ error: Error) async {
        log("Setup failed: \(error.localizedDescription)")
        panel.show("DMG AutoInstaller", error.localizedDescription, icon: icon)
        _ = await panel.ask("Quit")
    }

    private func abbreviated(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }
}
