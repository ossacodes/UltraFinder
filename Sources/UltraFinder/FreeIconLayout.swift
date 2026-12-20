import SwiftUI

struct IconPosition: Codable, Equatable {
    var x: Double
    var y: Double
    func snapped(width: Double, height: Double) -> Self {
        Self(x: max(0, (x / width).rounded() * width), y: max(0, (y / height).rounded() * height))
    }
}

extension AppState {
    var positionKey: String { "uf.positions." + (folderViewKey ?? "none") }
    func positions() -> [String: IconPosition] {
        guard let data = UserDefaults.standard.data(forKey: positionKey) else { return [:] }
        return (try? JSONDecoder().decode([String: IconPosition].self, from: data)) ?? [:]
    }
    func savePositions(_ values: [String: IconPosition]) {
        if let data = try? JSONEncoder().encode(values) { UserDefaults.standard.set(data, forKey: positionKey) }
    }
    func cleanUpIcons() {
        savePositions([:])
        layout.freeIcons = true
        positionsRevision += 1
        rememberView()
        objectWillChange.send()
    }
}

struct FreeIconLayout: View {
    @EnvironmentObject var state: AppState
    let paneWidth: CGFloat
    @State private var positions = [String:IconPosition]()
    @State private var dragging: String?
    @State private var origin: IconPosition?
    private var cellW: CGFloat { state.layout.iconSize + 48 }
    private var cellH: CGFloat { state.layout.iconSize + 54 }
    private var columns: Int { max(1, Int(paneWidth / cellW)) }
    private func position(_ item: FileItem, index: Int) -> IconPosition {
        positions[item.id] ?? IconPosition(x: Double(index % columns) * cellW, y: Double(index / columns) * cellH)
    }
    var body: some View {
        let items = state.flatSortedItems
        let height = max(cellH, (items.enumerated().map { position($0.element, index: $0.offset).y }.max() ?? 0) + cellH)
        ScrollView {
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle()).onTapGesture { state.clearSelection() }
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let p = position(item, index: index)
                    VStack(spacing: 5) {
                        ItemVisual(item: item, folderWidth: state.layout.iconSize, glyphSize: state.layout.iconSize * 0.72)
                            .frame(height: state.layout.iconSize)
                        Text(item.displayName(showExtension: state.showExtensions)).lineLimit(2).font(.system(size: state.layout.textSize))
                            .padding(3).background(state.selection.contains(item.id) ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 5))
                    }
                    .frame(width: cellW, height: cellH)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { state.open(item) }
                    .onTapGesture { state.selectOnly(item) }
                    .gesture(DragGesture(minimumDistance: 5)
                        .onChanged { value in
                            if dragging != item.id { dragging = item.id; origin = p; state.selectOnly(item) }
                            guard let origin else { return }
                            positions[item.id] = IconPosition(x: min(max(0, origin.x + value.translation.width), max(0, paneWidth - cellW)),
                                                              y: max(0, origin.y + value.translation.height))
                        }.onEnded { _ in
                            if state.layout.snapIcons == true, let value = positions[item.id] {
                                positions[item.id] = value.snapped(width: cellW, height: cellH)
                            }
                            state.savePositions(positions)
                            dragging = nil
                            origin = nil
                        })
                    .contextMenu { ItemContextMenu(item: item) }
                    .modifier(FileDropModifier(destination: item.isFolder ? item.url : nil))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.name)
                    .accessibilityValue(state.selection.contains(item.id) ? "Selected" : item.kindText)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { state.selectOnly(item) }
                    .accessibilityAction(named: Text("Open")) { state.open(item) }
                    .offset(x: p.x, y: p.y)
                }
            }.frame(width: paneWidth, height: height + 50)
        }
        .background { FolderBackdrop(options: state.layout).allowsHitTesting(false) }
        .onAppear { positions = state.positions() }
        .onChange(of: state.positionKey) { _,_ in positions = state.positions() }
        .onChange(of: state.positionsRevision) { _,_ in positions = state.positions() }
    }
}
