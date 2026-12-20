import SwiftUI
import UniformTypeIdentifiers
import AppKit

/// Publish the original file URLs directly. SwiftUI's file providers can create
/// a cache copy when another app reads the drag pasteboard during a hover.
@MainActor
final class FileDragSource: NSObject, NSDraggingSource {
    private(set) var activeURLs: [URL] = []
    private weak var browser: AppState?

    func begin(_ urls: [URL], event: NSEvent, browser: AppState) {
        guard activeURLs.isEmpty, !urls.isEmpty, event.type == .leftMouseDragged,
              let view = event.window?.contentView else { return }
        let point = view.convert(event.locationInWindow, from: nil)
        let items = Self.draggingItems(for: urls, at: point)
        activeURLs = urls
        self.browser = browser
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
        browser?.finishSpringLoading(cancelled: true)
        browser = nil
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
            guard transfers.begin(unique.count) else {
                showToast("A transfer is already running", symbol: "exclamationmark.triangle")
                return
            }
            defer { transfers.finish() }
            var changes = [FileMove]()
            var created = [URL]()
            var replaced = [FileMove]()
            var failed = 0
            var skipped = 0
            var completedItems = 0
            for url in unique {
                guard await transfers.checkpoint(url.lastPathComponent) else { break }
                defer { transfers.completed += 1 }
                if FileSystemService.isSameDropFolder(url, destination: destination) {
                    skipped += 1
                    continue
                }
                let sourcePath = url.resolvingSymlinksInPath().standardizedFileURL.path
                let destinationPath = destination.resolvingSymlinksInPath().standardizedFileURL.path
                guard destinationPath != sourcePath && !destinationPath.hasPrefix(sourcePath + "/") else {
                    failed += 1
                    continue
                }
                let decision = ConflictResolution.destination(for: url, in: destination)
                do {
                    switch decision {
                    case .skip:
                        skipped += 1
                    case .merge(let target):
                        let merged = try ConflictResolution.merge(url, into: target, move: move)
                        if move { changes.append(contentsOf: merged.moves) }
                        else { created.append(contentsOf: merged.created) }
                        completedItems += 1
                    case .replace(let target):
                        guard !sourcePath.hasPrefix(target.resolvingSymlinksInPath().standardizedFileURL.path + "/") else {
                            failed += 1
                            continue
                        }
                        let backup = try FileSystemService.trash(target)
                        do {
                            try await Task.detached(priority: .userInitiated) {
                                if move { try FileManager.default.moveItem(at: url, to: target) }
                                else { try FileManager.default.copyItem(at: url, to: target) }
                            }.value
                        } catch {
                            do { try FileManager.default.moveItem(at: backup, to: target) }
                            catch { TrashJournal.record([FileMove(from: target, to: backup)]) }
                            throw error
                        }
                        TrashJournal.record([FileMove(from: target, to: backup)])
                        replaced.append(FileMove(from: target, to: backup))
                        if move { changes.append(FileMove(from: url, to: target)) }
                        else { created.append(target) }
                        completedItems += 1
                    case .use(let target):
                        let result = try await Task.detached(priority: .userInitiated) {
                            if move { try FileManager.default.moveItem(at: url, to: target) }
                            else { try FileManager.default.copyItem(at: url, to: target) }
                            return target
                        }.value
                        if move { changes.append(FileMove(from: url, to: result)) }
                        else { created.append(result) }
                        completedItems += 1
                    }
                } catch { failed += 1 }
            }
            // Record the drop once so undo/redo cannot split a merge into
            // several unrelated steps.
            recordMoves(move ? changes : [], created: move ? [] : created, replaced: replaced)
            if failed > 0 {
                showToast("Dropped \(completedItems) items · \(failed) failed", symbol: "exclamationmark.triangle.fill")
            } else if completedItems > 0 {
                showToast("\(move ? "Moved" : "Copied") \(completedItems) \(completedItems == 1 ? "item" : "items")")
            } else if skipped > 0 {
                showToast("Items are already in this folder.", symbol: "info.circle.fill")
            }
            if completedItems > 0 { refreshAfterDrop() }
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
                    state.fileDragSource.begin(urls, event: event, browser: state)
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
            content.onDrop(of: [.fileURL], delegate: FileDropDelegate(state: state, destination: destination, springLoad: true))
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
    var springLoad = false

    func dropEntered(info: DropInfo) {
        if springLoad { state.scheduleSpringLoad(destination) }
    }

    func dropExited(info: DropInfo) {
        if springLoad { state.cancelSpringLoad(destination) }
        state.returnFromSpringLoadIfOutside()
    }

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
        state.finishSpringLoading(cancelled: false)
        let providers = state.fileDragSource.activeURLs.isEmpty ? info.itemProviders(for: [.fileURL]) : []
        return state.receiveDrop(providers, into: destination)
    }
}
