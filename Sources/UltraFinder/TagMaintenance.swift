import AppKit
import SwiftUI

enum TagMaintenance {
    static let colors = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Gray"]
    static let codes = [6, 7, 5, 2, 4, 3, 1]
    static let attribute = "com.apple.metadata:_kMDItemUserTags"

    static func tags(_ url: URL) throws -> [String] {
        let size = getxattr(url.path, attribute, nil, 0, 0, XATTR_NOFOLLOW)
        if size < 0 {
            if errno == ENOATTR { return [] }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES)
        }
        var data = Data(count: size)
        let count = data.withUnsafeMutableBytes { getxattr(url.path, attribute, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
        guard count == size else { throw FileSystemError.generic("Tag information changed.") }
        return (try PropertyListSerialization.propertyList(from: data, format: nil) as? [String]) ?? []
    }

    static func name(_ value: String) -> String { value.components(separatedBy: "\n")[0] }

    static func rewrite(_ url: URL, from old: String, to new: String, color: Int?) throws {
        let current = try tags(url)
        var changed = false
        let updated = current.map { value -> String in
            guard name(value) == old else { return value }
            changed = true
            let suffix = value.dropFirst(old.count)
            return new + (color.map { "\n" + String($0) } ?? String(suffix))
        }
        guard changed else { return }
        let data = try PropertyListSerialization.data(fromPropertyList: updated, format: .binary, options: 0)
        let result = data.withUnsafeBytes { setxattr(url.path, attribute, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES) }
    }

    static func find(_ tag: String) throws -> [URL] {
        let escaped = tag.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["-0", "kMDItemUserTags == \"*" + escaped + "*\"cd"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw FileSystemError.generic("Spotlight couldn’t find tagged items.") }
        return data.split(separator: 0).compactMap { bytes in
            let url = URL(fileURLWithPath: String(decoding: bytes, as: UTF8.self))
            guard (try? url.resourceValues(forKeys: [.volumeIsLocalKey])).flatMap(\.volumeIsLocal) == true,
                  let tags = try? tags(url), tags.contains(where: { name($0) == tag }) else { return nil }
            return url
        }
    }
}

struct TagMaintenanceEditor: View {
    let tag: String
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var color: Int?
    @State private var urls: [URL]?
    @State private var busy = false
    @State private var message = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label("Edit Tag", systemImage: "tag").font(.title3.bold())
            TextField("Tag name", text: $title).textFieldStyle(.roundedBorder)
            HStack(spacing: 12) {
                ForEach(TagMaintenance.codes.indices, id: \.self) { index in
                    Button { color = TagMaintenance.codes[index] } label: {
                        Circle().fill(TagPalette.presetsForColors[index])
                            .frame(width: 24, height: 24)
                            .overlay { if color == TagMaintenance.codes[index] { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                    }.buttonStyle(.plain).help(TagMaintenance.colors[index])
                }
            }
            Text("Changes apply to indexed items on local volumes. Unindexed or inaccessible items may retain the old tag.")
                .font(.caption).foregroundStyle(.secondary)
            if let urls { Text("\(urls.count) indexed items found").font(.caption).foregroundStyle(.secondary) }
            else if message.isEmpty { ProgressView().controlSize(.small) }
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.disabled(busy)
                Button(busy ? "Applying…" : "Apply") { apply() }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || urls == nil || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title.contains("\n") || (title == tag && color == nil))
            }
        }.padding(22).frame(width: 410).interactiveDismissDisabled(busy)
        .task {
            title = tag
            do { urls = try await Task.detached { try TagMaintenance.find(tag) }.value }
            catch { message = error.localizedDescription }
        }
    }

    private func apply() {
        guard let urls else { return }
        let new = title.trimmingCharacters(in: .whitespacesAndNewlines), selectedColor = color
        if new != tag && state.sidebarTags.contains(new) {
            message = "A tag with that name already exists."
            return
        }
        busy = true
        Task {
            let failed = await Task.detached {
                var failures = 0
                for url in urls {
                    do { try TagMaintenance.rewrite(url, from: tag, to: new, color: selectedColor) }
                    catch { failures += 1 }
                }
                return failures
            }.value
            state.updateTagName(from: tag, to: new)
            if let selectedColor, let index = TagMaintenance.codes.firstIndex(of: selectedColor) {
                TagPalette.setColor(index, for: new)
            }
            state.refreshAfterDrop()
            state.showToast(failed == 0 ? "Tag updated" : "\(failed) items couldn’t be updated",
                            symbol: failed == 0 ? "checkmark.circle" : "exclamationmark.triangle")
            dismiss()
        }
    }
}

extension AppState {
    func updateTagName(from old: String, to new: String) {
        if old != new {
            var renamed = Set(UserDefaults.standard.stringArray(forKey: "uf.renamedTags") ?? [])
            renamed.insert(old)
            renamed.remove(new)
            UserDefaults.standard.set(renamed.sorted(), forKey: "uf.renamedTags")
            customTags = Array(Set(customTags.map { $0 == old ? new : $0 })).sorted()
            if !customTags.contains(new) { customTags.append(new) }
            for index in savedSearches.indices {
                if savedSearches[index].rules.tag == old { savedSearches[index].rules.tag = new }
                for i in savedSearches[index].rules.criteria.indices where savedSearches[index].rules.criteria[i].field == .tag && savedSearches[index].rules.criteria[i].value == old {
                    savedSearches[index].rules.criteria[i].value = new
                }
            }
            if rules.tag == old { rules.tag = new }
        }
        objectWillChange.send()
    }
}
