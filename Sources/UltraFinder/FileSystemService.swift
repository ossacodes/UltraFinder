import Foundation
import AppKit
import UniformTypeIdentifiers
import CryptoKit
import Darwin

enum FileSystemError: LocalizedError {
    case notFound
    case invalidName
    case alreadyExists
    case generic(String)

    var errorDescription: String? {
        switch self {
        case .notFound: return "The item couldn't be found."
        case .invalidName: return "That name can't be used. Try a different one."
        case .alreadyExists: return "An item with that name already exists."
        case .generic(let message): return message
        }
    }
}

struct VolumeInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let url: URL
    let total: Int64
    let free: Int64
    let isInternal: Bool

    var usedFraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(total - free) / Double(total)))
    }
}

struct NetworkSnapshot {
    var hostName: String
    var userName: String
    var addresses: [String]
    var volumes: [VolumeInfo]
}

enum FileSystemService {

    // MARK: Listing

    static let resourceKeys: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .isApplicationKey, .isHiddenKey, .isSymbolicLinkKey,
        .fileSizeKey, .creationDateKey, .contentModificationDateKey, .contentTypeKey, .addedToDirectoryDateKey
    ]

    /// Read Finder tags directly. Asking URLResourceValues for `.tagNamesKey`
    /// routes through DesktopServices/Metadata; a single home-directory entry
    /// can stall that prefetch inside getxattr and block the whole folder load.
    private static func tagNames(of url: URL) -> [String] {
        let attribute = "com.apple.metadata:_kMDItemUserTags"
        let size = getxattr(url.path, attribute, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return [] }
        var data = Data(count: size)
        let count = data.withUnsafeMutableBytes {
            getxattr(url.path, attribute, $0.baseAddress, size, 0, XATTR_NOFOLLOW)
        }
        guard count == size,
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String] else {
            return []
        }
        return values.map { $0.components(separatedBy: "\n")[0] }
    }

    static func list(directory: URL, includeHidden: Bool, countFolders: Bool = true) throws -> [FileItem] {
        let fm = FileManager.default
        let urls = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: resourceKeys,
                                             options: includeHidden ? [] : [.skipsHiddenFiles])
        var items: [FileItem] = []
        items.reserveCapacity(urls.count)
        for url in urls {
            guard let item = makeItem(url: url, includeHidden: includeHidden, countFolder: countFolders) else { continue }
            if !includeHidden && item.isHidden { continue }
            items.append(item)
        }
        return items
    }

    static func makeItem(url: URL, includeHidden: Bool, countFolder: Bool = true) -> FileItem? {
        let values = try? url.resourceValues(forKeys: Set(resourceKeys))
        let isDir = values?.isDirectory ?? false
        let isPackage = values?.isPackage ?? false
        let isApp = values?.isApplication ?? false
        let rawHidden = (values?.isHidden ?? false) || url.lastPathComponent.hasPrefix(".")
        let ext = url.pathExtension.lowercased()
        let contentType = values?.contentType
        let kind = detectKind(url: url, ext: ext, isDir: isDir, isPackage: isPackage, isApp: isApp, contentType: contentType)
        let size = Int64(values?.fileSize ?? 0)
        let created = values?.creationDate ?? .distantPast
        let modified = values?.contentModificationDate ?? .distantPast
        let tags = tagNames(of: url)
        let name = url.lastPathComponent
        var childCount: Int? = nil
        if kind == .folder && countFolder && !isProtectedHomeFolder(url) {
            childCount = countChildren(of: url, includeHidden: includeHidden)
        }
        var finderInfo = [UInt8](repeating: 0, count: 32)
        let hasIcon = getxattr(url.path, "com.apple.FinderInfo", &finderInfo, 32, 0, XATTR_NOFOLLOW) == 32 && finderInfo[8] & 4 != 0
        return FileItem(
            id: url.standardizedFileURL.path,
            name: name,
            url: url,
            kind: kind,
            isDirectory: kind == .folder,
            size: size,
            createdAt: created,
            modifiedAt: modified,
            childCount: childCount,
            tags: tags,
            isHidden: rawHidden,
            demoNodeID: nil,
            isPackage: isPackage, customIcon: hasIcon
        )
    }

    static func isProtectedHomeFolder(_ url: URL) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ["Downloads", "Documents", "Desktop", "Movies", "Music", "Pictures"].contains {
            home.appendingPathComponent($0, isDirectory: true).standardizedFileURL.path == url.standardizedFileURL.path
        }
    }

    static func countChildren(of directory: URL, includeHidden: Bool) -> Int {
        // One shallow directory read, letting the OS skip hidden entries —
        // previously this prefetched and then re-queried resource values for
        // every child of every folder in the listing.
        let fm = FileManager.default
        if includeHidden {
            return (try? fm.contentsOfDirectory(atPath: directory.path))?.count ?? 0
        }
        let urls = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return urls.count
    }

    static func detectKind(url: URL, ext: String, isDir: Bool, isPackage: Bool, isApp: Bool, contentType: UTType?) -> FileKind {
        if isApp || ext == "app" { return .application }
        let designExts: Set<String> = ["fig", "sketch", "xd", "psd", "ai", "ae", "afdesign", "afphoto", "blend", "ase", "indd", "c4d", "fbx", "obj", "glb"]
        let codeExts: Set<String> = ["swift", "js", "jsx", "ts", "tsx", "py", "rb", "rs", "go", "c", "h", "cpp", "hpp", "java", "kt", "kts", "sh", "zsh", "bash", "json", "yaml", "yml", "toml", "xml", "css", "scss", "sass", "less", "html", "htm", "php", "sql", "graphql", "vue", "svelte", "dart", "lua", "pl", "r", "m", "mm", "tsx"]
        let textExts: Set<String> = ["txt", "md", "markdown", "rtf", "log", "csv", "tex", "nfo"]
        let archiveExts: Set<String> = ["zip", "rar", "7z", "tar", "gz", "bz2", "xz", "dmg", "pkg", "iso", "xip", "tgz", "zst"]
        let fontExts: Set<String> = ["ttf", "otf", "ttc", "woff", "woff2"]
        let docExts: Set<String> = ["doc", "docx", "pages", "rtf", "rtfd", "odt"]
        let sheetExts: Set<String> = ["xls", "xlsx", "numbers", "csv", "ods"]
        let presExts: Set<String> = ["ppt", "pptx", "key", "odp"]

        if designExts.contains(ext) { return .design }
        if fontExts.contains(ext) { return .font }
        if archiveExts.contains(ext) { return .archive }
        if presExts.contains(ext) { return .presentation }
        if sheetExts.contains(ext) { return ext == "csv" ? .spreadsheet : .spreadsheet }
        if docExts.contains(ext) { return .document }
        if codeExts.contains(ext) { return .code }
        if ext == "pdf" { return .pdf }
        if isDir { return .folder }
        if let ct = contentType {
            if ct.conforms(to: .image) { return .image }
            if ct.conforms(to: .audio) { return .audio }
            if ct.conforms(to: .movie) || ct.conforms(to: .video) || ct.conforms(to: .audiovisualContent) { return .video }
            if ct.conforms(to: .pdf) { return .pdf }
            if ct.conforms(to: .font) { return .font }
            if ct.conforms(to: .archive) { return .archive }
            if ct.conforms(to: .sourceCode) { return .code }
            if ct.conforms(to: .spreadsheet) { return .spreadsheet }
            if ct.conforms(to: .presentation) { return .presentation }
            if ct.conforms(to: .image) { return .image }
            if textExts.contains(ext) || ct.conforms(to: .plainText) || ct.conforms(to: .text) { return .text }
            if ct.conforms(to: .content) && ext != "bin" { return .document }
        }
        if textExts.contains(ext) { return .text }
        return .other
    }

    // MARK: Paths & names

    /// `fileExists(atPath:)` follows symlinks, so it reports a dangling link as
    /// free. Our rename/copy logic must never treat that occupied name as free.
    static func pathExists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    static func sameFile(_ first: URL, _ second: URL) -> Bool {
        var a = stat()
        var b = stat()
        guard lstat(first.path, &a) == 0, lstat(second.path, &b) == 0 else { return false }
        return a.st_dev == b.st_dev && a.st_ino == b.st_ino
    }

    static func uniqueURL(for name: String, in directory: URL, isDirectory: Bool = false) -> URL {
        var candidate = directory.appendingPathComponent(name, isDirectory: isDirectory)
        guard pathExists(candidate) else { return candidate }
        let ns = name as NSString
        let ext = isDirectory ? "" : ns.pathExtension
        let base = ext.isEmpty ? name : ns.deletingPathExtension
        var i = 2
        while true {
            let next = ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)"
            candidate = directory.appendingPathComponent(next, isDirectory: isDirectory)
            if !pathExists(candidate) { return candidate }
            i += 1
        }
    }

    static func isValidName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && !trimmed.contains("/") && !trimmed.contains(":") && trimmed != "." && trimmed != ".."
    }

    static func createFolder(in directory: URL, named name: String = "New Folder") throws -> URL {
        let url = uniqueURL(for: name, in: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    static func rename(_ url: URL, to newName: String) throws -> URL {
        guard isValidName(newName) else { throw FileSystemError.invalidName }
        let dest = url.deletingLastPathComponent().appendingPathComponent(newName)
        if dest.standardizedFileURL == url.standardizedFileURL { return url }
        if pathExists(dest), !sameFile(url, dest) { throw FileSystemError.alreadyExists }
        try FileManager.default.moveItem(at: url, to: dest)
        return dest
    }

    static func duplicate(_ url: URL) throws -> URL {
        let dir = url.deletingLastPathComponent()
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let ns = url.lastPathComponent as NSString
        let ext = isDirectory ? "" : ns.pathExtension
        let base = ext.isEmpty ? url.lastPathComponent : ns.deletingPathExtension
        let candidateName = ext.isEmpty ? "\(base) copy" : "\(base) copy.\(ext)"
        let dest = uniqueURL(for: candidateName, in: dir, isDirectory: isDirectory)
        try FileManager.default.copyItem(at: url, to: dest)
        return dest
    }

    static func makeAlias(for url: URL) throws -> URL {
        let name = url.deletingPathExtension().lastPathComponent + " alias"
        let destination = uniqueURL(for: name, in: url.deletingLastPathComponent())
        let bookmark = try url.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
        try URL.writeBookmarkData(bookmark, to: destination)
        return destination
    }

    static func trash(_ url: URL) throws -> URL {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        guard let result = resulting else {
            throw FileSystemError.generic("The item was moved to Trash but the new location could not be determined.")
        }
        return result as URL
    }

    static func isSameDropFolder(_ source: URL, destination: URL) -> Bool {
        let parent = source.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        let target = destination.standardizedFileURL.resolvingSymlinksInPath()
        return parent.path == target.path
    }

    /// Returns false for a drop back into the source folder, before any
    /// collision naming or filesystem mutation can occur.
    static func performDrop(_ source: URL, into destination: URL, move: Bool) throws -> Bool {
        try transfer(source, into: destination, move: move) != nil
    }

    static func transfer(_ source: URL, into destination: URL, move: Bool) throws -> URL? {
        if isSameDropFolder(source, destination: destination) { return nil }
        let src = source.standardizedFileURL.resolvingSymlinksInPath().path
        let dest = destination.standardizedFileURL.resolvingSymlinksInPath().path
        guard dest != src, !dest.hasPrefix(src + "/") else {
            throw FileSystemError.generic("An item cannot be dropped inside itself.")
        }
        return try move ? moveItem(source, into: destination) : copyItem(source, into: destination)
    }

    static func copyItem(_ url: URL, into directory: URL) throws -> URL {
        let dest = uniqueURL(for: url.lastPathComponent, in: directory)
        try FileManager.default.copyItem(at: url, to: dest)
        return dest
    }

    static func moveItem(_ url: URL, into directory: URL) throws -> URL {
        let dest = directory.appendingPathComponent(url.lastPathComponent)
        if dest.standardizedFileURL == url.standardizedFileURL { return url }
        let final = uniqueURL(for: url.lastPathComponent, in: directory)
        try FileManager.default.moveItem(at: url, to: final)
        return final
    }

    static func compress(_ urls: [URL], in directory: URL) throws -> URL {
        guard let first = urls.first else { throw FileSystemError.notFound }
        let fm = FileManager.default
        let base = urls.count == 1 ? first.deletingPathExtension().lastPathComponent : "Archive"
        let zipURL = uniqueURL(for: "\(base).zip", in: directory)
        var staging: URL?
        defer { if let staging { try? fm.removeItem(at: staging) } }
        var args = ["-c", "-k", "--sequesterRsrc"]
        if urls.count == 1 {
            // ditto can archive only one source at a time. Preserve a single
            // selected folder/file as the archive's top-level item.
            args.append("--keepParent")
            args.append(first.path)
        } else {
            // Stage the selected items so ditto can archive all of them at the
            // archive root. It rejects multiple source arguments.
            let stage = fm.temporaryDirectory.appendingPathComponent("ultrafinder-compress-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: stage, withIntermediateDirectories: false)
            staging = stage
            for url in urls {
                let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                let target = uniqueURL(for: url.lastPathComponent, in: stage, isDirectory: isDirectory)
                try fm.copyItem(at: url, to: target)
            }
            args.append(stage.path)
        }
        args.append(zipURL.path)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = args
        do {
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw FileSystemError.generic("Compression failed.") }
        } catch {
            try? fm.removeItem(at: zipURL)
            throw error
        }
        return zipURL
    }

    static func extractZip(_ archive: URL) throws -> URL {
        guard archive.pathExtension.lowercased() == "zip" else {
            throw FileSystemError.generic("Only ZIP archives are supported.")
        }
        let destination = uniqueURL(for: archive.deletingPathExtension().lastPathComponent,
                                    in: archive.deletingLastPathComponent(), isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        do {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-x", "-k", archive.path, destination.path]
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw FileSystemError.generic("Couldn’t extract the ZIP archive.") }
            return destination
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        do {
            while true {
                guard let data = try handle.read(upToCount: 1_048_576), !data.isEmpty else { break }
                hasher.update(data: data)
            }
        } catch {
            // Never present a digest of a partial read as a valid checksum.
            return nil
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Storage & network

    static func volumeInfo(for url: URL) -> (total: Int64, free: Int64)? {
        let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        guard let total = values?.volumeTotalCapacity else { return nil }
        let free = values?.volumeAvailableCapacityForImportantUsage ?? Int64(values?.volumeAvailableCapacity ?? 0)
        return (Int64(total), max(0, free))
    }

    static func volumes() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                      .volumeAvailableCapacityKey, .volumeIsInternalKey, .volumeIsBrowsableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        var out: [VolumeInfo] = []
        for url in urls {
            let v = try? url.resourceValues(forKeys: Set(keys))
            let name = v?.volumeName ?? url.lastPathComponent
            let total = Int64(v?.volumeTotalCapacity ?? 0)
            let free = v?.volumeAvailableCapacityForImportantUsage ?? Int64(v?.volumeAvailableCapacity ?? 0)
            // Disk images report no internal flag (nil), and should still be
            // listed/ejectable. Only an explicitly internal volume is hidden
            // from the /Volumes sidebar section.
            out.append(VolumeInfo(id: url.path, name: name, url: url, total: total, free: free, isInternal: v?.volumeIsInternal ?? false))
        }
        return out.sorted { $0.isInternal && !$1.isInternal }
    }

    static func localIPv4Addresses() -> [String] {
        var result: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return result }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let interface = current.pointee
            if interface.ifa_addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name != "lo0" {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: host)
                        if !result.contains(ip) { result.append(ip) }
                    }
                }
            }
            ptr = interface.ifa_next
        }
        return result
    }

    static func networkSnapshot() -> NetworkSnapshot {
        let host = ProcessInfo.processInfo.hostName.replacingOccurrences(of: ".local", with: "")
        return NetworkSnapshot(hostName: host, userName: NSUserName(), addresses: localIPv4Addresses(), volumes: volumes())
    }

    static func defaultDownloadsURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    }
}
