import SwiftUI
import AppKit

extension AppState {
    func selectOnly(_ item: FileItem) {
        selection = [item.id]
        lastSelectedID = item.id
    }
}

struct MainPaneView: View {
    @AppStorage("uf.toolbarSearch") private var toolbarSearch = true
    @AppStorage("uf.toolbarViews") private var toolbarViews = false
    @AppStorage("uf.toolbarInfo") private var toolbarInfo = false
    @AppStorage("uf.toolbarActions") private var toolbarActions = true
    @State private var customizeToolbar = false
    @State private var toolbarWidth: CGFloat = 60
    @EnvironmentObject private var state: AppState
    let paneWidth: CGFloat
    var paneHeight: CGFloat = 640
    private let inspectorWidth: CGFloat = Theme.inspectorWidth

    private var inspectorVisible: Bool { state.showInspector }
    private var contentWidth: CGFloat { max(160, paneWidth - (inspectorVisible ? inspectorWidth : 0)) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            MainGlassBackground()
                .frame(width: paneWidth, height: paneHeight)

            // Content region (below the fixed header, above the status bar —
            // the status bar takes layout space instead of overlaying rows)
            content
                .frame(width: contentWidth, height: max(80, paneHeight - Theme.headerHeight - (state.bottomBarVisible ? Theme.statusBarHeight : 0)), alignment: .topLeading)
                .modifier(FileDropModifier(destination: state.currentBrowsingURL))
                .padding(.top, Theme.headerHeight)
                .clipped()

            // Inspector panel
            if inspectorVisible {
                InspectorView()
                    .frame(width: inspectorWidth, height: max(200, paneHeight - Theme.headerHeight - (state.bottomBarVisible ? Theme.statusBarHeight : 0)))
                    .offset(x: paneWidth - inspectorWidth, y: Theme.headerHeight)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .zIndex(5)
            }

            // Header
            header
                .frame(width: paneWidth, height: Theme.headerHeight, alignment: .topLeading)
                .zIndex(10)

            // Status bar
            if state.bottomBarVisible {
                BottomStatusBar(paneWidth: contentWidth)
                    .offset(y: paneHeight - Theme.statusBarHeight)
                    .zIndex(8)
            }

            // Toast
            if let toast = state.toast {
                ToastView(toast: toast)
                    .frame(width: contentWidth)
                    .offset(y: paneHeight - Theme.headerHeight)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(20)
            }
        }
        .frame(width: paneWidth, height: paneHeight, alignment: .topLeading)
        .clipped()
        .sheet(isPresented: $customizeToolbar) { ToolbarOptions() }
        .sheet(isPresented: $state.showViewOptions) { ViewOptionsPanel().environmentObject(state) }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: state.showInspector)
    }

    // MARK: Content switch

    @ViewBuilder
    private var content: some View {
        let available = contentWidth
        let bodyHeight = max(80, paneHeight - Theme.headerHeight - (state.bottomBarVisible ? Theme.statusBarHeight : 0))
        if state.currentLocation.isVirtual {
            VirtualLocationView(location: state.currentLocation, width: available, height: bodyHeight)
        } else if state.isLoading {
            LoadingView(title: state.displayTitle)
                .frame(width: available, height: bodyHeight)
        } else if let error = state.loadError {
            LoadErrorView(message: error, location: state.currentLocation) {
                state.refresh()
            }
            .frame(width: available, height: bodyHeight)
        } else if state.filteredItems.isEmpty && !state.isDeepSearching {
            EmptyFolderView(query: state.searchText.isEmpty ? state.searchLabel : state.searchText, isSearch: state.isSearchActive && state.hasQuery) {
                state.beginNewFolder()
            }
            .frame(width: available, height: bodyHeight)
        } else {
            switch state.viewMode {
            case .grid:
                if state.layout.freeIcons == true { FreeIconLayout(paneWidth: available) }
                else { GridModeView(paneWidth: available) }
            case .list:
                ListModeView(paneWidth: available)
            case .columns:
                ColumnsModeView(paneWidth: available)
            case .gallery:
                GalleryModeView(paneWidth: available)
            }
        }
    }

    // MARK: Header

    private var header: some View {
        let inset: CGFloat = state.showSidebar || state.tabs.count > 1 ? 0 : 92
        return ZStack(alignment: .topLeading) {
            WindowDragView(enabled: true)
                .frame(width: paneWidth, height: Theme.headerHeight)

            NavigationPill()
                .frame(width: Theme.navPillRect.width, height: Theme.navPillRect.height)
                .offset(x: inset + Theme.navPillRect.minX, y: Theme.navPillRect.minY)

            if state.isSearchActive {
                SearchFieldView(availableWidth: max(180, paneWidth - inset - Theme.titleX - 84))
                    .offset(x: inset + Theme.titleX, y: 16)
            } else {
                Text(state.displayTitle)
                    .font(Theme.font(18, .semibold))
                    .kerning(0.45)
                    .foregroundColor(Theme.titleText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: max(120, paneWidth - inset - Theme.titleX - 84), height: Theme.navPillRect.height, alignment: .leading)
                    .offset(x: inset + Theme.titleX, y: Theme.navPillRect.minY)
            }

            HStack(spacing: 4) {
                if toolbarViews {
                    Menu {
                        ForEach(ViewMode.allCases) { mode in
                            Button(mode.title) { state.setViewMode(mode) }
                        }
                    } label: { Image(systemName: state.viewMode.symbol) }.menuStyle(.borderlessButton).fixedSize()
                }
                if toolbarInfo {
                    HeaderIconButton(symbol: "info.circle", help: "Inspector") { state.toggleInspector() }
                }
                if toolbarSearch {
                    HeaderIconButton(symbol: "magnifyingglass", help: "Search (⌘F)") { state.beginSearch() }
                }
                if toolbarActions { MoreMenuButton() }
            }
            .frame(height: 28)
            .background {
                GeometryReader { geometry in
                    Color.clear.onAppear { toolbarWidth = geometry.size.width }
                        .onChange(of: geometry.size.width) { _, value in toolbarWidth = value }
                }
            }
            .contextMenu { Button("Customize Toolbar…") { customizeToolbar = true } }
            .offset(x: max(inset, paneWidth - toolbarWidth - 16), y: Theme.headerIconY)
        }
        .frame(width: paneWidth, height: Theme.headerHeight, alignment: .topLeading)
    }
}

// MARK: - Navigation pill

struct NavigationPill: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 0) {
            navigationButton("chevron.left", help: "Back (⌘[)", enabled: state.canGoBack) {
                state.goBack()
            }
            .contextMenu { historyMenu(back: true) }
            Rectangle().fill(.white.opacity(0.10)).frame(width: 1, height: 16)
            navigationButton("chevron.right", help: "Forward (⌘])", enabled: state.canGoForward) {
                state.goForward()
            }
            .contextMenu { historyMenu(back: false) }
        }
        .frame(width: Theme.navPillRect.width, height: Theme.navPillRect.height)
        .background {
            Capsule()
                .fill(LinearGradient(colors: [.black.opacity(0.45), .black.opacity(0.12)],
                                     startPoint: .leading, endPoint: .trailing))
                .overlay {
                    Capsule().strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0.04), .white.opacity(0.19)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1
                    )
                }
        }
    }

    @ViewBuilder private func historyMenu(back: Bool) -> some View {
        let indexes = back ? Array(state.history.indices.filter { $0 < state.historyIndex }.reversed()) :
            Array(state.history.indices.filter { $0 > state.historyIndex })
        if indexes.isEmpty { Text("No History") }
        ForEach(indexes, id: \.self) { index in
            Button(state.history[index].displayTitle) { state.goToHistoryIndex(index) }
        }
    }

    private func navigationButton(_ symbol: String, help: String, enabled: Bool,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white.opacity(enabled ? 0.95 : 0.35))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(Text(help))
        .help(help)
    }
}

// MARK: - Header controls

struct HeaderIconButton: View {
    let symbol: String
    var help: String = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Color.white.opacity(0.82))
                .frame(width: 28, height: 28)
                .background(Circle().fill(.white.opacity(hover ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel(Text(help.isEmpty ? symbol : help))
        .help(help)
    }
}

struct MoreMenuButton: View {
    @EnvironmentObject private var state: AppState
    @State private var hover = false

    var body: some View {
        Menu {
            Section("View") {
                ForEach(ViewMode.allCases) { mode in
                    Button {
                        state.setViewMode(mode)
                    } label: {
                        Label("\(mode.title)\(state.viewMode == mode ? "  ✓" : "")", systemImage: mode.symbol)
                    }
                }
                Divider()
                Button { state.showViewOptions = true } label: { Label("View Options…", systemImage: "slider.horizontal.3") }
                Button {
                    state.toggleInspector()
                } label: {
                    Label(state.showInspector ? "Hide Inspector" : "Show Inspector", systemImage: "sidebar.right")
                }
                Button {
                    state.setShowHiddenFiles(!state.showHiddenFiles)
                } label: {
                    Label(state.showHiddenFiles ? "Hide Hidden Files" : "Show Hidden Files", systemImage: state.showHiddenFiles ? "eye.slash" : "eye")
                }
                Button {
                    state.showStatusBar.toggle()
                } label: {
                    Label(state.showStatusBar ? "Hide Status Bar" : "Show Status Bar", systemImage: "rectangle.bottomthird.inset.filled")
                }
                Button { state.showPathBar.toggle() } label: {
                    Label(state.showPathBar ? "Hide Path Bar" : "Show Path Bar", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                }
            }
            Section("Sort By") {
                ForEach(SortField.allCases) { field in
                    Button {
                        state.setSort(field: field)
                    } label: {
                        Label("\(field.title)\(state.sortField == field ? (state.sortAscending ? "  ↑" : "  ↓") : "")", systemImage: field.symbol)
                    }
                }
                Button {
                    state.toggleSortDirection()
                } label: {
                    Label(state.sortAscending ? "Descending" : "Ascending", systemImage: state.sortAscending ? "arrow.down" : "arrow.up")
                }
            }
            Section("Actions") {
                Button { AppDelegate.shared.newWindow() } label: { Label("New Window", systemImage: "macwindow.badge.plus") }
                Button { state.newTab() } label: { Label("New Tab", systemImage: "plus.square.on.square") }
                Button { state.beginNewFolder() } label: { Label("New Folder", systemImage: "folder.badge.plus") }
                Button { state.paste() } label: { Label("Paste Items", systemImage: "doc.on.clipboard") }.disabled(!state.canPaste)
                Button { state.openCurrentInTerminal() } label: { Label("Open in Terminal", systemImage: "terminal") }
                Button { state.appearanceSettings() } label: { Label("Settings…", systemImage: "gearshape") }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Color.white.opacity(0.82))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 28, height: 28)
        .background(Circle().fill(.white.opacity(hover ? 0.12 : 0)))
        .onHover { hover = $0 }
        .accessibilityLabel(Text("More actions"))
        .help("More actions")
    }
}

extension AppState {
    func appearanceSettings() {
        activeSheet = .settings
    }
}

// MARK: - Search field

struct SearchFieldView: View {
    @EnvironmentObject private var state: AppState
    @FocusState private var focused: Bool
    @State private var showFilters = false
    let availableWidth: CGFloat

    var body: some View {
        HStack(spacing: 7) {
            Menu {
                if state.recentQueries.isEmpty { Text("No Recent Searches") }
                ForEach(state.recentQueries, id: \.self) { query in
                    Button(query) { state.setSearchText(query) }
                }
                if !state.recentQueries.isEmpty {
                    Divider()
                    Button("Clear Recent Searches") {
                        UserDefaults.standard.removeObject(forKey: "uf.recentQueries")
                        state.objectWillChange.send()
                    }
                }
            } label: {
                Image(systemName: state.isDeepSearching ? "arrow.triangle.2.circlepath" : "magnifyingglass")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color.white.opacity(0.55))
            }.menuStyle(.borderlessButton).fixedSize()
             .help("Recent searches")
            TextField(state.searchLabel.isEmpty ? (state.searchScope == .mac ? "Search This Mac" : "Search \(state.displayTitle)") : state.searchLabel, text: Binding(
                get: { state.searchText },
                set: { state.setSearchText($0) }
            ))
            .textFieldStyle(.plain)
            .font(Theme.font(13.5, .regular))
            .foregroundColor(.white)
            .focused($focused)
            .onExitCommand { state.closeSearch() }
            .onSubmit {
                state.rememberSearch()
                if state.searchScope == .deep && state.effectiveQueryForSearch.isEmpty {
                    state.setSearchScope(.deep)
                }
            }
            if !state.searchText.isEmpty {
                Button {
                    state.setSearchText("")
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundColor(.white.opacity(0.45))
                }
                .buttonStyle(.plain)
            }
            Button {
                showFilters.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.3")
                    if availableWidth > 310 { Text(state.searchKind?.label ?? state.searchScope.title) }
                }
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 9).frame(height: 23)
                .background(Capsule().fill(state.rules.hasFilter || state.searchKind != nil || state.searchScope != .folder ? Theme.accent.opacity(0.55) : Color.white.opacity(0.09)))
            }
            .buttonStyle(.plain).help("Filters and Smart Folders")
            .popover(isPresented: $showFilters) { FilterPanel().environmentObject(state) }
            Button { state.closeSearch() } label: { Image(systemName: "xmark").font(.system(size: 11)) }
                .buttonStyle(.plain).help("Close Search")
        }
        .padding(.horizontal, 13)
        .frame(width: max(200, availableWidth), height: 32)
        .background(
            Capsule(style: .continuous)
                .fill(Color(r: 28, g: 29, b: 31).opacity(0.82))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: focused ? [Theme.accent.opacity(0.85), Color.white.opacity(0.14)] : [Color.white.opacity(0.22), Color.white.opacity(0.07)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.1
                )
        )
        .shadow(color: Color.black.opacity(0.25), radius: 8, y: 4)
        .onAppear { focused = true }
        .onChange(of: state.searchFocusToken) { _, _ in focused = true }
    }
}

extension AppState {
    var effectiveQueryForSearch: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
}

// MARK: - Bottom status bar

struct BottomStatusBar: View {
    @EnvironmentObject private var state: AppState
    let paneWidth: CGFloat

    var body: some View {
        HStack(spacing: 8) {
            if state.showPathBar {
            HStack(spacing: 4) {
                ForEach(Array(state.breadcrumbs.enumerated()), id: \.element.id) { index, crumb in
                    if index > 0 {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(Color.white.opacity(0.24))
                    }
                    Button {
                        state.navigate(to: crumb)
                    } label: {
                        Text(crumb.title)
                            .font(Theme.font(11, index == state.breadcrumbs.count - 1 ? .semibold : .regular))
                            .foregroundColor(Color.white.opacity(index == state.breadcrumbs.count - 1 ? 0.72 : 0.46))
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .frame(height: 18)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.white.opacity(0.0))
                            )
                    }
                    .buttonStyle(.plain)
                    .help(crumb.title)
                }
            }
            }
            Spacer(minLength: 10)
            if state.showStatusBar && state.isDeepSearching {
                ProgressView().controlSize(.mini).scaleEffect(0.7)
            }
            if state.showStatusBar {
            Text(state.statusSummary)
                .font(Theme.font(11, .regular))
                .foregroundColor(Color.white.opacity(0.46))
                .lineLimit(1)
            }
        }
        .padding(.horizontal, 18)
        .frame(width: paneWidth, height: Theme.statusBarHeight)
        .background(
            ZStack {
                Color.black.opacity(0.18)
                LinearGradient(colors: [Color.white.opacity(0.035), Color.black.opacity(0.10)], startPoint: .top, endPoint: .bottom)
            }
        )
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.075)).frame(height: 1)
        }
        .clipped()
    }
}

// MARK: - Toast

struct ToastView: View {
    @EnvironmentObject private var state: AppState
    let toast: ToastMessage

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: toast.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.accent)
            Text(toast.text)
                .font(Theme.font(12.5, .medium))
                .foregroundColor(Color.white.opacity(0.92))
                .lineLimit(1)
            if toast.undo != nil {
                Button("Undo") {
                    state.performUndoFromToast()
                }
                .buttonStyle(.plain)
                .font(Theme.font(13, .semibold))
                .foregroundColor(Color(r: 126, g: 166, b: 255))
                .padding(.leading, 4)
            } else {
                Button {
                    state.dismissToast()
                } label: {
                    Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).foregroundColor(.white.opacity(0.4))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 34)
        .background(
            Capsule(style: .continuous)
                .fill(Color(r: 30, g: 31, b: 34).opacity(0.94))
        )
        .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.45), radius: 18, y: 8)
        .padding(.bottom, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}
