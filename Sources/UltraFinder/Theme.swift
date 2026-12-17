import SwiftUI
import AppKit

/// Design tokens for UltraFinder. The interface is a native, full-size macOS
/// window: the sidebar and the main glass pane fill the whole window edge to
/// edge, and every measurement below is expressed in window points.
enum Theme {
    // MARK: Window geometry
    static let defaultWindowSize = CGSize(width: 1044, height: 780)
    static let minWindowSize = NSSize(width: 760, height: 520)
    static let windowCornerRadius: CGFloat = 28
    static let headerHeight: CGFloat = 68
    static let statusBarHeight: CGFloat = 26

    // MARK: Responsive sidebar
    static let sidebarMinWidth: CGFloat = 180
    static let sidebarMaxWidth: CGFloat = 220
    /// The sidebar takes roughly 19% of the window width (standard Finder
    /// density), clamped to a comfortable range, so it grows and shrinks
    /// fluidly with the window without ever dominating the main pane.
    static func sidebarWidth(for windowWidth: CGFloat) -> CGFloat {
        let scaled = (windowWidth * 0.19).rounded()
        return min(sidebarMaxWidth, max(sidebarMinWidth, scaled))
    }

    // Sidebar internals (window-point geometry inside the sidebar)
    /// Empty strip at the very top that leaves room for the native macOS
    /// traffic lights and acts as a window drag handle.
    static let sidebarDragHeight: CGFloat = 60
    static let sidebarPillX: CGFloat = 12
    static let sidebarRowHeight: CGFloat = 36
    static let sidebarRowSpacing: CGFloat = 1
    static let sidebarPillCornerRadius: CGFloat = 11
    /// Icon centre, measured from the leading edge of the selection pill.
    static let sidebarIconCenterX: CGFloat = 21
    /// Label leading edge, measured from the leading edge of the pill.
    static let sidebarLabelX: CGFloat = 42
    static let sidebarSectionHeight: CGFloat = 18
    /// Gap between a heading and the first row underneath it.
    static let sidebarSectionGapBefore: CGFloat = 6
    /// Gap between a group of rows and the next section heading.
    static let sidebarSectionGapAfter: CGFloat = 30
    static let sidebarFooterHeight: CGFloat = 32
    static let sidebarFooterBottom: CGFloat = 12

    // MARK: Main pane header
    static let navPillRect = CGRect(x: 14, y: 14, width: 82, height: 36)
    static let titleX: CGFloat = 114
    static let headerIconY: CGFloat = 18
    static let inspectorWidth: CGFloat = 242

    // MARK: Responsive icon grid
    /// Folder icon artwork size.
    static let gridColumnWidth: CGFloat = 72
    /// Cell frame is wider than the artwork so long names can sit under it.
    static let gridCellWidth: CGFloat = 120
    static let gridCellHeight: CGFloat = 108
    static let gridHorizontalInset: CGFloat = 24
    static let gridRightInset: CGFloat = 24
    /// Smallest comfortable distance between two columns' cells.
    static let gridMinimumPitch: CGFloat = 120
    static let gridRowPitch: CGFloat = 118    // cell height (108) + breathing room
    static let gridHeadingFontSize: CGFloat = 15
    static let gridFolderOffset: CGFloat = 42      // from section top to folder artwork top
    static let gridSectionPitch: CGFloat = 168
    static let gridDividerOffset: CGFloat = 24     // from section top to divider

    /// Number of icon columns that fit a main pane of the given width.
    static func gridColumns(for paneWidth: CGFloat) -> Int {
        let usable = paneWidth - gridHorizontalInset - gridRightInset - gridColumnWidth
        return max(1, Int(floor(usable / gridMinimumPitch)) + 1)
    }

    /// Horizontal distance between column centres; columns are spread evenly
    /// between the pane's left and right insets.
    static func gridPitch(for paneWidth: CGFloat) -> CGFloat {
        let cols = gridColumns(for: paneWidth)
        guard cols > 1 else { return 0 }
        return (paneWidth - gridHorizontalInset - gridRightInset - gridColumnWidth) / CGFloat(cols - 1)
    }

    /// Left edge of the first column's folder artwork.
    static func gridStartX(for paneWidth: CGFloat) -> CGFloat {
        let cols = gridColumns(for: paneWidth)
        if cols == 1 { return max(gridHorizontalInset, (paneWidth - gridColumnWidth) / 2) }
        return gridHorizontalInset
    }

    /// Width of the hairline divider that sits below a section heading.
    static func gridDividerWidth(for paneWidth: CGFloat) -> CGFloat {
        max(10, paneWidth - gridStartX(for: paneWidth) - gridRightInset)
    }

    // MARK: Palette (calibrated against the dark smoked-glass look)
    static let titleText = Color(red: 0.885, green: 0.885, blue: 0.898)
    static let sectionText = Color(red: 0.765, green: 0.765, blue: 0.774)
    static let itemLabel = Color(red: 0.866, green: 0.866, blue: 0.858)
    static let countBlue = Color(red: 0.49, green: 0.62, blue: 0.95)
    static let sidebarSectionText = Color(red: 0.64, green: 0.64, blue: 0.63)
    static let sidebarLabel = Color(red: 0.866, green: 0.866, blue: 0.856)
    static let sidebarSelectedLabel = Color(red: 0.972, green: 0.972, blue: 0.968)
    static let divider = Color.white.opacity(0.08)
    static let accent = Color(red: 0.345, green: 0.565, blue: 0.980)

    // Typography
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    static func nsFont(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }

    init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.init(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: a)
    }
}

extension CGPoint {
    func offset(dx: CGFloat, dy: CGFloat) -> CGPoint { CGPoint(x: x + dx, y: y + dy) }
}
