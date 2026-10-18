import AppKit

struct Options {
    var watchDirectory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    var destination = URL(fileURLWithPath: "/Applications")
    /// When false, apps that pass Gatekeeper install without a prompt; others still ask.
    var askFirst = true
}

/// Mounts each disk image, copies its app into the destination, then ejects and trashes the image.
@MainActor
final class AutoInstaller {
    private enum Outcome {
        case installed(app: URL, title: String, icon: NSImage)
        case skipped
        case unsupported(String)
    }

    private struct Assessment {
        let accepted: Bool
        let summary: String
    }

    private let options: Options
    private let panel = InstallPanel()
    private var queue: [URL] = []
    private var isRunning = false

    init(options: Options) {
        self.options = options
    }

    func enqueue(_ dmg: URL) {
        log("Detected \(dmg.path)")
        queue.append(dmg)
        guard !isRunning else { return }
        isRunning = true
        Task {
            while !queue.isEmpty {
                await process(queue.removeFirst())
            }
            panel.close()
            isRunning = false
        }
    }

    private func process(_ dmg: URL) async {
        let name = dmg.lastPathComponent
        panel.show(
            "Found \(name)", "Mounting disk image…",
            icon: NSWorkspace.shared.icon(forFile: dmg.path), progress: .indeterminate
        )

        let image: MountedImage
        do {
            image = try await DiskImage.attach(dmg)
        } catch {
            return await fail(error, name)
        }
        log("Mounted \(name) at \(image.mountPoint.path)")

        let outcome: Outcome
        do {
            outcome = try await install(from: image.mountPoint, dmgName: name)
        } catch {
            await DiskImage.detach(image)
            return await fail(error, name)
        }
        await DiskImage.detach(image)

        switch outcome {
        case .skipped:
            log("Skipped \(name)")
        case .unsupported(let reason):
            log("Nothing to install in \(name): \(reason)")
            panel.show("Nothing to install", reason, progress: .hidden)
            if await panel.ask("Open Disk Image", cancel: "Dismiss", timeout: 15) {
                NSWorkspace.shared.open(dmg)
            }
        case .installed(let app, let title, let icon):
            do {
                try FileManager.default.trashItem(at: dmg, resultingItemURL: nil)
            } catch {
                log("Couldn't trash \(name): \(error.localizedDescription)")
            }
            log("Installed \(app.path)")
            panel.show("Installed \(title)", "Saved to \(options.destination.path)", icon: icon, progress: .hidden)
            if await panel.ask("Open", cancel: "Done", timeout: 8) {
                NSWorkspace.shared.open(app)
            }
        }
    }

    private func install(from volume: URL, dmgName: String) async throws -> Outcome {
        let items = try FileManager.default.contentsOfDirectory(
            at: volume, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )
        let apps = items.filter { $0.pathExtension == "app" }
        guard apps.count == 1, let source = apps.first else {
            return .unsupported(apps.isEmpty
                ? "\(dmgName) doesn't contain an app."
                : "\(dmgName) contains \(apps.count) apps, so it's unclear which to install.")
        }

        let appName = source.deletingPathExtension().lastPathComponent
        let version = appVersion(source)
        let title = [appName, version].compactMap { $0 }.joined(separator: " ")
        let icon = NSWorkspace.shared.icon(forFile: source.path)
        let target = options.destination.appendingPathComponent(source.lastPathComponent)
        let exists = FileManager.default.fileExists(atPath: target.path)
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.bundleURL?.standardizedFileURL.path == target.standardizedFileURL.path
        }

        panel.show(title, "Checking signature…", icon: icon, progress: .indeterminate)
        let assessment = await assess(source)

        if options.askFirst || !assessment.accepted {
            var lines: [String] = []
            if exists {
                let current = appVersion(target).map { " \($0)" } ?? ""
                lines.append("Replaces\(current) in \(options.destination.path).")
            } else {
                lines.append("Copies to \(options.destination.path).")
            }
            lines.append(assessment.summary)
            if !running.isEmpty {
                lines.append("\(appName) is running and will be quit.")
            }
            panel.show(exists ? "Update \(title)?" : "Install \(title)?", lines.joined(separator: "\n"), icon: icon)
            guard await panel.ask(exists ? "Update" : "Install", cancel: "Skip") else {
                return .skipped
            }
        }

        for app in running {
            panel.show(title, "Quitting \(appName)…", icon: icon, progress: .indeterminate)
            guard await quit(app) else {
                throw InstallError("\(appName) is still running. Quit it and open the disk image manually.")
            }
        }

        panel.show("Installing \(title)", "Copying to \(options.destination.path)…", icon: icon, progress: .fraction(0))
        let staging = options.destination.appendingPathComponent(".\(appName)-\(UUID().uuidString.prefix(8)).app")
        do {
            try await copy(source, to: staging)
            if exists {
                try FileManager.default.trashItem(at: target, resultingItemURL: nil)
            }
            try FileManager.default.moveItem(at: staging, to: target)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
        return .installed(app: target, title: title, icon: icon)
    }

    /// Copies with ditto (preserving signatures, xattrs and quarantine) while polling the
    /// destination size to drive the progress bar.
    private func copy(_ source: URL, to destination: URL) async throws {
        let total = await Task.detached { directorySize(source) }.value
        let poller = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                let copied = await Task.detached { directorySize(destination) }.value
                if total > 0 && !Task.isCancelled {
                    panel.setProgress(min(Double(copied) / Double(total), 1))
                }
            }
        }
        defer { poller.cancel() }
        try await run("/usr/bin/ditto", [source.path, destination.path])
        panel.setProgress(1)
    }

    private func assess(_ app: URL) async -> Assessment {
        do {
            let output = try await run("/usr/sbin/spctl", ["--assess", "--type", "execute", "-vv", app.path])
            let origin = output.split(separator: "\n")
                .first { $0.hasPrefix("origin=") }?
                .dropFirst("origin=".count)
                .replacingOccurrences(of: "Developer ID Application: ", with: "")
            return Assessment(accepted: true, summary: origin.map { "Signed by \($0)." } ?? "Accepted by Gatekeeper.")
        } catch {
            return Assessment(accepted: false, summary: "⚠️ Gatekeeper rejects this app (unsigned or not notarized).")
        }
    }

    private func quit(_ app: NSRunningApplication) async -> Bool {
        app.terminate()
        for _ in 0..<40 where !app.isTerminated {
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return app.isTerminated
    }

    private func fail(_ error: Error, _ name: String) async {
        log("Failed \(name): \(error.localizedDescription)")
        panel.show("Couldn't install \(name)", error.localizedDescription, progress: .hidden)
        _ = await panel.ask("Dismiss", timeout: 20)
    }
}

/// Reads Info.plist directly, since Bundle caches by path and mount points get reused.
private func appVersion(_ app: URL) -> String? {
    let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
    return info?["CFBundleShortVersionString"] as? String
}

private func directorySize(_ url: URL) -> Int64 {
    let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
    guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) else { return 0 }
    var total: Int64 = 0
    for case let file as URL in files {
        let values = try? file.resourceValues(forKeys: Set(keys))
        if values?.isRegularFile == true {
            total += Int64(values?.fileSize ?? 0)
        }
    }
    return total
}
