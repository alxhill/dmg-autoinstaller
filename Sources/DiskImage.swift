import Foundation

struct MountedImage {
    let mountPoint: URL
    let device: String
}

enum DiskImage {
    static func attach(_ dmg: URL) async throws -> MountedImage {
        // The "Y" accepts the license agreement that some older images show before mounting;
        // that license text is printed ahead of the plist, so the plist is located by its markers.
        let output = try await run(
            "/usr/bin/hdiutil",
            ["attach", dmg.path, "-nobrowse", "-noautoopen", "-readonly", "-plist"],
            input: "Y\n"
        )
        guard let start = output.range(of: "<?xml"),
              let end = output.range(of: "</plist>", options: .backwards)
        else { throw InstallError("hdiutil returned no mount information") }

        let data = Data(output[start.lowerBound..<end.upperBound].utf8)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        let entities = plist?["system-entities"] as? [[String: Any]] ?? []
        // The shortest dev-entry is the whole disk (e.g. /dev/disk4 rather than /dev/disk4s1),
        // which is what has to be detached to release the image.
        guard let mountPoint = entities.lazy.compactMap({ $0["mount-point"] as? String }).first,
              let device = entities.compactMap({ $0["dev-entry"] as? String }).min(by: { $0.count < $1.count })
        else { throw InstallError("\(dmg.lastPathComponent) has no mountable volume") }

        return MountedImage(mountPoint: URL(fileURLWithPath: mountPoint), device: device)
    }

    static func detach(_ image: MountedImage) async {
        do {
            try await run("/usr/bin/hdiutil", ["detach", image.device])
        } catch {
            log("Detach failed, forcing: \(error.localizedDescription)")
            _ = try? await run("/usr/bin/hdiutil", ["detach", image.device, "-force"])
        }
    }
}
