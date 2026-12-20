import SwiftUI
import CoreServices
import UniformTypeIdentifiers

enum GroupMode: String, Codable, CaseIterable {
    case modified = "Date Modified", created = "Date Created", opened = "Last Opened", kind = "Kind", size = "Size", none = "None"
    func sections(_ sorted: [FileItem]) -> [GridSection] {
        let now = Date()
        let sizes = ["Folders", "Under 1 MB", "1–10 MB", "10–100 MB", "100 MB–1 GB", "1 GB or more"]
        let groups = Dictionary(grouping: sorted) { item -> String in
            switch self {
            case .kind: return item.kind.label
            case .none: return ""
            case .size:
                if item.isFolder { return sizes[0] }
                return sizes[1 + [1_000_000,10_000_000,100_000_000,1_000_000_000].filter { item.size >= $0 }.count]
            case .opened:
                guard let date = item.lastOpenedAt else { return "Never Opened" }
                return DateBucket.bucket(for: date, now: now).rawValue
            case .created, .modified:
                return DateBucket.bucket(for: self == .created ? item.createdAt : item.modifiedAt, now: now).rawValue
            }
        }
        let names: [String]
        switch self {
        case .size: names = sizes
        case .none, .kind: names = groups.keys.sorted()
        default: names = DateBucket.allCases.map(\.rawValue) + ["Never Opened"]
        }
        return names.compactMap { name in groups[name].map { GridSection(title: name, items: $0) } }
    }
}

struct ViewOptions: Codable, Equatable {
    var group = GroupMode.modified
    var iconSize: Double = 72
    var spacing: Double = 0
    var textSize: Double = 13
    var showKind = true
    var showDate = true
    var showSize = true
    var foldersFirst = false
    var freeIcons: Bool?
    var snapIcons: Bool?
    var background: String?
    var backgroundImage: String?
    var columnOrder: [DetailColumn]?
    var extraColumns: [DetailColumn]?
    var columnWidths: [String: Double]?
    var mode: String?
    var sort: String?
    var ascending: Bool?
    var desktopStacks: Bool?
}

extension AppState {
    func rememberView(reset: Bool = false) {
        guard let key = folderViewKey else { return }
        var values = UserDefaults.standard.dictionary(forKey: "uf.folderViews") as? [String:Data] ?? [:]
        var copy = layout
        copy.mode = viewMode.rawValue
        copy.sort = sortField.rawValue
        copy.ascending = sortAscending
        values[key] = reset ? nil : try? JSONEncoder().encode(copy)
        UserDefaults.standard.set(values, forKey: "uf.folderViews")
        if reset { layout = ViewOptions() }
        refreshDerived()
        if layout.group == .opened { readOpenedDates() }
    }

    func restoreView() {
        let key = folderViewKey
        guard key != layoutPath else { return }
        layoutPath = key
        let values = UserDefaults.standard.dictionary(forKey: "uf.folderViews") as? [String:Data]
        let stored = key.flatMap {values?[$0]}.flatMap {try? JSONDecoder().decode(ViewOptions.self, from: $0)}
        let defaults = UserDefaults.standard.data(forKey: "uf.defaultLayout").flatMap { try? JSONDecoder().decode(ViewOptions.self, from: $0) }
        let resolved = stored ?? defaults
        layout = resolved ?? ViewOptions()
        if let mode = resolved?.mode.flatMap(ViewMode.init(rawValue:)) { viewMode = mode }
        if let sort = resolved?.sort.flatMap(SortField.init(rawValue:)) { sortField = sort }
        if let ascending = resolved?.ascending { sortAscending = ascending }
    }

    func readOpenedDates() {
        guard mode == .live,
              layout.group == .opened || layout.columns.contains(.opened) ||
              (isSearchActive && rules.dateField == .opened && rules.days > 0) else { return }
        let urls = items.compactMap(\.url)
        let root = liveURL
        Task { [weak self] in
            let dates = await Task.detached(priority: .utility) {
                var dates = [URL:Date]()
                for url in urls {
                    if let metadata = MDItemCreateWithURL(nil, url as CFURL) {
                        dates[url] = MDItemCopyAttribute(metadata, kMDItemLastUsedDate) as? Date
                    }
                }
                return dates
            }.value
            guard let self, root == self.liveURL else { return }
            self.items = self.items.map { item in
                var copy = item
                if let url = item.url { copy.lastOpenedAt = dates[url] }
                return copy
            }
            self.refreshDerived()
        }
    }

    func expand(_ item: FileItem) {
        if expanded[item.id] != nil {
            expanded[item.id] = nil
            refreshDerived()
            selection.formIntersection(Set(flatSortedItems.map(\.id)))
            return
        }
        if let id = item.demoNodeID, let root = demoRoots[currentLocation], let node = DemoTree.find(id, in: root) {
            expanded[item.id] = DemoTree.items(from: node.children)
            refreshDerived()
        } else if let url = item.url {
            let hidden = showHiddenFiles
            Task {
                do {
                    let children = try await Task.detached(priority: .userInitiated) {
                        try FileSystemService.list(directory: url, includeHidden: hidden)
                    }.value
                    guard flatSortedItems.contains(where: {$0.id == item.id}) else { return }
                    expanded[item.id] = children
                    refreshDerived()
                } catch { showToast(error.localizedDescription, symbol: "exclamationmark.triangle") }
            }
        }
    }

    func outline(_ sorted: [FileItem]) -> [FileItem] {
        var result = [FileItem]()
        var levels = [String:Int]()
        func append(_ rows: [FileItem], depth: Int) {
            for row in rows where levels[row.id] == nil {
                result.append(row)
                levels[row.id] = depth
                if let children = expanded[row.id] { append(sortItems(children), depth: depth + 1) }
            }
        }
        append(sorted, depth: 0)
        listDepth = levels
        return result
    }
}

struct ViewOptionsPanel: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("View Options", systemImage: "slider.horizontal.3").font(.title3.bold())
            Picker("Group icons by", selection: $state.layout.group) {
                ForEach(GroupMode.allCases, id:\.self) { Text($0.rawValue).tag($0) }
            }
            Toggle("Keep folders on top", isOn: $state.layout.foldersFirst)
            Toggle("Allow free icon positioning", isOn: Binding(get: { state.layout.freeIcons == true }, set: { state.layout.freeIcons = $0 }))
            Toggle("Snap icons to grid", isOn: Binding(get: { state.layout.snapIcons == true }, set: { state.layout.snapIcons = $0 }))
            if state.currentBrowsingURL?.standardizedFileURL == FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.standardizedFileURL {
                Toggle("Use Desktop Stacks", isOn: Binding(get: { state.layout.desktopStacks == true }, set: { state.layout.desktopStacks = $0 }))
            }
            Button("Clean Up Icons") { state.cleanUpIcons() }
            Picker("Background", selection: Binding(get: { state.layout.background ?? "Glass" }, set: { state.layout.background = $0 })) {
                ForEach(["Glass", "Slate", "Midnight", "Charcoal", "Forest"], id: \.self) { Text($0).tag($0) }
            }
            HStack {
                Button("Choose Background Image…") {
                    let panel = NSOpenPanel()
                    if let type = UTType(filenameExtension: "png") { panel.allowedContentTypes = [.image, type] }
                    if panel.runModal() == .OK { state.layout.backgroundImage = panel.url?.path }
                }
                Button("Remove Image") { state.layout.backgroundImage = nil }
                    .disabled(state.layout.backgroundImage == nil)
            }
            Divider()
            row("Icon size", $state.layout.iconSize, 48...112, 8)
            row("Grid spacing", $state.layout.spacing, 0...40, 4)
            row("Text size", $state.layout.textSize, 11...16, 1)
            Divider()
            Text("List columns").font(.headline)
            HStack {
                Toggle("Modified", isOn: $state.layout.showDate)
                Toggle("Size", isOn: $state.layout.showSize)
                Toggle("Kind", isOn: $state.layout.showKind)
            }
            ForEach(DetailColumn.allCases.filter { ![.modified, .size, .kind].contains($0) }) { column in
                Toggle(column.rawValue, isOn: Binding(get: { state.layout.extraColumns?.contains(column) == true }, set: { enabled in
                    var values = Set(state.layout.extraColumns ?? [])
                    if enabled { values.insert(column) } else { values.remove(column) }
                    state.layout.extraColumns = Array(values)
                }))
            }
            HStack {
                Button("Use as Defaults") {
                    var defaults = state.layout
                    defaults.mode = state.viewMode.rawValue
                    defaults.sort = state.sortField.rawValue
                    defaults.ascending = state.sortAscending
                    if let data = try? JSONEncoder().encode(defaults) {
                        UserDefaults.standard.set(data, forKey: "uf.defaultLayout")
                        state.showToast("Saved default view options")
                    }
                }
                Button("Reset") { state.rememberView(reset: true); dismiss() }
                Spacer()
                Button("Done") { state.rememberView(); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .onChange(of: state.layout) { _, _ in
            state.refreshDerived()
            state.readOpenedDates()
        }
        .padding(22).frame(width: 340)
    }
    private func row(_ title: String, _ value: Binding<Double>, _ limits: ClosedRange<Double>, _ step: Double) -> some View {
        HStack {
            Text(title).frame(width: 90, alignment: .leading)
            Slider(value: value, in: limits, step: step)
            Text("\(Int(value.wrappedValue))").monospacedDigit().foregroundStyle(.secondary).frame(width: 30)
        }
    }
}

enum DetailColumn: String, Codable, CaseIterable, Identifiable {
    case modified = "Date Modified", size = "Size", kind = "Kind", created = "Date Created", added = "Date Added", opened = "Last Opened", tags = "Tags"
    var id: String { rawValue }
    var width: Double {
        switch self {
        case .size: return 84
        case .kind: return 128
        case .tags: return 110
        default: return 154
        }
    }
    func text(_ item: FileItem) -> String {
        switch self {
        case .modified: return DisplayFormat.listDate(item.modifiedAt)
        case .created: return DisplayFormat.listDate(item.createdAt)
        case .added:
            if let url = item.url, let date = (try? url.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate {
                return DisplayFormat.listDate(date)
            }
            return "—"
        case .opened: return item.lastOpenedAt.map(DisplayFormat.listDate) ?? "—"
        case .size: return item.isFolder ? "—" : DisplayFormat.bytes(item.size)
        case .kind: return item.kindText
        case .tags: return item.tags.joined(separator: ", ")
        }
    }
}

extension ViewOptions {
    var columns: [DetailColumn] {
        let order = columnOrder ?? DetailColumn.allCases
        return order.filter {
            switch $0 {
            case .modified: return showDate
            case .size: return showSize
            case .kind: return showKind
            default: return extraColumns?.contains($0) == true
            }
        }
    }
    func width(for column: DetailColumn) -> CGFloat { CGFloat(columnWidths?[column.rawValue] ?? column.width) }
}

extension DetailColumn {
    var sortField: SortField? {
        switch self {
        case .modified: return .dateModified
        case .size: return .size
        case .kind: return .kind
        default: return nil
        }
    }
}

struct ColumnResizeHandle: View {
    let width: CGFloat
    let update: (CGFloat) -> Void
    @State private var start: CGFloat?
    var body: some View {
        Rectangle().fill(.white.opacity(0.15))
            .frame(width: 1, height: 18)
            .frame(width: 8, height: 30)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if start == nil { start = width }
                    update(min(360, max(64, (start ?? width) + value.translation.width)))
                }.onEnded { _ in start = nil })
            .help("Drag to resize column")
    }
}

struct FolderBackdrop: View {
    let options: ViewOptions
    @State private var image: NSImage?
    private var tint: Color {
        switch options.background {
        case "Slate": return Color(red: 0.19, green: 0.24, blue: 0.31)
        case "Midnight": return Color(red: 0.08, green: 0.11, blue: 0.21)
        case "Charcoal": return Color(white: 0.12)
        case "Forest": return Color(red: 0.10, green: 0.22, blue: 0.18)
        default: return .clear
        }
    }
    var body: some View {
        GeometryReader { geo in
            ZStack {
                tint
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                }
            }
        }
        .task(id: options.backgroundImage) {
            if let path = options.backgroundImage { image = NSImage(contentsOfFile: path) }
            else { image = nil }
        }
    }
}
