import SwiftUI
import AppKit

// MARK: - Wrapping layout for chips

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        let width = maxWidth.isFinite ? maxWidth : widest
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

enum TagPalette {
    static let presets: [String] = ["Work", "Design", "Finance", "Fonts", "Tools", "Video", "Important", "Personal", "Product", "Archive"]

    static let presetsForColors: [Color] = [.red, .orange, .yellow, .green, .blue, .purple, .gray]
    static func setColor(_ index: Int, for tag: String) {
        UserDefaults.standard.set(index, forKey: "uf.tagColor." + tag)
    }
    static func color(for tag: String) -> Color {
        if let index = UserDefaults.standard.object(forKey: "uf.tagColor." + tag) as? Int,
           presetsForColors.indices.contains(index) { return presetsForColors[index] }
        let known: [String: Color] = [
            "Work": Color(r: 86, g: 140, b: 255),
            "Design": Color(r: 186, g: 118, b: 255),
            "Finance": Color(r: 72, g: 196, b: 140),
            "Fonts": Color(r: 255, g: 170, b: 70),
            "Tools": Color(r: 130, g: 136, b: 150),
            "Video": Color(r: 255, g: 108, b: 132),
            "Important": Color(r: 255, g: 92, b: 84),
            "Personal": Color(r: 255, g: 206, b: 84),
            "Product": Color(r: 70, g: 196, b: 214),
            "Archive": Color(r: 150, g: 140, b: 120),
            "Screenshots": Color(r: 104, g: 176, b: 255),
            "Red": Color(r: 255, g: 96, b: 88),
            "Orange": Color(r: 255, g: 164, b: 72),
            "Yellow": Color(r: 255, g: 208, b: 78),
            "Green": Color(r: 88, g: 196, b: 112),
            "Blue": Color(r: 84, g: 140, b: 250),
            "Purple": Color(r: 178, g: 118, b: 250),
            "Gray": Color(r: 140, g: 144, b: 152)
        ]
        if let c = known[tag] { return c }
        let hash = tag.utf8.reduce(0) { (($0 &* 31) &+ Int($1)) & 0x7fffffff }
        let palette: [Color] = [
            Color(r: 86, g: 140, b: 255), Color(r: 186, g: 118, b: 255), Color(r: 72, g: 196, b: 140),
            Color(r: 255, g: 160, b: 76), Color(r: 255, g: 108, b: 132), Color(r: 70, g: 190, b: 214)
        ]
        return palette[hash % palette.count]
    }
}

struct TagChip: View {
    let tag: String
    var removable: Bool = false
    var onRemove: (() -> Void)? = nil

    var body: some View {
        let c = TagPalette.color(for: tag)
        HStack(spacing: 5) {
            Circle().fill(c).frame(width: 7, height: 7)
            Text(tag)
                .font(Theme.font(11.5, .medium))
                .foregroundColor(.white.opacity(0.88))
            if removable {
                Button {
                    onRemove?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 7.5, weight: .heavy))
                        .foregroundColor(.white.opacity(0.55))
                        .frame(width: 13, height: 13)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, removable ? 5 : 9)
        .frame(height: 24)
        .background(Capsule().fill(c.opacity(0.22)))
        .overlay(Capsule().strokeBorder(c.opacity(0.45), lineWidth: 0.8))
    }
}

struct FlowTagList: View {
    let tags: [String]
    var removable: Bool = false
    var onRemove: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(tags, id: \.self) { tag in
                TagChip(tag: tag, removable: removable) { onRemove(tag) }
            }
        }
    }
}

// MARK: - Inspector panel

struct InspectorView: View {
    @EnvironmentObject private var state: AppState

    private var singleItem: FileItem? {
        let selected = state.selectedItems
        return selected.count == 1 ? selected[0] : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Inspector")
                    .font(Theme.font(15, .semibold))
                    .foregroundColor(.white.opacity(0.92))
                Spacer()
                Button {
                    state.toggleInspector()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.55))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .help("Close Inspector")
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    if let item = singleItem {
                        singleContent(item)
                    } else if state.selectedItems.count > 1 {
                        multiContent(state.selectedItems)
                    } else {
                        folderContent
                    }
                }
                .padding(16)
                .padding(.bottom, 20)
            }
        }
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blending: .withinWindow, state: .active)
                Color(r: 24, g: 25, b: 28).opacity(0.78)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.18), Color.white.opacity(0.05), Color.black.opacity(0.2)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.35), radius: 18, x: 0, y: 10)
        .padding(.trailing, 12)
        .padding(.bottom, 8)
    }

    // MARK: Content variants

    private func singleContent(_ item: FileItem) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // Preview hero
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(colors: [Color.white.opacity(0.075), Color.white.opacity(0.025)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                ItemVisual(item: item, folderWidth: 78, glyphSize: 60)
                    .padding(8)
            }
            .frame(height: 96)
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(Theme.font(16.5, .semibold))
                    .foregroundColor(.white.opacity(0.95))
                    .lineLimit(3)
                    .textSelection(.enabled)
                Text(item.kindText)
                    .font(Theme.font(12.5, .regular))
                    .foregroundColor(Color.white.opacity(0.50))
            }

            section("General") {
                infoRow("Kind", item.kind == .folder ? "Folder" : item.kindText)
                if item.kind == .folder {
                    infoRow("Contains", item.countText ?? "—")
                    if let url = item.url { FolderSizeView(url: url).id(url) }
                } else {
                    infoRow("Size", DisplayFormat.bytes(item.size))
                }
                infoRow("Created", DisplayFormat.fullDateFormatter.string(from: item.createdAt))
                infoRow("Modified", DisplayFormat.fullDateFormatter.string(from: item.modifiedAt))
                if item.isHidden { infoRow("Visibility", "Hidden") }
            }

            if let url = item.url, [.image, .video, .audio].contains(item.kind) {
                section("Media") { MediaMetadata(url: url).id(url) }
            }

            section("Tags") {
                FlowTagList(tags: item.tags, removable: true) { tag in
                    state.updateTags(for: item, remove: tag)
                }
                Menu {
                    if let url = item.url {
                        Button("Edit Tags…") { state.itemEditor = .tags([url]) }
                        Divider()
                    }
                    let available = TagPalette.presets.filter { !item.tags.contains($0) }
                    if available.isEmpty {
                        Text("All preset tags added")
                    } else {
                        ForEach(available, id: \.self) { tag in
                            Button {
                                state.updateTags(for: item, add: tag)
                            } label: {
                                Label(tag, systemImage: "tag")
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                        Text("Add Tag").font(Theme.font(11.5, .semibold))
                    }
                    .foregroundColor(Color.white.opacity(0.72))
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            if let url = item.url {
                section("File Settings") {
                    Button { state.itemEditor = .properties(url) } label: { Label("Comments & Extension…", systemImage: "doc.text") }
                }
                section("Access") {
                    Button { state.itemEditor = .access(url) } label: { Label("Permissions…", systemImage: "lock.shield") }
                    if !item.isFolder {
                        DefaultAppMenu(url: url)
                    }
                }
            }

            section("Location") {
                if state.mode == .demo {
                    infoRow("Path", state.breadcrumbs.map(\.title).joined(separator: " / "))
                } else if let url = item.url {
                    Text(url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(Theme.font(11.5, .regular))
                        .foregroundColor(Color.white.opacity(0.72))
                        .lineLimit(3)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                HStack(spacing: 8) {
                    smallButton("Copy Path", symbol: "link") {
                        state.copyPath(of: item)
                    }
                    if state.mode == .live {
                        smallButton("Reveal", symbol: "finder") {
                            state.revealInFinder(item)
                        }
                    }
                }
                .padding(.top, 2)
            }

            section("SHA-256 Checksum") {
                if let hash = state.inspectorHashes[item.id] {
                    Text(hash)
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.78))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    smallButton("Copy Checksum", symbol: "doc.on.doc") {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(hash, forType: .string)
                        state.showToast("Copied SHA-256 checksum", symbol: "checkmark.circle.fill")
                    }
                } else {
                    smallButton(state.hashingIDs.contains(item.id) ? "Computing…" : "Compute Checksum", symbol: "number") {
                        state.computeHash(for: item)
                    }
                    .disabled(state.hashingIDs.contains(item.id))
                }
            }

            section("Actions") {
                HStack(spacing: 8) {
                    smallButton("Duplicate", symbol: "plus.square.on.square") {
                        state.selectOnly(item)
                        state.duplicateSelected()
                    }
                    smallButton("Trash", symbol: "trash", tint: Color(r: 255, g: 110, b: 104)) {
                        state.selectOnly(item)
                        state.trashSelected()
                    }
                }
            }
        }
    }

    private func multiContent(_ items: [FileItem]) -> some View {
        let totalSize = items.reduce(Int64(0)) { $0 + $1.size }
        let folders = items.filter(\.isFolder).count
        return VStack(alignment: .leading, spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.05))
                VStack(spacing: 6) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 36, weight: .medium))
                        .foregroundColor(Theme.accent)
                    Text("\(items.count) Items Selected")
                        .font(Theme.font(15, .semibold))
                        .foregroundColor(.white.opacity(0.92))
                }
            }
            .frame(height: 112)

            section("Summary") {
                infoRow("Items", "\(items.count)")
                if folders > 0 { infoRow("Folders", "\(folders)") }
                if items.count - folders > 0 { infoRow("Files", "\(items.count - folders)") }
                infoRow("Total Size", DisplayFormat.bytes(totalSize))
            }

            section("Selection") {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(items.prefix(12)) { item in
                        HStack(spacing: 7) {
                            ItemMiniIcon(item: item, size: 17)
                                .frame(width: 20, height: 20)
                            Text(item.name)
                                .font(Theme.font(12, .regular))
                                .foregroundColor(Color.white.opacity(0.80))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    if items.count > 12 {
                        Text("and \(items.count - 12) more…")
                            .font(Theme.font(11.5, .regular))
                            .foregroundColor(Color.white.opacity(0.42))
                    }
                }
            }

            section("Actions") {
                HStack(spacing: 8) {
                    smallButton("Compress", symbol: "archivebox") { state.compressSelected() }
                    smallButton("Trash", symbol: "trash", tint: Color(r: 255, g: 110, b: 104)) { state.trashSelected() }
                }
            }
        }
    }

    private var folderContent: some View {
        let items = state.filteredItems
        let totalSize = items.reduce(Int64(0)) { $0 + $1.size }
        let folders = items.filter(\.isFolder).count
        return VStack(alignment: .leading, spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.05))
                FolderIconView(width: 98, height: 80)
                    .padding(.top, 6)
            }
            .frame(height: 112)

            VStack(alignment: .leading, spacing: 4) {
                Text(state.displayTitle)
                    .font(Theme.font(16.5, .semibold))
                    .foregroundColor(.white.opacity(0.95))
                    .lineLimit(2)
                Text(state.mode == .demo ? "Demo Library" : "Live Mac")
                    .font(Theme.font(12.5, .regular))
                    .foregroundColor(Color.white.opacity(0.50))
            }

            section("Folder") {
                infoRow("Items", "\(items.count)")
                infoRow("Folders", "\(folders)")
                infoRow("Files", "\(items.count - folders)")
                infoRow("Size", DisplayFormat.bytes(totalSize))
            }

            section("Location") {
                Text(state.breadcrumbs.map(\.title).joined(separator: " / "))
                    .font(Theme.font(11.5, .regular))
                    .foregroundColor(Color.white.opacity(0.72))
                    .lineLimit(4)
                    .textSelection(.enabled)
            }
        }
    }

    // MARK: Building blocks

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(Theme.font(11, .semibold))
                .textCase(.uppercase)
                .kerning(0.7)
                .foregroundColor(Color.white.opacity(0.42))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.065), lineWidth: 1)
        )
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(Theme.font(12, .regular))
                .foregroundColor(Color.white.opacity(0.44))
                .frame(width: 64, alignment: .leading)
            Text(value)
                .font(Theme.font(12, .medium))
                .foregroundColor(Color.white.opacity(0.82))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    private func smallButton(_ title: String, symbol: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10.5, weight: .semibold))
                Text(title).font(Theme.font(11.5, .semibold))
            }
            .foregroundColor(tint.opacity(0.88))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.075)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
