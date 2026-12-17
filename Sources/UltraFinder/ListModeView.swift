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
    private let dateW: CGFloat = 154
    private let sizeW: CGFloat = 84
    private let kindW: CGFloat = 128

    private var nameWidth: CGFloat {
        max(140, paneWidth - hPad * 2 - dateW - sizeW - kindW - 36)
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
                                item: item,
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
                .frame(width: dateW, alignment: .leading)
            sortHeader(.size, title: "Size")
                .frame(width: sizeW, alignment: .trailing)
            sortHeader(.kind, title: "Kind")
                .frame(width: kindW, alignment: .leading)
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
    let selected: Bool
    let isAlt: Bool
    let nameWidth: CGFloat
    let dateText: String
    let sizeText: String
    let kindText: String

    @EnvironmentObject private var state: AppState
    @State private var hovered = false

    private let rowHeight: CGFloat = 32
    private let dateW: CGFloat = 154
    private let sizeW: CGFloat = 84
    private let kindW: CGFloat = 128

    static func == (lhs: ListRowView, rhs: ListRowView) -> Bool {
        lhs.item == rhs.item
            && lhs.selected == rhs.selected
            && lhs.isAlt == rhs.isAlt
            && lhs.nameWidth == rhs.nameWidth
            && lhs.dateText == rhs.dateText
            && lhs.sizeText == rhs.sizeText
            && lhs.kindText == rhs.kindText
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 9) {
                ItemMiniIcon(item: item, size: 23)
                    .frame(width: 26, height: 26)
                Text(item.name)
                    .font(Theme.font(13.5, selected ? .semibold : .regular))
                    .foregroundColor(selected ? .white : Theme.itemLabel)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
            }
            .padding(.leading, 6)
            .frame(width: nameWidth + 36, alignment: .leading)

            Text(dateText)
                .font(Theme.font(12.5, .regular))
                .foregroundColor(selected ? Color.white.opacity(0.9) : Color.white.opacity(0.58))
                .lineLimit(1)
                .frame(width: dateW, alignment: .leading)

            Text(sizeText)
                .font(Theme.font(12.5, .regular))
                .foregroundColor(selected ? Color.white.opacity(0.9) : Color.white.opacity(0.58))
                .lineLimit(1)
                .frame(width: sizeW, alignment: .trailing)

            Text(kindText)
                .font(Theme.font(12.5, .regular))
                .foregroundColor(selected ? Color.white.opacity(0.9) : Color.white.opacity(0.58))
                .lineLimit(1)
                .frame(width: kindW, alignment: .leading)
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
