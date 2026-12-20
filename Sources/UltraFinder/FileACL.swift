import AppKit

enum FileACL {
    private static func descriptor(_ url: URL) throws -> Int32 {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES) }
        return fd
    }

    static func read(_ url: URL) throws -> String {
        let fd = try descriptor(url)
        defer { close(fd) }
        guard let acl = acl_get_fd_np(fd, ACL_TYPE_EXTENDED) else {
            if errno == ENOENT || errno == ENOTSUP { return "" }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES)
        }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        guard let text = acl_to_text(acl, nil) else { throw FileSystemError.generic("Couldn’t read access rules.") }
        defer { acl_free(text) }
        return String(cString: text)
    }

    static func write(_ text: String, to url: URL) throws {
        let fd = try descriptor(url)
        defer { close(fd) }
        let acl: acl_t
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Clearing the text field removes the extended ACL instead of
            // failing validation, so permissions can be reset entirely.
            guard let empty = acl_init(0) else { throw FileSystemError.generic("The access rules couldn’t be cleared.") }
            acl = empty
        } else {
            guard let parsed = acl_from_text(text) else { throw FileSystemError.generic("The access rules are invalid.") }
            acl = parsed
        }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        guard acl_set_fd_np(fd, acl, ACL_TYPE_EXTENDED) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES)
        }
    }
}
