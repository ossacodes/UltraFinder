import AppKit

enum Stationery {
    private static let attribute = "com.apple.FinderInfo"
    private static func info(_ url: URL) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 32)
        let size = getxattr(url.path, attribute, &bytes, 32, 0, XATTR_NOFOLLOW)
        if size < 0 {
            if errno == ENOATTR { return bytes }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES)
        }
        guard size == 32 else { throw FileSystemError.generic("Unexpected Finder information.") }
        return bytes
    }
    static func isStationery(_ url: URL) -> Bool {
        ((try? info(url))?[8] ?? 0) & 0x08 != 0
    }
    static func set(_ value: Bool, at url: URL) throws {
        var bytes = try info(url)
        if value { bytes[8] |= 0x08 } else { bytes[8] &= ~0x08 }
        let result = bytes.withUnsafeBytes { setxattr(url.path, attribute, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES) }
    }
    static func makeCopy(_ url: URL) throws -> URL {
        let base = "Untitled " + url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        let name = ext.isEmpty ? base : base + "." + ext
        let target = FileSystemService.uniqueURL(for: name, in: url.deletingLastPathComponent())
        try FileManager.default.copyItem(at: url, to: target)
        do { try set(false, at: target) }
        catch { try? FileManager.default.removeItem(at: target); throw error }
        return target
    }
}
