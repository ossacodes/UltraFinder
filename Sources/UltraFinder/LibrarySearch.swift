import SwiftUI
import AppKit

struct SearchRules: Codable, Equatable {
    enum DateField: String, CaseIterable, Codable {
        case modified = "Modified", created = "Created", opened = "Last opened"
    }
    var tag = ""
    var dateField = DateField.modified
    var days = 0
    var minimumMB = 0
    var contents = false
    enum Match: String, Codable, CaseIterable { case all = "All", any = "Any", none = "None" }
    enum Field: String, Codable, CaseIterable { case name = "Name", tag = "Tag", author = "Author", width = "Width", height = "Height", duration = "Duration" }
    struct Criterion: Codable, Equatable {
        var field = Field.name
        var value = ""
    }
    var match = Match.all
    var criteria = [Criterion]()
    enum CodingKeys: String, CodingKey { case tag, dateField, days, minimumMB, contents, match, criteria }
    init() {}
    init(tag: String = "", dateField: DateField = .modified, days: Int = 0, minimumMB: Int = 0, contents: Bool = false) {
        self.tag = tag; self.dateField = dateField; self.days = days; self.minimumMB = minimumMB; self.contents = contents
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tag = try c.decodeIfPresent(String.self, forKey: .tag) ?? ""
        dateField = try c.decodeIfPresent(DateField.self, forKey: .dateField) ?? .modified
        days = try c.decodeIfPresent(Int.self, forKey: .days) ?? 0
        minimumMB = try c.decodeIfPresent(Int.self, forKey: .minimumMB) ?? 0
        contents = try c.decodeIfPresent(Bool.self, forKey: .contents) ?? false
        match = try c.decodeIfPresent(Match.self, forKey: .match) ?? .all
        criteria = try c.decodeIfPresent([Criterion].self, forKey: .criteria) ?? []
    }
    var hasFilter: Bool { !tag.isEmpty || days > 0 || minimumMB > 0 || criteria.contains { !$0.value.isEmpty } }
    func criterionPredicate(_ rule: Criterion) -> NSPredicate? {
        guard !rule.value.isEmpty else { return nil }
        let key: String
        switch rule.field {
        case .name: key = "kMDItemFSName"
        case .tag: key = "kMDItemUserTags"
        case .author: key = "kMDItemAuthors"
        case .width: key = "kMDItemPixelWidth"
        case .height: key = "kMDItemPixelHeight"
        case .duration: key = "kMDItemDurationSeconds"
        }
        switch rule.field {
        case .width, .height, .duration:
            guard let number = Double(rule.value), number >= 0 else {
                // A non-numeric width/height/duration must never silently drop
                // the criterion and broaden the search to arbitrary files.
                return NSPredicate(format: "%K == %@", "kMDItemFSName", "__UltraFinder_Invalid_Numeric_Criterion__")
            }
            return NSPredicate(format: "%K >= %@", key, NSNumber(value: number))
        default: return NSPredicate(format: "%K CONTAINS[cd] %@", key, rule.value)
        }
    }
    func matches(_ item: FileItem, now: Date = Date()) -> Bool {
        guard tag.isEmpty || item.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }),
              item.size >= Int64(minimumMB) * 1_000_000 else { return false }
        guard days > 0 else { return true }
        let date = dateField == .modified ? item.modifiedAt : dateField == .created ? item.createdAt : item.lastOpenedAt ?? .distantPast
        return date >= now.addingTimeInterval(-Double(days) * 86400)
    }
}

struct FolderSearch: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var directory: URL? = nil
    var text = ""
    var scope = SearchScope.mac
    var kind: FileKind?
    var rules = SearchRules()
    var recent = false
    var native: NativeSmartFolder?

    var predicate: NSPredicate {
        var terms = [NSPredicate]()
        let extra = rules.criteria.compactMap(rules.criterionPredicate)
        if !extra.isEmpty {
            let combined: NSPredicate
            if extra.count == 1 { combined = extra[0] }
            else if rules.match == .all { combined = NSCompoundPredicate(andPredicateWithSubpredicates: extra) }
            else { combined = NSCompoundPredicate(orPredicateWithSubpredicates: extra) }
            terms.append(rules.match == .none ? NSCompoundPredicate(notPredicateWithSubpredicate: combined) : combined)
        }
        if !text.isEmpty {
            let name = NSPredicate(format: "%K CONTAINS[cd] %@", "kMDItemFSName", text)
            terms.append(rules.contents ? NSCompoundPredicate(orPredicateWithSubpredicates: [
                name, NSPredicate(format: "%K CONTAINS[cd] %@", "kMDItemTextContent", text)
            ]) : name)
        }
        if !rules.tag.isEmpty {
            terms.append(NSPredicate(format: "%K ==[cd] %@", "kMDItemUserTags", rules.tag))
        }
        if recent { terms.append(NSPredicate(format: "kMDItemLastUsedDate > %@", Date(timeIntervalSince1970: 0) as NSDate)) }
        if rules.days > 0 {
            let key = rules.dateField == .modified ? "kMDItemFSContentChangeDate" : rules.dateField == .created ? "kMDItemFSCreationDate" : "kMDItemLastUsedDate"
            terms.append(NSPredicate(format: "%K >= %@", key, Date(timeIntervalSinceNow: -86400 * Double(rules.days)) as NSDate))
        }
        if rules.minimumMB > 0 {
            terms.append(NSPredicate(format: "kMDItemFSSize >= %@", NSNumber(value: rules.minimumMB * 1_000_000)))
        }
        if let kind {
            var alternatives = kind.spotlightTypes.map {
                NSPredicate(format: "kMDItemContentTypeTree == %@", $0)
            }
            alternatives += kind.spotlightExtensions.map {
                NSPredicate(format: "kMDItemFSName LIKE[c] %@", "*.\($0)")
            }
            if alternatives.count == 1 {
                terms.append(alternatives[0])
            } else if alternatives.count > 1 {
                terms.append(NSCompoundPredicate(orPredicateWithSubpredicates: alternatives))
            }
        }
        if terms.isEmpty { return NSPredicate(format: "kMDItemFSName LIKE '*'") }
        // Spotlight rejects an AND with only one child.
        return terms.dropFirst().reduce(terms[0]) { NSCompoundPredicate(andPredicateWithSubpredicates: [$0, $1]) }
    }
}

/// Retain the live Spotlight query while its results are on screen.
@MainActor
final class IndexedFiles: NSObject {
    private var query = NSMetadataQuery()
    private var timeout: Task<Void, Never>?
    private var delivery: Task<Void, Never>?
    private var callback: (([FileItem]) -> Void)?
    private var includeHidden = false
    private var kind: FileKind?
    private var recent = false

    func start(_ search: FolderSearch, hidden: Bool, update: @escaping ([FileItem]) -> Void) -> Bool {
        stop()
        query = NSMetadataQuery()
        includeHidden = hidden
        callback = update
        kind = search.kind
        recent = search.recent
        query.searchScopes = [NSMetadataQueryLocalComputerScope]
        query.predicate = search.predicate
        query.sortDescriptors = [NSSortDescriptor(key: recent ? "kMDItemLastUsedDate" : "kMDItemFSContentChangeDate", ascending: false)]
        for event in [NSNotification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            NotificationCenter.default.addObserver(self, selector: #selector(queryChanged(_:)), name: event, object: query)
        }
        guard query.start() else { return false }
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            self?.changed()
        }
        return true
    }

    func stop() {
        timeout?.cancel()
        delivery?.cancel()
        NotificationCenter.default.removeObserver(self)
        if query.isStarted { query.stop() }
        callback = nil
    }

    @objc private func queryChanged(_ note: Notification) { changed() }

    private func changed() {
        timeout?.cancel()
        query.disableUpdates()
        let paths = (0..<query.resultCount).compactMap { index -> (String,Date?)? in
            guard let result = query.result(at: index) as? NSMetadataItem,
                  let path = result.value(forAttribute: "kMDItemPath") as? String else { return nil }
            return (path, result.value(forAttribute: "kMDItemLastUsedDate") as? Date)
        }
        query.enableUpdates()
        delivery?.cancel()
        let hidden = includeHidden, type = kind, filesOnly = recent
        delivery = Task.detached(priority: .userInitiated) { [weak self] in
            var files = [FileItem]()
            for (path,date) in paths {
                guard !Task.isCancelled else { return }
                if !hidden && path.contains("/.") { continue }
                let url = URL(fileURLWithPath: path)
                guard var item = FileSystemService.makeItem(url: url, includeHidden: hidden, countFolder: false),
                      hidden || !item.isHidden, type == nil || item.kind == type,
                      !filesOnly || (!item.isFolder && item.kind != .application) else { continue }
                item.lastOpenedAt = date ?? item.lastOpenedAt
                files.append(item)
                if files.count == 1000 { break }
            }
            await self?.publish(files)
        }
    }

    private func publish(_ files: [FileItem]) {
        if !Task.isCancelled { callback?(files) }
    }
}

extension AppState {
    var activeSearch: FolderSearch {
        FolderSearch(name: searchLabel, directory: searchScope == .mac ? nil : liveURL,
                     text: effectiveQueryForSearch, scope: searchScope, kind: searchKind, rules: rules, recent: recents, native: nativeSearch)
    }

    func openSearch(_ search: FolderSearch, navigate: Bool = true) {
        if navigate {
            if let root = search.directory { openLiveFolder(root) }
            else if currentLocation.isVirtual || loadError != nil { openLiveFolder(homeURL) }
        }
        clearSearchState()
        isSearchActive = true
        searchScope = search.scope
        searchText = search.text
        searchKind = search.kind
        rules = search.rules
        searchLabel = search.name
        recents = search.recent
        nativeSearch = search.native
        updateSearch()
    }

    func saveSearch(_ title: String) {
        var search = activeSearch
        search.name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !search.name.isEmpty else { return }
        if let index = savedSearches.firstIndex(where: { $0.name == search.name }) {
            search.id = savedSearches[index].id
            savedSearches[index] = search
        } else { savedSearches.append(search) }
        searchLabel = search.name
        showToast("Saved “\(search.name)”")
    }
}

struct FilterPanel: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Search filters", systemImage: "line.3.horizontal.decrease.circle").font(.headline)
            Picker("Search in", selection: Binding(get: {state.searchScope}, set: state.setSearchScope)) {
                ForEach(SearchScope.allCases.filter { state.mode == .live || $0 != .mac }, id:\.self) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
            if state.searchScope == .mac {
                Toggle("Include file contents", isOn: $state.rules.contents)
            }
            HStack {
                Picker("Kind", selection: $state.searchKind) {
                    Text("Any kind").tag(nil as FileKind?)
                    ForEach(FileKind.allCases, id:\.self) { Text($0.label).tag(Optional($0)) }
                }
                Picker("Size", selection: $state.rules.minimumMB) {
                    Text("Any size").tag(0)
                    ForEach([1,10,100,500,1000], id:\.self) { Text("≥ \($0) MB").tag($0) }
                }
            }
            HStack {
                Picker("Date", selection: $state.rules.dateField) {
                    ForEach(SearchRules.DateField.allCases, id:\.self) { Text($0.rawValue).tag($0) }
                }
                Picker("Within", selection: $state.rules.days) {
                    Text("Any time").tag(0)
                    ForEach([1,7,30,90,365], id:\.self) { Text("Last \($0) days").tag($0) }
                }.labelsHidden()
            }
            TextField("Tag name", text: $state.rules.tag)
            if state.searchScope == .mac {
                DisclosureGroup("Advanced criteria") {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Match", selection: $state.rules.match) {
                            ForEach(SearchRules.Match.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                        ForEach(state.rules.criteria.indices, id: \.self) { index in
                            HStack {
                                Picker("Field", selection: $state.rules.criteria[index].field) {
                                    ForEach(SearchRules.Field.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                                }.labelsHidden()
                                TextField("Value", text: $state.rules.criteria[index].value)
                                Button { state.rules.criteria.remove(at: index) } label: { Image(systemName: "minus.circle") }
                            }
                        }
                        Button { state.rules.criteria.append(.init()) } label: { Label("Add Criterion", systemImage: "plus") }
                    }.padding(.top, 8)
                }
            }
            if state.mode == .live {
                Divider()
                HStack {
                    TextField("Smart Folder name", text: $title)
                    Button(state.savedSearches.contains(where: {$0.name == title}) ? "Update" : "Save") {
                        state.saveSearch(title)
                        dismiss()
                    }.disabled(title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !state.hasQuery)
                }
            }
            HStack {
                Button("Reset") { state.rules = SearchRules(); state.searchKind = nil; state.recents = false; state.searchLabel = ""; state.updateSearch() }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .onChange(of: state.rules) { _,_ in state.updateSearch() }
        .onChange(of: state.searchKind) { _,_ in state.updateSearch() }
        .onAppear { title = state.savedSearches.contains(where: {$0.name == state.searchLabel}) ? state.searchLabel : "" }
        .textFieldStyle(.roundedBorder).padding(18).frame(width: 350)
    }
}
