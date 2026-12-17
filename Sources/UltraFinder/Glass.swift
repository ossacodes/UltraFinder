import SwiftUI
import AppKit

/// AppKit samples the desktop for the window and the app content for floating panels.
struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blending: NSVisualEffectView.BlendingMode = .withinWindow
    var state: NSVisualEffectView.State = .active
    var emphasizesContrast = false

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = state
        view.isEmphasized = emphasizesContrast
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blending
        nsView.state = state
        nsView.isEmphasized = emphasizesContrast
    }
}

// Both panes share one live backdrop, so changes behind the window stay
// continuous across the divider. Only the surface tint differs.
struct WindowGlass: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if reduceTransparency {
            Color(hex: 0x303034)
        } else {
            VisualEffectView(material: .hudWindow, blending: .behindWindow)
        }
    }
}

struct SidebarGlassBackground: View {
    var body: some View {
        LinearGradient(
            colors: [Color(hex: 0x111210, alpha: 0.68), Color(hex: 0x111210, alpha: 0.72)],
            startPoint: .top, endPoint: .bottom
        )
        .overlay {
            LinearGradient(colors: [.white.opacity(0.055), .clear],
                           startPoint: .topLeading, endPoint: UnitPoint(x: 0.35, y: 0.18))
        }
        .allowsHitTesting(false)
    }
}

struct MainGlassBackground: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: Color(hex: 0x303136, alpha: 0.66), location: 0),
                .init(color: Color(hex: 0x222326, alpha: 0.64), location: 0.32),
                .init(color: Color(hex: 0x171819, alpha: 0.64), location: 0.76),
                .init(color: Color(hex: 0x141516, alpha: 0.67), location: 1)
            ],
            startPoint: .top, endPoint: .bottom
        )
        .allowsHitTesting(false)
    }
}
