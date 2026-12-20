import SwiftUI
import AppKit

struct ColumnsModeView: View {
    @EnvironmentObject private var state: AppState
    let paneWidth: CGFloat
    @State private var chain: [FileItem] = []
    @State private var hoveredID: String?
    /// Children per chain folder, loaded asynchronously. Previously these
    /// were listed synchronously inside `body` (disk I/O + child counts on
    /// the main actor on every render — very laggy in Live mode).
    @State private var loadedChildren: [String: [FileItem]] = [:]
    @State private var refreshRevision = 0

    private let columnWidth: CGFloat = 236
    private let rowHeight: CGFloat = 28

    private var chainKey: String {
        chain.map(\.id).joined(separator: "|")
            + "#" + String(describing: state.sortField) + (state.sortAscending ? "↑" : "↓")
            + (state.showHiddenFiles ? "#h" : "")
            + "#" + String(refreshRevision)
    }

    private var columns: [[FileItem]] {
        var result: [[FileItem]] = [state.flatSortedItems]
        for item in chain where item.isDirectory {
            guard let kids = loadedChildren[item.id] else { break }
            result.append(kids)
        }
        return result
    }

    private func loadChainChildren() async {
        let snapshot = chain
        var cache: [String: [FileItem]] = [:]
        for item in snapshot where item.isDirectory {
            if Task.isCancelled { return }
            if let nodeID = item.demoNodeID,
               let root = state.demoRoots[state.currentLocation],
               let node = DemoTree.find(nodeID, in: root) {
                cache[item.id] = state.sortItems(DemoTree.items(from: node.children))
            } else if let url = item.url {
                let includeHidden = state.showHiddenFiles
                let list: [FileItem] = await Task.detached(priority: .userInitiated) {
                    (try? FileSystemService.list(directory: url, includeHidden: includeHidden)) ?? []
                }.value
                cache[item.id] = state.sortItems(list)
            } else {
                cache[item.id] = []
            }
        }
        guard !Task.isCancelled, chain.map(\.id) == snapshot.map(\.id) else { return }
        loadedChildren = cache
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    let cols = columns
                    ForEach(Array(cols.enumerated()), id: \.offset) { index, items in
                        column(items, index: index)
                            .frame(width: columnWidth, height: 760, alignment: .topLeading)
                        Rectangle()
                            .fill(Color.white.opacity(0.075))
                            .frame(width: 1)
                    }
                    previewColumn
                        .frame(minWidth: max(230, paneWidth - 500), maxWidth: .infinity, minHeight: 760, alignment: .top)
                }
                .frame(height: 760, alignment: .topLeading)
            }
            .task(id: chainKey) {
                await loadChainChildren()
            }
            .onChange(of: state.items) { _, _ in
                // Root metadata changed (for example a child was added): reload
                // the deeper columns too, not only the first one.
                refreshRevision += 1
            }
            .onChange(of: state.flatSortedItems.map(\.id)) { _, ids in
                // Search/filter changes can invalidate the chain without
                // changing the item set. Truncate at the first folder that is
                // no longer visible instead of showing stale child columns.
                let visible = Set(ids)
                if let firstInvalid = chain.firstIndex(where: { !visible.contains($0.id) }) {
                    chain = Array(chain.prefix(firstInvalid))
                    loadedChildren = [:]
                }
            }
            .onChange(of: chain.count) { _, count in
                if count > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            proxy.scrollTo("end", anchor: .trailing)
                        }
                    }
                }
            }
        }
    }

    private func column(_ items: [FileItem], index: Int) -> some View {
        let selectedID = index < chain.count ? chain[index].id : nil
        return ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(spacing: 2) {
                if items.isEmpty {
                    Text("No items")
                        .font(Theme.font(12.5, .regular))
                        .foregroundColor(Color.white.opacity(0.34))
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 40)
                }
                ForEach(items) { item in
                    let selected = selectedID == item.id || (index == chain.count && state.selection.contains(item.id) && !chain.contains(where: { $0.id == item.id }))
                    columnRow(item, selected: selected, columnIndex: index)
                        .id("col-\(index)-\(item.id)")
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .padding(.bottom, 70)
            .frame(minHeight: 760, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(VisibleScroller().frame(width: 0, height: 0).allowsHitTesting(false))
                .background {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture {
                        chain = []
                        state.clearSelection()
                    }
            }
        }
        .background(index % 2 == 0 ? Color.clear : Color.white.opacity(0.012))
    }

    private func columnRow(_ item: FileItem, selected: Bool, columnIndex: Int) -> some View {
        let hovered = hoveredID == "\(columnIndex)-\(item.id)"
        return HStack(spacing: 8) {
            ItemMiniIcon(item: item, size: 21)
                .frame(width: 24, height: 24)
            Text(item.displayName(showExtension: state.showExtensions))
                .font(Theme.font(13, selected ? .semibold : .regular))
                .foregroundColor(selected ? .white : Theme.itemLabel)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 2)
            if item.isDirectory {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(Color.white.opacity(selected ? 0.85 : 0.32))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .fill(selected ? Theme.accent.opacity(0.86) : (hovered ? Color.white.opacity(0.055) : Color.clear))
        )
        .contentShape(Rectangle())
        .modifier(FileDragModifier(item: item))
        .onTapGesture(count: 2) {
            state.selectOnly(item)
            chain = []
            state.open(item)
        }
        .simultaneousGesture(TapGesture(count: 1).onEnded {
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            if flags.contains(.command) {
                // Let the user multi-select within a column via state, but keep the column chain intact.
                state.handleClick(on: item, modifiers: flags)
            } else {
                chain = Array(chain.prefix(columnIndex)) + [item]
                state.selectOnly(item)
            }
        })
        .onHover { inside in
            if inside { hoveredID = "\(columnIndex)-\(item.id)" }
            else if hoveredID == "\(columnIndex)-\(item.id)" { hoveredID = nil }
        }
        .contextMenu { ItemContextMenu(item: item) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(item.name))
        .accessibilityValue(Text(selected ? "Selected" : item.kindText))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            chain = Array(chain.prefix(columnIndex)) + [item]
            state.selectOnly(item)
        }
        .accessibilityAction(named: Text("Open")) {
            state.selectOnly(item)
            chain = []
            state.open(item)
        }
    }

    private var previewColumn: some View {
        let item = chain.last ?? state.primarySelectedItem
        return VStack(spacing: 12) {
            if let item {
                ItemVisual(item: item, folderWidth: 84, glyphSize: 68)
                    .padding(.top, 36)
                Text(item.displayName(showExtension: state.showExtensions))
                    .font(Theme.font(15, .semibold))
                    .foregroundColor(.white.opacity(0.94))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 24)
                Text(item.kind == .folder ? (item.countText ?? "Folder") : item.kindText)
                    .font(Theme.font(13, .regular))
                    .foregroundColor(item.kind == .folder ? Theme.countBlue : Color.white.opacity(0.55))
                VStack(spacing: 5) {
                    if item.kind != .folder {
                        previewLine("Size", DisplayFormat.bytes(item.size))
                    }
                    previewLine("Modified", DisplayFormat.listDate(item.modifiedAt))
                    previewLine("Created", DisplayFormat.shortDate(item.createdAt))
                }
                .padding(.top, 8)
                .padding(.horizontal, 26)

                if item.isDirectory {
                    Button {
                        state.selectOnly(item)
                        chain = []
                        state.open(item)
                    } label: {
                        Label("Open Folder", systemImage: "arrow.right.circle.fill")
                            .font(Theme.font(13, .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .frame(height: 34)
                            .background(Capsule().fill(Theme.accent.opacity(0.85)))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 10)
                } else {
                    Button {
                        state.selectOnly(item)
                        state.quickLook = QuickLookPayload(item: item)
                    } label: {
                        Label("Quick Look", systemImage: "eye.fill")
                            .font(Theme.font(13, .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .frame(height: 34)
                            .background(Capsule().fill(Color.white.opacity(0.10)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 10)
                }
            } else {
                FolderIconView(width: 84, height: 69)
                    .padding(.top, 40)
                Text(state.displayTitle)
                    .font(Theme.font(15, .semibold))
                    .foregroundColor(.white.opacity(0.92))
                Text("\(state.filteredItems.count) items · Select a folder to peek inside")
                    .font(Theme.font(12.5, .regular))
                    .foregroundColor(Color.white.opacity(0.48))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .id("end")
    }

    private func previewLine(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(Theme.font(12, .regular))
                .foregroundColor(Color.white.opacity(0.42))
            Spacer(minLength: 8)
            Text(value)
                .font(Theme.font(12, .medium))
                .foregroundColor(Color.white.opacity(0.78))
        }
    }
}
