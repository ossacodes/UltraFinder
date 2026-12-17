import SwiftUI
import AppKit

// MARK: - Icon / Grid view (responsive Finder-style grouped grid)

struct GridModeView: View {
    @EnvironmentObject private var state: AppState
    let paneWidth: CGFloat

    private let cellWidth: CGFloat = Theme.gridCellWidth
    private let cellHeight: CGFloat = Theme.gridCellHeight

    private var columns: Int { Theme.gridColumns(for: paneWidth - 16) }
    private var pitch: CGFloat { Theme.gridPitch(for: paneWidth - 16) }
    private var startX: CGFloat { Theme.gridStartX(for: paneWidth - 16) }

    var body: some View {
        GeometryReader { geometry in
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(state.groupedSections) { section in
                        Section {
                            ForEach(section.rows(columns: columns), id: \.first?.id) { row in
                                gridRow(row)
                                    .frame(height: row.endIndex == section.items.endIndex
                                           ? Theme.gridSectionPitch - Theme.gridFolderOffset
                                           : Theme.gridRowPitch, alignment: .top)
                            }
                        } header: {
                            sectionHeader(section)
                        }
                    }
                }
                .frame(width: max(0, paneWidth - 16), alignment: .topLeading)
                .padding(.top, 2)
                .padding(.bottom, 70)
                .frame(minHeight: geometry.size.height, alignment: .topLeading)
                .background(VisibleScroller().frame(width: 0, height: 0).allowsHitTesting(false))
                .background {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { state.clearSelection() }
                }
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
            .onChange(of: paneWidth) { _, _ in
                state.setGridColumnCount(columns)
            }
        }
        }
    }

    private func sectionHeader(_ section: GridSection) -> some View {
        ZStack(alignment: .topLeading) {
            Text(section.bucket.rawValue)
                .font(Theme.font(Theme.gridHeadingFontSize, .semibold))
                .kerning(0.24)
                .foregroundColor(Theme.sectionText)
                .fixedSize()
                .offset(x: startX - 1, y: -2)
            Rectangle()
                .fill(LinearGradient(colors: [Color.white.opacity(0.082), Color.white.opacity(0.066), Color.white.opacity(0.054)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: Theme.gridDividerWidth(for: paneWidth), height: 1)
                .offset(x: startX, y: Theme.gridDividerOffset)
        }
        .frame(width: paneWidth, height: Theme.gridFolderOffset, alignment: .topLeading)
    }

    private func gridRow(_ row: ArraySlice<FileItem>) -> some View {
        HStack(alignment: .top, spacing: pitch - cellWidth) {
            ForEach(row) { item in
                GridCellView(item: item, selected: state.selection.contains(item.id),
                             showCounts: state.showCounts, countText: item.countText,
                             sizeLabel: item.isFolder ? "" : item.sizeText)
                    .equatable()
                    .frame(width: cellWidth, height: cellHeight, alignment: .top)
                    .id(item.id)
            }
        }
        .padding(.leading, startX - (cellWidth - Theme.gridColumnWidth) / 2)
        .frame(width: paneWidth, alignment: .leading)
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
    let selected: Bool
    let showCounts: Bool
    let countText: String?
    let sizeLabel: String

    @EnvironmentObject private var state: AppState
    @State private var hovered = false

    static func == (lhs: GridCellView, rhs: GridCellView) -> Bool {
        lhs.item == rhs.item
            && lhs.selected == rhs.selected
            && lhs.showCounts == rhs.showCounts
            && lhs.countText == rhs.countText
            && lhs.sizeLabel == rhs.sizeLabel
    }

    var body: some View {
        let cellWidth = Theme.gridCellWidth
        let cellHeight = Theme.gridCellHeight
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
                    .frame(width: 92, height: 74)
                    .offset(y: -5)
            }

            ItemVisual(item: item, folderWidth: Theme.gridColumnWidth, glyphSize: 52)
                .frame(width: 96, height: 60, alignment: .bottom)

            // Name
            Text(item.name)
                .font(Theme.font(13, .regular))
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
                .offset(y: 66)

            // Count (folders) or kind
            if let count = countText, showCounts {
                Text(count)
                    .font(Theme.font(11, .regular))
                    .kerning(0)
                    .foregroundColor(selected ? Color.white.opacity(0.85) : Theme.countBlue)
                    .lineLimit(1)
                    .frame(width: cellWidth, alignment: .center)
                    .offset(y: 84)
            } else if item.kind != .folder {
                Text(sizeLabel)
                    .font(Theme.font(11, .regular))
                    .foregroundColor(Color.white.opacity(0.62))
                    .lineLimit(1)
                    .frame(width: cellWidth, alignment: .center)
                    .offset(y: 84)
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
        Divider()
        Button("Rename…") {
            prepare()
            state.activeSheet = .rename(item)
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
            if !state.showInspector { state.toggleInspector() }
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
