import SwiftUI
import AppKit

/// Keeps the file browser's vertical scroller available for dragging.
struct VisibleScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> ScrollerObserver { ScrollerObserver() }
    func updateNSView(_ view: ScrollerObserver, context: Context) {
        view.configureScroller()
    }

    final class ScrollerObserver: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configureScroller()
        }

        func configureScroller() {
            DispatchQueue.main.async { [weak self] in
                guard let scrollView = self?.enclosingScrollView else { return }
                scrollView.scrollerStyle = .legacy
                scrollView.hasVerticalScroller = true
                scrollView.autohidesScrollers = false
                scrollView.verticalScroller?.controlSize = .small
                scrollView.scrollerKnobStyle = .light

            }
        }
    }
}
