import SwiftUI
import AppKit

enum DisplayFormat {
    static let dateTime: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    static let fullDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d MMM yyyy 'at' HH:mm:ss"
        return f
    }()

    static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d MMM yyyy"
        return f
    }()

    static func shortDate(_ date: Date) -> String {
        shortDateFormatter.string(from: date)
    }

    static func fullDate(_ date: Date) -> String {
        fullDateFormatter.string(from: date)
    }

    // Formatters are allocated once and reused: creating a DateFormatter per
    // row per render (hundreds of live items) was a measurable main-thread
    // cost. Only used from the main actor (views / AppState derived cache).
    private static func makeFormatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale.current
        f.dateFormat = format
        return f
    }

    private static let todayFormatter = makeFormatter("'Today', HH:mm")
    private static let yesterdayFormatter = makeFormatter("'Yesterday', HH:mm")
    private static let fullDateTimeFormatter = makeFormatter("d MMM yyyy, HH:mm")

    static func listDate(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return todayFormatter.string(from: date) }
        if cal.isDateInYesterday(date) { return yesterdayFormatter.string(from: date) }
        return fullDateTimeFormatter.string(from: date)
    }

    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
}

struct ListModeView: View {
    @EnvironmentObject private var state: AppState
    let paneWidth: CGFloat

    private let rowHeight: CGFloat = 32
    private let hPad: CGFloat = 16
    private var dateW: CGFloat { state.layout.showDate && paneWidth >= 465 ? 154 : 0 }
    private var sizeW: CGFloat { state.layout.showSize && paneWidth >= 345 ? 84 : 0 }
    private var kindW: CGFloat { state.layout.showKind && paneWidth >= 625 ? 128 : 0 }

    private var nameWidth: CGFloat {
        max(76, paneWidth - hPad * 2 - dateW - sizeW - kindW - 64)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 0) {
                        let items = state.flatSortedItems
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            ListRowView(
                                item: item, paneWidth: paneWidth, depth: state.listDepth[item.id] ?? 0, isExpanded: state.expanded[item.id] != nil,
                                selected: state.selection.contains(item.id),
                                isAlt: index % 2 == 1,
                                nameWidth: nameWidth,
                                dateText: DisplayFormat.listDate(item.modifiedAt),
                                sizeText: item.kind == .folder ? "—" : DisplayFormat.bytes(item.size),
                                kindText: item.kindText
                            )
                            .equatable()
                                .id(item.id)
                        }
                    }
                    .padding(.horizontal, hPad)
                    .padding(.top, 4)
                    .padding(.bottom, 80)
                    .frame(minHeight: geometry.size.height, alignment: .topLeading)
                    .background(VisibleScroller().frame(width: 0, height: 0).allowsHitTesting(false))
                .background {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { state.clearSelection() }
                    }
                }
                .onChange(of: state.scrollTarget) { _, target in
                    guard let target else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                    DispatchQueue.main.async { _ = state.consumeScrollTarget() }
                }
            }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            sortHeader(.name, title: "Name")
                .frame(width: nameWidth + 36, alignment: .leading)
            sortHeader(.dateModified, title: "Date Modified")
                .frame(width: dateW, alignment: .leading).clipped().opacity(dateW > 0 ? 1 : 0)
            sortHeader(.size, title: "Size")
                .frame(width: sizeW, alignment: .trailing).clipped().opacity(sizeW > 0 ? 1 : 0)
            sortHeader(.kind, title: "Kind")
                .frame(width: kindW, alignment: .leading).clipped().opacity(kindW > 0 ? 1 : 0)
                .padding(.leading, 12)
        }
        .padding(.horizontal, hPad)
        .frame(height: 34)
        .background(
            ZStack {
                Color(r: 28, g: 29, b: 31).opacity(0.72)
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).frame(maxHeight: .infinity, alignment: .bottom)
            }
        )
        .padding(.top, 2)
    }

    private func sortHeader(_ field: SortField, title: String) -> some View {
        Button {
            state.setSort(field: field)
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(Theme.font(12, .semibold))
                    .foregroundColor(state.sortField == field ? Color.white.opacity(0.9) : Color.white.opacity(0.52))
                if state.sortField == field {
                    Image(systemName: state.sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(Theme.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

}

/// One list row. Equatable over everything it displays, with cell-local
/// hover, so selection/hover changes redraw only the affected rows.
struct ListRowView: View, Equatable {
    let item: FileItem
    let paneWidth: CGFloat
    let depth: Int
    let isExpanded: Bool
    let selected: Bool
    let isAlt: Bool
    let nameWidth: CGFloat
    let dateText: String
    let sizeText: String
    let kindText: String

    @EnvironmentObject private var state: AppState
    @State private var hovered = false

    private let rowHeight: CGFloat = 32
    private var dateW: CGFloat { state.layout.showDate && paneWidth >= 465 ? 154 : 0 }
    private var sizeW: CGFloat { state.layout.showSize && paneWidth >= 345 ? 84 : 0 }
    private var kindW: CGFloat { state.layout.showKind && paneWidth >= 625 ? 128 : 0 }

    static func == (lhs: ListRowView, rhs: ListRowView) -> Bool {
        lhs.item == rhs.item && lhs.depth == rhs.depth && lhs.isExpanded == rhs.isExpanded && lhs.paneWidth == rhs.paneWidth
            && lhs.selected == rhs.selected
            && lhs.isAlt == rhs.isAlt
            && lhs.nameWidth == rhs.nameWidth
            && lhs.dateText == rhs.dateText
            && lhs.sizeText == rhs.sizeText
            && lhs.kindText == rhs.kindText
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                if item.isFolder && !state.isSearchActive {
                    Button { state.expand(item) } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                            .frame(width: 16, height: 26).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(isExpanded ? "Collapse" : "Expand")
                } else { Color.clear.frame(width: 16) }
                ItemMiniIcon(item: item, size: 23)
                    .frame(width: 26, height: 26)
                Text(item.name)
                    .font(Theme.font(state.layout.textSize + 0.5, selected ? .semibold : .regular))
                    .foregroundColor(selected ? .white : Theme.itemLabel)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
            }
            .padding(.leading, 4 + min(CGFloat(depth * 15), nameWidth * 0.45))
            .frame(width: nameWidth + 36, alignment: .leading)

            Text(dateText)
                .font(Theme.font(12.5, .regular))
                .foregroundColor(selected ? Color.white.opacity(0.9) : Color.white.opacity(0.58))
                .lineLimit(1)
                .frame(width: dateW, alignment: .leading).clipped().opacity(dateW > 0 ? 1 : 0)

            Text(sizeText)
                .font(Theme.font(12.5, .regular))
                .foregroundColor(selected ? Color.white.opacity(0.9) : Color.white.opacity(0.58))
                .lineLimit(1)
                .frame(width: sizeW, alignment: .trailing).clipped().opacity(sizeW > 0 ? 1 : 0)

            Text(kindText)
                .font(Theme.font(12.5, .regular))
                .foregroundColor(selected ? Color.white.opacity(0.9) : Color.white.opacity(0.58))
                .lineLimit(1)
                .frame(width: kindW, alignment: .leading).clipped().opacity(kindW > 0 ? 1 : 0)
                .padding(.leading, 12)
        }
        .frame(height: rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(selected ? Theme.accent.opacity(0.86) : (hovered ? Color.white.opacity(0.055) : (isAlt ? Color.white.opacity(0.022) : Color.clear)))
        )
        .contentShape(Rectangle())
        .modifier(FileDragModifier(item: item))
        .onTapGesture(count: 2) {
            state.selectOnly(item)
            state.open(item)
        }
        .simultaneousGesture(TapGesture(count: 1).onEnded {
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            state.handleClick(on: item, modifiers: flags)
        })
        .onHover { inside in hovered = inside }
        .contextMenu { ItemContextMenu(item: item) }
    }
}
