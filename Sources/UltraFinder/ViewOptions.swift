import SwiftUI
import CoreServices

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
    var mode: String?
    var sort: String?
    var ascending: Bool?
}

extension AppState {
    func rememberView(reset: Bool = false) {
        guard let key = currentBrowsingURL?.path else { return }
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
        let key = currentBrowsingURL?.path
        guard key != layoutPath else { return }
        layoutPath = key
        let values = UserDefaults.standard.dictionary(forKey: "uf.folderViews") as? [String:Data]
        let stored = key.flatMap {values?[$0]}.flatMap {try? JSONDecoder().decode(ViewOptions.self, from: $0)}
        layout = stored ?? ViewOptions()
        if let mode = stored?.mode.flatMap(ViewMode.init(rawValue:)) { viewMode = mode }
        if let sort = stored?.sort.flatMap(SortField.init(rawValue:)) { sortField = sort }
        if let ascending = stored?.ascending { sortAscending = ascending }
    }

    func readOpenedDates() {
        guard mode == .live, layout.group == .opened || (isSearchActive && rules.dateField == .opened && rules.days > 0) else { return }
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
            HStack {
                Button("Reset") { state.rememberView(reset: true); dismiss() }
                Spacer()
                Button("Done") { state.rememberView(); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .onChange(of: state.layout) { _,_ in state.refreshDerived() }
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
