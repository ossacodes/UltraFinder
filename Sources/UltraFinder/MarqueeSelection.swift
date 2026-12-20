import SwiftUI
import AppKit

private struct ItemFrames: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func selectionFrame(_ id: String) -> some View {
        background {
            GeometryReader { geometry in
                Color.clear.preference(key: ItemFrames.self, value: [id: geometry.frame(in: .named("fileSelection"))])
            }.allowsHitTesting(false)
        }
    }
    func marqueeSelection(_ state: AppState) -> some View {
        modifier(MarqueeSelection(state: state))
    }
}

enum MarqueeGeometry {
    static func rect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(a.x-b.x), height: abs(a.y-b.y))
    }
    static func hits(_ rect: CGRect, frames: [String: CGRect]) -> Set<String> {
        Set(frames.filter { rect.intersects($0.value) }.keys)
    }
}

private struct MarqueeSelection: ViewModifier {
    @ObservedObject var state: AppState
    @State private var frames = [String: CGRect]()
    @State private var rect: CGRect?
    @State private var initial = Set<String>()

    func body(content: Content) -> some View {
        content
            .background {
                Color.clear.contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("fileSelection"))
                        .onChanged { value in
                            if rect == nil {
                                initial = NSEvent.modifierFlags.contains(.command) ? state.selection : []
                            }
                            let area = MarqueeGeometry.rect(value.startLocation, value.location)
                            rect = area
                            state.selection = initial.union(MarqueeGeometry.hits(area, frames: frames))
                            state.lastSelectedID = state.selection.first
                        }
                        .onEnded { _ in rect = nil })
                    .onTapGesture { state.clearSelection() }
            }
            .overlay(alignment: .topLeading) {
                if let rect {
                    Rectangle().fill(Color.accentColor.opacity(0.17))
                        .overlay(Rectangle().strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1))
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                        .allowsHitTesting(false)
                }
            }
            .coordinateSpace(name: "fileSelection")
            .onPreferenceChange(ItemFrames.self) { frames = $0 }
    }
}
