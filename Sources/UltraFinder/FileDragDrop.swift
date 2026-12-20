import SwiftUI
import UniformTypeIdentifiers
import AppKit

private struct DragPreviewIcon: View {
    let item: FileItem
    let thumbnail: NSImage?
    let side: CGFloat

    @ViewBuilder
    private var icon: some View {
        if item.customIcon, let url = item.url {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable().scaledToFit()
        } else if item.kind == .application, let url = item.url {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable().scaledToFit()
        } else if item.kind == .folder {
            FolderIconView(width: side, height: side * 102 / 124)
        } else if item.kind == .image || item.kind == .video {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: side * 0.16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: side * 0.16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                    )
            } else {
                FileGlyph(kind: item.kind, size: side)
            }
        } else {
            FileGlyph(kind: item.kind, size: side)
        }
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            icon
                .frame(width: side, height: side)
            HStack(spacing: -3) {
                ForEach(item.tags.prefix(3), id: \.self) { tag in
                    Circle().fill(TagPalette.color(for: tag)).frame(width: 10, height: 10)
                        .overlay(Circle().stroke(.black.opacity(0.38), lineWidth: 1))
                }
            }
        }
        .opacity(item.isHidden ? 0.55 : 1)
        .shadow(color: .black.opacity(0.35), radius: 4, x: 0, y: 2)
    }
}

private struct DragPreview: View {
    let item: FileItem
    let thumbnail: NSImage?

    var body: some View {
        VStack(spacing: 3) {
            DragPreviewIcon(item: item, thumbnail: thumbnail, side: 64)
            Text(item.name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.accentColor.opacity(0.95))
                )
        }
        .padding(8)
        .frame(width: 148)
    }
}

/// Publish the original file URLs directly. SwiftUI's file providers can create
/// a cache copy when another app reads the drag pasteboard during a hover.
@MainActor
final class FileDragSource: NSObject, NSDraggingSource {
    private(set) var activeURLs: [URL] = []
    private weak var browser: AppState?

    func begin(_ previews: [FileItem], event: NSEvent, browser: AppState) {
        guard activeURLs.isEmpty, !previews.isEmpty, event.type == .leftMouseDragged,
              let view = event.window?.contentView else { return }
        let items = previews.filter { $0.url != nil }
        guard !items.isEmpty else { return }
        let point = view.convert(event.locationInWindow, from: nil)
        let dragging = Self.draggingItems(for: items, at: point)
        activeURLs = items.compactMap(\.url)
        self.browser = browser
        let session = view.beginDraggingSession(with: dragging, event: event, source: self)
        session.draggingFormation = .pile
    }

    /// Compatibility helper for tests and callers that only have file URLs.
    static func draggingItems(for urls: [URL], at point: NSPoint) -> [NSDraggingItem] {
        let items = urls.compactMap { FileSystemService.makeItem(url: $0, includeHidden: true, countFolder: false) }
        if items.count == urls.count {
            return draggingItems(for: items, at: point)
        }
        return urls.map { url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            item.setDraggingFrame(NSRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48), contents: icon)
            return item
        }
    }

    static func draggingItems(for items: [FileItem], at point: NSPoint) -> [NSDraggingItem] {
        items.compactMap { item in
            guard let url = item.url else { return nil }
            let dragging = NSDraggingItem(pasteboardWriter: url as NSURL)
            let preview = previewImage(for: item)
                ?? NSWorkspace.shared.icon(forFile: url.path)
            let size = preview.size
            let width = max(size.width, 64)
            let height = max(size.height, 64)
            dragging.setDraggingFrame(NSRect(x: point.x - width / 2, y: point.y - height / 2,
                                             width: width, height: height), contents: preview)
            return dragging
        }
    }

    static func previewImage(for item: FileItem) -> NSImage? {
        let thumbnail: NSImage?
        if item.kind == .image, let url = item.url {
            thumbnail = ThumbnailCache.loadThumbnail(url: url, maxPixel: 128)
        } else if item.kind == .video, let url = item.url {
            let key = "video:\(url.path)#\(item.modifiedAt.timeIntervalSince1970)"
            thumbnail = ThumbnailCache.shared.image(for: key)
        } else {
            thumbnail = nil
        }
        let renderer = ImageRenderer(content: DragPreview(item: item, thumbnail: thumbnail))
        renderer.scale = 2
        renderer.isOpaque = false
        return renderer.nsImage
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
                    let draggingItems = state.selection.contains(item.id) ? state.selectedItems : [item]
                    state.fileDragSource.begin(draggingItems.filter { $0.url != nil }, event: event, browser: state)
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
