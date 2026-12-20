import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ItemEditor: Identifiable {
    case trim(URL), imageTools(URL), properties(URL), icon(URL), tags([URL]), access(URL), automation([URL]), markup(URL), burn([URL]), globalTag(String)
    var id: String { String(describing: self) }
    @ViewBuilder var body: some View {
        switch self {
        case .trim(let url): MediaTrimEditor(url: url)
        case .imageTools(let url): ImageToolsEditor(url: url)
        case .properties(let url): PropertiesEditor(url: url)
        case .icon(let url): IconEditor(url: url)
        case .tags(let urls): TagEditor(urls: urls)
        case .access(let url): AccessEditor(url: url)
        case .automation(let urls): AutomationPicker(urls: urls)
        case .markup(let url): MarkupEditor(url: url)
        case .burn(let urls): DiscBurnEditor(urls: urls)
        case .globalTag(let tag): TagMaintenanceEditor(tag: tag)
        }
    }
}

struct FolderArtwork: View {
    var angle: Double = 0
    var symbol = ""
    var character = ""
    var side: CGFloat = 128
    var body: some View {
        ZStack {
            FolderIconView(width: side * 0.91, height: side * 0.75)
                .hueRotation(.degrees(angle))
            Group {
                if !character.isEmpty {
                    Text(String(character.prefix(1))).font(.system(size: side * 0.34))
                } else if !symbol.isEmpty {
                    Image(systemName: symbol)
                        .font(.system(size: side * 0.29, weight: .semibold))
                        .foregroundStyle(LinearGradient(colors: [.white, .white.opacity(0.76)], startPoint: .top, endPoint: .bottom))
                }
            }
            .shadow(color: .black.opacity(0.22), radius: side * 0.016, y: side * 0.015)
            .offset(y: side * 0.067)
        }.frame(width: side, height: side)
    }

    @MainActor func render() -> NSImage? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 2
        return renderer.nsImage
    }
}

struct IconEditor: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var state: AppState
    @State private var angle = 0.0
    @State private var symbol = ""
    @State private var character = ""
    @State private var photo: NSImage?
    @State private var error = ""
    private let colors: [(String,Double)] = [("Blue",0),("Violet",50),("Rose",110),("Coral",144),("Amber",184),("Green",264),("Teal",305)]
    private let symbols = ["", "star.fill", "heart.fill", "bolt.fill", "camera.fill", "music.note", "briefcase.fill", "film.fill", "paintbrush.fill", "chevron.left.forwardslash.chevron.right", "book.fill", "leaf.fill"]
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Customize Icon", systemImage: "paintpalette").font(.title3.bold())
            VStack(spacing: 2) {
                if let photo {
                    Image(nsImage: photo).resizable().scaledToFit().frame(width: 118, height: 128)
                } else {
                    FolderArtwork(angle: angle, symbol: symbol, character: character)
                }
                Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle).font(.headline)
            }.padding(.vertical, 14).frame(maxWidth: .infinity)
             .background(.black.opacity(0.15), in: RoundedRectangle(cornerRadius: 16))
            HStack(spacing: 15) {
                ForEach(colors, id: \.0) { name, hue in
                    Button { angle = hue; photo = nil } label: {
                        Circle().fill(Color(r: 103,g: 142,b: 251).gradient).hueRotation(.degrees(hue))
                            .frame(width: 25,height: 25)
                            .overlay(Circle().stroke(.primary.opacity(photo == nil && hue == angle ? 0.9 : 0), lineWidth: 1.5).padding(-3))
                    }.buttonStyle(.plain).help(name).accessibilityLabel(name)
                }
                Spacer()
                TextField("😀", text: $character).multilineTextAlignment(.center)
                    .textFieldStyle(.roundedBorder).frame(width: 42)
                    .onChange(of: character) { _, value in
                        if !value.isEmpty { character = String(value.prefix(1)); symbol = ""; photo = nil }
                    }.help("Enter an emoji or initial")
            }.padding(.horizontal, 6)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6),spacing: 8) {
                ForEach(symbols, id: \.self) { icon in
                    Button { symbol = icon; photo = nil; character = "" } label: {
                        Image(systemName: icon.isEmpty ? "nosign" : icon)
                            .font(.system(size: 17,weight: .medium)).frame(maxWidth: .infinity).frame(height: 38)
                            .background(photo == nil && symbol == icon && character.isEmpty ? Color.accentColor.opacity(0.48) : Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).accessibilityLabel(icon.isEmpty ? "Plain" : icon)
                }
            }
            HStack {
                Button("Choose Image…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.image]
                    if panel.runModal() == .OK, let path = panel.url {
                        photo = NSImage(contentsOf: path)
                        error = photo == nil ? "This image couldn’t be read." : ""
                    }
                }
                Button("Restore Default") { apply(nil) }
            }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") {
                    guard let image = photo ?? FolderArtwork(angle: angle, symbol: symbol, character: character, side: 512).render() else {
                        error = "Couldn’t render this icon."; return
                    }
                    apply(image)
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 402)
    }

    private func apply(_ image: NSImage?) {
        guard NSWorkspace.shared.setIcon(image, forFile: url.path, options: []) else {
            error = "You don’t have permission to change this icon."; return
        }
        if !state.upsertLiveItems([url]) { state.refreshAfterDrop() }
        dismiss()
    }
}

enum FinderTags {
    static func edit(_ urls: [URL], adding: [String], removing: Set<String>) throws {
        for url in urls {
            try TagMaintenance.edit(url, adding: adding, removing: removing)
        }
    }
}

struct TagEditor: View {
    let urls: [URL]
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var adding = Set<String>()
    @State private var removing = Set<String>()
    @State private var existing = Set<String>()
    @State private var input = ""
    @State private var error = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label("Tags for \(urls.count) \(urls.count == 1 ? "item" : "items")", systemImage: "tag").font(.title3.bold())
            TextField("Add a tag", text: $input).textFieldStyle(.roundedBorder).onSubmit { add() }
            FlowLayout(spacing: 8, lineSpacing: 10) {
                ForEach(Set(state.sidebarTags).union(adding).union(existing).sorted(), id: \.self) { tag in
                    let selected = (existing.contains(tag) || adding.contains(tag)) && !removing.contains(tag)
                    Button {
                        if selected { adding.remove(tag); removing.insert(tag) }
                        else { removing.remove(tag); adding.insert(tag) }
                    } label: {
                        HStack(spacing: 6) {
                            Circle().fill(TagPalette.color(for: tag)).frame(width: 10, height: 10)
                            Text(tag).lineLimit(1)
                            if selected { Image(systemName: "checkmark").font(.caption.bold()) }
                        }.padding(.horizontal,10).padding(.vertical,6)
                         .background(.primary.opacity(selected ? 0.16 : 0.05), in: Capsule())
                    }.buttonStyle(.plain)
                }
            }
            Text("Checked tags apply to every selected item. Other tags stay as they are.").font(.caption).foregroundStyle(.secondary)
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") {
                    add()
                    do {
                        try FinderTags.edit(urls, adding: adding.sorted(), removing: removing)
                        let tags = adding.subtracting(state.sidebarTags)
                        state.customTags.append(contentsOf: tags.sorted())
                        if !state.refreshLiveTags(for: urls) { state.refreshAfterDrop() }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 380)
        .onAppear {
            let sets = urls.map { Set(((try? TagMaintenance.tags($0)) ?? []).map(TagMaintenance.name)) }
            if let first = sets.first { existing = sets.dropFirst().reduce(first) { $0.intersection($1) } }
        }
    }
    private func add() {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { adding.insert(name); removing.remove(name); input = "" }
    }
}

enum FileAccess {
    static func read(_ url: URL) throws -> Int {
        let values = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let mode = values[.posixPermissions] as? NSNumber, values[.type] as? FileAttributeType != .typeSymbolicLink else {
            throw FileSystemError.generic("Choose the original file to edit its permissions.")
        }
        return mode.intValue
    }
    static func changeContents(_ root: URL, mode: Int) -> Int {
        guard let iterator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey]) else { return 1 }
        var failed = 0
        var children = [URL]()
        while let url = iterator.nextObject() as? URL {
            if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                iterator.skipDescendants()
                continue
            }
            children.append(url)
        }
        for url in children.reversed() {
            do {
                let original = try read(url)
                try change(url, mode: mode, original: original)
            } catch { failed += 1 }
        }
        return failed
    }

    static func change(_ url: URL, mode: Int, original: Int) throws {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        if fd >= 0 {
            defer { close(fd) }
            var info = stat()
            guard fstat(fd, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES) }
            let current = Int(info.st_mode) & 0o7777
            let desired = (original & 0o7000) | (mode & 0o777)
            // Allow a no-op retry when a previous apply changed the mode but a
            // later step (for example an ACL write) failed.
            guard current == original || current == desired else {
                throw FileSystemError.generic("Permissions changed. Reopen this panel and try again.")
            }
            guard fchmod(fd, mode_t(desired)) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES)
            }
            return
        }
        // A mode-000 file cannot be opened read-only, even by its owner. Fall
        // back to lstat + chmod so the permissions editor can repair it.
        guard errno == EACCES else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES)
        }
        var info = stat()
        guard lstat(url.path, &info) == 0, (info.st_mode & S_IFMT) != S_IFLNK else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES)
        }
        let current = Int(info.st_mode) & 0o7777
        let desired = (original & 0o7000) | (mode & 0o777)
        guard current == original || current == desired else {
            throw FileSystemError.generic("Permissions changed. Reopen this panel and try again.")
        }
        guard chmod(url.path, mode_t(desired)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES)
        }
    }
}

struct AccessEditor: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0
    @State private var original: Int?
    @State private var applyEnclosed = false
    @State private var owner = ""
    @State private var group = ""
    @State private var error = ""
    @State private var acl = ""
    @State private var originalACL: String?
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Permissions", systemImage: "lock.shield").font(.title3.bold())
            Text(url.lastPathComponent).foregroundStyle(.secondary).lineLimit(1)
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 14) {
                GridRow {
                    Text("Account")
                    Text("Read")
                    Text("Write")
                    Text(url.hasDirectoryPath ? "Enter" : "Execute")
                }.font(.caption).foregroundStyle(.secondary)
                ForEach(0..<3, id: \.self) { row in
                    GridRow {
                        Text([owner,group,"Everyone else"][row]).lineLimit(1).frame(width: 132,alignment: .leading)
                        ForEach(0..<3, id: \.self) { col in
                            let bit = 1 << (8 - 3 * row - col)
                            Toggle("", isOn: Binding(get: { mode & bit != 0 }, set: { mode = $0 ? mode | bit : mode & ~bit }))
                                .labelsHidden().toggleStyle(.checkbox).disabled(original == nil)
                        }
                    }
                }
            }.padding(15).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
            if url.hasDirectoryPath {
                Toggle("Apply to enclosed items", isOn: $applyEnclosed)
            }
            DisclosureGroup("Advanced access rules") {
                if originalACL != nil {
                    TextEditor(text: $acl).font(.system(size: 11, design: .monospaced))
                        .frame(height: 95).border(.secondary.opacity(0.25))
                    Text("Uses the macOS ACL text format. Changes can affect access to this item.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Access rules are unavailable.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") {
                    guard let original else { return }
                    if applyEnclosed {
                        let alert = NSAlert()
                        alert.messageText = "Apply permissions to enclosed items?"
                        alert.informativeText = "This changes permissions throughout the folder."
                        alert.addButton(withTitle: "Cancel")
                        alert.addButton(withTitle: "Apply")
                        guard alert.runModal() == .alertSecondButtonReturn else { return }
                    }
                    busy = true
                    let newMode = mode, recurse = applyEnclosed, rules = acl, oldRules = originalACL
                    Task {
                        do {
                            let failures = try await Task.detached {
                                let count = recurse ? FileAccess.changeContents(url, mode: newMode) : 0
                                if newMode != original { try FileAccess.change(url, mode: newMode, original: original) }
                                if let oldRules, rules != oldRules { try FileACL.write(rules, to: url) }
                                return count
                            }.value
                            if failures > 0 { self.error = "\(failures) items could not be changed."; busy = false; return }
                            dismiss()
                        } catch { self.error = error.localizedDescription; busy = false }
                        }
                }.disabled(busy || original == nil || (original == mode && originalACL == acl && !applyEnclosed)).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:410).disabled(busy).interactiveDismissDisabled(busy)
        .onAppear {
            do {
                let values = try FileManager.default.attributesOfItem(atPath: url.path)
                owner = "Owner · " + (values[.ownerAccountName] as? String ?? "—")
                group = "Group · " + (values[.groupOwnerAccountName] as? String ?? "—")
                mode = try FileAccess.read(url)
                original = mode
                originalACL = try? FileACL.read(url)
                acl = originalACL ?? ""
            } catch { self.error = error.localizedDescription }
        }
    }
}
