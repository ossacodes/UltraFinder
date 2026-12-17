import Foundation

/// Reference-type node used by the in-app Demo Library. It behaves like a real
/// filesystem tree for browsing, searching, renaming, duplicating and trashing.
final class DemoNode: Identifiable {
    let id: UUID
    var name: String
    var kind: FileKind
    var isDirectory: Bool
    var size: Int64
    var createdAt: Date
    var modifiedAt: Date
    var tags: [String]
    var isHidden: Bool
    var children: [DemoNode]

    init(id: UUID = UUID(), name: String, kind: FileKind, size: Int64 = 0,
         createdAt: Date? = nil, modifiedAt: Date, tags: [String] = [],
         isHidden: Bool = false, children: [DemoNode] = []) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isDirectory = kind == .folder
        self.size = size
        self.createdAt = createdAt ?? modifiedAt.addingTimeInterval(-86_400 * 12)
        self.modifiedAt = modifiedAt
        self.tags = tags
        self.isHidden = isHidden
        self.children = children
    }

    var countText: String {
        "\(children.count) \(children.count == 1 ? "Item" : "Items")"
    }

    func clone() -> DemoNode {
        let copy = DemoNode(name: name, kind: kind, size: size, createdAt: createdAt,
                            modifiedAt: Date(), tags: tags, isHidden: isHidden,
                            children: children.map { $0.clone() })
        return copy
    }
}

enum DemoTree {
    static func find(_ id: UUID, in root: DemoNode) -> DemoNode? {
        if root.id == id { return root }
        for child in root.children {
            if let found = find(id, in: child) { return found }
        }
        return nil
    }

    static func findParent(of id: UUID, in root: DemoNode) -> (parent: DemoNode, index: Int)? {
        for (i, child) in root.children.enumerated() {
            if child.id == id { return (root, i) }
            if let found = findParent(of: id, in: child) { return found }
        }
        return nil
    }

    /// Path from `root` down to `id`, inclusive. Returns [] if not found.
    static func path(to id: UUID, in root: DemoNode) -> [DemoNode] {
        if root.id == id { return [root] }
        for child in root.children {
            let sub = path(to: id, in: child)
            if !sub.isEmpty { return [root] + sub }
        }
        return []
    }

    static func allNodes(in root: DemoNode) -> [DemoNode] {
        [root] + root.children.flatMap { allNodes(in: $0) }
    }

    static func fileItem(from node: DemoNode) -> FileItem {
        FileItem(
            id: "demo:\(node.id.uuidString)",
            name: node.name,
            url: nil,
            kind: node.kind,
            isDirectory: node.isDirectory,
            size: node.size,
            createdAt: node.createdAt,
            modifiedAt: node.modifiedAt,
            childCount: node.isDirectory ? node.children.count : nil,
            tags: node.tags,
            isHidden: node.isHidden,
            demoNodeID: node.id
        )
    }

    static func items(from nodes: [DemoNode]) -> [FileItem] {
        nodes.map(fileItem(from:))
    }
}

// MARK: - Curated demo library

enum DemoLibrary {

    static func makeRoots(now: Date = Date()) -> [SidebarLocation: DemoNode] {
        var roots: [SidebarLocation: DemoNode] = [:]
        roots[.downloads] = makeDownloads(now: now)
        roots[.documents] = makeDocuments(now: now)
        roots[.desktop] = makeDesktop(now: now)
        roots[.applications] = makeApplications(now: now)
        roots[.icloud] = makeICloud(now: now)
        roots[.home] = makeHome(now: now)
        return roots
    }

    // MARK: Builders

    private static let cal = Calendar.current

    static func date(daysAgo: Int, hour: Int = 11, minute: Int = 20, now: Date = Date()) -> Date {
        if daysAgo <= 0 {
            // Today: guarantee it stays inside today even around midnight.
            let start = cal.startOfDay(for: now)
            let secondsSinceStart = max(60, now.timeIntervalSince(start) - 120)
            let fraction = min(0.9, Double(hour) / 24.0 + 0.08)
            return start.addingTimeInterval(min(secondsSinceStart, secondsSinceStart * fraction + 60))
        }
        let day = cal.date(byAdding: .day, value: -daysAgo, to: now) ?? now
        var comps = cal.dateComponents([.year, .month, .day], from: day)
        comps.hour = hour
        comps.minute = minute
        comps.second = 12
        return cal.date(from: comps) ?? day
    }

    private static func folder(_ name: String, daysAgo: Int, hour: Int, tags: [String] = [], children: [DemoNode], now: Date) -> DemoNode {
        let d = date(daysAgo: daysAgo, hour: hour, now: now)
        let total = children.reduce(Int64(0)) { $0 + max($1.size, 1024) }
        return DemoNode(name: name, kind: .folder, size: total, createdAt: d.addingTimeInterval(-86_400 * 9),
                        modifiedAt: d, tags: tags, children: children)
    }

    private static func file(_ name: String, _ kind: FileKind, daysAgo: Int, hour: Int, minute: Int = 12,
                             size: Int64, tags: [String] = [], hidden: Bool = false, now: Date) -> DemoNode {
        let d = date(daysAgo: daysAgo, hour: hour, minute: minute, now: now)
        return DemoNode(name: name, kind: kind, size: size, createdAt: d.addingTimeInterval(-86_400 * 20),
                        modifiedAt: d, tags: tags, isHidden: hidden)
    }

    private static func genericFiles(_ prefix: String, count: Int, kinds: [FileKind], daysAgo: Int, hour: Int,
                                     tags: [String] = [], now: Date) -> [DemoNode] {
        let names: [FileKind: [String]] = [
            .pdf: ["\(prefix)-Brief.pdf", "\(prefix)-Report.pdf", "\(prefix)-Summary.pdf"],
            .image: ["\(prefix)-Cover.png", "\(prefix)-Preview.png", "\(prefix)-Detail.png"],
            .design: ["\(prefix)-Source.fig", "\(prefix)-System.fig", "\(prefix)-Layout.fig"],
            .code: ["\(prefix)-config.json", "\(prefix)-script.js", "\(prefix)-styles.css"],
            .text: ["\(prefix)-Notes.md", "\(prefix)-README.txt", "\(prefix)-Changelog.md"],
            .document: ["\(prefix)-Proposal.docx", "\(prefix)-Plan.pages", "\(prefix)-Overview.rtf"],
            .archive: ["\(prefix)-Bundle.zip", "\(prefix)-Backup.tar.gz", "\(prefix)-Package.dmg"],
            .font: ["\(prefix)-Display.ttf", "\(prefix)-Text.otf", "\(prefix)-Mono.woff2"],
            .spreadsheet: ["\(prefix)-Budget.xlsx", "\(prefix)-Tracker.numbers", "\(prefix)-Sheet.csv"],
            .presentation: ["\(prefix)-Deck.key", "\(prefix)-Pitch.pptx", "\(prefix)-Review.key"],
            .audio: ["\(prefix)-Take-01.wav", "\(prefix)-Mix.mp3", "\(prefix)-Voice.m4a"],
            .video: ["\(prefix)-Cut-01.mp4", "\(prefix)-Reel.mov", "\(prefix)-Preview.m4v"],
            .other: ["\(prefix)-Asset-\(UUID().uuidString.prefix(4)).dat"]
        ]
        var out: [DemoNode] = []
        for i in 0..<count {
            let kind = kinds[i % kinds.count]
            let pool = names[kind] ?? names[.other]!
            let base = pool[(i / kinds.count) % pool.count]
            let stem = base.split(separator: ".").first.map(String.init) ?? prefix
            let ext = base.split(separator: ".").last.map(String.init) ?? "dat"
            let unique = i < pool.count ? base : "\(stem)-\(String(format: "%02d", i + 1)).\(ext)"
            let size: Int64
            switch kind {
            case .image: size = Int64(420_000 + (i * 93_117) % 3_800_000)
            case .pdf, .document, .presentation: size = Int64(180_000 + (i * 57_331) % 2_400_000)
            case .video, .archive: size = Int64(4_200_000 + (i * 987_331) % 46_000_000)
            case .audio: size = Int64(1_200_000 + (i * 313_337) % 9_000_000)
            case .font: size = Int64(86_000 + (i * 9_011) % 140_000)
            default: size = Int64(12_000 + (i * 17_777) % 460_000)
            }
            out.append(file(unique, kind, daysAgo: daysAgo, hour: max(0, hour - (i % 3)), minute: 10 + (i * 7) % 45,
                             size: size, tags: tags, now: now))
        }
        return out
    }

    // MARK: Downloads (the reference screen)

    static func makeDownloads(now: Date = Date()) -> DemoNode {
        let rows: [DemoNode] = [
            // ---- Today
            folder("geist-font", daysAgo: 0, hour: 10, tags: ["Design", "Fonts"], children: fontFiles(now: now), now: now),
            folder("PulseBoard", daysAgo: 0, hour: 9, tags: ["Work", "Product"], children: pulseBoardFiles(now: now), now: now),
            folder("Atlas", daysAgo: 0, hour: 8, tags: ["Design"], children: atlasFiles(now: now), now: now),
            // ---- Yesterday
            folder("AEUX_0.8.2", daysAgo: 1, hour: 16, tags: ["Tools"], children: aeuxFiles(now: now), now: now),
            folder("Invoices", daysAgo: 1, hour: 14, tags: ["Finance"], children: invoiceFiles(now: now), now: now),
            folder("Liquidity", daysAgo: 1, hour: 11, tags: ["Finance", "Work"], children: liquidityFiles(now: now), now: now),
            // ---- Previous 7 Days
            folder("Brand Assets", daysAgo: 3, hour: 17, tags: ["Design"], children: genericFiles("Brand", count: 14, kinds: [.image, .pdf, .design, .text], daysAgo: 3, hour: 17, tags: ["Design"], now: now), now: now),
            folder("Screenshots", daysAgo: 4, hour: 15, tags: ["Screenshots"], children: screenshotFiles(count: 26, daysAgo: 4, now: now), now: now),
            folder("Motion Reel", daysAgo: 5, hour: 12, tags: ["Video"], children: genericFiles("Reel", count: 9, kinds: [.video, .image, .audio], daysAgo: 5, hour: 12, tags: ["Video"], now: now), now: now),
            // ---- Earlier
            folder("Archive 2025", daysAgo: 14, hour: 13, children: genericFiles("Archive", count: 21, kinds: [.pdf, .archive, .document, .spreadsheet], daysAgo: 14, hour: 13, now: now), now: now),
            folder("Client Contracts", daysAgo: 23, hour: 16, children: genericFiles("Contract", count: 17, kinds: [.pdf, .document], daysAgo: 23, hour: 16, now: now), now: now),
            folder("Wallpapers", daysAgo: 35, hour: 10, children: genericFiles("Wallpaper", count: 32, kinds: [.image], daysAgo: 35, hour: 10, tags: ["Design"], now: now), now: now)
        ]
        return DemoNode(name: "Downloads", kind: .folder, size: 0,
                        createdAt: date(daysAgo: 120, now: now),
                        modifiedAt: date(daysAgo: 0, hour: 10, now: now), children: rows)
    }

    private static func fontFiles(now: Date) -> [DemoNode] {
        [
            file("Geist-Regular.ttf", .font, daysAgo: 0, hour: 10, minute: 42, size: 148_320, tags: ["Fonts"], now: now),
            file("Geist-Medium.ttf", .font, daysAgo: 0, hour: 10, minute: 40, size: 151_904, tags: ["Fonts"], now: now),
            file("Geist-SemiBold.ttf", .font, daysAgo: 0, hour: 10, minute: 38, size: 153_216, tags: ["Fonts"], now: now),
            file("Geist-Bold.ttf", .font, daysAgo: 0, hour: 10, minute: 36, size: 154_880, tags: ["Fonts"], now: now),
            file("GeistMono-Regular.ttf", .font, daysAgo: 0, hour: 10, minute: 33, size: 162_448, tags: ["Fonts"], now: now),
            file("OFL-License.txt", .text, daysAgo: 0, hour: 10, minute: 30, size: 4_382, now: now)
        ]
    }

    private static func pulseBoardFiles(now: Date) -> [DemoNode] {
        let src = folder("src", daysAgo: 0, hour: 9, children: [
            file("App.tsx", .code, daysAgo: 0, hour: 9, minute: 41, size: 18_420, now: now),
            file("main.tsx", .code, daysAgo: 0, hour: 9, minute: 38, size: 2_184, now: now),
            file("router.ts", .code, daysAgo: 0, hour: 9, minute: 32, size: 5_210, now: now),
            file("store.ts", .code, daysAgo: 0, hour: 9, minute: 28, size: 9_772, now: now),
            file("theme.css", .code, daysAgo: 0, hour: 9, minute: 20, size: 14_106, now: now)
        ], now: now)
        let components = folder("components", daysAgo: 0, hour: 9, children: [
            file("BoardColumn.tsx", .code, daysAgo: 0, hour: 9, minute: 12, size: 7_316, now: now),
            file("Card.tsx", .code, daysAgo: 0, hour: 9, minute: 8, size: 4_922, now: now),
            file("Sidebar.tsx", .code, daysAgo: 0, hour: 9, minute: 4, size: 6_544, now: now),
            file("Toolbar.tsx", .code, daysAgo: 0, hour: 9, minute: 1, size: 5_832, now: now)
        ], now: now)
        let assets = folder("assets", daysAgo: 0, hour: 8, children: [
            file("AppIcon.png", .image, daysAgo: 0, hour: 8, minute: 50, size: 1_042_118, now: now),
            file("hero-gradient.png", .image, daysAgo: 0, hour: 8, minute: 46, size: 2_360_402, now: now),
            file("empty-state.png", .image, daysAgo: 0, hour: 8, minute: 42, size: 488_210, now: now)
        ], now: now)
        return [
            src, components, assets,
            file("README.md", .text, daysAgo: 0, hour: 9, minute: 44, size: 6_820, now: now),
            file("package.json", .code, daysAgo: 0, hour: 9, minute: 43, size: 1_912, now: now),
            file("AppIcon.png", .image, daysAgo: 0, hour: 9, minute: 15, size: 984_220, tags: ["Design"], now: now),
            file("Dashboard-Dark.png", .image, daysAgo: 0, hour: 9, minute: 14, size: 3_141_882, tags: ["Design"], now: now),
            file("Dashboard-Light.png", .image, daysAgo: 0, hour: 9, minute: 12, size: 2_975_400, tags: ["Design"], now: now),
            file("PulseBoard.fig", .design, daysAgo: 0, hour: 9, minute: 10, size: 12_420_880, tags: ["Design"], now: now),
            file("tsconfig.json", .code, daysAgo: 0, hour: 9, minute: 6, size: 742, now: now),
            file("LICENSE", .text, daysAgo: 0, hour: 8, minute: 40, size: 1_070, now: now),
            file("CHANGELOG.md", .text, daysAgo: 0, hour: 8, minute: 36, size: 3_904, now: now)
        ]
    }

    private static func atlasFiles(now: Date) -> [DemoNode] {
        let components = folder("Components", daysAgo: 0, hour: 8, children: genericFiles("Atlas-Component", count: 9, kinds: [.design, .image, .code], daysAgo: 0, hour: 8, tags: ["Design"], now: now), now: now)
        let exports = folder("Exports", daysAgo: 0, hour: 8, children: genericFiles("Atlas-Export", count: 12, kinds: [.image, .pdf, .archive], daysAgo: 0, hour: 8, now: now), now: now)
        return [
            file("Atlas-Design-System.fig", .design, daysAgo: 0, hour: 8, minute: 21, size: 28_420_110, tags: ["Design"], now: now),
            file("Cover.png", .image, daysAgo: 0, hour: 8, minute: 18, size: 4_210_448, tags: ["Design"], now: now),
            file("Color-Tokens.json", .code, daysAgo: 0, hour: 8, minute: 16, size: 8_920, now: now),
            file("Typography.pdf", .pdf, daysAgo: 0, hour: 8, minute: 14, size: 2_410_882, now: now),
            file("Icons.zip", .archive, daysAgo: 0, hour: 8, minute: 12, size: 8_224_600, now: now),
            file("README.md", .text, daysAgo: 0, hour: 8, minute: 10, size: 4_128, now: now),
            components,
            exports
        ]
    }

    private static func aeuxFiles(now: Date) -> [DemoNode] {
        [
            file("AEUX_0.8.2.dmg", .archive, daysAgo: 1, hour: 16, minute: 20, size: 64_820_118, now: now),
            file("Release-Notes.md", .text, daysAgo: 1, hour: 16, minute: 16, size: 5_420, now: now),
            file("SHA256SUMS.txt", .text, daysAgo: 1, hour: 16, minute: 14, size: 612, now: now),
            file("aeux-banner.png", .image, daysAgo: 1, hour: 16, minute: 10, size: 1_842_220, now: now)
        ]
    }

    private static func invoiceFiles(now: Date) -> [DemoNode] {
        let clients = ["Northwind", "Acme", "Lumen", "Vertex", "Orbit", "Nimbus", "Quartz", "Halcyon"]
        var out: [DemoNode] = []
        for i in 0..<48 {
            let num = String(format: "%03d", i + 1)
            let client = clients[i % clients.count]
            let size = Int64(96_400 + (i * 31_337) % 920_000)
            out.append(file("Invoice-2026-\(num)-\(client).pdf", .pdf, daysAgo: 1, hour: 14,
                            minute: max(0, 59 - i), size: size, tags: ["Finance"], now: now))
        }
        return out
    }

    private static func liquidityFiles(now: Date) -> [DemoNode] {
        [
            file("Liquidity-Model.xlsx", .spreadsheet, daysAgo: 1, hour: 11, minute: 22, size: 842_110, tags: ["Finance"], now: now),
            file("Board-Summary.pdf", .pdf, daysAgo: 1, hour: 11, minute: 18, size: 1_240_480, tags: ["Finance"], now: now)
        ]
    }

    private static func screenshotFiles(count: Int, daysAgo: Int, now: Date) -> [DemoNode] {
        var out: [DemoNode] = []
        for i in 0..<count {
            let hour = 9 + (i % 9)
            let minute = (i * 6) % 60
            let name = String(format: "Screenshot 2026-12-%02d at %02d.%02d.%02d.png", 10 + (i % 5), hour, minute, (i * 13) % 60)
            out.append(file(name, .image, daysAgo: daysAgo, hour: hour, minute: minute, size: Int64(740_000 + (i * 211_337) % 4_200_000), tags: ["Screenshots"], now: now))
        }
        return out
    }

    // MARK: Documents

    static func makeDocuments(now: Date) -> DemoNode {
        let specs: [(String, Int, [FileKind])] = [
            ("Design Docs", 12, [.pdf, .design, .text]),
            ("Meeting Notes", 15, [.text, .document]),
            ("Contracts", 8, [.pdf, .document]),
            ("Product Roadmaps", 7, [.presentation, .pdf, .spreadsheet]),
            ("Invoices 2025", 24, [.pdf]),
            ("Research", 11, [.pdf, .spreadsheet, .image]),
            ("Tax Returns", 6, [.pdf, .spreadsheet]),
            ("Presentations", 9, [.presentation, .pdf]),
            ("Onboarding", 5, [.document, .text, .pdf]),
            ("Archive", 31, [.pdf, .archive, .document]),
            ("Legal", 14, [.pdf, .document]),
            ("Personal", 4, [.document, .text, .image])
        ]
        let order: [(daysAgo: Int, hour: Int, range: Range<Int>)] = [
            (0, 10, 0..<3), (1, 15, 3..<6), (4, 13, 6..<9), (18, 11, 9..<12)
        ]
        var rows: [DemoNode] = []
        for (daysAgo, hour, range) in order {
            for (offset, idx) in range.enumerated() {
                let (name, count, kinds) = specs[idx]
                rows.append(folder(name, daysAgo: daysAgo, hour: hour - offset * 2,
                                   children: genericFiles(name.replacingOccurrences(of: " ", with: "-"), count: count,
                                                          kinds: kinds, daysAgo: daysAgo, hour: hour - offset, now: now),
                                   now: now))
            }
        }
        return DemoNode(name: "Documents", kind: .folder, createdAt: date(daysAgo: 220, now: now),
                        modifiedAt: date(daysAgo: 0, hour: 10, now: now), children: rows)
    }

    // MARK: Desktop

    static func makeDesktop(now: Date) -> DemoNode {
        let specs: [(String, Int, [FileKind], Int, Int)] = [
            ("Quick Drafts", 5, [.text, .document, .image], 0, 11),
            ("Screenshots", 18, [.image], 0, 10),
            ("Exports", 9, [.image, .video, .archive], 0, 9),
            ("Moodboard", 13, [.image, .design, .pdf], 1, 15),
            ("Client Review", 6, [.pdf, .presentation, .image], 1, 12),
            ("Logos", 8, [.image, .design, .font], 1, 10),
            ("Wallpapers", 22, [.image], 3, 14),
            ("Voice Memos", 7, [.audio], 4, 11),
            ("Video Cuts", 4, [.video], 5, 16),
            ("Old Desktop", 28, [.image, .pdf, .archive], 16, 13)
        ]
        let rows = specs.map { name, count, kinds, daysAgo, hour in
            folder(name, daysAgo: daysAgo, hour: hour,
                   children: genericFiles(name.replacingOccurrences(of: " ", with: "-"), count: count, kinds: kinds,
                                          daysAgo: daysAgo, hour: hour, now: now), now: now)
        }
        return DemoNode(name: "Desktop", kind: .folder, createdAt: date(daysAgo: 190, now: now),
                        modifiedAt: date(daysAgo: 0, hour: 11, now: now), children: rows)
    }

    // MARK: Applications

    static func makeApplications(now: Date) -> DemoNode {
        let apps: [(String, Int, Int, Int64)] = [
            ("Arc", 0, 10, 148_000_000), ("Figma", 0, 9, 214_000_000), ("Raycast", 0, 8, 62_000_000),
            ("Xcode", 1, 15, 3_240_000_000), ("Notion", 1, 12, 188_000_000), ("Slack", 1, 10, 236_000_000),
            ("Linear", 3, 16, 94_000_000), ("Spotify", 4, 13, 312_000_000), ("Things", 5, 11, 42_000_000),
            ("CleanShot X", 12, 14, 68_000_000), ("1Password", 21, 12, 178_000_000), ("Visual Studio Code", 34, 10, 452_000_000)
        ]
        let rows = apps.map { name, daysAgo, hour, size in
            file("\(name).app", .application, daysAgo: daysAgo, hour: hour, minute: 10, size: size, now: now)
        }
        return DemoNode(name: "Applications", kind: .folder, createdAt: date(daysAgo: 300, now: now),
                        modifiedAt: date(daysAgo: 0, hour: 10, now: now), children: rows)
    }

    // MARK: iCloud Drive

    static func makeICloud(now: Date) -> DemoNode {
        let specs: [(String, Int, [FileKind], Int, Int)] = [
            ("Shared with You", 9, [.pdf, .image, .document], 0, 10),
            ("Pages", 12, [.document, .pdf], 0, 9),
            ("Numbers", 6, [.spreadsheet], 0, 8),
            ("Keynote", 4, [.presentation], 1, 16),
            ("Scans", 15, [.pdf, .image], 1, 13),
            ("Ideas", 8, [.text, .image], 1, 11),
            ("Family", 23, [.image, .video], 3, 15),
            ("Travel", 18, [.image, .pdf], 5, 12),
            ("Recipes", 11, [.document, .image], 6, 10),
            ("Backups", 4, [.archive], 24, 14)
        ]
        let rows = specs.map { name, count, kinds, daysAgo, hour in
            folder(name, daysAgo: daysAgo, hour: hour,
                   children: genericFiles(name.replacingOccurrences(of: " ", with: "-"), count: count, kinds: kinds,
                                          daysAgo: daysAgo, hour: hour, now: now), now: now)
        }
        return DemoNode(name: "iCloud Drive", kind: .folder, createdAt: date(daysAgo: 400, now: now),
                        modifiedAt: date(daysAgo: 0, hour: 10, now: now), children: rows)
    }

    // MARK: Home

    static func makeHome(now: Date) -> DemoNode {
        let folders: [(String, Int, [FileKind], Int, Int)] = [
            ("Desktop", 9, [.image, .pdf], 0, 10),
            ("Documents", 12, [.pdf, .document, .text], 0, 9),
            ("Downloads", 9, [.archive, .image, .design], 0, 8),
            ("Projects", 18, [.code, .design, .text], 1, 14),
            ("Pictures", 24, [.image], 3, 12),
            ("Music", 36, [.audio], 5, 11),
            ("Movies", 12, [.video], 9, 16)
        ]
        var children: [DemoNode] = folders.map { name, count, kinds, daysAgo, hour in
            folder(name, daysAgo: daysAgo, hour: hour,
                   children: genericFiles(name, count: count, kinds: kinds, daysAgo: daysAgo, hour: hour, now: now), now: now)
        }
        children.append(file("README.md", .text, daysAgo: 0, hour: 8, minute: 30, size: 3_240, now: now))
        children.append(file(".zshrc", .code, daysAgo: 0, hour: 8, minute: 25, size: 1_872, hidden: true, now: now))
        children.append(file("Notes.md", .text, daysAgo: 1, hour: 18, minute: 10, size: 12_440, now: now))
        return DemoNode(name: "byJWXN", kind: .folder, createdAt: date(daysAgo: 500, now: now),
                        modifiedAt: date(daysAgo: 0, hour: 10, now: now), children: children)
    }
}
