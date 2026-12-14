import AppKit

let usage = """
    usage: DMGAutoInstaller [--foreground | --uninstall] [-WatchDirectory DIR] [-Destination DIR] [-AutoInstall YES]
      (no flags)     set up the background agent, or manage it if it's already on
      --foreground   watch for disk images in this process instead of the agent
      --uninstall    remove the background agent
    Settings can also be stored with `defaults write com.alxhill.DMGAutoInstaller <key> <value>`.
    """

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let isWatcher: Bool
    private let setup = Setup()
    private let installer = AutoInstaller()
    private var watcher: DownloadWatcher?

    init(isWatcher: Bool) {
        self.isWatcher = isWatcher
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard isWatcher else {
            Task {
                await setup.start()
                NSApp.terminate(nil)
            }
            return
        }

        let watcher = DownloadWatcher(directory: Settings.watchDirectory) { [installer] in installer.enqueue($0) }
        do {
            try watcher.start()
        } catch {
            log(error.localizedDescription)
            exit(1)
        }
        self.watcher = watcher
        log("Watching \(Settings.watchDirectory.path), installing into \(Settings.destination.path)")
    }

    /// Opening the app while the agent is running reopens the agent rather than launching a second copy.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        log("Reopened")
        if isWatcher {
            Task { await setup.manage() }
        }
        return false
    }
}

signal(SIGPIPE, SIG_IGN)

let arguments = CommandLine.arguments
if arguments.contains("--help") || arguments.contains("-h") {
    print(usage)
    exit(0)
}
if arguments.contains("--uninstall") {
    let done = DispatchSemaphore(value: 0)
    Task.detached {
        await LaunchAgent.uninstall()
        done.signal()
    }
    done.wait()
    print("Removed \(LaunchAgent.plistURL.path)")
    exit(0)
}

setvbuf(stdout, nil, _IOLBF, 0)
let isAgent = ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == LaunchAgent.label

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate(isWatcher: isAgent || arguments.contains("--foreground"))
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
