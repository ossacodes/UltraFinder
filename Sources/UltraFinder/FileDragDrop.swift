import SwiftUI
import UniformTypeIdentifiers
import AppKit

/// Publish the original file URLs directly. SwiftUI's file providers can create
/// a cache copy when another app reads the drag pasteboard during a hover.
@MainActor
final class FileDragSource: NSObject, NSDraggingSource {
    private(set) var activeURLs: [URL] = []

    func begin(_ urls: [URL], event: NSEvent) {
        guard activeURLs.isEmpty, !urls.isEmpty, event.type == .leftMouseDragged,
              let view = event.window?.contentView else { return }
        let point = view.convert(event.locationInWindow, from: nil)
        let items = Self.draggingItems(for: urls, at: point)
        activeURLs = urls
        let session = view.beginDraggingSession(with: items, event: event, source: self)
        session.draggingFormation = .pile
    }

    static func draggingItems(for urls: [URL], at point: NSPoint) -> [NSDraggingItem] {
        urls.map { url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            item.setDraggingFrame(NSRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48), contents: icon)
            return item
        }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.copy, .move] : .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        activeURLs = []
    }
}

@MainActor
extension AppState {
    func receiveDrop(_ providers: [NSItemProvider], into destination: URL) -> Bool {
        guard mode == .live else { return false }
        // Snapshot this session before AppKit sends draggingSession(_:endedAt:operation:).
        let localURLs = fileDragSource.activeURLs
        let move = !localURLs.isEmpty && !NSEvent.modifierFlags.contains(.option)
        Task {
            var urls = localURLs
            if urls.isEmpty {
                for provider in providers {
                    let data: Data? = await withCheckedContinuation { continuation in
                        _ = provider.loadDataRepresentation(for: .fileURL) { data, _ in
                            continuation.resume(returning: data)
                        }
                    }
                    if let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL {
                        urls.append(url)
                    }
                }
            }
            guard !urls.isEmpty else { return }
            let unique = Array(Set(urls.map(\.standardizedFileURL)))
            let results = await Task.detached(priority: .userInitiated) {
                var changes = [FileMove]()
                var failed = 0
                for url in unique {
                    do {
                        if let result = try FileSystemService.transfer(url, into: destination, move: move) {
                            changes.append(FileMove(from: url, to: result))
                        }
                    } catch { failed += 1 }
                }
                return (changes.count, failed, changes)
            }.value
            if move { recordMoves(results.2) } else { recordMoves(created: results.2.map(\.to)) }
            if results.1 > 0 {
                showToast("Dropped \(results.0) items · \(results.1) failed", symbol: "exclamationmark.triangle.fill")
            } else if results.0 > 0 {
                showToast("\(move ? "Moved" : "Copied") \(results.0) \(results.0 == 1 ? "item" : "items")")
            }
            if results.0 > 0 { refreshAfterDrop() }
        }
        return true
    }
}

struct FileDragModifier: ViewModifier {
    @EnvironmentObject private var state: AppState
    let item: FileItem

    func body(content: Content) -> some View {
        if state.mode == .live, let url = item.url {
            content
                .simultaneousGesture(DragGesture(minimumDistance: 4).onChanged { _ in
                    guard let event = NSApp.currentEvent else { return }
                    let urls = state.selection.contains(item.id) ? state.selectedItems.compactMap(\.url) : [url]
                    state.fileDragSource.begin(urls, event: event)
                })
                .modifier(FileDropModifier(destination: item.isFolder ? url : nil))
        } else {
            content
        }
    }
}

struct FileDropModifier: ViewModifier {
    @EnvironmentObject private var state: AppState
    let destination: URL?

    func body(content: Content) -> some View {
        if state.mode == .live, let destination {
            content.onDrop(of: [.fileURL], delegate: FileDropDelegate(state: state, destination: destination))
        } else {
            content
        }
    }
}

/// Decline a return to blank space before showing a copy cursor or loading
/// any provider. FileSystemService also checks aliases before writing to disk.
private struct FileDropDelegate: DropDelegate {
    let state: AppState
    let destination: URL

    func validateDrop(info: DropInfo) -> Bool {
        let urls = state.fileDragSource.activeURLs
        return urls.isEmpty || urls.contains { url in
            url.deletingLastPathComponent().path != destination.path && url.path != destination.path
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let copy = state.fileDragSource.activeURLs.isEmpty || NSEvent.modifierFlags.contains(.option)
        return DropProposal(operation: copy ? .copy : .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard validateDrop(info: info) else { return false }
        let providers = state.fileDragSource.activeURLs.isEmpty ? info.itemProviders(for: [.fileURL]) : []
        return state.receiveDrop(providers, into: destination)
    }
}
