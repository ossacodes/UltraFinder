import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Modes & sidebar

enum DataMode: String, Codable, CaseIterable, Identifiable {
    case demo, live
    var id: String { rawValue }
    var title: String { self == .demo ? "Demo" : "Live Mac" }
}

enum SidebarLocation: String, Codable, CaseIterable, Identifiable, Hashable {
    case downloads, documents, desktop, applications, icloud, home, airdrop, network

    var id: String { rawValue }

    static let favourites: [SidebarLocation] = [.downloads, .documents, .desktop, .applications]
    static let locations: [SidebarLocation] = [.icloud, .home, .airdrop, .network]

    func title(mode: DataMode, homeName: String) -> String {
        switch self {
        case .downloads: return "Downloads"
        case .documents: return "Documents"
        case .desktop: return "Desktop"
        case .applications: return "Applications"
        case .icloud: return "iCloud Drive"
        case .home: return mode == .demo ? "byJWXN" : homeName
        case .airdrop: return "AirDrop"
        case .network: return "Network"
        }
    }

    var iconKind: SidebarIconKind {
        switch self {
        case .downloads: return .downloads
        case .documents: return .documents
        case .desktop: return .desktop
        case .applications: return .applications
        case .icloud: return .icloud
        case .home: return .home
        case .airdrop: return .airdrop
        case .network: return .network
        }
    }

    var isVirtual: Bool { self == .airdrop || self == .network }

    func liveURL(home: URL) -> URL? {
        switch self {
        case .downloads: return home.appendingPathComponent("Downloads", isDirectory: true)
        case .documents: return home.appendingPathComponent("Documents", isDirectory: true)
        case .desktop: return home.appendingPathComponent("Desktop", isDirectory: true)
        case .applications: return URL(fileURLWithPath: "/Applications", isDirectory: true)
        case .icloud:
            return home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        case .home: return home
        case .airdrop, .network: return nil
        }
    }

    /// The folder that should be selected/highlighted in the sidebar for a
    /// given live URL (used when going "up" from a nested folder).
    static func matching(url: URL, home: URL) -> SidebarLocation? {
        let p = url.standardizedFileURL.path
        if p == home.standardizedFileURL.path { return .home }
        for loc in [SidebarLocation.downloads, .documents, .desktop, .applications, .icloud] {
            if let root = loc.liveURL(home: home), p == root.standardizedFileURL.path { return loc }
        }
        return nil
    }
}

enum SidebarIconKind: String {
    case downloads, documents, desktop, applications, icloud, home, airdrop, network
}

// MARK: - View options

enum ViewMode: String, Codable, CaseIterable, Identifiable {
    case grid, list, columns, gallery
    var id: String { rawValue }
    var title: String {
        switch self {
        case .grid: return "Icons"
        case .list: return "List"
        case .columns: return "Columns"
        case .gallery: return "Gallery"
        }
    }
    var symbol: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .list: return "list.bullet"
        case .columns: return "rectangle.split.3x1"
        case .gallery: return "rectangle.inset.filled.and.person.filled"
        }
    }
}

enum SortField: String, CaseIterable, Identifiable {
    case name, dateModified, size, kind
    var id: String { rawValue }
    var title: String {
        switch self {
        case .name: return "Name"
        case .dateModified: return "Date Modified"
        case .size: return "Size"
        case .kind: return "Kind"
        }
    }
    var symbol: String {
        switch self {
        case .name: return "textformat.abc"
        case .dateModified: return "calendar"
        case .size: return "externaldrive"
        case .kind: return "square.grid.2x2"
        }
    }
}

enum SearchScope: String, CaseIterable, Codable {
    case folder, deep, mac
    var title: String { self == .folder ? "Folder" : self == .deep ? "Subfolders" : "This Mac" }
}

enum DateBucket: String, CaseIterable, Identifiable {
    case today = "Today"
    case yesterday = "Yesterday"
    case previous7 = "Previous 7 Days"
    case earlier = "Earlier"
    var id: String { rawValue }

    static func bucket(for date: Date, now: Date = Date(), calendar: Calendar = .current) -> DateBucket {
        let d = calendar.dateComponents([.day],
                                       from: calendar.startOfDay(for: date),
                                       to: calendar.startOfDay(for: now)).day ?? 0
        if d <= 0 { return .today }
        if d == 1 { return .yesterday }
        if d < 7 { return .previous7 }
        return .earlier
    }
}

// MARK: - File model

enum FileKind: String, CaseIterable, Codable {
    case folder, image, pdf, text, code, audio, video, archive, font, design, application, document, spreadsheet, presentation, other

    var label: String {
        switch self {
        case .folder: return "Folder"
        case .image: return "Image"
        case .pdf: return "PDF Document"
        case .text: return "Plain Text"
        case .code: return "Source File"
        case .audio: return "Audio File"
        case .video: return "Movie"
        case .archive: return "Archive"
        case .font: return "Font"
        case .design: return "Design File"
        case .application: return "Application"
        case .document: return "Document"
        case .spreadsheet: return "Spreadsheet"
        case .presentation: return "Presentation"
        case .other: return "Document"
        }
    }

    var badge: String {
        switch self {
        case .folder: return ""
        case .image: return "IMG"
        case .pdf: return "PDF"
        case .text: return "TXT"
        case .code: return "CODE"
        case .audio: return "AUD"
        case .video: return "MOV"
        case .archive: return "ZIP"
        case .font: return "Aa"
        case .design: return "FIG"
        case .application: return "APP"
        case .document: return "DOC"
        case .spreadsheet: return "XLS"
        case .presentation: return "KEY"
        case .other: return "FILE"
        }
    }

    var tint: Color {
        switch self {
        case .folder: return Color(hex: 0x5B8DFB)
        case .image: return Color(hex: 0x3DB8A4)
        case .pdf: return Color(hex: 0xE8564A)
        case .text: return Color(hex: 0x8C96A8)
        case .code: return Color(hex: 0x8C6BF2)
        case .audio: return Color(hex: 0xF26AAE)
        case .video: return Color(hex: 0xEA8A3C)
        case .archive: return Color(hex: 0xD5A13A)
        case .font: return Color(hex: 0x4AA8F0)
        case .design: return Color(hex: 0xF0648C)
        case .application: return Color(hex: 0x4E7BF2)
        case .document: return Color(hex: 0x4F8FEA)
        case .spreadsheet: return Color(hex: 0x3BA776)
        case .presentation: return Color(hex: 0xE9853B)
        case .other: return Color(hex: 0x7C8597)
        }
    }

    /// Spotlight content types for kinds that have a useful public UTI.
    var spotlightTypes: [String] {
        switch self {
        case .folder: return ["public.folder"]
        case .image: return ["public.image"]
        case .pdf: return ["com.adobe.pdf"]
        case .text: return ["public.text"]
        case .code: return ["public.source-code"]
        case .audio: return ["public.audio"]
        case .video: return ["public.movie"]
        case .archive: return ["public.archive"]
        case .font: return ["public.font"]
        case .application: return ["com.apple.application-bundle"]
        case .spreadsheet: return ["public.spreadsheet"]
        case .presentation: return ["public.presentation"]
        case .design, .document, .other: return []
        }
    }

    /// Some app-level kinds have no common public UTI (for example design
    /// source files). Match those by extension as a fallback so kind filters
    /// survive native Smart Folder export.
    var spotlightExtensions: [String] {
        switch self {
        case .design:
            return ["fig", "sketch", "xd", "psd", "ai", "ae", "afdesign", "afphoto", "blend", "ase", "indd", "c4d", "fbx", "obj", "glb"]
        case .document:
            return ["doc", "docx", "pages", "rtf", "rtfd", "odt"]
        case .code:
            return ["swift", "js", "jsx", "ts", "tsx", "py", "rb", "rs", "go", "c", "h", "cpp", "hpp",
                    "java", "kt", "kts", "sh", "zsh", "bash", "json", "yaml", "yml", "toml", "xml",
                    "css", "scss", "sass", "less", "html", "htm", "php", "sql", "graphql", "vue",
                    "svelte", "dart", "lua", "pl", "r", "m", "mm"]
        case .spreadsheet:
            return ["xls", "xlsx", "numbers", "csv", "ods"]
        case .presentation:
            return ["ppt", "pptx", "key", "odp"]
        case .text:
            return ["txt", "md", "markdown", "log", "tex", "nfo"]
        default:
            return []
        }
    }
}

struct FileItem: Identifiable, Hashable {
    let id: String
    var name: String
    let url: URL?
    var kind: FileKind
    var isDirectory: Bool
    var size: Int64
    var createdAt: Date
    var modifiedAt: Date
    var childCount: Int?
    var tags: [String]
    var isHidden: Bool
    var demoNodeID: UUID?
    var isPackage: Bool = false
    var lastOpenedAt: Date?
    var customIcon = false

    var isFolder: Bool { kind == .folder }

    func displayName(showExtension: Bool) -> String {
        guard !showExtension, !isFolder, !name.hasPrefix("."), !(name as NSString).pathExtension.isEmpty else { return name }
        return (name as NSString).deletingPathExtension
    }

    var countText: String? {
        guard kind == .folder, let c = childCount else { return nil }
        return "\(c) \(c == 1 ? "Item" : "Items")"
    }

    var sizeText: String {
        if kind == .folder { return countText ?? "--" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var kindText: String {
        if kind == .folder { return "Folder" }
        if let ext = name.split(separator: ".").last, name.contains("."), ext.count <= 5, kind == .other || kind == .text || kind == .document {
            return "\(ext.uppercased()) \(kind.label)"
        }
        return kind.label
    }

    var pathDisplay: String {
        if let url { return url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
        return name
    }


    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - Navigation & overlays

struct HistoryEntry: Codable, Equatable {
    var mode: DataMode
    var location: SidebarLocation
    var demoNodeID: UUID?
    var liveURL: URL?
    var displayTitle: String
    /// Demo node IDs are regenerated per launch. Store the stable folder path
    /// so restored demo tabs reopen the same folder in the new tree.
    var demoPath: [String]? = nil
}

enum ActiveSheet: Identifiable {
    case rename(FileItem)
    case newFolder
    case goToFolder
    case settings
    case shortcuts
    case keyboardCustomization

    var id: String {
        switch self {
        case .rename(let item): return "rename-\(item.id)"
        case .newFolder: return "new-folder"
        case .goToFolder: return "go-to"
        case .settings: return "settings"
        case .shortcuts: return "shortcuts"
        case .keyboardCustomization: return "keyboard-customization"
        }
    }
}

struct ToastMessage: Identifiable {
    let id = UUID()
    var text: String
    var symbol: String = "checkmark.circle.fill"
    var undo: (() -> Void)? = nil
}

struct ClipboardPayload {
    var items: [FileItem]
    var isCut: Bool
    var sourceMode: DataMode
    var sourceDemoParentID: UUID?
    var sourceURL: URL?
}

struct QuickLookPayload: Identifiable {
    let id = UUID()
    var item: FileItem
}
