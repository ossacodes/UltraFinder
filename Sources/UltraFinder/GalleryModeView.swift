import SwiftUI
import AppKit

struct GalleryModeView: View {
    @EnvironmentObject private var state: AppState
    let paneWidth: CGFloat

    private var items: [FileItem] { state.flatSortedItems }
    private var current: FileItem? {
        state.primarySelectedItem ?? items.first
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 14) {
                previewCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                filmstrip
                    .frame(height: 70)
            }
            .padding(.horizontal, 22)
            .padding(.top, 10)
            .padding(.bottom, 46)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            infoPanel
                .frame(width: min(208, max(168, paneWidth * 0.30)))
                .padding(.top, 10)
                .padding(.bottom, 46)
                .padding(.trailing, 16)
        }
    }

    private var previewCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    LinearGradient(colors: [Color.white.opacity(0.065), Color.white.opacity(0.025)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                )
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.04)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            if let item = current {
                VStack(spacing: 16) {
                    Spacer(minLength: 0)
                    if let url = item.url, !item.isFolder && item.kind != .application {
                        SystemPreview(url: url).id(url).clipShape(RoundedRectangle(cornerRadius: 12))
                    } else {
                        ItemVisual(item: item, folderWidth: 128, glyphSize: 104)
                            .shadow(color: Color.black.opacity(0.35), radius: 12, y: 8)
                    }
                    if item.url != nil { QuickActionsMenu(items: [item]).fixedSize() }
                    VStack(spacing: 5) {
                        Text(item.displayName(showExtension: state.showExtensions))
                            .font(Theme.font(17, .semibold))
                            .foregroundColor(.white.opacity(0.95))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                        if let count = item.countText {
                            Text(count)
                                .font(Theme.font(12.5, .regular))
                                .foregroundColor(Theme.countBlue)
                        } else {
                            Text("\(item.kindText) · \(DisplayFormat.bytes(item.size))")
                                .font(Theme.font(12, .regular))
                                .foregroundColor(Color.white.opacity(0.52))
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(18)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    state.selectOnly(item)
                    state.open(item)
                }
            } else {
                Text("Nothing to preview")
                    .font(Theme.font(15, .regular))
                    .foregroundColor(Color.white.opacity(0.4))
            }
        }
        .clipped()
    }

    private var filmstrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items) { item in
                        let selected = state.selection.contains(item.id)
                        Button {
                            state.selectOnly(item)
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(selected ? Theme.accent.opacity(0.35) : Color.white.opacity(0.045))
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(selected ? Theme.accent : Color.white.opacity(0.10), lineWidth: selected ? 2 : 1)
                                ItemMiniIcon(item: item, size: 34)
                            }
                            .frame(width: 54, height: 54)
                        }
                        .buttonStyle(.plain)
                        .modifier(FileDragModifier(item: item))
                        .id(item.id)
                        .accessibilityLabel(Text(item.name))
                        .accessibilityValue(Text(selected ? "Selected" : item.kindText))
                        .help(item.name)
                        .contextMenu { ItemContextMenu(item: item) }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.black.opacity(0.22))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
            )
            .onChange(of: state.lastSelectedID) { _, id in
                if let id {
                    withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
    }

    private var infoPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let item = current {
                Text("Info")
                    .font(Theme.font(13, .semibold))
                    .foregroundColor(Color.white.opacity(0.45))
                    .textCase(.uppercase)
                    .kerning(0.6)

                Text(item.displayName(showExtension: state.showExtensions))
                    .font(Theme.font(15, .semibold))
                    .foregroundColor(.white.opacity(0.94))
                    .lineLimit(3)

                VStack(alignment: .leading, spacing: 7) {
                    infoRow("Kind", item.kindText)
                    if item.kind == .folder {
                        infoRow("Contains", item.countText ?? "—")
                    } else {
                        infoRow("Size", DisplayFormat.bytes(item.size))
                    }
                    infoRow("Modified", DisplayFormat.listDate(item.modifiedAt))
                    infoRow("Created", DisplayFormat.listDate(item.createdAt))
                }

                if !item.tags.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Tags")
                            .font(Theme.font(11.5, .semibold))
                            .foregroundColor(Color.white.opacity(0.42))
                        FlowTagList(tags: item.tags, removable: false) { _ in }
                    }
                }

                if state.mode == .live, let url = item.url {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Where")
                            .font(Theme.font(11.5, .semibold))
                            .foregroundColor(Color.white.opacity(0.42))
                        Text(url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .font(Theme.font(12, .regular))
                            .foregroundColor(Color.white.opacity(0.68))
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }

                Spacer(minLength: 8)

                VStack(spacing: 8) {
                    galleryButton("Open", symbol: "arrow.up.forward.app.fill", prominent: true) {
                        state.selectOnly(item)
                        state.open(item)
                    }
                    galleryButton("Quick Look", symbol: "eye.fill") {
                        state.selectOnly(item)
                        state.quickLook = QuickLookPayload(item: item)
                    }
                    galleryButton("Rename…", symbol: "pencil") {
                        state.selectOnly(item)
                        state.activeSheet = .rename(item)
                    }
                    galleryButton("Get Info", symbol: "info.circle") {
                        state.selectOnly(item)
                        if state.mode == .live {
                            InfoWindows.shared.show(item, state: state)
                        } else if !state.showInspector {
                            state.toggleInspector()
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(Theme.font(12, .regular))
                .foregroundColor(Color.white.opacity(0.42))
                .frame(width: 58, alignment: .leading)
            Text(value)
                .font(Theme.font(12, .medium))
                .foregroundColor(Color.white.opacity(0.80))
                .lineLimit(1)
        }
    }

    private func galleryButton(_ title: String, symbol: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11.5, weight: .semibold))
                Text(title).font(Theme.font(12.5, .semibold))
            }
            .foregroundColor(.white.opacity(prominent ? 0.98 : 0.82))
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(prominent ? Theme.accent.opacity(0.85) : Color.white.opacity(0.075))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(prominent ? 0.18 : 0.10), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
