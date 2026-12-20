import AppKit
import SwiftUI

enum FinderProperties {
    static let commentKey = "com.apple.metadata:kMDItemFinderComment"
    static func comment(_ url: URL) -> String {
        let size = getxattr(url.path, commentKey, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return "" }
        var bytes = [UInt8](repeating: 0, count: size)
        guard getxattr(url.path, commentKey, &bytes, size, 0, XATTR_NOFOLLOW) == size else { return "" }
        return (try? PropertyListSerialization.propertyList(from: Data(bytes), format: nil)) as? String ?? ""
    }
    static func saveComment(_ comment: String, at url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: comment, format: .binary, options: 0)
        let result = data.withUnsafeBytes { setxattr(url.path, commentKey, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES) }
    }
}

struct PropertiesEditor: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var state: AppState
    @State private var comment = ""
    @State private var hidden = false
    @State private var stationery = false
    @State private var error = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("File Settings", systemImage: "doc.text").font(.title3.bold())
            Text(url.lastPathComponent).lineLimit(1).foregroundStyle(.secondary)
            Text("Finder comments").font(.headline)
            TextEditor(text: $comment).frame(height: 100)
                .padding(5).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            if !url.pathExtension.isEmpty {
                Toggle("Hide extension", isOn: $hidden)
            }
            Toggle("Stationery pad", isOn: $stationery)
                .help("Opening this file creates an editable copy.")
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        try FinderProperties.saveComment(comment, at: url)
                        var values = URLResourceValues()
                        values.hasHiddenExtension = hidden
                        var target = url
                        try target.setResourceValues(values)
                        if Stationery.isStationery(url) != stationery { try Stationery.set(stationery, at: url) }
                        if !state.upsertLiveItems([url]) { state.refreshAfterDrop() }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 390)
        .onAppear {
            comment = FinderProperties.comment(url)
            hidden = (try? url.resourceValues(forKeys: [.hasHiddenExtensionKey]).hasHiddenExtension) ?? false
            stationery = Stationery.isStationery(url)
        }
    }
}
