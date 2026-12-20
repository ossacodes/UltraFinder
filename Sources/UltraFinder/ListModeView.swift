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

    /// Hide secondary columns before the Name column is squeezed out. Optional
    /// columns (Created, Tags, and so on) remain available when explicitly
    /// enabled in View Options.
    private var columns: [DetailColumn] {
        state.layout.columns.filter { column in
            switch column {
            case .modified: return paneWidth >= 465
            case .size: return paneWidth >= 345
            case .kind: return paneWidth >= 625
            default: return true
            }
        }
    }
    private var nameWidth: CGFloat {
        max(76, paneWidth - hPad * 2 - columns.reduce(0) { $0 + state.layout.width(for: $1) } - 48)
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
                                layout: state.layout,
                                columns: columns,
                                isSearchActive: state.isSearchActive,
                                showExtensions: state.showExtensions,
                                dateText: DisplayFormat.listDate(item.modifiedAt),
                                sizeText: item.kind == .folder ? "—" : DisplayFormat.bytes(item.size),
                                kindText: item.kindText
                            )
                            .equatable()
                            .selectionFrame(item.id)
                                .id(item.id)
                        }
                    }
                    .padding(.horizontal, hPad)
                    .padding(.top, 4)
                    .padding(.bottom, 80)
                    .frame(minHeight: geometry.size.height, alignment: .topLeading)
                    .background(VisibleScroller().frame(width: 0, height: 0).allowsHitTesting(false))
                    .marqueeSelection(state)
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
            ForEach(columns) { column in
                HStack(spacing: 0) {
                    if let field = column.sortField {
                        sortHeader(field, title: column.rawValue)
                    } else {
                        Text(column.rawValue).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    ColumnResizeHandle(width: state.layout.width(for: column)) { width in
                        var widths = state.layout.columnWidths ?? [:]
                        widths[column.rawValue] = Double(width)
                        state.layout.columnWidths = widths
                        state.rememberView()
                    }
                }
                .padding(.leading, 8)
                .frame(width: state.layout.width(for: column))
                .contextMenu {
                    Button("Move Left") { moveColumn(column, delta: -1) }
                    Button("Move Right") { moveColumn(column, delta: 1) }
                }
            }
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

    private func moveColumn(_ column: DetailColumn, delta: Int) {
        var order = state.layout.columnOrder ?? DetailColumn.allCases
        guard let i = order.firstIndex(of: column), order.indices.contains(i + delta) else { return }
        order.swapAt(i, i + delta)
        state.layout.columnOrder = order
        state.rememberView()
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
    let layout: ViewOptions
    let columns: [DetailColumn]
    let isSearchActive: Bool
    let showExtensions: Bool
    let dateText: String
    let sizeText: String
    let kindText: String

    @EnvironmentObject private var state: AppState
    @State private var hovered = false

    private let rowHeight: CGFloat = 32

    static func == (lhs: ListRowView, rhs: ListRowView) -> Bool {
        lhs.item == rhs.item && lhs.depth == rhs.depth && lhs.isExpanded == rhs.isExpanded && lhs.paneWidth == rhs.paneWidth
            && lhs.selected == rhs.selected
            && lhs.isAlt == rhs.isAlt
            && lhs.nameWidth == rhs.nameWidth
            && lhs.layout == rhs.layout
            && lhs.columns == rhs.columns
            && lhs.isSearchActive == rhs.isSearchActive
            && lhs.showExtensions == rhs.showExtensions
            && lhs.dateText == rhs.dateText
            && lhs.sizeText == rhs.sizeText
            && lhs.kindText == rhs.kindText
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                if item.isFolder && !isSearchActive {
                    Button { state.expand(item) } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                            .frame(width: 16, height: 26).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(isExpanded ? "Collapse" : "Expand")
                } else { Color.clear.frame(width: 16) }
                ItemMiniIcon(item: item, size: 23)
                    .frame(width: 26, height: 26)
                InlineFilename(item: item)
                    .font(Theme.font(layout.textSize + 0.5, selected ? .semibold : .regular))
                    .foregroundColor(selected ? .white : Theme.itemLabel)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
            }
            .padding(.leading, 4 + min(CGFloat(depth * 15), nameWidth * 0.45))
            .frame(width: nameWidth + 36, alignment: .leading)

            ForEach(columns) { column in
                Text(column.text(item))
                    .font(Theme.font(12.5, .regular))
                    .foregroundColor(selected ? Color.white.opacity(0.9) : Color.white.opacity(0.58))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, 8)
                    .padding(.trailing, 8)
                    .frame(width: layout.width(for: column), alignment: column == .size ? .trailing : .leading)
                    .clipped()
            }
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
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.name)
        .accessibilityValue(selected ? "Selected" : item.kindText)
        .accessibilityAction(named: Text("Open")) { state.open(item) }
    }
}
