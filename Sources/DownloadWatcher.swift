import Foundation

/// Watches a directory and reports .dmg files that appear after startup once they've finished downloading.
@MainActor
final class DownloadWatcher {
    private let directory: URL
    private let onReady: (URL) -> Void
    private var source: DispatchSourceFileSystemObject?
    private var pollTimer: Timer?
    /// Images that already existed or have been handed off; never reported again while they stay put.
    private var seen: Set<URL> = []
    /// Candidate images and their size at the previous poll.
    private var pending: [URL: Int64] = [:]

    init(directory: URL, onReady: @escaping (URL) -> Void) {
        self.directory = directory
        self.onReady = onReady
    }

    func start() throws {
        seen = diskImages()
        let fd = open(directory.path, O_EVTONLY)
        guard fd >= 0 else {
            throw InstallError("Can't watch \(directory.path): \(String(cString: strerror(errno)))")
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scan() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    private func diskImages() -> Set<URL> {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )) ?? []
        return Set(contents.filter { $0.pathExtension.lowercased() == "dmg" })
    }

    private func scan() {
        let current = diskImages()
        // Forget images that were removed so a re-download with the same name is picked up again.
        seen.formIntersection(current)
        pending = pending.filter { current.contains($0.key) }
        for dmg in current.subtracting(seen) where pending[dmg] == nil {
            pending[dmg] = -1
        }
        if !pending.isEmpty && pollTimer == nil {
            pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkPending() }
            }
        }
    }

    /// An image is ready once its size is non-zero, unchanged since the last poll,
    /// and no browser partial-download file sits next to it.
    private func checkPending() {
        for (dmg, lastSize) in pending {
            guard let size = fileSize(dmg) else {
                pending[dmg] = nil
                continue
            }
            if size > 0 && size == lastSize && !hasPartialDownload(dmg) {
                pending[dmg] = nil
                seen.insert(dmg)
                onReady(dmg)
            } else {
                pending[dmg] = size
            }
        }
        if pending.isEmpty {
            pollTimer?.invalidate()
            pollTimer = nil
        }
    }

    private func fileSize(_ url: URL) -> Int64? {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values?.isRegularFile == true else { return nil }
        return Int64(values?.fileSize ?? 0)
    }

    /// Firefox (.part) and Safari (.download) keep these beside the final name while downloading.
    private func hasPartialDownload(_ dmg: URL) -> Bool {
        ["part", "download", "crdownload"].contains {
            FileManager.default.fileExists(atPath: dmg.path + "." + $0)
        }
    }
}
