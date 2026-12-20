import SwiftUI
import AppKit

struct SidebarSelectionPill: View {
    var cornerRadius: CGFloat = Theme.sidebarPillCornerRadius

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape.fill(Color.black.opacity(0.09))
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.06), .white.opacity(0.19)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1
                )
            }
    }
}

struct SidebarView: View {
    @EnvironmentObject private var state: AppState
    let width: CGFloat
    let height: CGFloat
    @Namespace private var selectionNS
    @State private var tagsExpanded = false
    @State private var volumes: [VolumeInfo] = []
    @State private var hovered: SidebarLocation?

    private var pillWidth: CGFloat { max(120, width - Theme.sidebarPillX * 2) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            SidebarGlassBackground()

            VStack(spacing: 0) {
                // Top strip: clear of the native traffic lights and draggable.
                WindowDragView(enabled: true)
                    .frame(width: width, height: Theme.sidebarDragHeight)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        sectionTitle("Favourites")
                        if state.mode == .live {
                            link("Recents", "clock", selected: state.recents) {
                                state.openSearch(FolderSearch(name: "Recents", recent: true))
                            }
                        }
                        rows(for: SidebarLocation.favourites)
                        if state.mode == .live {
                            ForEach(state.pinnedFolderPaths, id: \.self) { path in
                                pinnedRow(URL(fileURLWithPath: path, isDirectory: true))
                            }
                        }

                        Color.clear
                            .frame(height: Theme.sidebarSectionGapAfter)

                        sectionTitle("Locations")
                        rows(for: SidebarLocation.locations)
                        if state.mode == .live {
                            libraryLinks
                        }

                        Color.clear
                            .frame(height: 20)
                    }
                    .frame(width: width, alignment: .topLeading)
                    .padding(.top, 4)
                    .padding(.bottom, 6)
                }
                .frame(width: width)

                footer
                    .padding(.horizontal, Theme.sidebarPillX)
                    .padding(.bottom, Theme.sidebarFooterBottom)
                    .padding(.top, 4)
            }
            .frame(width: width, height: height, alignment: .topLeading)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color.white.opacity(0.12))
                .frame(width: 1)
                .allowsHitTesting(false)
        }
        .clipped()
        .onAppear { refreshDrives() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in refreshDrives() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in refreshDrives() }
    }

    // MARK: Pieces

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(Theme.font(12, .regular))
            .kerning(0.32)
            .foregroundColor(Theme.sidebarSectionText)
            .fixedSize()
            .frame(height: Theme.sidebarSectionHeight, alignment: .center)
            .padding(.leading, Theme.sidebarPillX + 1)
    }

    private func rows(for locations: [SidebarLocation]) -> some View {
        VStack(spacing: Theme.sidebarRowSpacing) {
            ForEach(locations, id: \.self) { location in
                sidebarRow(location)
            }
        }
        .padding(.top, Theme.sidebarSectionGapBefore)
        .padding(.horizontal, Theme.sidebarPillX)
        .frame(width: width, alignment: .leading)
    }

    private func sidebarRow(_ location: SidebarLocation) -> some View {
        let selected = state.searchLabel.isEmpty && state.currentLocation == location &&
            (state.mode == .demo || location.isVirtual ||
             state.liveURL?.standardizedFileURL == location.liveURL(home: state.homeURL)?.standardizedFileURL)
        let title = location.title(mode: state.mode, homeName: state.homeDisplayName)
        return Button {
            state.selectLocation(location)
        } label: {
            ZStack(alignment: .leading) {
                if selected {
                    SidebarSelectionPill()
                        .frame(width: pillWidth, height: Theme.sidebarRowHeight)
                        .matchedGeometryEffect(id: "sidebar-selection", in: selectionNS)
                } else if hovered == location {
                    RoundedRectangle(cornerRadius: Theme.sidebarPillCornerRadius, style: .continuous)
                        .fill(Color.white.opacity(0.035))
                        .frame(width: pillWidth, height: Theme.sidebarRowHeight)
                }
                SidebarIconView(kind: location.iconKind, selected: selected)
                    .offset(x: Theme.sidebarIconCenterX - 10)
                Text(title)
                    .font(Theme.font(14.5, .regular))
                    .kerning(0.2)
                    .foregroundColor(selected ? Theme.sidebarSelectedLabel : Theme.sidebarLabel)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .padding(.leading, Theme.sidebarLabelX)
                    .padding(.trailing, 10)
            }
            .frame(width: pillWidth, height: Theme.sidebarRowHeight, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: Theme.sidebarPillCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) {
                if inside { hovered = location } else if hovered == location { hovered = nil }
            }
        }
        .contextMenu {
            if state.mode == .live, let url = location.liveURL(home: FileManager.default.homeDirectoryForCurrentUser), location != .icloud {
                Button("Open in New Tab") { state.newTab(); state.openLiveFolder(url) }
                Button("Open in New Window") { AppDelegate.shared.newWindow(at:url) }
                if location == .desktop { Button("Open on Desktop") { AppDelegate.shared.desktopWindow() } }
            }
        }
        .animation(.spring(response: 0.30, dampingFraction: 0.86), value: state.currentLocation)
    }

    private func pinnedRow(_ url: URL) -> some View {
        let selected = state.searchLabel.isEmpty && state.liveURL?.standardizedFileURL == url.standardizedFileURL && !state.currentLocation.isVirtual
        return Button {
            state.openLiveFolder(url)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill")
                    .frame(width: 20)
                    .foregroundColor(.white.opacity(0.55))
                Text(url.lastPathComponent)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(Theme.font(14.5, .regular))
            .foregroundColor(Theme.sidebarLabel)
            .padding(.horizontal, 10)
            .frame(width: pillWidth, height: Theme.sidebarRowHeight)
            .background {
                if selected { SidebarSelectionPill() }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Theme.sidebarPillX)
        .modifier(FileDropModifier(destination: url))
        .contextMenu {
            if let i = state.pinnedFolderPaths.firstIndex(of: url.path) {
                Button("Move Up") { state.pinnedFolderPaths.swapAt(i, i-1) }.disabled(i == 0)
                Button("Move Down") { state.pinnedFolderPaths.swapAt(i, i+1) }.disabled(i+1 >= state.pinnedFolderPaths.count)
            }
            Button("Remove from Favourites") { state.unpinFolder(url) }
        }
        .help(url.path)
    }

    private func link(_ title: String, _ symbol: String, selected: Bool = false, tint: Color = .white.opacity(0.62), action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(tint).frame(width: 20)
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .font(Theme.font(14, .regular)).foregroundStyle(Theme.sidebarLabel)
            .padding(.horizontal, 10)
            .frame(width: pillWidth, height: Theme.sidebarRowHeight)
            .background { if selected { SidebarSelectionPill() } }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.horizontal, Theme.sidebarPillX)
    }

    @ViewBuilder private var libraryLinks: some View {
        link("Trash", "trash", selected: state.inTrash) { state.showTrash() }
            .contextMenu { Button("Empty Trash…") { state.emptyTrash() } }
            .onDrop(of: [.fileURL], isTargeted: nil) { _ in
                let urls = state.fileDragSource.activeURLs
                guard !urls.isEmpty else { return false }
                state.moveToBin(urls)
                return true
            }
        ForEach(volumes) { volume in
            link(volume.name, "externaldrive", selected: state.currentBrowsingURL?.path == volume.url.path) {
                state.openLiveFolder(volume.url)
            }
            .modifier(FileDropModifier(destination: volume.url))
            .contextMenu {
                Button("Eject “\(volume.name)”") { state.eject(volume) }
            }
        }
        if !state.savedSearches.isEmpty {
            sectionTitle("Smart Folders").padding(.top, 18)
            ForEach(state.savedSearches) { search in
                link(search.name, "folder.badge.gearshape", selected: state.searchLabel == search.name, tint: Theme.countBlue) {
                    state.openSearch(search)
                }
                .contextMenu {
                    Button("Open in New Tab") { state.newTab(); state.openSearch(search) }
                    Button("Remove Smart Folder") { state.savedSearches.removeAll { $0.id == search.id } }
                }
            }
        }
        Button { withAnimation(.easeOut(duration: 0.15)) { tagsExpanded.toggle() } } label: {
            HStack {
                sectionTitle("Tags")
                Spacer()
                Image(systemName: tagsExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            }.padding(.trailing, 19).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.top, 16)
        if tagsExpanded {
            ForEach(state.sidebarTags, id: \.self) { tag in
                link(tag, "circle.fill", selected: state.isSearchActive && state.rules.tag == tag, tint: TagPalette.color(for: tag)) {
                    state.openSearch(FolderSearch(name: tag, rules: SearchRules(tag: tag)))
                }
                .contextMenu {
                    if state.customTags.contains(tag) {
                        Button("Unpin Tag") { state.customTags.removeAll { $0 == tag } }
                    } else {
                        Button("Pin Tag") { state.customTags.append(tag) }
                    }
                }
            }
        }
    }

    private func refreshDrives() {
        Task {
            volumes = await Task.detached(priority: .utility) {
                FileSystemService.volumes().filter { !$0.isInternal && $0.url.path.hasPrefix("/Volumes/") }
            }.value
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            modeToggle
                .frame(maxWidth: .infinity)
                .frame(height: Theme.sidebarFooterHeight)
            Button {
                state.activeSheet = .settings
            } label: {
                ZStack {
                    Circle().fill(Color.white.opacity(0.055))
                    Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(Color.white.opacity(0.62))
                }
                .frame(width: 32, height: 32)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Settings (⌘,)")
        }
        .frame(width: pillWidth, height: Theme.sidebarFooterHeight + 4, alignment: .center)
    }

    private var modeToggle: some View {
        ZStack(alignment: .leading) {
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.30))
                .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
            GeometryReader { geo in
                let half = (geo.size.width - 6) / 2
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(colors: [Color.white.opacity(0.18), Color.white.opacity(0.11)], startPoint: .top, endPoint: .bottom)
                    )
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.20), lineWidth: 0.8))
                    .shadow(color: Color.black.opacity(0.28), radius: 4, y: 2)
                    .frame(width: half, height: geo.size.height - 6)
                    .offset(x: state.mode == .demo ? 3 : half + 3, y: 3)
                    .animation(.spring(response: 0.30, dampingFraction: 0.82), value: state.mode)
            }
            HStack(spacing: 0) {
                modeButton(.demo)
                modeButton(.live)
            }
        }
    }

    private func modeButton(_ mode: DataMode) -> some View {
        let active = state.mode == mode
        return Button {
            state.setMode(mode)
        } label: {
            Text(mode.title)
                .font(Theme.font(11.5, .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.9)
                .foregroundColor(active ? .white.opacity(0.95) : .white.opacity(0.62))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(mode == .demo ? "Browse the curated demo library" : "Browse your real files")
    }
}
