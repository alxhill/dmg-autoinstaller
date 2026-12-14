import Foundation

/// App Translocation runs a quarantined app from a read-only mount at a random path until the user
/// moves it in Finder. Replacing a translocated app leaves its old mount behind, and the new copy
/// then fails to open with error -47 (fBsyErr).
enum Translocation {
    private static let quarantineKey = "com.apple.quarantine"
    /// The quarantine flag Finder sets when the user moves an app. Gatekeeper still checks the app on first launch.
    private static let doNotTranslocate: UInt32 = 0x0100

    /// Marks a quarantined app as deliberately placed, as dragging it in Finder would. Does nothing if it isn't quarantined.
    static func markAsMoved(_ app: URL) throws {
        let size = getxattr(app.path, quarantineKey, nil, 0, 0, 0)
        if size < 0 && errno == ENOATTR { return }
        guard size >= 0 else { throw posixError() }
        var data = [UInt8](repeating: 0, count: size)
        guard getxattr(app.path, quarantineKey, &data, size, 0, 0) == size else { throw posixError() }

        // The value is "flags;timestamp;agent;uuid", with the flags in hex.
        var fields = String(decoding: data, as: UTF8.self).components(separatedBy: ";")
        guard let flags = UInt32(fields[0], radix: 16) else {
            throw InstallError("Unrecognized quarantine attribute on \(app.lastPathComponent)")
        }
        fields[0] = String(format: "%04x", flags | doNotTranslocate)
        let value = Array(fields.joined(separator: ";").utf8)
        guard setxattr(app.path, quarantineKey, value, value.count, 0, 0) == 0 else { throw posixError() }
    }

    /// Where a running app's bundle really is, if it was launched from a translocated path.
    static func originalURL(_ bundle: URL) -> URL {
        var info = statfs()
        guard bundle.path.contains("/AppTranslocation/"), statfs(bundle.path, &info) == 0 else { return bundle }
        let source = withUnsafeBytes(of: &info.f_mntfromname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return source.hasPrefix("/") ? URL(fileURLWithPath: source) : bundle
    }

    private static func posixError() -> Error {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
