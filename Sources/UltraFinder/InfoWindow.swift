import AppKit
import SwiftUI

@MainActor
final class InfoWindows: NSObject, NSWindowDelegate {
    static let shared = InfoWindows()
    private var windows = [NSWindow]()
    func show(_ item: FileItem, state: AppState) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 410, height: 620),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = item.name + " Info"
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = NSHostingView(rootView: InfoWindowContent(item: item).environmentObject(state))
        window.delegate = self
        window.center()
        windows.append(window)
        window.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow { windows.removeAll { $0 === window } }
    }
}

struct InfoWindowContent: View {
    let item: FileItem
    @EnvironmentObject var state: AppState
    @State private var editor: ItemEditor?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    ItemVisual(item: item, folderWidth: 64, glyphSize: 52)
                    VStack(alignment: .leading) {
                        Text(item.name).font(.title3.bold()).textSelection(.enabled)
                        Text(item.kindText).foregroundStyle(.secondary)
                    }
                }
                Divider()
                LabeledContent("Size", value: DisplayFormat.bytes(item.size))
                LabeledContent("Created", value: DisplayFormat.fullDate(item.createdAt))
                LabeledContent("Modified", value: DisplayFormat.fullDate(item.modifiedAt))
                if let url = item.url {
                    Text(url.deletingLastPathComponent().path).font(.caption).textSelection(.enabled)
                    Divider()
                    if item.isFolder { FolderSizeView(url: url) }
                    if [.image, .video, .audio].contains(item.kind) { MediaMetadata(url: url) }
                    Text(FinderProperties.comment(url)).foregroundStyle(.secondary)
                    // Present editors on this window; the browser's sheet
                    // would otherwise appear behind the Get Info window.
                    Button("Comments & Extension…") { editor = .properties(url) }
                    Button("Permissions…") { editor = .access(url) }
                    Button("Customize Icon…") { editor = .icon(url) }
                    Button("Tags…") { editor = .tags([url]) }
                }
            }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(item: $editor) { editor in
            editor.body.environmentObject(state)
        }
    }
}
