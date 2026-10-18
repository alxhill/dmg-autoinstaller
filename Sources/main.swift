import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
signal(SIGPIPE, SIG_IGN)

let usage = """
    usage: DMGAutoInstaller [--watch DIR] [--dest DIR] [--auto]
      --watch DIR  directory to watch for new .dmg files (default: ~/Downloads)
      --dest DIR   where apps are installed (default: /Applications)
      --auto       install Gatekeeper-approved apps without asking
    """

var options = Options()
var arguments = CommandLine.arguments.dropFirst()
func directoryArgument() -> URL {
    guard let path = arguments.popFirst() else {
        print(usage)
        exit(64)
    }
    return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
}
while let argument = arguments.popFirst() {
    switch argument {
    case "--watch": options.watchDirectory = directoryArgument()
    case "--dest": options.destination = directoryArgument()
    case "--auto": options.askFirst = false
    default:
        print(usage)
        exit(argument == "--help" || argument == "-h" ? 0 : 64)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let installer = AutoInstaller(options: options)
    let watcher = DownloadWatcher(directory: options.watchDirectory) { installer.enqueue($0) }
    do {
        try watcher.start()
    } catch {
        log(error.localizedDescription)
        exit(1)
    }
    log("Watching \(options.watchDirectory.path), installing into \(options.destination.path)")
    app.run()
}
