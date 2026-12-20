import SwiftUI
import CoreServices
import AppKit
import Combine
import CryptoKit

struct GridSection: Identifiable {
    let title: String
    var items: [FileItem]
    var id: String { title }
}

struct Breadcrumb: Identifiable, Hashable {
    let id: String
    let title: String
    let demoNodeID: UUID?
    let url: URL?
    let isRoot: Bool
}

struct BrowserTab: Codable, Identifiable {
    let id: UUID
    var entry: HistoryEntry
    var history: [HistoryEntry]
    var historyIndex: Int
    var search: FolderSearch?
    var view: ViewMode?
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    // MARK: Navigation state
    @Published var mode: DataMode
    @Published var currentLocation: SidebarLocation = .downloads
    @Published var demoRoots: [SidebarLocation: DemoNode]
    @Published var demoFolderID: UUID?
    @Published var liveURL: URL?
    @Published var displayTitle: String = "Downloads"
    @Published var items: [FileItem] = []
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var history: [HistoryEntry] = []
    @Published var historyIndex: Int = -1
    @Published var tabs: [BrowserTab] = []
    @Published var activeTabID: UUID?
    @Published var pinnedFolderPaths: [String] = UserDefaults.standard.stringArray(forKey: "uf.pinnedFolders") ?? [] {
        didSet { UserDefaults.standard.set(pinnedFolderPaths, forKey: "uf.pinnedFolders") }
    }

    // MARK: View options
    @Published var layout = ViewOptions()
    var layoutPath: String?
    var expanded = [String:[FileItem]]()
    var listDepth = [String:Int]()
    @Published var showViewOptions = false
    @Published var inlineRenameID: String?
    @Published var itemEditor: ItemEditor?
    @Published var viewMode: ViewMode
    @Published var sortField: SortField
    @Published var sortAscending: Bool
    @Published var showHiddenFiles: Bool
    @Published var showCounts: Bool
    @Published var showInspector: Bool = false
    @Published var showStatusBar = UserDefaults.standard.object(forKey: "uf.statusBar") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showStatusBar, forKey: "uf.statusBar") }
    }
    @Published var showPathBar = UserDefaults.standard.object(forKey: "uf.pathBar") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showPathBar, forKey: "uf.pathBar") }
    }
    @Published var showExtensions = UserDefaults.standard.object(forKey: "uf.showExtensions") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showExtensions, forKey: "uf.showExtensions") }
    }
    @Published var warnOnExtensionChange = UserDefaults.standard.object(forKey: "uf.warnExtension") as? Bool ?? true {
        didSet { UserDefaults.standard.set(warnOnExtensionChange, forKey: "uf.warnExtension") }
    }
    var bottomBarVisible: Bool { showStatusBar || showPathBar }
    /// Column count of the icon grid for the current pane width; kept in sync
    /// by the grid so keyboard navigation jumps rows correctly.
    @Published var gridColumnCount: Int = 4
    @Published var positionsRevision = 0
    @Published var openDesktopStacks = Set<String>()

    // MARK: Search
    @Published var searchText: String = ""
    @Published var isSearchActive: Bool = false
    @Published var searchScope: SearchScope
    @Published var deepSearchResults: [FileItem] = []
    @Published var isDeepSearching: Bool = false
    @Published var searchFocusToken = UUID()
    @Published var searchKind: FileKind? = nil
    @Published var rules = SearchRules()
    @Published var recents = false
    @Published var nativeSearch: NativeSmartFolder?
    @Published var searchLabel = ""
    @Published var savedSearches = (try? JSONDecoder().decode([FolderSearch].self, from: UserDefaults.standard.data(forKey: "uf.smart") ?? Data())) ?? [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(savedSearches), forKey: "uf.smart") }
    }
    let indexedFiles = IndexedFiles()
    var hasQuery: Bool { !effectiveQuery.isEmpty || searchKind != nil || rules.hasFilter || recents || nativeSearch != nil }
    private var deepSearchTask: Task<Void, Never>?

    // MARK: Selection & overlays
    @Published var selection: Set<String> = []
    @Published var lastSelectedID: String?
    @Published var scrollTarget: String?
    @Published var collapsedGroups = Set<String>()
    var typePrefix = ""
    var lastTypeDate = Date.distantPast
    @Published var quickLook: QuickLookPayload?
    @Published var batchRename: [URL]?
    let transfers = TransferQueue()
    @Published var fileHistory = [UndoRecord]()
    @Published var redoHistory = [RedoRecord]()
    @Published var showSidebar = true
    @Published var activeSheet: ActiveSheet?
    @Published var showCommandPalette: Bool = false
    @Published var toast: ToastMessage?
    @Published var clipboard: ClipboardPayload?
    @Published var inspectorHashes: [String: String] = [:]
    @Published var hashingIDs: Set<String> = []

    // MARK: Private
    let homeURL: URL = FileManager.default.homeDirectoryForCurrentUser
    static let sessionSource = FileDragSource()
    var springTask: Task<Void, Never>?
    var springWatchTask: Task<Void, Never>?
    var springTarget: URL?
    var springOrigin: URL?
    var fileDragSource: FileDragSource { Self.sessionSource }
    @Published var customTags = UserDefaults.standard.stringArray(forKey: "uf.tags") ?? [String]() {
        didSet { UserDefaults.standard.set(customTags, forKey: "uf.tags") }
    }
    var sidebarTags: [String] {
        let hidden = Set(UserDefaults.standard.stringArray(forKey: "uf.renamedTags") ?? [])
        let colors = ["Red","Orange","Yellow","Green","Blue","Purple","Gray"].filter { !hidden.contains($0) }
        return colors + Set(customTags + items.flatMap(\.tags)).subtracting(colors).sorted()
    }
    func syncLibrary() {
        pinnedFolderPaths = defaults.stringArray(forKey: "uf.pinnedFolders") ?? []
        customTags = defaults.stringArray(forKey: "uf.tags") ?? []
        savedSearches = (try? JSONDecoder().decode([FolderSearch].self, from: defaults.data(forKey: "uf.smart") ?? Data())) ?? []
    }
    func stopBrowsing() {
        deepSearchTask?.cancel()
        indexedFiles.stop()
        liveMonitor.stop()
        liveRefreshTask?.cancel()
        springTask?.cancel()
        springWatchTask?.cancel()
        springTask = nil
        springWatchTask = nil
        springTarget = nil
        springOrigin = nil
        loadGeneration += 1
    }
    private let liveMonitor = LiveFolderMonitor()
    private var liveRefreshTask: Task<Void, Never>?
    private(set) var loadGeneration = 0
    private var toastTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard
    var pendingSelectName: String?
    /// Suppresses the watcher's follow-up refresh for a self-induced change
    /// that has already been patched into the visible list.
    private var suppressLiveRefreshUntil = Date.distantPast

    var homeDisplayName: String {
        FileManager.default.homeDirectoryForCurrentUser.lastPathComponent
    }

    // MARK: Init

    init(arguments: [String] = CommandLine.arguments) {
        let d = UserDefaults.standard
        func argValue(_ prefix: String) -> String? {
            arguments.first(where: { $0.hasPrefix(prefix) })?.dropFirst(prefix.count).description
        }
        let persistedMode = d.string(forKey: "uf.mode").flatMap(DataMode.init(rawValue:)) ?? .demo
        var startMode = persistedMode
        if arguments.contains("--live") { startMode = .live }
        if arguments.contains("--demo") { startMode = .demo }
        mode = startMode
        viewMode = (argValue("--view=").flatMap(ViewMode.init(rawValue:))
                    ?? d.string(forKey: "uf.viewMode").flatMap(ViewMode.init(rawValue:)) ?? .grid)
        sortField = d.string(forKey: "uf.sortField").flatMap(SortField.init(rawValue:)) ?? .dateModified
        sortAscending = d.object(forKey: "uf.sortAscending") as? Bool ?? false
        showHiddenFiles = d.bool(forKey: "uf.showHidden")
        showCounts = d.object(forKey: "uf.showCounts") as? Bool ?? true
        searchScope = d.string(forKey: "uf.searchScope").flatMap(SearchScope.init(rawValue:)) ?? .folder
        demoRoots = DemoLibrary.makeRoots()
        if startMode == .demo && searchScope == .mac { searchScope = .folder }
        showInspector = arguments.contains("--inspector")
        if arguments.contains("--hidden") { showHiddenFiles = true }

        if let path = argValue("--open-live=") {
            mode = .live
            liveURL = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
            currentLocation = SidebarLocation.matching(url: liveURL!, home: homeURL) ?? .home
        }
        if mode == .live, liveURL == nil, !arguments.contains(where: { $0.hasPrefix("--open-") }),
           let path = d.string(forKey: "uf.startupFolder") {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
                liveURL = URL(fileURLWithPath: path, isDirectory: true)
                currentLocation = SidebarLocation.matching(url: liveURL!, home: homeURL) ?? .home
            }
        }
        if mode == .live, liveURL == nil {
            currentLocation = .home
        }
        bootstrapNavigation()
        if let folder = argValue("--open-demo=") { openDemoFolder(named: folder, recordHistory: true) }
        if let name = argValue("--select=") { pendingSelectName = name; selectByName(name) }
        if let text = argValue("--spotlight=") {
            openSearch(FolderSearch(name: "", text: text))
        }
        if let text = argValue("--search=") {
            isSearchActive = true
            if text.hasPrefix("deep:") { searchScope = .deep; setSearchText(String(text.dropFirst(5))) }
            else { setSearchText(text) }
            searchFocusToken = UUID()
        }
        if arguments.contains("--palette") { showCommandPalette = true }
        if arguments.contains("--quicklook"), let item = items.first(where: { $0.kind == .folder }) ?? items.first {
            quickLook = QuickLookPayload(item: item)
        }
        if let sheet = argValue("--sheet=") {
            switch sheet {
            case "settings": activeSheet = .settings
            case "shortcuts": activeSheet = .shortcuts
            case "keyboard": activeSheet = .keyboardCustomization
            case "gotofolder": activeSheet = .goToFolder
            case "newfolder": activeSheet = .newFolder
            default: break
            }
        }
        // An explicit launch view must win over a folder's stored view; this
        // also keeps `--view=` deterministic for capture and self-test runs.
        if let requested = argValue("--view=").flatMap(ViewMode.init(rawValue:)), requested != viewMode {
            viewMode = requested
            refreshDerived()
        }
    }

    private func bootstrapNavigation() {
        liveURL = liveURL ?? currentLocation.liveURL(home: homeURL)
        demoFolderID = nil
        history = []
        historyIndex = -1
        loadCurrent()
        pushHistory()
        let tab = BrowserTab(id: UUID(), entry: makeCurrentEntry(), history: history, historyIndex: historyIndex)
        tabs = [tab]
        activeTabID = tab.id
    }

    // MARK: Persistence helpers

    private func persist() {
        defaults.set(mode.rawValue, forKey: "uf.mode")
        defaults.set(viewMode.rawValue, forKey: "uf.viewMode")
        defaults.set(sortField.rawValue, forKey: "uf.sortField")
        defaults.set(sortAscending, forKey: "uf.sortAscending")
        defaults.set(showHiddenFiles, forKey: "uf.showHidden")
        defaults.set(showCounts, forKey: "uf.showCounts")
        defaults.set(searchScope.rawValue, forKey: "uf.searchScope")
    }

    // MARK: Derived content (cached)
    //
    // Filtering/sorting/grouping 400+ live items with locale-aware comparators
    // costs milliseconds per pass, and views used to recompute it several
    // times per render — so a mere selection change (which publishes) visibly
    // stuttered. These are now computed once in `refreshDerived()` whenever
    // their inputs change (items/search/sort/hidden/deep results), and are
    // plain stored values for views to read during selection/hover renders.

    @Published private(set) var filteredItems: [FileItem] = []
    @Published private(set) var groupedSections: [GridSection] = []
    @Published private(set) var flatSortedItems: [FileItem] = []
    @Published private(set) var breadcrumbs: [Breadcrumb] = []
    /// "12 GB available" style suffix, resolved once per folder load instead
    /// of a volume resource-value lookup on every status-bar render.
    @Published private(set) var cachedVolumeSummary: String?

    private var itemByID: [String: FileItem] = [:]
    private var gridRank: [String: Int] = [:]
    private var flatRank: [String: Int] = [:]

    private var effectiveQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isDeepSearchResult: Bool {
        isSearchActive && hasQuery && searchScope != .folder
    }

    var sourceItems: [FileItem] {
        isDeepSearchResult ? deepSearchResults : items
    }

    private func computeFilteredItems() -> [FileItem] {
        var list = sourceItems
        if !showHiddenFiles { list = list.filter { !$0.isHidden } }
        if isSearchActive && rules.hasFilter { list = list.filter { rules.matches($0) } }
        if isSearchActive, let searchKind { list = list.filter { $0.kind == searchKind } }
        // Native results may have matched file contents rather than the name;
        // do not discard them with a name-only local pass.
        let contentMatchedNative = nativeSearch != nil && rules.contents
        if !effectiveQuery.isEmpty && (!isDeepSearchResult || nativeSearch != nil) && !contentMatchedNative {
            let q = effectiveQuery
            list = list.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.kind.label.localizedCaseInsensitiveContains(q) }
        }
        return list
    }

    /// Rebuilds every cached derived collection. Call after any change to
    /// items, search text/scope, hidden-files flag, sort order, current
    /// location/mode, or deep-search results. Selection changes do not call
    /// this — selecting stays a cheap publish + cell-level redraw.
    func refreshDerived() {
        let filtered = computeFilteredItems()
        filteredItems = filtered
        let sorted = recents ? filtered : sortItems(filtered)
        flatSortedItems = viewMode == .list && !isSearchActive && !expanded.isEmpty ? outline(sorted) : sorted
        if expanded.isEmpty || isSearchActive { listDepth = [:] }
        groupedSections = recents ? [GridSection(title: "Recents", items: sorted)] : layout.group.sections(sorted)
        itemByID = Dictionary(flatSortedItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        flatRank = Dictionary(flatSortedItems.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: min)
        gridRank = Dictionary(groupedSections.flatMap { $0.items }.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: min)
        breadcrumbs = computeBreadcrumbs()

        if mode == .live, !currentLocation.isVirtual, let url = liveURL,
           let info = FileSystemService.volumeInfo(for: url) {
            cachedVolumeSummary = ByteCountFormatter.string(fromByteCount: info.free, countStyle: .file) + " available"
        } else {
            cachedVolumeSummary = nil
        }
    }

    func compare(_ a: FileItem, _ b: FileItem) -> ComparisonResult {
        let primary: ComparisonResult
        switch sortField {
        case .name:
            primary = a.name.localizedStandardCompare(b.name)
        case .dateModified:
            primary = a.modifiedAt == b.modifiedAt ? .orderedSame : (a.modifiedAt < b.modifiedAt ? .orderedAscending : .orderedDescending)
        case .size:
            primary = a.size == b.size ? .orderedSame : (a.size < b.size ? .orderedAscending : .orderedDescending)
        case .kind:
            primary = a.kind.label.localizedStandardCompare(b.kind.label)
        }
        if primary == .orderedSame {
            let tie = a.name.localizedStandardCompare(b.name)
            return tie == .orderedSame ? a.id.compare(b.id) : tie
        }
        if sortAscending { return primary }
        return primary == .orderedAscending ? .orderedDescending : .orderedAscending
    }

    func sortItems(_ list: [FileItem]) -> [FileItem] {
        list.sorted {
            if layout.foldersFirst && $0.isFolder != $1.isFolder { return $0.isFolder }
            return compare($0, $1) == .orderedAscending
        }
    }

    var desktopStacksActive: Bool {
        guard mode == .live, layout.desktopStacks == true,
              let liveURL else { return false }
        return liveURL.standardizedFileURL ==
            FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.standardizedFileURL
    }

    /// Sections exactly as the icon view renders them, including Desktop
    /// Stacks. Keyboard navigation and Quick Look stepping use this too, so
    /// they never traverse items in a closed stack.
    var displaySections: [GridSection] {
        if viewMode == .grid, desktopStacksActive {
            return GroupMode.kind.sections(flatSortedItems)
        }
        return groupedSections
    }

    /// Order used for keyboard navigation and cmd-click range selection.
    var orderedItems: [FileItem] {
        guard viewMode == .grid else { return flatSortedItems }
        if layout.freeIcons == true { return flatSortedItems }
        if desktopStacksActive {
            return displaySections.filter { openDesktopStacks.contains($0.title) }.flatMap(\.items)
        }
        return groupedSections.filter { !collapsedGroups.contains($0.title) }.flatMap(\.items)
    }

    var selectedItems: [FileItem] {
        guard !selection.isEmpty else { return [] }
        let ranks = viewMode == .grid ? gridRank : flatRank
        let selected = selection.compactMap { itemByID[$0] }
        if !selected.isEmpty {
            return selected.sorted { (ranks[$0.id] ?? Int.max) < (ranks[$1.id] ?? Int.max) }
        }
        // Selection can briefly outlive a reload or a filter change.
        return items.filter { selection.contains($0.id) }
    }

    var primarySelectedItem: FileItem? {
        selectedItems.first
    }

    var statusSummary: String {
        let count = filteredItems.count
        let itemWord = count == 1 ? "item" : "items"
        if !selection.isEmpty {
            let sel = selectedItems
            let size = sel.reduce(Int64(0)) { $0 + $1.size }
            let sizeText = size > 0 && sel.contains(where: { !$0.isFolder }) ? " · " + ByteCountFormatter.string(fromByteCount: size, countStyle: .file) : ""
            return "\(sel.count) of \(count) \(itemWord) selected\(sizeText)"
        }
        var text = "\(count) \(itemWord)"
        if isDeepSearchResult && count >= 1000 { text = "First 1,000 matches" }
        if isDeepSearchResult && isDeepSearching { text = "Searching…" }
        if let cachedVolumeSummary {
            text += " · \(cachedVolumeSummary)"
        }
        return text
    }

    /// Current folder URL for live browsing, or nil in demo/virtual locations.
    var currentBrowsingURL: URL? {
        guard mode == .live, !currentLocation.isVirtual else { return nil }
        return liveURL
    }

    /// Stable key for per-folder views, icon positions and column layouts.
    /// Demo node IDs are regenerated each launch, so derive the key from the
    /// demo path names instead.
    var folderViewKey: String? {
        if let url = currentBrowsingURL { return url.path }
        guard mode == .demo, !currentLocation.isVirtual else { return nil }
        var names = [currentLocation.rawValue]
        if let root = demoRoots[currentLocation] {
            let folder = demoFolderID.flatMap { DemoTree.find($0, in: root) } ?? root
            names.append(contentsOf: DemoTree.path(to: folder.id, in: root).map(\.name))
        }
        return "demo:" + names.joined(separator: "/")
    }

    // MARK: Breadcrumbs

    private func computeBreadcrumbs() -> [Breadcrumb] {
        if currentLocation.isVirtual {
            return [Breadcrumb(id: "virtual-\(currentLocation.rawValue)", title: displayTitle, demoNodeID: nil, url: nil, isRoot: true)]
        }
        if mode == .demo {
            guard let root = demoRoots[currentLocation] else { return [] }
            let folder = demoFolderID.flatMap { DemoTree.find($0, in: root) } ?? root
            let chain = DemoTree.path(to: folder.id, in: root)
            return chain.enumerated().map { index, node in
                Breadcrumb(id: "demo-\(node.id.uuidString)", title: node.name, demoNodeID: node.id,
                           url: nil, isRoot: index == 0)
            }
        }
        guard let url = liveURL else { return [] }
        let standardized = url.standardizedFileURL
        var result: [Breadcrumb] = []
        if let rootLoc = currentLocation.liveURL(home: homeURL), rootLoc.standardizedFileURL.path == standardized.path {
            let title = currentLocation.title(mode: .live, homeName: homeDisplayName)
            return [Breadcrumb(id: "live-root", title: title, demoNodeID: nil, url: standardized, isRoot: true)]
        }
        // Build chain relative to the sidebar root when possible, otherwise relative to home.
        let base: URL
        if let rootLoc = currentLocation.liveURL(home: homeURL),
           standardized.path.hasPrefix(rootLoc.standardizedFileURL.path + "/") {
            base = rootLoc.standardizedFileURL
        } else if standardized.path.hasPrefix(homeURL.standardizedFileURL.path) {
            base = homeURL.standardizedFileURL
        } else {
            base = URL(fileURLWithPath: "/")
        }
        var isFirst = true
        if base.path != "/" {
            let baseTitle = base.path == homeURL.standardizedFileURL.path
                ? homeDisplayName
                : (SidebarLocation.matching(url: base, home: homeURL)?.title(mode: .live, homeName: homeDisplayName) ?? base.lastPathComponent)
            result.append(Breadcrumb(id: "live-\(base.path)", title: baseTitle, demoNodeID: nil, url: base, isRoot: true))
            isFirst = false
        }
        let rel = String(standardized.path.dropFirst(base.path == "/" ? 1 : base.path.count))
            .split(separator: "/").map(String.init)
        var accum = base
        for (i, comp) in rel.enumerated() {
            accum.appendPathComponent(comp)
            result.append(Breadcrumb(id: "live-\(accum.path)", title: comp, demoNodeID: nil, url: accum, isRoot: i == 0 && isFirst))
        }
        return result
    }

    // MARK: Toast

    func showToast(_ text: String, symbol: String = "checkmark.circle.fill", undo: (() -> Void)? = nil) {
        let message = ToastMessage(text: text, symbol: symbol, undo: undo)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            toast = message
        }
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: undo == nil ? 2_400_000_000 : 5_500_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if self?.toast?.id == message.id {
                    withAnimation(.easeOut(duration: 0.2)) { self?.toast = nil }
                }
            }
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) { toast = nil }
    }

    func performUndoFromToast() {
        let action = toast?.undo
        dismissToast()
        action?()
    }

    // MARK: Loading

    func loadCurrent() {
        expanded = [:]
        collapsedGroups.removeAll()
        restoreView()
        liveMonitor.stop()
        liveRefreshTask?.cancel()
        liveRefreshTask = nil
        loadGeneration += 1
        let generation = loadGeneration
        loadError = nil
        if quickLook != nil { quickLook = nil }

        if currentLocation.isVirtual {
            items = []
            displayTitle = currentLocation.title(mode: mode, homeName: homeDisplayName)
            isLoading = false
            deepSearchResults = []
            selection = []
            refreshDerived()
            return
        }

        switch mode {
        case .demo:
            guard let root = demoRoots[currentLocation] else {
                items = []
                displayTitle = currentLocation.title(mode: mode, homeName: homeDisplayName)
                isLoading = false
                refreshDerived()
                return
            }
            if demoFolderID != nil && DemoTree.find(demoFolderID!, in: root) == nil { demoFolderID = nil }
            let effectiveFolder = demoFolderID.flatMap { DemoTree.find($0, in: root) } ?? root
            displayTitle = effectiveFolder.name
            items = DemoTree.items(from: effectiveFolder.children)
            isLoading = false
            pruneSelection()
            refreshDerived()
            if let name = pendingSelectName { pendingSelectName = nil; selectByName(name) }
            if isDeepSearchResult { runDeepSearch() }

        case .live:
            guard let url = liveURL else {
                items = []
                displayTitle = currentLocation.title(mode: mode, homeName: homeDisplayName)
                isLoading = false
                refreshDerived()
                return
            }
            let folderName = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
            displayTitle = inTrash ? "Trash" : folderName
            isLoading = true
            items = []
            selection = []
            lastSelectedID = nil
            deepSearchResults = []
            refreshDerived()
            let includeHidden = showHiddenFiles
            let gen = generation
            Task { [weak self] in
                let result: Result<[FileItem], Error> = await Task.detached(priority: .userInitiated) {
                    Result { try FileSystemService.list(directory: url, includeHidden: includeHidden, countFolders: false) }
                }.value
                guard let self, self.loadGeneration == gen, self.mode == .live else { return }
                self.isLoading = false
                switch result {
                case .success(let list):
                    self.items = list
                    self.readOpenedDates()
                    let title = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
                    self.displayTitle = self.inTrash ? "Trash" : title
                    self.pruneSelection()
                    self.refreshDerived()
                    self.populateFolderCounts(url: url, generation: gen)
                    if let name = self.pendingSelectName { self.pendingSelectName = nil; self.selectByName(name) }
                    if self.isDeepSearchResult { self.runDeepSearch() }
                    self.liveMonitor.start(url: url) { [weak self] in
                        self?.scheduleLiveRefresh(url: url, generation: gen)
                    }
                case .failure(let error):
                    self.items = []
                    self.refreshDerived()
                    let nsError = error as NSError
                    if self.currentLocation == .icloud && !FileManager.default.fileExists(atPath: url.path) {
                        self.loadError = "iCloud Drive isn’t set up on this Mac."
                    } else if nsError.domain == NSCocoaErrorDomain && (nsError.code == 257 || nsError.code == 260) {
                        self.loadError = "UltraFinder doesn’t have permission to view “\(self.displayTitle)”."
                    } else {
                        self.loadError = error.localizedDescription
                    }
                }
            }
        }
    }

    private func scheduleLiveRefresh(url: URL, generation: Int) {
        guard mode == .live, liveURL == url, loadGeneration == generation,
              !isLoading, liveRefreshTask == nil,
              Date() >= suppressLiveRefreshUntil else { return }
        let includeHidden = showHiddenFiles
        let openRows = viewMode == .list ? flatSortedItems.filter { expanded[$0.id] != nil } : []
        liveRefreshTask = Task { [weak self] in
            // Coalesce bursts from Finder and file copy operations.
            do { try await Task.sleep(nanoseconds: 200_000_000) }
            catch { return }
            let (result, children) = await Task.detached(priority: .utility) {
                var children = [String:[FileItem]]()
                for item in openRows {
                    if let folder = item.url {
                        children[item.id] = try? FileSystemService.list(directory: folder, includeHidden: includeHidden)
                    }
                }
                return (Result { try FileSystemService.list(directory: url, includeHidden: includeHidden, countFolders: false) },children)
            }.value
            guard let self, !Task.isCancelled, self.mode == .live,
                  self.liveURL == url, self.loadGeneration == generation else { return }
            self.liveRefreshTask = nil
            if case .success(let rawList) = result {
                let oldItems = Dictionary(self.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                let list = rawList.map { item -> FileItem in
                    var copy = item
                    if let old = oldItems[item.id], old.modifiedAt == item.modifiedAt { copy.childCount = old.childCount }
                    return copy
                }
                // Directory enumeration order can vary between reads.
                let previous = Dictionary(self.items.map { item -> (String,FileItem) in
                    var previous = item
                    previous.lastOpenedAt = nil
                    return (item.id, previous)
                }, uniquingKeysWith: { first, _ in first })
                let updated = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                if self.isDeepSearchResult && self.searchScope == .deep { self.runDeepSearch() }
                var rowsChanged = false
                for item in openRows where self.expanded[item.id] != nil && self.expanded[item.id] != children[item.id] {
                    self.expanded[item.id] = children[item.id]
                    rowsChanged = true
                }
                guard previous != updated || rowsChanged else { return }
                self.items = list
                self.readOpenedDates()
                self.refreshDerived()
                self.populateFolderCounts(url: url, generation: generation)
                self.selection.formIntersection(Set(self.orderedItems.map(\.id)))
            }
        }
    }

    private func populateFolderCounts(url: URL, generation: Int) {
        let pending = items.filter { $0.isFolder && $0.childCount == nil }.compactMap(\.url)
            .filter { !FileSystemService.isProtectedHomeFolder($0) }
        guard !pending.isEmpty else { return }
        let hidden = showHiddenFiles
        let dates = Dictionary(items.map { ($0.id, $0.modifiedAt) }, uniquingKeysWith: { first, _ in first })
        Task { [weak self] in
            let counts = await Task.detached(priority: .utility) {
                Dictionary(pending.map { ($0.path, FileSystemService.countChildren(of: $0, includeHidden: hidden)) },
                           uniquingKeysWith: { first, _ in first })
            }.value
            guard let self, self.liveURL == url, self.loadGeneration == generation, self.mode == .live else { return }
            var changed = false
            let updated = self.items.map { item in
                guard item.childCount == nil, dates[item.id] == item.modifiedAt,
                      let path = item.url?.path, let count = counts[path] else { return item }
                var copy = item
                copy.childCount = count
                changed = true
                return copy
            }
            if changed { self.items = updated; self.refreshDerived() }
        }
    }

    // MARK: Incremental live-folder updates

    /// True when the visible list is a plain folder whose contents can be
    /// patched item-by-item without a full directory reload.
    private var canPatchLiveFolder: Bool {
        mode == .live && !isSearchActive && !isDeepSearchResult && !currentLocation.isVirtual && liveURL != nil
    }

    private func noteLocalMutation() {
        // A background diff started before this local operation must not land
        // afterwards and resurrect a row we just removed or overwrite a row
        // we just inserted.
        liveRefreshTask?.cancel()
        liveRefreshTask = nil
        suppressLiveRefreshUntil = Date().addingTimeInterval(0.8)
    }

    /// Inserts or replaces items that are direct children of the displayed
    /// folder. Returns false when the caller should fall back to a normal
    /// reload (search results, expanded rows, hidden-file changes, etc.).
    @discardableResult
    func upsertLiveItems(_ urls: [URL], selecting: String? = nil) -> Bool {
        guard canPatchLiveFolder, let dir = liveURL?.standardizedFileURL else { return false }
        var newItems = [FileItem]()
        for raw in urls {
            let url = raw.standardizedFileURL
            guard url.deletingLastPathComponent().standardizedFileURL == dir else { return false }
            guard let item = FileSystemService.makeItem(url: url, includeHidden: showHiddenFiles, countFolder: true),
                  showHiddenFiles || !item.isHidden else { return false }
            newItems.append(item)
        }
        guard !newItems.isEmpty else { return false }
        var changed = false
        for newItem in newItems {
            if let index = items.firstIndex(where: { $0.id == newItem.id }) {
                var merged = newItem
                if items[index].lastOpenedAt != nil { merged.lastOpenedAt = items[index].lastOpenedAt }
                if items[index] != merged {
                    items[index] = merged
                    changed = true
                }
            } else {
                items.append(newItem)
                changed = true
            }
        }
        if changed { refreshDerived() }
        if let selecting {
            let chosen = newItems.last(where: { $0.name == selecting }) ?? newItems.last
            if let chosen {
                selection = [chosen.id]
                lastSelectedID = chosen.id
                scrollTarget = chosen.id
            }
        }
        noteLocalMutation()
        return true
    }

    /// Removes deleted/restored entries from the visible folder, deep-search
    /// results and expanded list rows without re-listing the directory.
    @discardableResult
    func removeVisibleLiveItems(_ urls: [URL]) -> Bool {
        let ids = Set(urls.map { $0.standardizedFileURL.path })
        guard !ids.isEmpty else { return false }
        var changed = false
        var nestedRowsChanged = false
        let oldItemsCount = items.count
        items.removeAll { ids.contains($0.id) }
        if items.count != oldItemsCount { changed = true }
        if !expanded.isEmpty {
            for key in Array(expanded.keys) {
                guard let rows = expanded[key] else { continue }
                let filtered = rows.filter { !ids.contains($0.id) }
                if filtered.count != rows.count {
                    expanded[key] = filtered
                    changed = true
                    nestedRowsChanged = true
                }
            }
        }
        for id in ids where expanded[id] != nil {
            expanded[id] = nil
            changed = true
        }
        let oldDeepCount = deepSearchResults.count
        deepSearchResults.removeAll { ids.contains($0.id) }
        if deepSearchResults.count != oldDeepCount { changed = true }
        guard changed else { return false }
        if let current = quickLook, ids.contains(current.item.id) { quickLook = nil }
        refreshDerived()
        let valid = Set(orderedItems.map(\.id))
        selection.formIntersection(valid)
        if let last = lastSelectedID, !valid.contains(last) { lastSelectedID = selection.first }
        if nestedRowsChanged {
            // A nested expanded row's parent needs its child count/metadata
            // refreshed. Do that as a background diff, never as a blanking
            // loadCurrent().
            refreshAfterDrop()
        } else {
            noteLocalMutation()
        }
        return true
    }

    /// Renames one item in place, provided it is a top-level row that is not
    /// an expanded folder. Nested list rows use the ordinary reload path.
    private func renameLiveItem(_ item: FileItem, to newURL: URL) -> Bool {
        guard canPatchLiveFolder, let dir = liveURL?.standardizedFileURL,
              let oldURL = item.url,
              oldURL.deletingLastPathComponent().standardizedFileURL == dir,
              oldURL.standardizedFileURL == item.url?.standardizedFileURL,
              expanded[item.id] == nil,
              let index = items.firstIndex(where: { $0.id == item.id }),
              let newItem = FileSystemService.makeItem(url: newURL, includeHidden: showHiddenFiles, countFolder: true),
              showHiddenFiles || !newItem.isHidden else { return false }
        var merged = newItem
        merged.lastOpenedAt = items[index].lastOpenedAt
        items.remove(at: index)
        items.append(merged)
        if selection.remove(item.id) != nil { selection.insert(merged.id) }
        if lastSelectedID == item.id { lastSelectedID = merged.id }
        refreshDerived()
        selectByName(merged.name)
        noteLocalMutation()
        return true
    }

    /// Applies a batch rename wholly inside the visible folder. Returns false
    /// if any source is nested/expanded or the view is filtered, so the
    /// caller can fall back to a reload.
    @discardableResult
    func applyLiveRenames(_ moves: [FileMove]) -> Bool {
        guard canPatchLiveFolder, let dir = liveURL?.standardizedFileURL else { return false }
        var replacements = [FileItem]()
        for move in moves {
            let oldPath = move.from.standardizedFileURL.path
            guard move.from.deletingLastPathComponent().standardizedFileURL == dir,
                  let index = items.firstIndex(where: { $0.id == oldPath }),
                  expanded[oldPath] == nil,
                  let newItem = FileSystemService.makeItem(url: move.to, includeHidden: showHiddenFiles, countFolder: true),
                  showHiddenFiles || !newItem.isHidden else { return false }
            var merged = newItem
            merged.lastOpenedAt = items[index].lastOpenedAt
            replacements.append(merged)
        }
        let oldIDs = Set(moves.map { $0.from.standardizedFileURL.path })
        let newIDs = Set(replacements.map(\.id))
        items.removeAll { oldIDs.contains($0.id) || newIDs.contains($0.id) }
        items.append(contentsOf: replacements)
        selection = []
        lastSelectedID = nil
        refreshDerived()
        noteLocalMutation()
        return true
    }

    /// Refreshes tags on one or more items (and matching expanded/search rows)
    /// without re-reading the folder listing.
    @discardableResult
    func refreshLiveTags(for url: URL) -> Bool {
        refreshLiveTags(for: [url])
    }

    @discardableResult
    func refreshLiveTags(for urls: [URL]) -> Bool {
        var tagsByID = [String: [String]]()
        for url in urls {
            guard let raw = try? TagMaintenance.tags(url) else { continue }
            tagsByID[url.standardizedFileURL.path] = raw.map(TagMaintenance.name)
        }
        guard !tagsByID.isEmpty else { return false }
        let ids = Set(tagsByID.keys)
        func applying(_ item: FileItem) -> FileItem {
            guard let tags = tagsByID[item.id] else { return item }
            var copy = item
            copy.tags = tags
            return copy
        }
        var changed = false
        if items.contains(where: { ids.contains($0.id) }) {
            let mappedItems = items.map(applying)
            if mappedItems != items { items = mappedItems; changed = true }
        }
        if deepSearchResults.contains(where: { ids.contains($0.id) }) {
            let mappedDeep = deepSearchResults.map(applying)
            if mappedDeep != deepSearchResults { deepSearchResults = mappedDeep; changed = true }
        }
        for key in Array(expanded.keys) {
            guard let rows = expanded[key], rows.contains(where: { ids.contains($0.id) }) else { continue }
            let mapped = rows.map(applying)
            if mapped != rows { expanded[key] = mapped; changed = true }
        }
        guard changed else { return false }
        refreshDerived()
        noteLocalMutation()
        return true
    }

    /// Keeps the list in sync after a file is moved out of or back into Trash.
    func patchTrashMove(from removed: URL, to restored: URL) {
        if isSearchActive || isDeepSearchResult {
            loadCurrent()
            return
        }
        guard canPatchLiveFolder, let dir = liveURL?.standardizedFileURL else { return }
        var changed = removeVisibleLiveItems([removed])
        if restored.deletingLastPathComponent().standardizedFileURL == dir {
            if upsertLiveItems([restored]) { changed = true }
        }
        if !changed { refreshAfterDrop() }
    }

    func refreshAfterHistoryChange() {
        if isSearchActive || isDeepSearchResult {
            loadCurrent()
        } else {
            refreshAfterDrop()
        }
    }

    func refreshAfterDrop() {
        guard mode == .live, let url = liveURL else { return }
        // An operation explicitly asking for a refresh must not be swallowed
        // by the short self-induced-change suppression window.
        suppressLiveRefreshUntil = .distantPast
        scheduleLiveRefresh(url: url, generation: loadGeneration)
    }

    func refresh() {
        loadCurrent()
    }

    private func pruneSelection() {
        let valid = Set(items.map(\.id))
        selection = selection.intersection(valid)
        if let last = lastSelectedID, !valid.contains(last) { lastSelectedID = nil }
    }

    // MARK: History

    func saveSessionTab() { saveActiveTab() }

    /// The visible tabs, including the active tab's current entry/history.
    func snapshotTabs() -> [BrowserTab] {
        saveActiveTab()
        return tabs
    }

    @discardableResult
    func restoreSessionTabs(_ restored: [BrowserTab], active: UUID) -> Bool {
        let valid = restored.filter { tab in
            switch tab.entry.mode {
            case .live:
                guard let url = tab.entry.liveURL else { return false }
                return FileManager.default.fileExists(atPath: url.path)
            case .demo:
                // Demo folders are rebuilt deterministically; a missing folder
                // simply falls back to that location's root when it loads.
                return true
            }
        }
        guard !valid.isEmpty else { return false }
        let selected = valid.first(where: { $0.id == active }) ?? valid[0]
        tabs = valid
        activeTabID = selected.id
        history = selected.history.isEmpty ? [selected.entry] : selected.history
        historyIndex = selected.history.indices.contains(selected.historyIndex) ? selected.historyIndex
            : max(0, history.count - 1)
        if let view = selected.view { viewMode = view }
        apply(selected.entry)
        if let search = selected.search { openSearch(search, navigate: false) }
        return true
    }

    private func saveActiveTab() {
        guard let index = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        tabs[index].entry = makeCurrentEntry()
        tabs[index].history = history
        tabs[index].historyIndex = historyIndex
        tabs[index].view = viewMode
        tabs[index].search = isSearchActive ? activeSearch : nil
    }

    func newTab() {
        saveActiveTab()
        let entry = makeCurrentEntry()
        let tab = BrowserTab(id: UUID(), entry: entry, history: [entry], historyIndex: 0)
        tabs.append(tab)
        activeTabID = tab.id
        history = tab.history
        historyIndex = 0
        apply(entry)
    }

    func selectTab(_ id: UUID) {
        guard id != activeTabID, let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        saveActiveTab()
        let tab = tabs[index]
        activeTabID = id
        history = tab.history
        historyIndex = tab.historyIndex
        if let view = tab.view { viewMode = view }
        apply(tab.entry)
        if let search = tab.search { openSearch(search, navigate: false) }
    }

    func closeTab(_ id: UUID) {
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        if activeTabID == id {
            let next = tabs[index == 0 ? 1 : index - 1].id
            selectTab(next)
        }
        tabs.removeAll { $0.id == id }
    }

    private func makeCurrentEntry() -> HistoryEntry {
        let nodeID: UUID?
        var demoPath: [String]? = nil
        if mode == .demo, !currentLocation.isVirtual {
            if let root = demoRoots[currentLocation] {
                let folder = demoFolderID.flatMap { DemoTree.find($0, in: root) } ?? root
                nodeID = folder.id == root.id ? nil : folder.id
                demoPath = DemoTree.path(to: folder.id, in: root).map(\.name)
            } else { nodeID = nil }
        } else { nodeID = nil }
        return HistoryEntry(mode: mode, location: currentLocation, demoNodeID: nodeID,
                            liveURL: mode == .live ? liveURL : nil, displayTitle: displayTitle,
                            demoPath: demoPath)
    }

    func pushHistory() {
        let entry = makeCurrentEntry()
        if historyIndex >= 0, historyIndex < history.count, history[historyIndex] == entry { return }
        if historyIndex < history.count - 1 {
            history = Array(history.prefix(historyIndex + 1))
        }
        history.append(entry)
        historyIndex = history.count - 1
    }

    private func apply(_ entry: HistoryEntry) {
        mode = entry.mode
        currentLocation = entry.location
        demoFolderID = entry.demoNodeID
        if mode == .demo, !currentLocation.isVirtual, let root = demoRoots[currentLocation],
           let path = entry.demoPath, !path.isEmpty {
            // Session restore creates a fresh demo tree with new node IDs, so
            // resolve the saved folder by name path instead.
            var node = root
            var valid = true
            for name in path {
                if node.name == name { continue }
                guard let child = node.children.first(where: { $0.isDirectory && $0.name == name }) else {
                    valid = false
                    break
                }
                node = child
            }
            if valid { demoFolderID = node.id == root.id ? nil : node.id }
        }
        liveURL = entry.liveURL ?? entry.location.liveURL(home: homeURL)
        clearSearchState()
        showCommandPalette = false
        loadCurrent()
        persist()
    }

    var canGoBack: Bool { historyIndex > 0 }
    var canGoForward: Bool { historyIndex >= 0 && historyIndex < history.count - 1 }

    func goToHistoryIndex(_ index: Int) {
        guard history.indices.contains(index), index != historyIndex else { return }
        historyIndex = index
        apply(history[index])
    }

    func goBack() {
        guard canGoBack else { return }
        historyIndex -= 1
        apply(history[historyIndex])
    }

    func goForward() {
        guard canGoForward else { return }
        historyIndex += 1
        apply(history[historyIndex])
    }

    // MARK: Navigation actions

    func selectLocation(_ location: SidebarLocation, recordHistory: Bool = true) {
        if currentLocation == location && demoFolderID == nil &&
            (mode == .demo || liveURL == location.liveURL(home: homeURL) || location.isVirtual) {
            clearSearchState()
            loadCurrent()
            return
        }
        currentLocation = location
        demoFolderID = nil
        liveURL = location.liveURL(home: homeURL)
        clearSearchState()
        loadCurrent()
        if recordHistory { pushHistory() }
    }

    func setMode(_ newMode: DataMode) {
        guard newMode != mode else { return }
        if newMode == .demo && searchScope == .mac { searchScope = .folder }
        mode = newMode
        demoFolderID = nil
        liveURL = currentLocation.liveURL(home: homeURL)
        clearSearchState()
        history = []
        historyIndex = -1
        loadCurrent()
        pushHistory()
        persist()
        showToast(newMode == .live ? "Live Mac — browsing your real files" : "Demo Library — curated reference content",
                  symbol: newMode == .live ? "internaldrive.fill" : "sparkles")
    }

    func openDemoFolder(named name: String, recordHistory: Bool) {
        guard let root = demoRoots[currentLocation] else { return }
        let current = demoFolderID.flatMap { DemoTree.find($0, in: root) } ?? root
        if let target = current.children.first(where: { $0.name == name && $0.isDirectory }) {
            openDemoNode(target, recordHistory: recordHistory)
        }
    }

    private func openDemoNode(_ node: DemoNode, recordHistory: Bool = true) {
        guard let root = demoRoots[currentLocation] else { return }
        demoFolderID = node.id == root.id ? nil : node.id
        clearSearchState()
        loadCurrent()
        if recordHistory { pushHistory() }
    }

    func openLiveFolder(_ url: URL, recordHistory: Bool = true) {
        let standardized = url.standardizedFileURL
        liveURL = standardized
        if let match = SidebarLocation.matching(url: standardized, home: homeURL) {
            currentLocation = match
        } else if currentLocation.isVirtual {
            currentLocation = .home
        }
        clearSearchState()
        loadCurrent()
        if recordHistory { pushHistory() }
    }

    func pinFolder(_ url: URL) {
        let path = url.standardizedFileURL.path
        guard !pinnedFolderPaths.contains(path) else { return }
        pinnedFolderPaths.append(path)
        showToast("Added to Favourites")
    }

    func unpinFolder(_ url: URL) {
        pinnedFolderPaths.removeAll { $0 == url.standardizedFileURL.path }
    }

    func open(_ item: FileItem) {
        if item.kind == .folder {
            if mode == .demo, let nodeID = item.demoNodeID, let root = demoRoots[currentLocation],
               let node = DemoTree.find(nodeID, in: root) {
                openDemoNode(node)
            } else if let url = item.url {
                openLiveFolder(url)
            }
            return
        }
        if mode == .live, let url = item.url {
            if url.pathExtension.lowercased() == "savedsearch" {
                do {
                    let native = try NativeSmartFolder.read(url)
                    var search = FolderSearch(name: item.name, scope: .mac)
                    search.native = native
                    openSearch(search)
                } catch { showToast(error.localizedDescription, symbol: "exclamationmark.triangle") }
                return
            }
            if Stationery.isStationery(url) {
                Task {
                    do {
                        let copy = try await Task.detached { try Stationery.makeCopy(url) }.value
                        recordMoves(created: [copy])
                        if !upsertLiveItems([copy]) { refreshAfterDrop() }
                        NSWorkspace.shared.open(copy)
                    } catch { showToast(error.localizedDescription, symbol: "exclamationmark.triangle") }
                }
                return
            }
            NSWorkspace.shared.open(url)
        } else if item.kind == .application {
            showToast("Demo app — switch to Live Mac to launch real apps.", symbol: "info.circle.fill")
        } else {
            quickLook = QuickLookPayload(item: item)
        }
    }

    func openSelected() {
        guard let item = selectedItems.first else { return }
        open(item)
    }

    func goUp() {
        if currentLocation.isVirtual { return }
        if mode == .demo {
            guard let root = demoRoots[currentLocation] else { return }
            guard let folderID = demoFolderID, let node = DemoTree.find(folderID, in: root) else { return }
            let chain = DemoTree.path(to: node.id, in: root)
            if chain.count >= 2 {
                let parent = chain[chain.count - 2]
                openDemoNode(parent)
            }
            return
        }
        guard let url = liveURL else { return }
        let parent = url.deletingLastPathComponent().standardizedFileURL
        guard parent.path != url.path, parent.path != "/" || url.path != "/" else { return }
        if parent.path == "/" { return }
        if let match = SidebarLocation.matching(url: parent, home: homeURL) {
            currentLocation = match
        } else {
            // Keep sidebar highlight only if parent is still inside the highlighted root or home.
            if let rootLoc = currentLocation.liveURL(home: homeURL) {
                let rp = rootLoc.standardizedFileURL.path
                if !(parent.path == rp || parent.path.hasPrefix(rp + "/")) {
                    if parent.path == homeURL.standardizedFileURL.path {
                        currentLocation = .home
                    }
                }
            }
        }
        liveURL = parent
        clearSearchState()
        loadCurrent()
        pushHistory()
    }

    func navigate(to breadcrumb: Breadcrumb) {
        if currentLocation.isVirtual { return }
        if mode == .demo {
            guard let root = demoRoots[currentLocation] else { return }
            if let nodeID = breadcrumb.demoNodeID, let node = DemoTree.find(nodeID, in: root) {
                openDemoNode(node)
            }
        } else if let url = breadcrumb.url {
            openLiveFolder(url)
        }
    }

    /// Returns true when navigation succeeded; false lets the sheet show an error.
    @discardableResult
    func goToPath(_ rawPath: String) -> Bool {
        var path = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return false }
        if path.hasPrefix("~") {
            path = homeURL.path + path.dropFirst()
        }
        if !path.hasPrefix("/") {
            if mode == .live, let base = liveURL {
                path = base.appendingPathComponent(path).path
            } else {
                path = "/Users/" + NSUserName() + "/" + path
            }
        }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        var isDir: ObjCBool = false
        if mode == .demo {
            // Resolve demo paths by sidebar location + nested folder names, e.g. ~/Downloads/geist-font
            var names = url.pathComponents.filter { $0 != "/" }
            if names.first == "Users" {
                names.removeFirst()
                if !names.isEmpty { names.removeFirst() } // user name
                if names.first == "byJWXN" { names.removeFirst() }
            }
            var location: SidebarLocation? = nil
            var cursor: DemoNode? = nil
            for comp in names {
                let lower = comp.lowercased()
                if let loc = SidebarLocation.allCases.first(where: {
                    $0.title(mode: .demo, homeName: homeDisplayName).lowercased() == lower ||
                    ($0 == .home && (lower == "~" || lower == NSUserName().lowercased()))
                }) {
                    location = loc
                    cursor = demoRoots[loc]
                    continue
                }
                if cursor == nil {
                    location = currentLocation
                    cursor = demoRoots[currentLocation]
                }
                guard let node = cursor, node.isDirectory else { return false }
                if let next = node.children.first(where: { $0.isDirectory && $0.name.lowercased() == lower }) {
                    cursor = next
                } else {
                    return false
                }
            }
            let targetLocation = location ?? currentLocation
            if targetLocation.isVirtual {
                currentLocation = targetLocation
                demoFolderID = nil
                clearSearchState()
                loadCurrent()
                pushHistory()
                return true
            }
            guard let root = demoRoots[targetLocation] else { return false }
            let target = cursor ?? root
            currentLocation = targetLocation
            demoFolderID = target.id == root.id ? nil : target.id
            clearSearchState()
            loadCurrent()
            pushHistory()
            return true
        }
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return false }
        if let match = SidebarLocation.matching(url: url, home: homeURL) {
            currentLocation = match
        } else if !url.path.hasPrefix(homeURL.standardizedFileURL.path) {
            currentLocation = .home
        }
        openLiveFolder(url)
        return true
    }

    // MARK: Selection

    func handleClick(on item: FileItem, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) {
            if selection.contains(item.id) {
                selection.remove(item.id)
                if lastSelectedID == item.id { lastSelectedID = selection.first }
            } else {
                selection.insert(item.id)
                lastSelectedID = item.id
            }
            return
        }
        if modifiers.contains(.shift), let anchorID = lastSelectedID,
           let anchorIndex = orderedItems.firstIndex(where: { $0.id == anchorID }),
           let targetIndex = orderedItems.firstIndex(where: { $0.id == item.id }) {
            let lo = min(anchorIndex, targetIndex), hi = max(anchorIndex, targetIndex)
            selection = Set(orderedItems[lo...hi].map(\.id))
            return
        }
        selection = [item.id]
        lastSelectedID = item.id
    }

    func clearSelection() {
        selection = []
        lastSelectedID = nil
    }

    func selectAll() {
        selection = Set(orderedItems.map(\.id))
        lastSelectedID = orderedItems.last?.id
    }

    func selectByName(_ name: String) {
        if let item = orderedItems.first(where: { $0.name == name }) {
            selection = [item.id]
            lastSelectedID = item.id
            scrollTarget = item.id
        }
    }

    func consumeScrollTarget() -> String? {
        let target = scrollTarget
        scrollTarget = nil
        return target
    }

    func moveSelection(_ direction: MoveCommand) {
        let order = orderedItems
        guard !order.isEmpty else { return }
        var index: Int
        if let firstID = lastSelectedID ?? selection.first, let idx = order.firstIndex(where: { $0.id == firstID }) {
            index = idx
        } else {
            index = direction == .left || direction == .up ? order.count : -1
        }
        let columns = viewMode == .grid ? max(1, gridColumnCount) : 1
        switch direction {
        case .left: index -= 1
        case .right: index += 1
        case .up: index -= columns
        case .down: index += columns
        }
        index = max(0, min(order.count - 1, index))
        let item = order[index]
        selection = [item.id]
        lastSelectedID = item.id
        scrollTarget = item.id
    }

    enum MoveCommand { case left, right, up, down }

    // MARK: Search

    func clearSearchState() {
        indexedFiles.stop()
        nativeSearch = nil
        rules = SearchRules()
        recents = false
        searchLabel = ""
        deepSearchTask?.cancel()
        searchText = ""
        deepSearchResults = []
        isDeepSearching = false
        isSearchActive = false
        searchKind = nil
        refreshDerived()
    }

    var recentQueries: [String] { UserDefaults.standard.stringArray(forKey: "uf.recentQueries") ?? [] }
    func rememberSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        var history = recentQueries.filter { $0 != query }
        history.insert(query, at: 0)
        UserDefaults.standard.set(Array(history.prefix(20)), forKey: "uf.recentQueries")
        objectWillChange.send()
    }
    func beginSearch() {
        isSearchActive = true
        searchFocusToken = UUID()
        refreshDerived()
    }

    func closeSearch() {
        clearSearchState()
    }

    func setSearchText(_ text: String) {
        if searchText == text { return }
        searchText = text
        updateSearch()
    }

    func setSearchScope(_ scope: SearchScope) {
        guard scope != searchScope else { return }
        nativeSearch = nil
        searchScope = scope
        if scope != .mac {
            recents = false
            rules.contents = false
            // Advanced criteria are Spotlight-only. Clear rather than retain
            // them invisibly after switching to Folder/Subfolders, which
            // would otherwise silently broaden the result set.
            rules.criteria = []
            rules.match = .all
        }
        persist()
        updateSearch()
    }

    func updateSearch() {
        readOpenedDates()
        clearSelection()
        deepSearchTask?.cancel()
        indexedFiles.stop()
        deepSearchResults = []
        isDeepSearching = isDeepSearchResult
        refreshDerived()
        if isDeepSearchResult { runDeepSearch() }
    }

    private func runDeepSearch() {
        deepSearchTask?.cancel()
        indexedFiles.stop()
        let query = effectiveQuery
        guard hasQuery else { return }
        if let native = nativeSearch, mode == .live {
            let hidden = showHiddenFiles
            // Combine the imported Finder query with any UI edits so the
            // search refreshes and exports reflect the current filters.
            let combined = NativeSmartFolder.make(activeSearch)
            isDeepSearching = true
            deepSearchTask = Task { [weak self] in
                while !Task.isCancelled {
                    do {
                        let results = try await Task.detached(priority: .utility) { try combined.results(hidden: hidden) }.value
                        guard !Task.isCancelled, let self, self.nativeSearch == native else { return }
                        self.deepSearchResults = results
                        self.isDeepSearching = false
                        self.refreshDerived()
                    } catch {
                        guard !Task.isCancelled, let self else { return }
                        self.isDeepSearching = false
                        self.showToast(error.localizedDescription, symbol: "exclamationmark.triangle")
                        return
                    }
                    do { try await Task.sleep(for: .seconds(8)) } catch { return }
                }
            }
            return
        }
        if mode == .live && searchScope == .mac {
            isDeepSearching = true
            deepSearchTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                guard let self else { return }
                let started = self.indexedFiles.start(self.activeSearch, hidden: self.showHiddenFiles) { [weak self] items in
                    guard let self else { return }
                    self.deepSearchResults = items
                    self.isDeepSearching = false
                    self.refreshDerived()
                    self.selection.formIntersection(Set(self.filteredItems.map(\.id)))
                }
                if !started {
                    self.isDeepSearching = false
                    self.showToast("Spotlight is unavailable", symbol: "exclamationmark.triangle")
                }
            }
            return
        }
        if currentLocation.isVirtual { isDeepSearching = false; deepSearchResults = []; refreshDerived(); return }
        if mode == .demo {
            guard let root = demoRoots[currentLocation] else { deepSearchResults = []; refreshDerived(); return }
            let baseFolder = demoFolderID.flatMap { DemoTree.find($0, in: root) } ?? root
            let includeHidden = showHiddenFiles
            var found: [FileItem] = []
            func walk(_ node: DemoNode) {
                for child in node.children {
                    if found.count >= 1000 { return }
                    if !includeHidden && child.isHidden { continue }
                    if query.isEmpty || child.name.localizedCaseInsensitiveContains(query) {
                        found.append(DemoTree.fileItem(from: child))
                    }
                    if child.isDirectory { walk(child) }
                }
            }
            walk(baseFolder)
            deepSearchResults = found
            isDeepSearching = false
            refreshDerived()
            return
        }
        guard let base = liveURL else { isDeepSearching = false; deepSearchResults = []; refreshDerived(); return }
        let filter = rules, kind = searchKind
        let includeHidden = showHiddenFiles
        isDeepSearching = true
        deepSearchResults = []
        deepSearchTask = Task { [weak self] in
            let scan = Task.detached(priority: .userInitiated) { () -> [FileItem] in
                var found: [FileItem] = []
                let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isHiddenKey, .isPackageKey, .nameKey]
                guard let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: keys,
                                                                     options: includeHidden ? [] : [.skipsHiddenFiles]) else { return found }
                var steps = 0
                while let url = enumerator.nextObject() as? URL {
                    steps += 1
                    if steps % 64 == 0 && Task.isCancelled { break }
                    if found.count >= 1000 { break }
                    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                    if (values?.isDirectory ?? false) && (values?.isPackage ?? false) { enumerator.skipDescendants() }
                    let name = url.lastPathComponent
                    if query.isEmpty || name.localizedCaseInsensitiveContains(query), var item = FileSystemService.makeItem(url: url, includeHidden: includeHidden, countFolder: false), kind == nil || item.kind == kind {
                        if filter.days > 0, filter.dateField == .opened, let metadata = MDItemCreateWithURL(nil, url as CFURL) {
                            item.lastOpenedAt = MDItemCopyAttribute(metadata, kMDItemLastUsedDate) as? Date
                        }
                        if filter.matches(item) { found.append(item) }
                    }
                }
                return found
            }
            let results = await withTaskCancellationHandler { await scan.value } onCancel: { scan.cancel() }
            guard let self, !Task.isCancelled else { return }
            if self.isDeepSearchResult && self.effectiveQuery == query {
                self.deepSearchResults = results
                self.isDeepSearching = false
                self.refreshDerived()
            }
        }
    }

    // MARK: View options

    func setViewMode(_ newMode: ViewMode) {
        guard newMode != viewMode else { return }
        withAnimation(.easeInOut(duration: 0.18)) { viewMode = newMode }
        refreshDerived()
        if folderViewKey != nil { rememberView() }
        persist()
    }

    func setSort(field: SortField, ascending: Bool? = nil) {
        if sortField == field, let ascending {
            sortAscending = ascending
        } else if sortField == field {
            sortAscending.toggle()
        } else {
            sortField = field
            sortAscending = ascending ?? (field == .name || field == .kind)
        }
        persist()
        rememberView()
        refreshDerived()
    }

    func toggleSortDirection() {
        sortAscending.toggle()
        persist()
        rememberView()
        refreshDerived()
    }

    func setShowHiddenFiles(_ value: Bool) {
        guard value != showHiddenFiles else { return }
        showHiddenFiles = value
        persist()
        refreshDerived()
        if mode == .live {
            loadCurrent()
        } else if isDeepSearchResult { runDeepSearch() }
    }

    func setShowCounts(_ value: Bool) {
        showCounts = value
        persist()
    }

    func setGridColumnCount(_ count: Int) {
        let clamped = max(1, count)
        if gridColumnCount != clamped { gridColumnCount = clamped }
    }

    func toggleInspector() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            showInspector.toggle()
        }
    }

    // MARK: File operations

    private var currentDemoFolder: DemoNode? {
        guard mode == .demo, let root = demoRoots[currentLocation] else { return nil }
        return demoFolderID.flatMap { DemoTree.find($0, in: root) } ?? root
    }

    private func demoCopyName(for name: String, in parent: DemoNode) -> String {
        let ns = name as NSString
        let ext = ns.pathExtension
        let stem = ns.deletingPathExtension
        let copyBase = ext.isEmpty ? "\(stem) copy" : "\(stem) copy.\(ext)"
        return uniqueDemoName(base: copyBase, in: parent)
    }

    private func uniqueDemoName(base: String, in parent: DemoNode) -> String {
        let existing = Set(parent.children.map(\.name))
        if !existing.contains(base) { return base }
        let ns = base as NSString
        let ext = ns.pathExtension
        let stem = ns.deletingPathExtension
        var i = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem) \(i)" : "\(stem) \(i).\(ext)"
            if !existing.contains(candidate) { return candidate }
            i += 1
        }
    }

    func beginNewFolder() {
        guard !currentLocation.isVirtual else { return }
        activeSheet = .newFolder
    }

    /// Validation message for the New Folder sheet (nil when the name is usable).
    func newFolderValidationError(for rawName: String) -> String? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "Please enter a folder name." }
        if !FileSystemService.isValidName(name) { return "Folder names can’t contain “/” or “:”." }
        if items.contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            return "An item named “\(name)” already exists here."
        }
        return nil
    }

    /// Creates a folder with the given name in the current location (sheet flow).
    @discardableResult
    func createFolder(named rawName: String) -> Bool {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard newFolderValidationError(for: name) == nil, !currentLocation.isVirtual else { return false }
        switch mode {
        case .demo:
            guard let root = demoRoots[currentLocation] else { return false }
            let folder = demoFolderID.flatMap { DemoTree.find($0, in: root) } ?? root
            let node = DemoNode(name: name, kind: .folder, modifiedAt: Date())
            folder.children.insert(node, at: 0)
            loadCurrent()
            selectByName(name)
            showToast("Created folder “\(name)”", symbol: "folder.badge.plus")
            return true
        case .live:
            guard let dir = liveURL else { return false }
            do {
                let url = try FileSystemService.createFolder(in: dir, named: name)
                recordMoves(created: [url])
                if !upsertLiveItems([url], selecting: url.lastPathComponent) {
                    pendingSelectName = url.lastPathComponent
                    loadCurrent()
                }
                showToast("Created folder “\(name)”", symbol: "folder.badge.plus")
                return true
            } catch {
                showToast(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
                return false
            }
        }
    }

    func commitRename(item: FileItem, to rawName: String) {
        let newName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard FileSystemService.isValidName(newName) else {
            showToast("That name can’t be used.", symbol: "exclamationmark.triangle.fill")
            return
        }
        guard newName != item.name else { return }
        if mode == .demo {
            if let nodeID = item.demoNodeID, let root = demoRoots[currentLocation], let node = DemoTree.find(nodeID, in: root) {
                guard let parent = DemoTree.findParent(of: nodeID, in: root)?.parent else { return }
                if parent.children.contains(where: { $0.id != nodeID && $0.name == newName }) {
                    showToast("An item named “\(newName)” already exists.", symbol: "exclamationmark.triangle.fill")
                    return
                }
                let old = node.name
                node.name = newName
                if let ext = newName.split(separator: ".").last, newName.contains("."), node.kind != .folder {
                    node.kind = FileSystemService.detectKind(url: URL(fileURLWithPath: newName), ext: String(ext).lowercased(), isDir: false, isPackage: false, isApp: false, contentType: nil)
                }
                loadCurrent()
                selectByName(newName)
                showToast("Renamed “\(old)” to “\(newName)”", undo: { [weak self] in
                    node.name = old
                    self?.loadCurrent()
                    self?.showToast("Rename undone")
                })
            }
        } else if let url = item.url {
            let newExtension = (newName as NSString).pathExtension
            if warnOnExtensionChange, !item.isFolder, url.pathExtension.lowercased() != newExtension.lowercased() {
                let alert = NSAlert()
                alert.messageText = "Change the filename extension?"
                alert.informativeText = "The file may open in a different application after this change."
                alert.addButton(withTitle: "Keep Extension")
                alert.addButton(withTitle: "Change")
                guard alert.runModal() == .alertSecondButtonReturn else { return }
            }
            do {
                let newURL = try FileSystemService.rename(url, to: newName)
                recordMoves([FileMove(from: url, to: newURL)])
                if !renameLiveItem(item, to: newURL) {
                    pendingSelectName = newURL.lastPathComponent
                    loadCurrent()
                }
                showToast("Renamed to “\(newName)”")
            } catch {
                showToast(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
            }
        }
    }

    func duplicateSelected() {
        let targets = selectedItems.isEmpty ? (primarySelectedItem.map { [$0] } ?? []) : selectedItems
        guard !targets.isEmpty else { return }
        if mode == .demo {
            var newIDs: [String] = []
            for item in targets {
                guard let nodeID = item.demoNodeID, let root = demoRoots[currentLocation],
                      let node = DemoTree.find(nodeID, in: root),
                      let found = DemoTree.findParent(of: nodeID, in: root) else { continue }
                let clone = node.clone()
                clone.name = demoCopyName(for: node.name, in: found.parent)
                // Keep the clone near the original in the list.
                let insertAt = min(found.parent.children.count, found.index + 1)
                found.parent.children.insert(clone, at: insertAt)
                clone.modifiedAt = Date()
                newIDs.append("demo:\(clone.id.uuidString)")
            }
            loadCurrent()
            selection = Set(newIDs)
            showToast(targets.count == 1 ? "Duplicated item" : "Duplicated \(targets.count) items")
        } else {
            var newURLs: [URL] = []
            for item in targets {
                guard let url = item.url else { continue }
                if let dest = try? FileSystemService.duplicate(url) { newURLs.append(dest) }
            }
            recordMoves(created: newURLs)
            if !newURLs.isEmpty {
                if !upsertLiveItems(newURLs, selecting: newURLs.last?.lastPathComponent) {
                    pendingSelectName = newURLs.last?.lastPathComponent
                    loadCurrent()
                }
            }
            if newURLs.isEmpty { showToast("Couldn’t duplicate the selection.", symbol: "exclamationmark.triangle.fill") }
            else { showToast(newURLs.count == 1 ? "Duplicated item" : "Duplicated \(newURLs.count) items") }
        }
    }

    func trashSelected() {
        let targets = selectedItems
        guard !targets.isEmpty else { return }
        if mode == .demo {
            guard let root = demoRoots[currentLocation] else { return }
            struct Removed { let node: DemoNode; let parent: DemoNode; let index: Int }
            var removed: [Removed] = []
            for item in targets {
                guard let nodeID = item.demoNodeID, let found = DemoTree.findParent(of: nodeID, in: root) else { continue }
                let node = found.parent.children.remove(at: found.index)
                removed.append(Removed(node: node, parent: found.parent, index: found.index))
            }
            loadCurrent()
            guard !removed.isEmpty else { return }
            let count = removed.count
            showToast(count == 1 ? "Moved “\(removed[0].node.name)” to Trash" : "Moved \(count) items to Trash", symbol: "trash.fill", undo: { [weak self] in
                for r in removed.reversed() {
                    let idx = min(r.index, r.parent.children.count)
                    r.parent.children.insert(r.node, at: idx)
                }
                self?.loadCurrent()
                self?.showToast("Put back \(count == 1 ? "item" : "\(count) items")")
            })
        } else {
            moveToBin(targets.compactMap(\.url))
        }
    }

    func copySelected() {
        let targets = selectedItems
        guard !targets.isEmpty else { return }
        if mode == .live { FileClipboard.write(targets.compactMap(\.url), cut: false) }
        clipboard = ClipboardPayload(items: targets, isCut: false, sourceMode: mode,
                                     sourceDemoParentID: currentDemoFolder?.id, sourceURL: liveURL)
        showToast(targets.count == 1 ? "Copied “\(targets[0].name)”" : "Copied \(targets.count) items", symbol: "doc.on.doc.fill")
    }

    func cutSelected() {
        let targets = selectedItems
        guard !targets.isEmpty else { return }
        if mode == .live { FileClipboard.write(targets.compactMap(\.url), cut: true) }
        clipboard = ClipboardPayload(items: targets, isCut: true, sourceMode: mode,
                                     sourceDemoParentID: currentDemoFolder?.id, sourceURL: liveURL)
        showToast(targets.count == 1 ? "Cut “\(targets[0].name)”" : "Cut \(targets.count) items", symbol: "scissors")
    }

    var canPaste: Bool {
        if mode == .live { return currentBrowsingURL != nil && NSPasteboard.general.canReadObject(forClasses:[NSURL.self], options:[.urlReadingFileURLsOnly:true]) }
        guard let clip = clipboard, !currentLocation.isVirtual else { return false }
        return clip.sourceMode == mode
    }

    func paste(move: Bool = false) {
        guard !currentLocation.isVirtual else { return }
        if mode == .live {
            let files = FileClipboard.read().compactMap { FileSystemService.makeItem(url:$0, includeHidden:true, countFolder:false) }
            guard !files.isEmpty else { return }
            let newURLs = Set(files.compactMap(\.url).map(\.standardizedFileURL))
            let previousURLs = Set((clipboard?.items ?? []).compactMap(\.url).map(\.standardizedFileURL))
            let previousSource = clipboard?.sourceMode == .live && newURLs == previousURLs ? clipboard?.sourceURL : nil
            clipboard = ClipboardPayload(items: files, isCut: move || FileClipboard.isCut, sourceMode: .live, sourceURL: previousSource)
        }
        guard let clip = clipboard, clip.sourceMode == mode else {
            if clipboard != nil { showToast("Clipboard items come from the other mode.", symbol: "info.circle.fill") }
            return
        }
        if mode == .demo {
            guard let dest = currentDemoFolder else { return }
            var pastedIDs: [String] = []
            var skippedIDs = Set<UUID>()
            for item in clip.items {
                guard let nodeID = item.demoNodeID, let root = demoRoots[currentLocation],
                      let node = DemoTree.find(nodeID, in: root) else { continue }
                if clip.isCut {
                    guard let found = DemoTree.findParent(of: nodeID, in: root) else { continue }
                    // Reject no-op moves into the same folder and moves into
                    // the item itself or any of its descendants. Without this
                    // guard the node is removed from its parent and appended to
                    // itself, detaching the whole subtree from the tree.
                    if found.parent.id == dest.id ||
                        DemoTree.path(to: dest.id, in: root).contains(where: { $0.id == node.id }) {
                        skippedIDs.insert(nodeID)
                        continue
                    }
                    if found.parent.children.contains(where: { $0.name == node.name }) {
                        node.name = uniqueDemoName(base: node.name, in: dest)
                    }
                    found.parent.children.remove(at: found.index)
                    dest.children.append(node)
                    node.modifiedAt = Date()
                    pastedIDs.append("demo:\(node.id.uuidString)")
                } else {
                    let clone = node.clone()
                    clone.name = demoCopyName(for: node.name, in: dest)
                    clone.modifiedAt = Date()
                    clone.createdAt = Date()
                    dest.children.append(clone)
                    pastedIDs.append("demo:\(clone.id.uuidString)")
                }
            }
            if clip.isCut {
                if pastedIDs.isEmpty {
                    clipboard = skippedIDs.isEmpty ? nil : clip
                } else {
                    let remaining = clip.items.filter { item in
                        guard let id = item.demoNodeID else { return false }
                        return skippedIDs.contains(id)
                    }
                    clipboard = remaining.isEmpty ? nil : ClipboardPayload(items: remaining, isCut: true, sourceMode: .demo,
                                                                          sourceDemoParentID: dest.id, sourceURL: nil)
                }
            }
            loadCurrent()
            selection = Set(pastedIDs)
            if pastedIDs.isEmpty && !skippedIDs.isEmpty {
                showToast("Items are already in this folder.", symbol: "info.circle.fill")
            } else {
                let suffix = skippedIDs.isEmpty ? "" : " · \(skippedIDs.count) skipped"
                showToast((pastedIDs.count == 1 ? "Pasted item" : "Pasted \(pastedIDs.count) items") + suffix,
                          symbol: "doc.on.clipboard.fill")
            }
        } else {
            guard let dest = liveURL, !clip.isCut || dest != clip.sourceURL?.standardizedFileURL else {
                showToast("Items are already in this folder.", symbol: "info.circle.fill")
                return
            }
            let urls = clip.items.compactMap(\.url)
            guard transfers.begin(urls.count) else {
                showToast("A transfer is already running", symbol: "exclamationmark.triangle")
                return
            }
            let move = clip.isCut
            Task {
                defer { transfers.finish() }
                var pasted = [URL]()
                var moves = [FileMove]()
                var created = [URL]()
                var replaced = [FileMove]()
                var processedURLs = Set<URL>()
                var failed = 0
                var skipped = 0
                for url in urls {
                    guard await transfers.checkpoint(url.lastPathComponent) else { break }
                    defer { transfers.completed += 1 }
                    do {
                        let sameFolder = FileSystemService.isSameDropFolder(url, destination: dest)
                        if sameFolder {
                            if move {
                                // A cut item already in this folder stays put.
                                skipped += 1
                                continue
                            }
                            let result = try await Task.detached { try FileSystemService.duplicate(url) }.value
                            pasted.append(result)
                            created.append(result)
                            processedURLs.insert(url.standardizedFileURL)
                            continue
                        }
                        let sourcePath = url.resolvingSymlinksInPath().standardizedFileURL.path
                        let destinationPath = dest.resolvingSymlinksInPath().standardizedFileURL.path
                        guard destinationPath != sourcePath, !destinationPath.hasPrefix(sourcePath + "/") else {
                            failed += 1
                            continue
                        }
                        switch ConflictResolution.destination(for: url, in: dest) {
                        case .skip:
                            skipped += 1
                            continue
                        case .merge(let target):
                            let changes = try ConflictResolution.merge(url, into: target, move: move)
                            if move { moves.append(contentsOf: changes.moves) } else { created.append(contentsOf: changes.created) }
                            pasted.append(target)
                            processedURLs.insert(url.standardizedFileURL)
                        case .replace(let target):
                            let src = url.resolvingSymlinksInPath().path
                            guard !src.hasPrefix(target.resolvingSymlinksInPath().path + "/") else {
                                failed += 1
                                continue
                            }
                            let backup = try await Task.detached { try FileSystemService.trash(target) }.value
                            do {
                                try await Task.detached {
                                    if move { try FileManager.default.moveItem(at: url, to: target) }
                                    else { try FileManager.default.copyItem(at: url, to: target) }
                                }.value
                            } catch {
                                // If the replacement copy/move failed, try hard
                                // to put the original back. If even that fails,
                                // journal it so Put Back can still recover it.
                                do { try FileManager.default.moveItem(at: backup, to: target) }
                                catch { TrashJournal.record([FileMove(from: target, to: backup)]) }
                                throw error
                            }
                            TrashJournal.record([FileMove(from: target, to: backup)])
                            replaced.append(FileMove(from: target, to: backup))
                            pasted.append(target)
                            if move { moves.append(FileMove(from: url, to: target)) }
                            else { created.append(target) }
                            processedURLs.insert(url.standardizedFileURL)
                        case .use(let target):
                            try await Task.detached {
                                if move { try FileManager.default.moveItem(at: url, to: target) }
                                else { try FileManager.default.copyItem(at: url, to: target) }
                            }.value
                            pasted.append(target)
                            if move { moves.append(FileMove(from: url, to: target)) }
                            else { created.append(target) }
                            processedURLs.insert(url.standardizedFileURL)
                        }
                    } catch { failed += 1 }
                }
                // One paste is one undo step, even when it contains merges and
                // replacements. Recording inside the loop let Cmd-Z undo only
                // the last merged item.
                recordMoves(move ? moves : [], created: move ? [] : created, replaced: replaced)
                if move {
                    // Keep only the items that were not moved so the cut state
                    // cannot point at files that are already elsewhere.
                    let remaining = clip.items.filter { item in
                        guard let url = item.url else { return false }
                        return !processedURLs.contains(url.standardizedFileURL)
                    }
                    if remaining.isEmpty {
                        clipboard = nil
                        FileClipboard.clear()
                    } else {
                        clipboard = ClipboardPayload(items: remaining, isCut: true, sourceMode: .live, sourceURL: clip.sourceURL)
                        FileClipboard.write(remaining.compactMap(\.url), cut: true)
                    }
                }
                if liveURL == dest, !pasted.isEmpty {
                    if !upsertLiveItems(pasted, selecting: pasted.last?.lastPathComponent) {
                        pendingSelectName = pasted.last?.lastPathComponent
                        loadCurrent()
                    }
                }
                if !pasted.isEmpty {
                    let suffix = (failed > 0 ? " · \(failed) failed" : "") + (skipped > 0 ? " · \(skipped) skipped" : "")
                    showToast("Pasted \(pasted.count) items\(suffix)", symbol: "doc.on.clipboard.fill")
                } else if failed > 0 {
                    showToast("\(failed) items couldn’t be pasted", symbol: "exclamationmark.triangle")
                } else if skipped > 0 {
                    showToast("No items were pasted", symbol: "info.circle.fill")
                }
            }
        }
    }

    func compressSelected() {
        let targets = selectedItems
        guard !targets.isEmpty else { return }
        if mode == .demo {
            guard let folder = currentDemoFolder else { return }
            let total = targets.reduce(Int64(0)) { $0 + max($1.size, 2048) }
            let base = targets.count == 1 ? (targets[0].name as NSString).deletingPathExtension : "Archive"
            let zip = DemoNode(name: uniqueDemoName(base: "\(base).zip", in: folder), kind: .archive, size: max(4096, total / 2),
                               createdAt: Date(), modifiedAt: Date(), tags: [])
            folder.children.append(zip)
            loadCurrent()
            selectByName(zip.name)
            showToast("Compressed \(targets.count) \(targets.count == 1 ? "item" : "items") into “\(zip.name)”", symbol: "archivebox.fill")
        } else {
            guard let dir = liveURL else { return }
            let urls = targets.compactMap(\.url)
            Task {
                do {
                    let zip = try await Task.detached(priority: .userInitiated) {
                        try FileSystemService.compress(urls, in: dir)
                    }.value
                    recordMoves(created: [zip])
                    if liveURL == dir {
                        if !upsertLiveItems([zip], selecting: zip.lastPathComponent) {
                            pendingSelectName = zip.lastPathComponent
                            loadCurrent()
                        }
                    }
                    showToast("Compressed into “\(zip.lastPathComponent)”", symbol: "archivebox.fill")
                } catch {
                    showToast(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
                }
            }
        }
    }

    func copyPath(of item: FileItem) {
        let path: String
        if mode == .demo {
            let chain = breadcrumbs.map(\.title)
            path = "~/" + chain.joined(separator: "/")
        } else {
            path = item.url?.path ?? item.name
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(path, forType: .string)
        showToast("Copied path", symbol: "link")
    }

    func revealInFinder(_ item: FileItem) {
        if mode == .live, let url = item.url {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            showToast("Reveal in Finder is available for real files in Live Mac.", symbol: "finder")
        }
    }

    func openCurrentInTerminal() {
        guard mode == .live, let url = liveURL else {
            showToast("Terminal is available in Live Mac.", symbol: "terminal.fill")
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", "Terminal", url.path]
        try? p.run()
    }

    func computeHash(for item: FileItem) {
        guard !hashingIDs.contains(item.id) else { return }
        hashingIDs.insert(item.id)
        Task { [weak self] in
            let hash: String
            if let url = item.url {
                hash = await Task.detached { FileSystemService.sha256(of: url) ?? "unavailable" }.value
            } else {
                hash = SHA256.hash(data: Data(item.id.utf8)).map { String(format: "%02x", $0) }.joined()
            }
            guard let self else { return }
            self.hashingIDs.remove(item.id)
            self.inspectorHashes[item.id] = hash
        }
    }

    func updateTags(for item: FileItem, add: String? = nil, remove: String? = nil) {
        var tags = item.tags
        if let add, !add.isEmpty, !tags.contains(add) { tags.append(add) }
        if let remove { tags.removeAll { $0 == remove } }
        if mode == .demo {
            if let nodeID = item.demoNodeID, let root = demoRoots[currentLocation], let node = DemoTree.find(nodeID, in: root) {
                node.tags = tags
                loadCurrent()
            }
        } else if let url = item.url {
            do {
                try TagMaintenance.edit(url,
                                        adding: add.map { [$0] } ?? [],
                                        removing: remove.map { [$0] } ?? [])
                if !refreshLiveTags(for: url) { refreshAfterDrop() }
            } catch {
                showToast("Couldn’t update tags.", symbol: "exclamationmark.triangle.fill")
            }
        }
    }

    // MARK: Quick Look / sheets / palette

    func showQuickLookForSelection() {
        if let existing = quickLook {
            quickLook = nil
            _ = existing
            return
        }
        guard let item = selectedItems.first ?? orderedItems.first else { return }
        quickLook = QuickLookPayload(item: item)
        if selection.isEmpty {
            selection = [item.id]
            lastSelectedID = item.id
        }
    }

    func closeTopOverlay() -> Bool {
        if quickLook != nil { quickLook = nil; return true }
        if showCommandPalette { showCommandPalette = false; return true }
        if activeSheet != nil { activeSheet = nil; return true }
        if isSearchActive && searchText.isEmpty { isSearchActive = false; return true }
        if isSearchActive { closeSearch(); return true }
        if !selection.isEmpty { clearSelection(); return true }
        return false
    }

    func openAppSupportFolder() {
        let fm = FileManager.default
        if let url = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let dir = url.appendingPathComponent("UltraFinder", isDirectory: true)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            NSWorkspace.shared.open(dir)
        }
    }
}
