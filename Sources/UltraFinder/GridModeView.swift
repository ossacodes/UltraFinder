import SwiftUI
import AppKit

// MARK: - Icon / Grid view (responsive Finder-style grouped grid)

struct GridModeView: View {
    @EnvironmentObject private var state: AppState
    let paneWidth: CGFloat
    private var desktopStacks: Bool { state.desktopStacksActive }
    private var sections: [GridSection] { state.displaySections }

    private var cellWidth: CGFloat { state.layout.iconSize + 48 }
    private var cellHeight: CGFloat { state.layout.iconSize + 36 + max(0, state.layout.textSize - 13) * 2 }

    private var usableWidth: CGFloat { max(cellWidth, paneWidth - 16) }
    private var columns: Int { max(1, Int((usableWidth + state.layout.spacing) / (cellWidth + state.layout.spacing))) }
    private var pitch: CGFloat { columns > 1 ? (usableWidth - cellWidth) / CGFloat(columns - 1) : cellWidth }
    private var startX: CGFloat { 24 }

    var body: some View {
        GeometryReader { geometry in
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(sections) { section in
                        Section {
                            if desktopStacks && !state.openDesktopStacks.contains(section.title) {
                                stackTile(section)
                            }
                            ForEach(section.rows(columns: columns).filter { _ in
                                desktopStacks ? state.openDesktopStacks.contains(section.title) : !state.collapsedGroups.contains(section.title)
                            }, id: \.first?.id) { row in
                                gridRow(row)
                                    .frame(height: row.endIndex == section.items.endIndex
                                           ? cellHeight + 18
                                           : cellHeight + 10 + state.layout.spacing / 2, alignment: .top)
                            }
                        } header: {
                            if !section.title.isEmpty { sectionHeader(section) }
                        }
                    }
                }
                .frame(width: max(0, paneWidth - 16), alignment: .topLeading)
                .padding(.top, 2)
                .padding(.bottom, 70)
                .frame(minHeight: geometry.size.height, alignment: .topLeading)
                .background(VisibleScroller().frame(width: 0, height: 0).allowsHitTesting(false))
                .marqueeSelection(state)
            }
            .background {
                FolderBackdrop(options: state.layout).allowsHitTesting(false)
            }
            .onChange(of: state.scrollTarget) { _, target in
                guard let target else { return }
                withAnimation(.easeInOut(duration: 0.22)) {
                    proxy.scrollTo(target, anchor: .center)
                }
                DispatchQueue.main.async { _ = state.consumeScrollTarget() }
            }
            .onAppear {
                state.setGridColumnCount(columns)
                if let id = state.lastSelectedID {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
            .onChange(of: columns) { _, _ in
                state.setGridColumnCount(columns)
            }
        }
        }
    }

    private func stackTile(_ section: GridSection) -> some View {
        Button {
            state.openDesktopStacks.insert(section.title)
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    ForEach(Array(section.items.prefix(3).enumerated()), id: \.element.id) { index, item in
                        ItemVisual(item: item, folderWidth: state.layout.iconSize * 0.8, glyphSize: state.layout.iconSize * 0.65)
                            .rotationEffect(.degrees(Double(index - 1) * 9))
                            .offset(x: CGFloat(index - 1) * 5, y: CGFloat(2 - index) * -4)
                    }
                }.frame(width: state.layout.iconSize + 18, height: state.layout.iconSize)
                Text("\(section.title) · \(section.items.count)")
                    .font(.system(size: state.layout.textSize, weight: .medium))
                    .lineLimit(2)
            }.frame(width: cellWidth, height: cellHeight, alignment: .top)
        }.buttonStyle(.plain).padding(.leading, startX)
         .accessibilityLabel("Open \(section.title) stack")
    }

    private func sectionHeader(_ section: GridSection) -> some View {
        ZStack(alignment: .topLeading) {
            Button {
                if desktopStacks {
                    if state.openDesktopStacks.contains(section.title) { state.openDesktopStacks.remove(section.title) }
                    else { state.openDesktopStacks.insert(section.title) }
                } else { state.toggleStack(section.title) }
            } label: {
                HStack(spacing: 7) {
                    Text(section.title)
                    if desktopStacks ? !state.openDesktopStacks.contains(section.title) : state.collapsedGroups.contains(section.title) {
                        Text("\(section.items.count)").font(.caption).foregroundStyle(.secondary)
                    }
                    Image(systemName: (desktopStacks ? !state.openDesktopStacks.contains(section.title) : state.collapsedGroups.contains(section.title)) ? "chevron.right" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                }
            }.buttonStyle(.plain)
                .font(Theme.font(Theme.gridHeadingFontSize, .semibold))
                .kerning(0.24)
                .foregroundColor(Theme.sectionText)
                .fixedSize()
                .offset(x: startX - 1, y: -2)
            Rectangle()
                .fill(LinearGradient(colors: [Color.white.opacity(0.082), Color.white.opacity(0.066), Color.white.opacity(0.054)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: Theme.gridDividerWidth(for: usableWidth), height: 1)
                .offset(x: startX, y: Theme.gridDividerOffset)
        }
        .frame(width: usableWidth, height: Theme.gridFolderOffset, alignment: .topLeading)
    }

    private func gridRow(_ row: ArraySlice<FileItem>) -> some View {
        HStack(alignment: .top, spacing: pitch - cellWidth) {
            ForEach(row) { item in
                GridCellView(item: item, layout: state.layout, selected: state.selection.contains(item.id),
                             showCounts: state.showCounts, countText: item.countText,
                             sizeLabel: item.isFolder ? "" : item.sizeText, showExtensions: state.showExtensions)
                    .equatable()
                    .frame(width: cellWidth, height: cellHeight, alignment: .top)
                    .selectionFrame(item.id)
                    .id(item.id)
            }
        }
        .padding(.leading, columns == 1 ? max(0, (usableWidth - cellWidth) / 2) : 0)
        .frame(width: usableWidth, alignment: .leading)
    }
}

extension GridSection {
    // Give each lazy row its first file's identity. Numeric row indices repeat
    // across date groups, which can make SwiftUI reuse another group's row.
    func rows(columns: Int) -> [ArraySlice<FileItem>] {
        stride(from: 0, to: items.count, by: columns).map { start in
            items[start..<min(start + columns, items.count)]
        }
    }
}

/// One icon-grid cell. Equatable over everything it displays, and hover is
/// cell-local state — so moving the mouse or changing the selection redraws
/// only the affected cell(s), not the whole folder's worth of Canvas icons.
struct GridCellView: View, Equatable {
    let item: FileItem
    let layout: ViewOptions
    let selected: Bool
    let showCounts: Bool
    let countText: String?
    let sizeLabel: String
    let showExtensions: Bool

    @EnvironmentObject private var state: AppState
    @State private var hovered = false

    static func == (lhs: GridCellView, rhs: GridCellView) -> Bool {
        lhs.item == rhs.item && lhs.layout == rhs.layout
            && lhs.selected == rhs.selected
            && lhs.showCounts == rhs.showCounts
            && lhs.countText == rhs.countText
            && lhs.sizeLabel == rhs.sizeLabel
            && lhs.showExtensions == rhs.showExtensions
    }

    var body: some View {
        let cellWidth = layout.iconSize + 48
        let cellHeight = layout.iconSize + 36 + max(0, layout.textSize - 13) * 2
        let iconHeight = layout.iconSize * 0.835
        let isHovered = hovered && !selected

        return ZStack(alignment: .top) {
            // Hover / selection halo behind the icon
            if selected || isHovered {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(selected ? 0.085 : 0.045))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(selected ? Theme.accent.opacity(0.75) : Color.white.opacity(0.10), lineWidth: 1)
                    )
                    .frame(width: layout.iconSize + 20, height: iconHeight + 14)
                    .offset(y: -5)
            }

            ItemVisual(item: item, folderWidth: layout.iconSize, glyphSize: layout.iconSize * 0.72)
                .frame(width: layout.iconSize + 24, height: iconHeight, alignment: .bottom)

            // Name
            InlineFilename(item: item)
                .font(Theme.font(layout.textSize, .regular))
                .kerning(0.15)
                .foregroundColor(selected ? Color.white : Theme.itemLabel)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? Theme.accent : Color.clear)
                )
                .frame(width: cellWidth, alignment: .center)
                .offset(y: iconHeight + 6)

            // Count (folders) or kind
            if let count = countText, showCounts {
                Text(count)
                    .font(Theme.font(11, .regular))
                    .kerning(0)
                    .foregroundColor(selected ? Color.white.opacity(0.85) : Theme.countBlue)
                    .lineLimit(1)
                    .frame(width: cellWidth, alignment: .center)
                    .offset(y: iconHeight + layout.textSize + 11)
            } else if item.kind != .folder {
                Text(sizeLabel)
                    .font(Theme.font(11, .regular))
                    .foregroundColor(Color.white.opacity(0.62))
                    .lineLimit(1)
                    .frame(width: cellWidth, alignment: .center)
                    .offset(y: iconHeight + layout.textSize + 11)
            }
        }
        .frame(width: cellWidth, height: cellHeight, alignment: .top)
        .contentShape(Rectangle())
        .modifier(FileDragModifier(item: item))
        .onTapGesture(count: 2) {
            state.clearSelection()
            state.selectOnly(item)
            state.open(item)
        }
        .simultaneousGesture(TapGesture(count: 1).onEnded {
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            state.handleClick(on: item, modifiers: flags)
        })
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.10)) { hovered = inside }
        }
        .contextMenu {
            ItemContextMenu(item: item)
        }
        .help("\(item.name) — \(item.kindText)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityValue(selected ? "Selected" : item.kindText)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { state.selectOnly(item) }
        .accessibilityAction(named: Text("Open")) { state.open(item) }
    }
}

// MARK: - Shared context menu

struct ItemContextMenu: View {
    @EnvironmentObject private var state: AppState
    let item: FileItem

    private func prepare() {
        if !state.selection.contains(item.id) {
            state.selectOnly(item)
        }
    }

    var body: some View {
        Button("Open") {
            prepare()
            state.open(item)
        }
        Button("Quick Look") {
            prepare()
            state.quickLook = QuickLookPayload(item: item)
        }
        if state.mode == .live, let url = item.url {
            let targets = state.selection.contains(item.id) ? state.selectedItems : [item]
            let urls = targets.compactMap(\.url)
            if ["dmg", "iso", "sparseimage", "sparsebundle"].contains(url.pathExtension.lowercased()) {
                Button("Mount Disk Image") { if !SystemTools.mountImage(url) { state.showToast("Couldn’t mount image") } }
            }
            if item.isPackage || item.kind == .application {
                Button("Show Package Contents") { state.openLiveFolder(url) }
            }
            if let values = try? url.resourceValues(forKeys: [.isAliasFileKey]), values.isAliasFile == true {
                Button("Show Original") {
                    do {
                        let original = try URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])
                        NSWorkspace.shared.activateFileViewerSelecting([original])
                    } catch { state.showToast(error.localizedDescription, symbol: "exclamationmark.triangle") }
                }
            }
            Button {
                do {
                    var values = try url.resourceValues(forKeys: [.isUserImmutableKey])
                    let locked = values.isUserImmutable == true
                    values.isUserImmutable = !locked
                    var target = url
                    try target.setResourceValues(values)
                    // The file's Finder flags changed, not its displayed
                    // metadata. The menu label re-reads the immutable flag on
                    // next open, so no folder reload is needed.
                    state.showToast(locked ? "Unlocked" : "Locked", symbol: locked ? "lock.open" : "lock")
                } catch { state.showToast(error.localizedDescription, symbol: "exclamationmark.triangle") }
            } label: {
                Label(((try? url.resourceValues(forKeys: [.isUserImmutableKey]).isUserImmutable) == true) ? "Unlock" : "Lock", systemImage: "lock")
            }
            Button("Delete Immediately…", role: .destructive) { state.deleteImmediately(targets.compactMap(\.url)) }
            if state.inTrash { Button("Put Back") { state.putBack(url) } }
            if item.isFolder {
                Button("Open in New Tab") { state.newTab(); state.openLiveFolder(url) }
                Button("Open in New Window") { AppDelegate.shared.newWindow(at: url) }
                Button("Add to Favourites") { state.pinFolder(url) }
            }
            if url.pathExtension.lowercased() == "zip" {
                Button("Extract ZIP") {
                    Task {
                        do {
                            let result = try await Task.detached(priority: .userInitiated) {
                                try FileSystemService.extractZip(url)
                            }.value
                            state.recordMoves(created: [result])
                            if !state.upsertLiveItems([result]) { state.refreshAfterDrop() }
                            state.showToast("Extracted to “\(result.lastPathComponent)”")
                        } catch {
                            state.showToast(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
                        }
                    }
                }
            }
            if targets.count > 1 && !state.isDeepSearchResult {
                Button("New Folder with Selection") { prepare(); state.groupSelection() }
            }
            QuickActionsMenu(items: targets)
            Button { state.itemEditor = .tags(urls) } label: { Label("Tags…", systemImage: "tag") }
            if urls.count == 1 {
                Button { state.itemEditor = .icon(url) } label: { Label("Customize Icon…", systemImage: "paintpalette") }
            }
            ShareLink(items: urls) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            Button { state.itemEditor = .burn(urls) } label: { Label("Burn to Disc…", systemImage: "opticaldiscdrive") }
            if !item.isFolder {
                Menu("Open With") {
                    let apps = NSWorkspace.shared.urlsForApplications(toOpen: url)
                    ForEach(apps, id: \.self) { app in
                        Button(FileManager.default.displayName(atPath: app.path)) {
                            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                        }
                    }
                    DefaultAppMenu(url: url)
                    if apps.isEmpty {
                        Text("No applications found")
                    }
                }
            }
            Button("Make Alias") {
                do {
                    let alias = try FileSystemService.makeAlias(for: url)
                    state.recordMoves(created: [alias])
                    if !state.upsertLiveItems([alias]) { state.refreshAfterDrop() }
                    state.showToast("Alias created")
                } catch {
                    state.showToast("Couldn’t create alias: \(error.localizedDescription)", symbol: "exclamationmark.triangle.fill")
                }
            }
        }
        Divider()
        if state.mode == .live && state.selection.contains(item.id) && state.selection.count > 1 {
            Button("Rename \(state.selection.count) Items…") { state.batchRename = state.selectedItems.compactMap(\.url) }
        } else {
            Button("Rename…") {
                prepare()
                if state.mode == .live { state.inlineRenameID = item.id }
                else { state.activeSheet = .rename(item) }
            }
        }
        Button("Duplicate") {
            prepare()
            state.duplicateSelected()
        }
        Button("Compress") {
            prepare()
            state.compressSelected()
        }
        Divider()
        Button("Copy") {
            prepare()
            state.copySelected()
        }
        Button("Cut") {
            prepare()
            state.cutSelected()
        }
        Button("Paste") {
            state.paste()
        }
        .disabled(!state.canPaste)
        Button("Copy Path") {
            state.copyPath(of: item)
        }
        Divider()
        Button("Get Info") {
            prepare()
            if state.mode == .live { InfoWindows.shared.show(item, state: state) }
            else if !state.showInspector { state.toggleInspector() }
        }
        Button("Reveal in Finder") {
            state.revealInFinder(item)
        }
        Button("Move to Trash") {
            prepare()
            state.trashSelected()
        }
    }
}
