import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - App entry point

@main
struct UltraFinderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsSheet()
                .environmentObject(AppState.shared)
                .padding(8)
        }
        .commands {
            // SwiftUI installs its own default main menu for the Settings
            // scene during launch, so also offer update checking there;
            // whichever menu ends up installed shows the command.
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { MenuTarget.shared.checkForUpdates(nil) }
            }
        }
    }
}

// MARK: - Chrome (sidebar + main pane), edge to edge

struct ChromeView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("uf.sidebarWidth") private var preferredSidebarWidth = 200.0
    @State private var dragStart: Double?
    @EnvironmentObject private var state: AppState
    var width: CGFloat = Theme.defaultWindowSize.width
    var height: CGFloat = Theme.defaultWindowSize.height

    var body: some View {
        let sidebarW = state.showSidebar ? min(max(160, preferredSidebarWidth), min(340, max(160, width - 360))) : 0
        let paneW = max(320, width - sidebarW)
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                if state.showSidebar {
                    SidebarView(width: sidebarW, height: height).frame(width: sidebarW, height: height)
                }
                VStack(spacing: 0) {
                    if state.tabs.count > 1 {
                        TabBarView()
                            .padding(.leading, state.showSidebar ? 0 : 92)
                            .frame(height: 34)
                    }
                    MainPaneView(paneWidth: paneW, paneHeight: height - (state.tabs.count > 1 ? 34 : 0))
                }
                .frame(width: paneW, height: height)
            }
            .frame(width: width, height: height, alignment: .topLeading)
            if state.showSidebar {
                Rectangle().fill(.clear)
                    .frame(width: 7, height: max(0, height - 56))
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { value in
                            if dragStart == nil { dragStart = preferredSidebarWidth }
                            preferredSidebarWidth = min(340, max(160, (dragStart ?? preferredSidebarWidth) + value.translation.width))
                        }.onEnded { _ in dragStart = nil })
                    .onHover { inside in
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .help("Drag to resize sidebar")
                    .offset(x: sidebarW - 3, y: 56)
            }

            // Window-wide overlays: Quick Look, command palette and sheets
            // float above both the sidebar and the main pane.
            if let payload = state.quickLook {
                QuickLookOverlay(payload: payload)
                    .frame(width: width, height: height)
                    .zIndex(30)
                    .transition(.opacity)
            }
            if state.showCommandPalette {
                CommandPaletteOverlay()
                    .frame(width: width, height: height)
                    .zIndex(31)
                    .transition(.opacity)
            }
            if state.activeSheet != nil {
                SheetOverlay()
                    .frame(width: width, height: height)
                    .zIndex(32)
                    .transition(.opacity)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .background { TransferPresentation(queue: state.transfers) }
        .sheet(item: $state.itemEditor) { editor in
            editor.body.environmentObject(state)
        }
        .sheet(isPresented: Binding(get: { state.batchRename != nil }, set: { if !$0 { state.batchRename = nil } })) {
            RenameGroup(urls: state.batchRename ?? []).environmentObject(state)
        }
        .animation(.easeInOut(duration: 0.18), value: state.activeSheet?.id)
        .animation(.easeInOut(duration: 0.15), value: state.quickLook?.id)
        .animation(.easeInOut(duration: 0.15), value: state.showCommandPalette)
        .transaction { transaction in
            if reduceMotion { transaction.animation = nil }
        }
    }
}

private struct TabBarView: View {
    @EnvironmentObject private var state: AppState
    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(state.tabs) { tab in
                        HStack(spacing: 6) {
                            Button {
                                state.selectTab(tab.id)
                            } label: {
                                Text(tab.id == state.activeTabID ? state.displayTitle : tab.entry.displayTitle)
                                    .lineLimit(1)
                                    .frame(maxWidth: 120)
                            }
                            .buttonStyle(.plain)
                            Button { state.closeTab(tab.id) } label: {
                                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                            }
                            .buttonStyle(.plain)
                        }
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(tab.id == state.activeTabID ? 0.13 : 0.03)))
                        .onDrag { NSItemProvider(object: ("ultrafinder-tab:" + tab.id.uuidString) as NSString) }
                        .onDrop(of: [.text], delegate: TabReorderDelegate(state: state, target: tab.id))
                        .contextMenu {
                            Button("Move Tab to New Window") {
                                AppDelegate.shared.moveTabToNewWindow(tab.id, from: state)
                            }.disabled(state.tabs.count < 2)
                            Button("Close Other Tabs") {
                                state.selectTab(tab.id)
                                state.tabs.removeAll { $0.id != tab.id }
                            }
                            Button("Close Tabs to the Right") {
                                if let index = state.tabs.firstIndex(where: { $0.id == tab.id }) {
                                    let ids = Set(state.tabs.dropFirst(index + 1).map(\.id))
                                    if let active = state.activeTabID, ids.contains(active) { state.selectTab(tab.id) }
                                    state.tabs.removeAll { ids.contains($0.id) }
                                }
                            }
                        }
                    }
                }
            }
            Button { state.newTab() } label: { Image(systemName: "plus").frame(width: 28, height: 26) }
                .buttonStyle(.plain)
                .help("New Tab")
        }
        .padding(.horizontal, 10)
        .background(Color(white: 0.10).opacity(0.66))
    }
}

/// Content of the single native UltraFinder window. It fills the window's
/// content view edge to edge, underneath the transparent title bar, so the
/// native traffic lights float over the top-left of the sidebar glass.
struct MainWindowView: View {
    var body: some View {
        ZStack {
            WindowGlass().allowsHitTesting(false)
            GeometryReader { geo in
                ChromeView(width: geo.size.width, height: geo.size.height)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            }
        }
        .overlay(alignment: .topLeading) {
            WindowControls()
                .padding(.leading, 20)
                .padding(.top, 16)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.windowCornerRadius, style: .continuous))
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }
}

// MARK: - Window

final class UltraWindow: NSWindow {
    var browser: AppState?
    private(set) static weak var lastActive: UltraWindow?
    static var active: AppState {
        if let browser = (NSApp.mainWindow as? UltraWindow)?.browser { return browser }
        // Get Info and other auxiliary windows can briefly be key/main. Menu
        // commands must still target the browser that opened them.
        if let browser = lastActive?.browser { return browser }
        return AppState.shared
    }
    override func becomeKey() {
        super.becomeKey()
        Self.lastActive = self
    }
    override func becomeMain() {
        super.becomeMain()
        Self.lastActive = self
        browser?.syncLibrary()
    }
    override func close() {
        browser?.stopBrowsing()
        super.close()
        AppDelegate.shared?.windows.removeAll { $0 === self }
        if let app = AppDelegate.shared, !app.isTerminating, app.windows.isEmpty,
           UserDefaults.standard.bool(forKey: "uf.restoreWindows") {
            // The final window was closed by the user; do not resurrect an
            // older saved session on the next launch. During Cmd-Q/Quit the
            // session is captured before AppKit tears the windows down.
            try? SessionStore.save([])
        }
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }


}

/// Custom window controls keep their inset independent of AppKit's titlebar layout.
private struct WindowControls: View {
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            control(color: Color(hex: 0xff605c), symbol: "xmark", title: "Close") { $0.performClose(nil) }
            control(color: Color(hex: 0xffbd44), symbol: "minus", title: "Minimize") { $0.miniaturize(nil) }
            control(color: Color(hex: 0x00ca4e), symbol: "plus", title: "Zoom") { $0.zoom(nil) }
        }
        .onHover { hovering = $0 }
    }

    private func control(color: Color, symbol: String, title: String,
                         action: @escaping (NSWindow) -> Void) -> some View {
        Button {
            if let window = NSApp.keyWindow { action(window) }
        } label: {
            ZStack {
                Circle().fill(color)
                Circle().strokeBorder(.black.opacity(0.15), lineWidth: 1)
                if hovering {
                    Image(systemName: symbol)
                        .font(.system(size: 8, weight: .heavy))
                        .foregroundColor(.black.opacity(0.65))
                }
            }
            .frame(width: 14, height: 14)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }
}

// MARK: - Draggable background areas

struct WindowDragView: NSViewRepresentable {
    var enabled = true

    func makeNSView(context: Context) -> DragNSView {
        let view = DragNSView()
        view.enabled = enabled
        return view
    }

    func updateNSView(_ nsView: DragNSView, context: Context) {
        nsView.enabled = enabled
    }
}

final class DragNSView: NSView {
    var enabled = true

    override func mouseDown(with event: NSEvent) {
        guard enabled, let window else { return }
        if event.clickCount == 2 {
            window.performZoom(nil)
        } else {
            window.performDrag(with: event)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - App delegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate!
    var windows: [UltraWindow] = []
    var isTerminating = false
    private var savedSessionOnTerminate = false
    private var mainMenuInstalled = false
    var mainWindow: UltraWindow? { NSApp.mainWindow as? UltraWindow ?? windows.last }

    /// SwiftUI installs a default main menu for the Settings scene during
    /// launch, replacing the custom one set here. Re-install ours after that
    /// (next runloop turn, and once more on first activation) so the full
    /// File/Edit/View… menus are the ones users see.
    func installMainMenuOnce() {
        guard !mainMenuInstalled else { return }
        mainMenuInstalled = true
        NSApp.mainMenu = MainMenuBuilder.build()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        // Rebuilding is cheap and shortcut registration is dictionary-based,
        // so this is safe to repeat; it also undoes any later SwiftUI install.
        NSApp.mainMenu = MainMenuBuilder.build()
    }

    func newWindow(at folder: URL? = nil) {
        let source = UltraWindow.active
        var args = ["UltraFinder", "--view=" + source.viewMode.rawValue]
        let startupPath = UserDefaults.standard.string(forKey: "uf.startupFolder")
        var startupDirectory: URL?
        if let startupPath {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: startupPath, isDirectory: &isDirectory), isDirectory.boolValue {
                startupDirectory = URL(fileURLWithPath: startupPath, isDirectory: true)
            }
        }
        if let url = folder ?? startupDirectory ?? source.currentBrowsingURL {
            args += ["--live", "--open-live=" + url.path]
        } else {
            args.append(source.mode == .demo ? "--demo" : "--live")
        }
        openMainWindow(args: args, browser: AppState(arguments: args))
    }

    /// Move one tab (with its history, search and view state) to its own
    /// window. The active tab is saved first so the current entry is current.
    func moveTabToNewWindow(_ id: UUID, from state: AppState) {
        state.saveSessionTab()
        guard let tab = state.tabs.first(where: { $0.id == id }), state.tabs.count > 1 else { return }
        let args: [String]
        if tab.entry.mode == .live, let url = tab.entry.liveURL,
           FileManager.default.fileExists(atPath: url.path) {
            args = ["UltraFinder", "--live", "--open-live=" + url.path]
        } else {
            args = ["UltraFinder", "--demo"]
        }
        let browser = AppState(arguments: args)
        guard browser.restoreSessionTabs([tab], active: tab.id) else {
            state.showToast("The tab’s folder is no longer available.", symbol: "exclamationmark.triangle")
            return
        }
        openMainWindow(args: args, browser: browser)
        state.closeTab(id)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NSApp.setActivationPolicy(.regular)
        NSApp.mainMenu = MainMenuBuilder.build()
        DispatchQueue.main.async { [weak self] in self?.installMainMenuOnce() }

        let args = CommandLine.arguments
        if let argument = args.first(where: { $0.hasPrefix("--test-trim=") }) {
            let url = URL(fileURLWithPath: String(argument.dropFirst("--test-trim=".count)))
            Task {
                do {
                    let result = try await MediaTrim.export(url, start: 0.25, end: 0.75, audioOnly: !args.contains("--video"))
                    print("Trim exported: \(result.path)")
                    exit(0)
                } catch { print("Trim failed: \(error)"); exit(1) }
            }
            return
        }
        if args.contains("--selftest") {
            SelfTest.runAndExit()
        }

        KeyHandler.shared.install()
        if args.contains("--ui-selftest") {
            Task { @MainActor in
                let passed = await UISelfTest.run()
                exit(passed ? 0 : 1)
            }
            return
        }
        UpdaterController.shared.startIfNeeded()
        AppState.shared.cleanExpiredTrash()

        if args.contains(where: { $0.hasPrefix("--screenshot=") || $0 == "--fresh" }) {
            prepareLaunchState(args: args)
        }
        let explicit = args.dropFirst().contains { $0.hasPrefix("--") }
        if explicit || !restoreSessions() { openMainWindow(args: args) }
        NSApp.activate(ignoringOtherApps: true)
        scheduleCaptureIfRequested(args: args)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        isTerminating = true
        // Capture sessions before AppKit closes the windows for termination.
        saveSessions()
        savedSessionOnTerminate = true
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        if !savedSessionOnTerminate { saveSessions() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { openMainWindow(args: CommandLine.arguments) }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first, url.isFileURL else { return }
        if let mainWindow {
            mainWindow.makeKeyAndOrderFront(nil)
        } else {
            openMainWindow()
        }
        let state = UltraWindow.active
        if state.mode != .live { state.setMode(.live) }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
            if isDir.boolValue {
                state.openLiveFolder(url)
            } else {
                // The folder load is asynchronous; queue the selection so it
                // is applied once the items arrive.
                state.pendingSelectName = url.lastPathComponent
                state.openLiveFolder(url.deletingLastPathComponent())
            }
        }
    }

    // MARK: Launch state

    /// Makes `--screenshot` / `--fresh` launches (and their `--view=`,
    /// `--select=`, … companions) start from a predictable demo library rather
    /// than whatever was persisted from the last interactive session.
    private func prepareLaunchState(args: [String]) {
        let s = AppState.shared
        let custom = args.contains("--live") || args.contains(where: { $0.hasPrefix("--open-demo=") })
        if !custom && (s.mode != .demo || s.currentLocation != .downloads || s.demoFolderID != nil) {
            s.mode = .demo
            s.currentLocation = .downloads
            s.demoFolderID = nil
            s.liveURL = nil
            s.clearSearchState()
            s.loadCurrent()
        }
        if !args.contains(where: { $0.hasPrefix("--select=") || $0.hasPrefix("--search=") }) {
            s.selection = []
            s.lastSelectedID = nil
        }
    }

    // MARK: Main window

    private func requestedWindowSize(args: [String]) -> NSSize? {
        guard let raw = args.first(where: { $0.hasPrefix("--size=") }) else { return nil }
        let parts = raw.dropFirst("--size=".count).lowercased().split(separator: "x")
        guard parts.count == 2, let w = Double(parts[0]), let h = Double(parts[1]), w > 0, h > 0 else { return nil }
        return NSSize(width: max(Theme.minWindowSize.width, w), height: max(Theme.minWindowSize.height, h))
    }

    func openMainWindow(args: [String] = CommandLine.arguments, browser: AppState? = nil) {
        if browser == nil, let existing = mainWindow {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let requested = requestedWindowSize(args: args)
        let size = requested ?? NSSize(width: Theme.defaultWindowSize.width, height: Theme.defaultWindowSize.height)
        let window = UltraWindow(contentRect: NSRect(origin: .zero, size: size),
                                 styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
        window.title = "UltraFinder"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        // Allow the behind-window visual effect to show through the glass.
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = true
        window.minSize = Theme.minWindowSize
        window.collectionBehavior = [.fullScreenPrimary]
        window.isRestorable = false
        window.appearance = NSAppearance(named: .darkAqua)
        if #available(macOS 11.0, *) { window.titlebarSeparatorStyle = .none }
        // Keep the native traffic lights — the content is laid out around them.

        let model = browser ?? AppState.shared
        window.isReleasedWhenClosed = false
        window.browser = model
        let hosting = NSHostingView(rootView: MainWindowView().environmentObject(model))
        hosting.autoresizingMask = [.width, .height]
        window.contentView = hosting

        fitAndCenter(window, size: size)
        if let other = mainWindow { window.cascadeTopLeft(from: NSPoint(x: other.frame.minX + 24, y: other.frame.maxY - 24)) }
        window.makeKeyAndOrderFront(nil)
        for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(type)?.isHidden = true
        }
        windows.append(window)
    }

    private func fitAndCenter(_ window: NSWindow, size: NSSize) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            window.center()
            return
        }
        let visible = screen.visibleFrame
        let w = min(size.width, visible.width)
        let h = min(size.height, visible.height)
        let x = visible.midX - w / 2
        let y = visible.midY - h / 2
        window.setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: w, height: h), display: true)
    }

    // MARK: Screenshot helper (screencapture -l)

    private func scheduleCaptureIfRequested(args: [String]) {
        guard let raw = args.first(where: { $0.hasPrefix("--screenshot=") }) else { return }
        let path = String(raw.dropFirst("--screenshot=".count))
        let delay: Double = args.first(where: { $0.hasPrefix("--delay=") })
            .flatMap { Double($0.dropFirst("--delay=".count)) } ?? 1.2
        let quitAfter = args.contains("--quit-after-screenshot")
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0.1, delay) * 1_000_000_000))
            let window: NSWindow? = self.mainWindow
            if let window, window.windowNumber > 0 {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                p.arguments = ["-x", "-o", "-l\(window.windowNumber)", path]
                do {
                    try p.run()
                    p.waitUntilExit()
                    FileHandle.standardError.write(Data("capture exit=\(p.terminationStatus) -> \(path)\n".utf8))
                } catch {
                    FileHandle.standardError.write(Data("capture error: \(error)\n".utf8))
                }
            }
            if quitAfter {
                try? await Task.sleep(nanoseconds: 250_000_000)
                NSApp.terminate(nil)
            }
        }
    }
}

// MARK: - Menu bar

@MainActor
final class MenuTarget: NSObject {
    static let shared = MenuTarget()

    private var state: AppState { UltraWindow.active }

    private func withTextEditor(_ action: (NSTextView) -> Void) -> Bool {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView {
            action(text)
            return true
        }
        return false
    }

    @objc func checkForUpdates(_ sender: Any?) {
        UpdaterController.shared.startIfNeeded()
        if UpdaterController.shared.isAvailable {
            UpdaterController.shared.checkForUpdates()
        } else {
            state.showToast("Updates are available in the built app.", symbol: "arrow.down.circle")
        }
    }
    @objc func openSettings(_ sender: Any?) { state.activeSheet = .settings }
    @objc func openShortcuts(_ sender: Any?) { state.activeSheet = .shortcuts }
    @objc func diskUtility(_ sender: Any?) { if !SystemTools.openDiskUtility() { state.showToast("Disk Utility is unavailable") } }
    @objc func devices(_ sender: Any?) { if !SystemTools.openDevices() { state.showToast("Device management is unavailable") } }
    @objc func mergeWindows(_ sender: Any?) {
        guard let destination = AppDelegate.shared.mainWindow, let browser = destination.browser else { return }
        for window in AppDelegate.shared.windows where window !== destination {
            guard let other = window.browser else { continue }
            // Persist the source window's active entry/history before copying;
            // otherwise merging restored the folder where its tab was opened.
            let sourceTabs = other.snapshotTabs()
            for tab in sourceTabs {
                let copy = BrowserTab(id: UUID(), entry: tab.entry, history: tab.history, historyIndex: tab.historyIndex, search: tab.search, view: tab.view)
                browser.tabs.append(copy)
            }
            window.close()
        }
        destination.makeKeyAndOrderFront(nil)
    }
    @objc func desktopWindow(_ sender: Any?) { AppDelegate.shared.desktopWindow() }
    @objc func desktopLevel(_ sender: Any?) {
        if let window = NSApp.mainWindow as? UltraWindow { window.pinToDesktop(window.level == .normal) }
    }
    @objc func groupItems(_ sender: Any?) { state.groupSelection() }
    @objc func moveHere(_ sender: Any?) { state.paste(move:true) }
    @objc func options(_ sender: Any?) { state.showViewOptions = true }
    @objc func customize(_ sender: Any?) {
        if let url = state.primarySelectedItem?.url { state.itemEditor = .icon(url) }
    }
    @objc func editTags(_ sender: Any?) {
        let urls = state.selectedItems.compactMap(\.url)
        if !urls.isEmpty { state.itemEditor = .tags(urls) }
    }
    @objc func newWindow(_ sender: Any?) { AppDelegate.shared.newWindow() }
    @objc func newTab(_ sender: Any?) { state.newTab() }
    @objc func newFolder(_ sender: Any?) { state.beginNewFolder() }
    @objc func openSelected(_ sender: Any?) { state.openSelected() }
    @objc func quickLook(_ sender: Any?) { state.showQuickLookForSelection() }
    @objc func goToFolder(_ sender: Any?) { state.activeSheet = .goToFolder }
    @objc func trashSelected(_ sender: Any?) { state.trashSelected() }
    @objc func duplicateSelected(_ sender: Any?) { state.duplicateSelected() }
    @objc func compressSelected(_ sender: Any?) { state.compressSelected() }
    @objc func sidebar(_ sender: Any?) { state.showSidebar.toggle() }
    @objc func redoFiles(_ sender: Any?) { if !withTextEditor({ $0.undoManager?.redo() }) { state.redoFileAction() } }
    @objc func undoFiles(_ sender: Any?) { if !withTextEditor({ $0.undoManager?.undo() }) { state.undoFileAction() } }
    @objc func copySelected(_ sender: Any?) { if !withTextEditor({ $0.copy(nil) }) { state.copySelected() } }
    @objc func cutSelected(_ sender: Any?) { if !withTextEditor({ $0.cut(nil) }) { state.cutSelected() } }
    @objc func pasteItems(_ sender: Any?) { if !withTextEditor({ $0.paste(nil) }) { state.paste() } }
    @objc func selectAll(_ sender: Any?) { if !withTextEditor({ $0.selectAll(nil) }) { state.selectAll() } }
    @objc func goBack(_ sender: Any?) { state.goBack() }
    @objc func goForward(_ sender: Any?) { state.goForward() }
    @objc func goUp(_ sender: Any?) { state.goUp() }
    @objc func setGrid(_ sender: Any?) { state.setViewMode(.grid) }
    @objc func setList(_ sender: Any?) { state.setViewMode(.list) }
    @objc func setColumns(_ sender: Any?) { state.setViewMode(.columns) }
    @objc func setGallery(_ sender: Any?) { state.setViewMode(.gallery) }
    @objc func toggleInspector(_ sender: Any?) { state.toggleInspector() }
    @objc func toggleHidden(_ sender: Any?) { state.setShowHiddenFiles(!state.showHiddenFiles) }
    @objc func toggleStatusBar(_ sender: Any?) { state.showStatusBar.toggle() }
    @objc func togglePathBar(_ sender: Any?) { state.showPathBar.toggle() }
    @objc func toggleMode(_ sender: Any?) { state.setMode(state.mode == .demo ? .live : .demo) }
    @objc func refresh(_ sender: Any?) { state.refresh() }
    @objc func openTerminal(_ sender: Any?) { state.openCurrentInTerminal() }
    @objc func openAppSupport(_ sender: Any?) { state.openAppSupportFolder() }

    @objc func sortByName(_ sender: Any?) { state.setSort(field: .name) }
    @objc func sortByDate(_ sender: Any?) { state.setSort(field: .dateModified) }
    @objc func sortBySize(_ sender: Any?) { state.setSort(field: .size) }
    @objc func sortByKind(_ sender: Any?) { state.setSort(field: .kind) }

    @objc func goLocation(_ sender: Any?) {
        guard let item = sender as? NSMenuItem, let raw = item.representedObject as? String,
              let location = SidebarLocation(rawValue: raw) else { return }
        state.selectLocation(location)
    }

    @objc func search(_ sender: Any?) {
        if state.isSearchActive { state.closeSearch() } else { state.beginSearch() }
    }

    @objc func deepSearch(_ sender: Any?) {
        state.setSearchScope(.deep)
        state.beginSearch()
    }
}

@MainActor
enum MainMenuBuilder {
    static func build() -> NSMenu {
        let main = NSMenu()
        let target = MenuTarget.shared

        func addMenu(_ title: String) -> NSMenu {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            item.submenu = menu
            main.addItem(item)
            return menu
        }

        @discardableResult func add(_ menu: NSMenu, _ title: String, _ action: Selector?, _ key: String = "",
                 _ mods: NSEvent.ModifierFlags = [.command], target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = key.isEmpty ? [] : mods
            item.target = action == nil ? nil : (target ?? MenuTarget.shared)
            menu.addItem(item)
            if action != nil { KeyboardBindings.register(item, key: key, flags: mods) }
            return item
        }

        // App menu
        let app = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = app
        main.addItem(appItem)
        app.addItem(withTitle: "About UltraFinder", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(withTitle: "Check for Updates…", action: #selector(MenuTarget.checkForUpdates(_:)), keyEquivalent: "").target = target
        app.addItem(.separator())
        app.addItem(withTitle: "Settings…", action: #selector(MenuTarget.openSettings(_:)), keyEquivalent: ",").target = target
        app.addItem(.separator())
        app.addItem(withTitle: "Hide UltraFinder", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit UltraFinder", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        // File
        let file = addMenu("File")
        add(file, "New Folder with Selection", #selector(MenuTarget.groupItems(_:)), "n", [.control,.command])
        add(file, "New Window", #selector(MenuTarget.newWindow(_:)), "n")
        add(file, "New Tab", #selector(MenuTarget.newTab(_:)), "t")
        add(file, "New Folder", #selector(MenuTarget.newFolder(_:)), "n", [.command, .shift])
        add(file, "Open", #selector(MenuTarget.openSelected(_:)), "o")
        add(file, "Customize Icon…", #selector(MenuTarget.customize(_:)), "i", [.command,.option])
        add(file, "Tags…", #selector(MenuTarget.editTags(_:)), "t", [.command,.option])
        add(file, "Quick Look", #selector(MenuTarget.quickLook(_:)), "y", [.command])
        add(file, "Go to Folder…", #selector(MenuTarget.goToFolder(_:)), "g", [.command, .shift])
        file.addItem(.separator())
        add(file, "Duplicate", #selector(MenuTarget.duplicateSelected(_:)), "d")
        add(file, "Compress", #selector(MenuTarget.compressSelected(_:)), "z", [.command, .control])
        file.addItem(.separator())
        add(file, "Move to Trash", #selector(MenuTarget.trashSelected(_:)), "\u{8}", [.command])
        file.addItem(.separator())
        let closeItem = add(file, "Close Window", #selector(NSWindow.performClose(_:)), "w")
        closeItem.target = nil

        // Edit
        let edit = addMenu("Edit")
        add(edit, "Undo", #selector(MenuTarget.undoFiles(_:)), "z")
        add(edit, "Redo", #selector(MenuTarget.redoFiles(_:)), "z", [.command,.shift])
        add(edit, "Copy", #selector(MenuTarget.copySelected(_:)), "c")
        add(edit, "Cut", #selector(MenuTarget.cutSelected(_:)), "x")
        add(edit, "Paste", #selector(MenuTarget.pasteItems(_:)), "v")
        add(edit, "Move Items Here", #selector(MenuTarget.moveHere(_:)), "v", [.option,.command])
        add(edit, "Select All", #selector(MenuTarget.selectAll(_:)), "a")
        edit.addItem(.separator())
        add(edit, "Find", #selector(MenuTarget.search(_:)), "f")
        add(edit, "Find in All Subfolders", #selector(MenuTarget.deepSearch(_:)), "f", [.command, .shift])

        // View
        let view = addMenu("View")
        add(view, "as Icons", #selector(MenuTarget.setGrid(_:)), "1")
        add(view, "as List", #selector(MenuTarget.setList(_:)), "2")
        add(view, "as Columns", #selector(MenuTarget.setColumns(_:)), "3")
        add(view, "as Gallery", #selector(MenuTarget.setGallery(_:)), "4")
        view.addItem(.separator())
        add(view, "Toggle Sidebar", #selector(MenuTarget.sidebar(_:)), "s", [.command,.control])
        add(view, "Show View Options", #selector(MenuTarget.options(_:)), "j")
        add(view, "Show Inspector", #selector(MenuTarget.toggleInspector(_:)), "i")
        add(view, "Show Hidden Files", #selector(MenuTarget.toggleHidden(_:)), ".", [.command, .shift])
        add(view, "Show Status Bar", #selector(MenuTarget.toggleStatusBar(_:)), "/", [.command, .shift])
        add(view, "Show Path Bar", #selector(MenuTarget.togglePathBar(_:)))
        view.addItem(.separator())
        let sort = NSMenuItem(title: "Sort By", action: nil, keyEquivalent: "")
        let sortMenu = NSMenu(title: "Sort By")
        sort.submenu = sortMenu
        view.addItem(sort)
        add(sortMenu, "Name", #selector(MenuTarget.sortByName(_:)))
        add(sortMenu, "Date Modified", #selector(MenuTarget.sortByDate(_:)))
        add(sortMenu, "Size", #selector(MenuTarget.sortBySize(_:)))
        add(sortMenu, "Kind", #selector(MenuTarget.sortByKind(_:)))
        view.addItem(.separator())
        add(view, "Refresh", #selector(MenuTarget.refresh(_:)), "r")

        // Go
        let go = addMenu("Go")
        add(go, "Disk Utility", #selector(MenuTarget.diskUtility(_:)))
        add(go, "Connected Devices in Finder", #selector(MenuTarget.devices(_:)))
        go.addItem(.separator())
        add(go, "Back", #selector(MenuTarget.goBack(_:)), "[")
        add(go, "Forward", #selector(MenuTarget.goForward(_:)), "]")
        add(go, "Enclosing Folder", #selector(MenuTarget.goUp(_:)), String(UnicodeScalar(NSUpArrowFunctionKey)!), [.command])
        go.addItem(.separator())
        for loc in SidebarLocation.allCases {
            let title = loc.title(mode: AppState.shared.mode, homeName: AppState.shared.homeDisplayName)
            let item = add(go, title, #selector(MenuTarget.goLocation(_:)), "")
            item.representedObject = loc.rawValue
        }

        // Workspace
        let workspace = addMenu("Workspace")
        add(workspace, "Toggle Demo / Live Mac", #selector(MenuTarget.toggleMode(_:)), "l", [.command, .shift])
        add(workspace, "Open in Terminal", #selector(MenuTarget.openTerminal(_:)), "t", [.command, .shift])
        workspace.addItem(.separator())
        add(workspace, "Open App Support Folder", #selector(MenuTarget.openAppSupport(_:)), "")

        // Window
        let window = addMenu("Window")
        add(window, "Merge All Windows", #selector(MenuTarget.mergeWindows(_:)))
        add(window, "New Desktop Window", #selector(MenuTarget.desktopWindow(_:)))
        add(window, "Pin or Unpin Window on Desktop", #selector(MenuTarget.desktopLevel(_:)))
        window.addItem(.separator())
        let minimizeItem = add(window, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
        minimizeItem.target = nil
        let zoomItem = add(window, "Zoom", #selector(NSWindow.performZoom(_:)), "")
        zoomItem.target = nil
        window.addItem(.separator())
        window.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window

        // Help
        let help = addMenu("Help")
        add(help, "Keyboard Shortcuts", #selector(MenuTarget.openShortcuts(_:)), "/")
        add(help, "UltraFinder Help", #selector(MenuTarget.openShortcuts(_:)))

        return main
    }
}

// MARK: - Keyboard handling (local monitor)

@MainActor
final class KeyHandler {
    static let shared = KeyHandler()
    private var monitor: Any?

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let consumed = MainActor.assumeIsolated { self.handle(event) }
            return consumed ? nil : event
        }
    }

    func handle(_ event: NSEvent) -> Bool {
        guard let state = (event.window as? UltraWindow)?.browser, event.window?.attachedSheet == nil else { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = KeyboardBindings.canonicalKey(for: event) ?? ""
        let keyCode = event.keyCode
        let editingText = ((event.window ?? NSApp.keyWindow)?.firstResponder is NSTextView)

        // Escape always closes the top-most overlay / sheet first.
        if keyCode == 53 {
            if state.quickLook != nil { state.quickLook = nil; return true }
            if state.activeSheet != nil { state.activeSheet = nil; return true }
            if state.showCommandPalette { state.showCommandPalette = false; return true }
            if !editingText {
                if state.isSearchActive { state.closeSearch(); return true }
                if !state.selection.isEmpty { state.clearSelection(); return true }
            }
            return false
        }

        // Quick Look is modal: arrows flip through items, Space closes. Handle
        // it before the text-editor guard so a search field that still has
        // focus cannot swallow Space/arrow keys while the preview is open.
        if state.quickLook != nil {
            switch keyCode {
            case 124: state.stepQuickLook(1); return true
            case 123: state.stepQuickLook(-1); return true
            case 49: state.quickLook = nil; return true
            default: return false
            }
        }

        // Let text editors handle their own keys (sheets, palette, search field).
        if editingText { return false }
        if state.inlineRenameID != nil { return false }
        if state.activeSheet != nil { return false }
        if state.showCommandPalette { return false }

        // Cmd-W closes the active tab when there are several tabs, regardless
        // of whether the "Close Window" menu shortcut was customized.
        if flags == .command && key == "w", state.tabs.count > 1, let id = state.activeTabID {
            state.closeTab(id)
            return true
        }

        if let handled = KeyboardBindings.route(event) { return handled }

        // Plain keys
        if flags.isEmpty {
            switch keyCode {
            case 49: // Space
                if let item = state.selectedItems.first {
                    state.quickLook = QuickLookPayload(item: item)
                } else {
                    state.showToast("Select an item to preview with Quick Look.", symbol: "eye")
                }
                return true
            case 36, 76: // Return / Enter
                if state.mode == .live && state.selectedItems.count > 1 {
                    state.batchRename = state.selectedItems.compactMap(\.url)
                    return true
                }
                if state.selectedItems.count == 1, let item = state.selectedItems.first, !state.currentLocation.isVirtual {
                    if state.mode == .live { state.inlineRenameID = item.id }
                    else { state.activeSheet = .rename(item) }
                    return true
                }
                return false
            case 123, 124:
                if state.viewMode == .list, let current = state.primarySelectedItem, current.isFolder,
                   (state.expanded[current.id] != nil) == (keyCode == 123), !state.isSearchActive {
                    state.expand(current)
                } else { state.moveSelection(keyCode == 123 ? .left : .right) }
                return true
            case 125: state.moveSelection(.down); return true
            case 126: state.moveSelection(.up); return true
            default:
                if key.first?.isLetter == true || key.first?.isNumber == true { state.selectByTyping(key); return true }
                return false
            }
        }

        // Command + Shift combos
        if flags == [.command, .shift] {
            switch key {
            case "z": state.redoFileAction(); return true
            case "n": state.beginNewFolder(); return true
            case "f": state.setSearchScope(.deep); state.beginSearch(); return true
            case "g": state.activeSheet = .goToFolder; return true
            case "l": state.setMode(state.mode == .demo ? .live : .demo); return true
            case "t": state.openCurrentInTerminal(); return true
            case ".": state.setShowHiddenFiles(!state.showHiddenFiles); return true
            case "/": state.showStatusBar.toggle(); return true
            default: return false
            }
        }
        if keyCode == 48 && (flags == [.control] || flags == [.control,.shift]) {
            state.moveTab(flags.contains(.shift) ? -1 : 1)
            return true
        }
        if flags == [.command, .option] {
            if keyCode == 34 { MenuTarget.shared.customize(nil); return true }
            if keyCode == 17 { MenuTarget.shared.editTags(nil); return true }
            if keyCode == 9 { state.paste(move:true); return true }
            if key == "c" {
                if let item = state.selectedItems.first { state.copyPath(of: item) }
                return true
            }
            return false
        }
        if flags == [.command, .control] {
            if key == "s" { state.showSidebar.toggle(); return true }
            if key == "n" { state.groupSelection(); return true }
            if key == "z" { state.compressSelected(); return true }
            return false
        }

        // Command combos
        if flags == .command {
            switch keyCode {
            case 126: state.goUp(); return true
            case 125: state.openSelected(); return true
            case 51, 117: state.trashSelected(); return true
            default: break
            }
            switch key {
            case "z": state.undoFileAction(); return true
            case "n": AppDelegate.shared.newWindow(); return true
            case "t": state.newTab(); return true
            case "w":
                if state.tabs.count > 1, let id = state.activeTabID { state.closeTab(id); return true }
                return false
            case "f": state.beginSearch(); return true
            case "k": state.showCommandPalette.toggle(); return true
            case "j": state.showViewOptions = true; return true
            case "i": state.toggleInspector(); return true
            case "o": state.openSelected(); return true
            case "d": state.duplicateSelected(); return true
            case "c": state.copySelected(); return true
            case "x": state.cutSelected(); return true
            case "v": state.paste(); return true
            case "a": state.selectAll(); return true
            case "r": state.refresh(); return true
            case "1": state.setViewMode(.grid); return true
            case "2": state.setViewMode(.list); return true
            case "3": state.setViewMode(.columns); return true
            case "4": state.setViewMode(.gallery); return true
            case "[": state.goBack(); return true
            case "]": state.goForward(); return true
            case ",": state.activeSheet = .settings; return true
            case "/": state.activeSheet = .shortcuts; return true
            default: return false
            }
        }
        return false
    }
}
