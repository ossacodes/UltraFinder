import SwiftUI
import AppKit

// MARK: - Command Palette

struct PaletteCommand: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    let shortcut: String
    let category: String
    let action: () -> Void
}

struct CommandPaletteOverlay: View {
    @EnvironmentObject private var state: AppState
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    private var commands: [PaletteCommand] {
        let s = state
        var out: [PaletteCommand] = []

        // Navigate
        for loc in SidebarLocation.allCases {
            let title = loc.title(mode: s.mode, homeName: s.homeDisplayName)
            out.append(PaletteCommand(id: "go-\(loc.rawValue)", title: "Go to \(title)", subtitle: "Sidebar location",
                                      symbol: "arrow.right.circle", shortcut: "", category: "Navigate") {
                s.selectLocation(loc)
            })
        }
        out.append(PaletteCommand(id: "go-back", title: "Go Back", subtitle: "Previous folder", symbol: "chevron.left",
                                  shortcut: "⌘[", category: "Navigate") { s.goBack() })
        out.append(PaletteCommand(id: "go-forward", title: "Go Forward", subtitle: "Next folder", symbol: "chevron.right",
                                  shortcut: "⌘]", category: "Navigate") { s.goForward() })
        out.append(PaletteCommand(id: "go-up", title: "Enclosing Folder", subtitle: "Go to parent folder", symbol: "arrow.up",
                                  shortcut: "⌘↑", category: "Navigate") { s.goUp() })
        out.append(PaletteCommand(id: "go-to-folder", title: "Go to Folder…", subtitle: "Jump to any path", symbol: "arrow.right.to.line",
                                  shortcut: "⇧⌘G", category: "Navigate") { s.activeSheet = .goToFolder })

        // View
        let viewSymbols = ["grid": "square.grid.2x2", "list": "list.bullet", "columns": "rectangle.split.3x1", "gallery": "photo.on.rectangle"]
        for (i, mode) in ViewMode.allCases.enumerated() {
            out.append(PaletteCommand(id: "view-\(mode.rawValue)", title: "Use \(mode.title) View", subtitle: "Change the window view",
                                      symbol: viewSymbols[mode.rawValue] ?? "square.grid.2x2", shortcut: "⌘\(i + 1)", category: "View") {
                s.setViewMode(mode)
            })
        }
        out.append(PaletteCommand(id: "toggle-inspector", title: s.showInspector ? "Hide Inspector" : "Show Inspector",
                                  subtitle: "File details, tags and checksum", symbol: "sidebar.right", shortcut: "⌘I", category: "View") {
            s.toggleInspector()
        })
        out.append(PaletteCommand(id: "toggle-hidden", title: s.showHiddenFiles ? "Hide Hidden Files" : "Show Hidden Files",
                                  subtitle: "Dotfiles and hidden items", symbol: s.showHiddenFiles ? "eye.slash" : "eye",
                                  shortcut: "⇧⌘.", category: "View") {
            s.setShowHiddenFiles(!s.showHiddenFiles)
        })
        out.append(PaletteCommand(id: "toggle-statusbar", title: s.showStatusBar ? "Hide Status Bar" : "Show Status Bar",
                                  subtitle: "Breadcrumbs and item summary", symbol: "rectangle.bottomthird.inset.filled",
                                  shortcut: "", category: "View") {
            s.showStatusBar.toggle()
        })
        for field in SortField.allCases {
            out.append(PaletteCommand(id: "sort-\(field.rawValue)", title: "Sort by \(field.title)",
                                      subtitle: "Currently \(s.sortField == field ? (s.sortAscending ? "ascending" : "descending") : "unsorted")",
                                      symbol: field.symbol, shortcut: "", category: "View") {
                s.setSort(field: field)
            })
        }
        out.append(PaletteCommand(id: "sort-reverse", title: "Reverse Sort Order", subtitle: s.sortAscending ? "Switch to descending" : "Switch to ascending",
                                  symbol: s.sortAscending ? "arrow.down" : "arrow.up", shortcut: "", category: "View") {
            s.toggleSortDirection()
        })

        // File
        out.append(PaletteCommand(id: "new-folder", title: "New Folder", subtitle: "Create a folder here", symbol: "folder.badge.plus",
                                  shortcut: "⇧⌘N", category: "File") {
            if s.currentLocation.isVirtual {
                s.showToast("Folders can’t be created here.", symbol: "info.circle.fill")
            } else { s.activeSheet = .newFolder }
        })
        out.append(PaletteCommand(id: "quick-look", title: "Quick Look Selection", subtitle: "Preview the selected item", symbol: "eye",
                                  shortcut: "Space", category: "File") { s.showQuickLookForSelection() })
        if let item = s.selectedItems.first {
            out.append(PaletteCommand(id: "rename", title: "Rename “\(item.name)”…", subtitle: "Change the item’s name", symbol: "pencil",
                                      shortcut: "↩", category: "File") { s.activeSheet = .rename(item) })
        }
        out.append(PaletteCommand(id: "duplicate", title: "Duplicate Selection", subtitle: "Make a copy next to the original", symbol: "plus.square.on.square",
                                  shortcut: "⌘D", category: "File") { s.duplicateSelected() })
        out.append(PaletteCommand(id: "compress", title: "Compress Selection", subtitle: "Create a .zip archive", symbol: "archivebox",
                                  shortcut: "", category: "File") { s.compressSelected() })
        out.append(PaletteCommand(id: "copy", title: "Copy Selection", subtitle: "Copy items to the clipboard", symbol: "doc.on.doc",
                                  shortcut: "⌘C", category: "File") { s.copySelected() })
        out.append(PaletteCommand(id: "cut", title: "Cut Selection", subtitle: "Move items on paste", symbol: "scissors",
                                  shortcut: "⌘X", category: "File") { s.cutSelected() })
        out.append(PaletteCommand(id: "paste", title: "Paste Items", subtitle: "Paste into this folder", symbol: "doc.on.clipboard",
                                  shortcut: "⌘V", category: "File") { s.paste() })
        out.append(PaletteCommand(id: "copy-path", title: "Copy Path", subtitle: "Copy the selected item’s path", symbol: "link",
                                  shortcut: "⌥⌘C", category: "File") {
            if let item = s.selectedItems.first { s.copyPath(of: item) }
            else { s.showToast("Select an item first.", symbol: "info.circle.fill") }
        })
        out.append(PaletteCommand(id: "trash", title: "Move Selection to Trash", subtitle: "Reversible from the toast", symbol: "trash",
                                  shortcut: "⌘⌫", category: "File") { s.trashSelected() })
        if s.mode == .live {
            out.append(PaletteCommand(id: "trash-action", title: "Open in Terminal", subtitle: "Open the current folder in Terminal", symbol: "terminal",
                                      shortcut: "⇧⌘T", category: "File") { s.openCurrentInTerminal() })
        }

        // Workspace
        out.append(PaletteCommand(id: "mode-switch", title: s.mode == .demo ? "Switch to Live Mac" : "Switch to Demo Library",
                                  subtitle: s.mode == .demo ? "Browse your real files" : "Browse the curated reference library",
                                  symbol: s.mode == .demo ? "internaldrive.fill" : "sparkles", shortcut: "⇧⌘L", category: "Workspace") {
            s.setMode(s.mode == .demo ? .live : .demo)
        })
        out.append(PaletteCommand(id: "refresh", title: "Refresh Folder", subtitle: "Reload the current location", symbol: "arrow.clockwise",
                                  shortcut: "⌘R", category: "Workspace") { s.refresh() })

        // App
        out.append(PaletteCommand(id: "settings", title: "Settings…", subtitle: "Appearance, browsing and workspace options", symbol: "gearshape",
                                  shortcut: "⌘,", category: "App") { s.activeSheet = .settings })
        out.append(PaletteCommand(id: "shortcuts", title: "Keyboard Shortcuts", subtitle: "See every shortcut", symbol: "keyboard",
                                  shortcut: "⌘/", category: "App") { s.activeSheet = .shortcuts })
        out.append(PaletteCommand(id: "app-support", title: "Open App Support Folder", subtitle: "Application Support/UltraFinder", symbol: "folder",
                                  shortcut: "", category: "App") { s.openAppSupportFolder() })
        out.append(PaletteCommand(id: "check-updates", title: "Check for Updates…", subtitle: "Check GitHub releases for a newer UltraFinder", symbol: "arrow.down.circle",
                                  shortcut: "", category: "App") { MenuTarget.shared.checkForUpdates(nil) })
        return out
    }

    private var filtered: [PaletteCommand] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return commands }
        let tokens = q.split(separator: " ").map(String.init)
        return commands.filter { cmd in
            let hay = "\(cmd.title) \(cmd.subtitle) \(cmd.category) \(cmd.shortcut)".lowercased()
            return tokens.allSatisfy { hay.contains($0) }
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.36)
                .contentShape(Rectangle())
                .onTapGesture { state.showCommandPalette = false }

            VStack(spacing: 0) {
                // Search row
                HStack(spacing: 11) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Color.white.opacity(0.55))
                    TextField("Type a command — navigate, switch views, manage files…", text: $query)
                        .textFieldStyle(.plain)
                        .font(Theme.font(16, .regular))
                        .foregroundColor(.white)
                        .focused($focused)
                        .onSubmit { runSelected() }
                        .onChange(of: query) { _, _ in index = 0 }
                        .onKeyPress(.downArrow) { move(1); return .handled }
                        .onKeyPress(.upArrow) { move(-1); return .handled }
                        .onKeyPress(.escape) { state.showCommandPalette = false; return .handled }
                    KeyCap("esc")
                }
                .padding(.horizontal, 18)
                .frame(height: 56)

                Rectangle().fill(Color.white.opacity(0.09)).frame(height: 1)

                if filtered.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 24, weight: .light))
                            .foregroundColor(Color.white.opacity(0.3))
                        Text("No commands match “\(query)”")
                            .font(Theme.font(13.5, .regular))
                            .foregroundColor(Color.white.opacity(0.5))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 180)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 2) {
                                let list = filtered
                                ForEach(Array(list.enumerated()), id: \.element.id) { i, cmd in
                                    if i == 0 || list[i - 1].category != cmd.category {
                                        Text(cmd.category)
                                            .font(Theme.font(10.5, .bold))
                                            .textCase(.uppercase)
                                            .kerning(0.8)
                                            .foregroundColor(Color.white.opacity(0.36))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 14)
                                            .padding(.top, i == 0 ? 8 : 12)
                                            .padding(.bottom, 3)
                                    }
                                    commandRow(cmd, selected: i == index)
                                        .id(cmd.id)
                                        .onTapGesture { run(cmd) }
                                        .onHover { inside in if inside { index = i } }
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.bottom, 8)
                        }
                        .frame(maxHeight: 420)
                        .onChange(of: index) { _, newValue in
                            let list = filtered
                            if newValue >= 0 && newValue < list.count {
                                withAnimation(.easeOut(duration: 0.12)) {
                                    proxy.scrollTo(list[newValue].id, anchor: .center)
                                }
                            }
                        }
                    }
                }

                Rectangle().fill(Color.white.opacity(0.09)).frame(height: 1)
                HStack(spacing: 14) {
                    hint("↑", "↓", "Navigate")
                    hint("⏎", "", "Run command")
                    hint("esc", "", "Close")
                    Spacer()
                    Text("\(filtered.count) commands")
                        .font(Theme.font(11, .regular))
                        .foregroundColor(Color.white.opacity(0.34))
                }
                .padding(.horizontal, 16)
                .frame(height: 38)
            }
            .frame(width: 640)
            .background(
                ZStack {
                    VisualEffectView(material: .hudWindow, blending: .withinWindow, state: .active)
                    Color(r: 27, g: 28, b: 32).opacity(0.90)
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.07), Color.black.opacity(0.25)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1.1
                    )
            )
            .shadow(color: Color.black.opacity(0.55), radius: 44, x: 0, y: 24)
            .offset(y: 96)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
        }
    }

    private func commandRow(_ cmd: PaletteCommand, selected: Bool) -> some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.32) : Color.white.opacity(0.06))
                Image(systemName: cmd.symbol)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(selected ? .white : Color.white.opacity(0.68))
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(cmd.title)
                    .font(Theme.font(13.5, .medium))
                    .foregroundColor(.white.opacity(selected ? 0.98 : 0.88))
                    .lineLimit(1)
                Text(cmd.subtitle)
                    .font(Theme.font(11.5, .regular))
                    .foregroundColor(Color.white.opacity(selected ? 0.60 : 0.38))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if !cmd.shortcut.isEmpty {
                KeyCap(cmd.shortcut)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(selected ? Color.white.opacity(0.095) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(selected ? Theme.accent.opacity(0.55) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
    }

    private func hint(_ key1: String, _ key2: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            KeyCap(key1)
            if !key2.isEmpty { KeyCap(key2) }
            Text(label)
                .font(Theme.font(11, .regular))
                .foregroundColor(Color.white.opacity(0.42))
        }
    }

    private func move(_ delta: Int) {
        let count = filtered.count
        guard count > 0 else { return }
        index = (index + delta + count) % count
    }

    private func runSelected() {
        let list = filtered
        guard index >= 0, index < list.count else { return }
        run(list[index])
    }

    private func run(_ cmd: PaletteCommand) {
        state.showCommandPalette = false
        DispatchQueue.main.async {
            cmd.action()
        }
    }
}

struct KeyCap: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .foregroundColor(Color.white.opacity(0.62))
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 20)
            .background(RoundedRectangle(cornerRadius: 5.5, style: .continuous).fill(Color.white.opacity(0.085)))
            .overlay(RoundedRectangle(cornerRadius: 5.5, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
    }
}

// MARK: - Sheets

struct SheetOverlay: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        GeometryReader { geo in
            let contentHeight = max(160, geo.size.height - 252)
            ZStack {
                Color.black.opacity(0.42)
                    .contentShape(Rectangle())
                    .onTapGesture { state.activeSheet = nil }

                Group {
                    switch state.activeSheet {
                    case .rename(let item):
                        RenameSheet(item: item)
                    case .newFolder:
                        NewFolderSheet()
                    case .goToFolder:
                        GoToFolderSheet()
                    case .settings:
                        SettingsSheet(maxContentHeight: contentHeight)
                    case .shortcuts:
                        ShortcutsSheet(maxContentHeight: contentHeight)
                    case .keyboardCustomization:
                        KeyboardCustomization()
                    case nil:
                        EmptyView()
                    }
                }
                .transition(.scale(scale: 0.95).combined(with: .opacity))
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

struct SheetCard<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var icon: String? = nil
    var width: CGFloat = 440
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                if let icon {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent.opacity(0.26))
                        Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundColor(.white.opacity(0.92))
                    }
                    .frame(width: 32, height: 32)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Theme.font(17, .semibold))
                        .foregroundColor(.white.opacity(0.96))
                    if let subtitle {
                        Text(subtitle)
                            .font(Theme.font(12.5, .regular))
                            .foregroundColor(Color.white.opacity(0.50))
                    }
                }
                Spacer(minLength: 0)
            }
            content()
        }
        .padding(22)
        .frame(width: width, alignment: .leading)
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blending: .withinWindow, state: .active)
                Color(r: 28, g: 29, b: 33).opacity(0.90)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.07), Color.black.opacity(0.28)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.1
                )
        )
        .shadow(color: Color.black.opacity(0.55), radius: 46, x: 0, y: 24)
    }
}

struct SheetTextField: View {
    let placeholder: String
    @Binding var text: String
    var onSubmit: () -> Void
    @FocusState.Binding var focused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(Theme.font(15, .regular))
            .foregroundColor(.white)
            .focused($focused)
            .onSubmit { onSubmit() }
            .padding(.horizontal, 13)
            .frame(height: 42)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.black.opacity(0.34)))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(focused ? Theme.accent.opacity(0.9) : Color.white.opacity(0.16), lineWidth: focused ? 1.5 : 1)
            )
    }
}

struct SheetButton: View {
    let title: String
    var prominent: Bool = false
    var tint: Color? = nil
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.font(13.5, .semibold))
                .foregroundColor(.white.opacity(disabled ? 0.35 : (prominent || tint != nil ? 0.98 : 0.82)))
                .padding(.horizontal, 18)
                .frame(height: 36)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(prominent ? Theme.accent.opacity(0.90) : (tint ?? Color.white).opacity(tint != nil ? 0.22 : 0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(prominent ? 0.18 : 0.12), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

struct RenameSheet: View {
    @EnvironmentObject private var state: AppState
    let item: FileItem
    @State private var name: String
    @State private var errorText: String?
    @FocusState private var focused: Bool

    init(item: FileItem) {
        self.item = item
        _name = State(initialValue: item.name)
    }

    var body: some View {
        SheetCard(title: "Rename Item", subtitle: "Enter a new name for “\(item.name)”", icon: "pencil", width: 450) {
            VStack(alignment: .leading, spacing: 10) {
                SheetTextField(placeholder: "Name", text: $name, onSubmit: commit, focused: $focused)
                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.font(12, .regular))
                        .foregroundColor(Color(r: 255, g: 140, b: 130))
                }
                HStack(spacing: 10) {
                    Spacer()
                    SheetButton(title: "Cancel") { state.activeSheet = nil }
                    SheetButton(title: "Rename", prominent: true, disabled: name.trimmingCharacters(in: .whitespaces).isEmpty) { commit() }
                }
                .padding(.top, 4)
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                focused = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                }
            }
        }
    }

    private func commit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard FileSystemService.isValidName(trimmed) else {
            errorText = "That name can’t be used. Try a different one."
            return
        }
        if trimmed != item.name {
            if state.items.contains(where: { $0.id != item.id && $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) {
                errorText = "An item named “\(trimmed)” already exists here."
                return
            }
            state.commitRename(item: item, to: trimmed)
        }
        state.activeSheet = nil
    }
}

struct NewFolderSheet: View {
    @EnvironmentObject private var state: AppState
    @State private var name = "New Folder"
    @State private var errorText: String?
    @FocusState private var focused: Bool

    var body: some View {
        SheetCard(title: "New Folder", subtitle: "Create a folder in “\(state.displayTitle)”", icon: "folder.badge.plus", width: 450) {
            VStack(alignment: .leading, spacing: 10) {
                SheetTextField(placeholder: "Folder name", text: $name, onSubmit: commit, focused: $focused)
                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.font(12, .regular))
                        .foregroundColor(Color(r: 255, g: 140, b: 130))
                }
                HStack(spacing: 10) {
                    Spacer()
                    SheetButton(title: "Cancel") { state.activeSheet = nil }
                    SheetButton(title: "Create Folder", prominent: true, disabled: state.newFolderValidationError(for: name) != nil) { commit() }
                }
                .padding(.top, 4)
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                focused = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                }
            }
        }
    }

    private func commit() {
        if let err = state.newFolderValidationError(for: name) {
            errorText = err
            return
        }
        if state.createFolder(named: name) {
            state.activeSheet = nil
        } else {
            errorText = "The folder couldn’t be created."
        }
    }
}

struct GoToFolderSheet: View {
    @EnvironmentObject private var state: AppState
    @State private var path = ""
    @State private var errorText: String?
    @FocusState private var focused: Bool

    private var suggestions: [String] {
        if state.mode == .demo {
            var base: [String] = ["~/Downloads", "~/Documents", "~/Desktop", "~/Applications"]
            if let root = state.demoRoots[state.currentLocation], !state.currentLocation.isVirtual {
                let prefix = "~/" + state.currentLocation.title(mode: .demo, homeName: state.homeDisplayName)
                for child in root.children where child.isDirectory {
                    base.append(prefix + "/" + child.name)
                }
            }
            return Array(base.prefix(8))
        }
        var base = [state.homeURL.path, state.homeURL.appendingPathComponent("Downloads").path,
                    state.homeURL.appendingPathComponent("Documents").path, "/Applications", "/tmp"]
        if let current = state.liveURL { base.insert(current.path, at: 0) }
        return Array(base.prefix(6))
    }

    var body: some View {
        SheetCard(title: "Go to Folder", subtitle: state.mode == .demo ? "Jump to a Demo Library location, e.g. ~/Downloads/PulseBoard" : "Enter an absolute path or one starting with ~",
                  icon: "arrow.right.to.line", width: 540) {
            VStack(alignment: .leading, spacing: 10) {
                SheetTextField(placeholder: state.mode == .demo ? "~/Downloads/geist-font" : "~/Documents/Projects", text: $path, onSubmit: submit, focused: $focused)
                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.font(12, .regular))
                        .foregroundColor(Color(r: 255, g: 140, b: 130))
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Suggestions")
                        .font(Theme.font(10.5, .semibold))
                        .textCase(.uppercase)
                        .kerning(0.7)
                        .foregroundColor(Color.white.opacity(0.36))
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button {
                            path = suggestion
                            submit()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "folder.fill").font(.system(size: 12)).foregroundColor(Theme.accent.opacity(0.9))
                                Text(suggestion.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                    .font(.system(size: 12.5, weight: .regular, design: .monospaced))
                                    .foregroundColor(Color.white.opacity(0.78))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Image(systemName: "arrow.turn.down.left").font(.system(size: 10, weight: .semibold)).foregroundColor(Color.white.opacity(0.25))
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.045)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
                HStack(spacing: 10) {
                    Spacer()
                    SheetButton(title: "Cancel") { state.activeSheet = nil }
                    SheetButton(title: "Go", prominent: true, disabled: path.trimmingCharacters(in: .whitespaces).isEmpty) { submit() }
                }
                .padding(.top, 2)
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { focused = true }
        }
    }

    private func submit() {
        if state.goToPath(path) {
            state.activeSheet = nil
        } else {
            errorText = state.mode == .demo ? "That location doesn’t exist in the Demo Library." : "That folder doesn’t exist or can’t be opened."
        }
    }
}

// MARK: - Settings

struct GlassToggle: View {
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(isOn ? Theme.accent.opacity(0.95) : Color.white.opacity(0.13))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                Circle()
                    .fill(Color.white)
                    .frame(width: 22, height: 22)
                    .shadow(color: Color.black.opacity(0.28), radius: 3, y: 1.5)
                    .padding(3)
            }
            .frame(width: 50, height: 28)
            .animation(.spring(response: 0.26, dampingFraction: 0.82), value: isOn)
        }
        .buttonStyle(.plain)
    }
}

struct GlassSegmentedOption: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.font(12.5, .semibold))
                .foregroundColor(selected ? .white : Color.white.opacity(0.55))
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(selected ? Color.white.opacity(0.16) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(selected ? Color.white.opacity(0.22) : Color.clear, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SettingsSheet: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var updater = UpdaterController.shared
    @AppStorage("uf.springLoading") private var springLoading = true
    @AppStorage("uf.springDelay") private var springDelay = 0.8
    @AppStorage("uf.startupFolder") private var startupFolder = ""
    var maxContentHeight: CGFloat = 480

    var body: some View {
        SheetCard(title: "Settings", subtitle: "Personalise UltraFinder", icon: "gearshape.fill", width: 580) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    // Appearance
                    settingsBlock("Appearance") {
                        themePreview
                    }

                    // Data source
                    settingsBlock("Library Source") {
                        VStack(spacing: 8) {
                            HStack(spacing: 6) {
                                ForEach(DataMode.allCases) { mode in
                                    GlassSegmentedOption(title: mode == .demo ? "Demo Library" : "Live Mac",
                                                         selected: state.mode == mode) { state.setMode(mode) }
                                }
                            }
                            .padding(4)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.30)))
                            Text(state.mode == .demo
                                 ? "Demo Library mirrors the reference composition with a full, mutable sample workspace."
                                 : "Live Mac browses your real home folder and disks. File actions here affect real files.")
                                .font(Theme.font(11.5, .regular))
                                .foregroundColor(Color.white.opacity(0.42))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    // Browsing
                    settingsBlock("Browsing") {
                        VStack(spacing: 10) {
                            toggleRow("Show hidden files", subtitle: "Display dotfiles such as .zshrc and .git", isOn: state.showHiddenFiles) {
                                state.setShowHiddenFiles(!state.showHiddenFiles)
                            }
                            Divider().overlay(Color.white.opacity(0.08))
                            toggleRow("Show item counts under folders", subtitle: "Blue “6 Items” captions in Icon view", isOn: state.showCounts) {
                                state.setShowCounts(!state.showCounts)
                            }
                            Divider().overlay(Color.white.opacity(0.08))
                            toggleRow("Show status bar", subtitle: "Breadcrumbs, item totals and available disk space", isOn: state.showStatusBar) {
                                state.showStatusBar.toggle()
                            }
                            Toggle("Show path bar", isOn: $state.showPathBar)
                            Toggle("Show all filename extensions", isOn: $state.showExtensions)
                            Toggle("Warn before changing a filename extension", isOn: $state.warnOnExtensionChange)
                            Toggle("Open folders while dragging", isOn: $springLoading)
                            if springLoading {
                                HStack {
                                    Text("Drag delay")
                                    Slider(value: $springDelay, in: 0.3...3, step: 0.1)
                                    Text(String(format: "%.1f s", springDelay)).monospacedDigit()
                                }.font(.caption)
                            }
                            Divider().overlay(Color.white.opacity(0.08))
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Default view").font(Theme.font(13, .medium)).foregroundColor(.white.opacity(0.88))
                                    Text("How folders open").font(Theme.font(11.5, .regular)).foregroundColor(Color.white.opacity(0.40))
                                }
                                Spacer()
                                HStack(spacing: 4) {
                                    ForEach(ViewMode.allCases) { mode in
                                        Button {
                                            state.setViewMode(mode)
                                        } label: {
                                            Image(systemName: mode.symbol)
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .foregroundColor(state.viewMode == mode ? .white : Color.white.opacity(0.46))
                                                .frame(width: 34, height: 28)
                                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                    .fill(state.viewMode == mode ? Theme.accent.opacity(0.82) : Color.white.opacity(0.05)))
                                        }
                                        .buttonStyle(.plain)
                                        .help(mode.title)
                                    }
                                }
                            }
                            Divider().overlay(Color.white.opacity(0.08))
                            Toggle("Restore windows on launch", isOn: Binding(
                                get: { UserDefaults.standard.bool(forKey: "uf.restoreWindows") },
                                set: { UserDefaults.standard.set($0, forKey: "uf.restoreWindows"); state.objectWillChange.send() }
                            ))
                            Toggle("Remove tracked Trash items after 30 days", isOn: Binding(
                                get: { UserDefaults.standard.bool(forKey: "uf.autoTrash") },
                                set: { UserDefaults.standard.set($0, forKey: "uf.autoTrash"); state.objectWillChange.send() }
                            ))
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("New window folder").font(.headline)
                                    Text(startupFolder.isEmpty ? "Home" : startupFolder)
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Button("Choose…") {
                                    let panel = NSOpenPanel()
                                    panel.canChooseDirectories = true
                                    panel.canChooseFiles = false
                                    if panel.runModal() == .OK, let url = panel.url {
                                        startupFolder = url.path
                                    }
                                }
                                Button("Reset") { startupFolder = "" }
                            }
                            toggleRow("Inspector panel", subtitle: "Metadata, tags and SHA-256 checksum sidebar", isOn: state.showInspector) {
                                state.toggleInspector()
                            }
                        }
                    }

                    // Updates
                    settingsBlock("Software Update") {
                        VStack(alignment: .leading, spacing: 10) {
                            toggleRow("Automatically check for updates", subtitle: "New versions are downloaded from GitHub releases", isOn: updater.automaticallyChecksForUpdates) {
                                updater.automaticallyChecksForUpdates.toggle()
                            }
                            Divider().overlay(Color.white.opacity(0.08))
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Installed version").font(Theme.font(13, .medium)).foregroundColor(.white.opacity(0.88))
                                    Text(updater.currentVersionString).font(Theme.font(11.5, .regular)).foregroundColor(Color.white.opacity(0.40))
                                }
                                Spacer()
                                SheetButton(title: "Check for Updates…") { MenuTarget.shared.checkForUpdates(nil) }
                                    .disabled(!updater.canCheckForUpdates && updater.isAvailable)
                            }
                        }
                    }

                    // About
                    settingsBlock("About") {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(LinearGradient(colors: [Color(r: 96, g: 150, b: 255), Color(r: 48, g: 82, b: 220)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                FolderIconView(width: 36, height: 30)
                            }
                            .frame(width: 46, height: 46)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("UltraFinder 1.0").font(Theme.font(14, .semibold)).foregroundColor(.white.opacity(0.94))
                                Text("Native SwiftUI + AppKit file explorer · \(state.mode == .demo ? "Demo Library" : "Live Mac") active")
                                    .font(Theme.font(11.5, .regular)).foregroundColor(Color.white.opacity(0.44))
                            }
                            Spacer()
                            SheetButton(title: "App Support") { state.openAppSupportFolder() }
                        }
                    }
                }
                .padding(.bottom, 4)
            }
            .frame(maxHeight: maxContentHeight)

            HStack {
                SheetButton(title: "Keyboard Shortcuts") { state.activeSheet = .shortcuts }
                Spacer()
                SheetButton(title: "Done", prominent: true) { state.activeSheet = nil }
            }
        }
    }

    /// Show the same tints over a sample backdrop inside the settings card.
    private var themePreview: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    SidebarGlassBackground()
                        .frame(width: 64)
                    MainGlassBackground()
                }
                HStack(spacing: 0) {
                    roundedBar(width: 58, height: 14, opacity: 0.16)
                        .padding(.leading, 12)
                    roundedBar(width: 72, height: 14, opacity: 0.10)
                }
            }
            .frame(width: 196, height: 74)
            .background(LinearGradient(colors: [Color(hex: 0x555963), Color(hex: 0x282822)],
                                       startPoint: .topTrailing, endPoint: .bottomLeading))
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Theme.accent)
                    Text("Smoked Glass · Dark")
                        .font(Theme.font(13.5, .semibold))
                        .foregroundColor(.white.opacity(0.92))
                }
                Text("The glass picks up the colors behind the window. Reduce Transparency in macOS switches to a solid background.")
                    .font(Theme.font(11.5, .regular))
                    .foregroundColor(Color.white.opacity(0.46))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
    }

    private func roundedBar(width: CGFloat, height: CGFloat, opacity: Double) -> some View {
        RoundedRectangle(cornerRadius: height / 2, style: .continuous)
            .fill(Color.white.opacity(opacity))
            .frame(width: width, height: height)
    }

    private func settingsBlock<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(Theme.font(11, .bold))
                .textCase(.uppercase)
                .kerning(0.8)
                .foregroundColor(Color.white.opacity(0.40))
            content()
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
        }
    }

    private func toggleRow(_ title: String, subtitle: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.font(13, .medium)).foregroundColor(.white.opacity(0.88))
                Text(subtitle).font(Theme.font(11.5, .regular)).foregroundColor(Color.white.opacity(0.40))
            }
            Spacer()
            GlassToggle(isOn: isOn, action: action)
                .accessibilityLabel(Text(title))
                .accessibilityValue(Text(isOn ? "On" : "Off"))
        }
    }
}

// MARK: - Shortcuts sheet

struct ShortcutsSheet: View {
    @EnvironmentObject private var state: AppState
    var maxContentHeight: CGFloat = 500

    private let groups: [(String, [(String, String)])] = [
        ("Navigation", [("Back / Forward", "⌘[  /  ⌘]"), ("Enclosing folder", "⌘↑"), ("Go to Folder…", "⇧⌘G"),
                        ("Open selection", "⌘O or double-click"), ("Move selection", "Arrow keys"), ("Select all", "⌘A")]),
        ("Search & Views", [("Search this folder", "⌘F"), ("Search all subfolders", "⇧⌘F"), ("Command palette", "⌘K"),
                            ("Icons / List / Columns / Gallery", "⌘1 – ⌘4"), ("Inspector", "⌘I"), ("Show hidden files", "⇧⌘."),
                            ("Quick Look", "Space"), ("Refresh", "⌘R")]),
        ("Files", [("New folder", "⇧⌘N"), ("Rename", "↩"), ("Duplicate", "⌘D"), ("Copy / Cut / Paste", "⌘C / ⌘X / ⌘V"),
                   ("Copy path", "⌥⌘C"), ("Move to Trash", "⌘⌫"), ("Compress", "⌃⌘Z")]),
        ("Workspace", [("Toggle Demo / Live Mac", "⇧⌘L"), ("Open in Terminal", "⇧⌘T"), ("Settings", "⌘,"),
                       ("Keyboard shortcuts", "⌘/"), ("Close overlay / clear", "Esc")])
    ]

    var body: some View {
        SheetCard(title: "Keyboard Shortcuts", subtitle: "Defaults and customization", icon: "keyboard", width: 640) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    Button("Customize Shortcuts…") { state.activeSheet = .keyboardCustomization }
                    let custom = KeyboardBindings.overrides
                    if !custom.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Your Custom Shortcuts")
                                .font(Theme.font(11, .bold))
                                .textCase(.uppercase)
                                .kerning(0.8)
                                .foregroundColor(Color.white.opacity(0.40))
                            VStack(spacing: 0) {
                                let keys = custom.keys.sorted()
                                ForEach(Array(keys.enumerated()), id: \.offset) { idx, title in
                                    HStack {
                                        Text(title)
                                            .font(Theme.font(13, .regular))
                                            .foregroundColor(Color.white.opacity(0.82))
                                        Spacer()
                                        KeyCap(custom[title]?.label ?? "—")
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: 34)
                                    if idx < keys.count - 1 {
                                        Rectangle().fill(Color.white.opacity(0.055)).frame(height: 1)
                                    }
                                }
                            }
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.04)))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
                        }
                    }
                    ForEach(groups, id: \.0) { group, rows in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group)
                                .font(Theme.font(11, .bold))
                                .textCase(.uppercase)
                                .kerning(0.8)
                                .foregroundColor(Color.white.opacity(0.40))
                            VStack(spacing: 0) {
                                ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                                    HStack {
                                        Text(row.0)
                                            .font(Theme.font(13, .regular))
                                            .foregroundColor(Color.white.opacity(0.82))
                                        Spacer()
                                        KeyCap(row.1)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: 34)
                                    if idx < rows.count - 1 {
                                        Rectangle().fill(Color.white.opacity(0.055)).frame(height: 1)
                                    }
                                }
                            }
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.04)))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
                        }
                    }
                }
                .padding(.bottom, 4)
            }
            .frame(maxHeight: maxContentHeight)
            HStack {
                Spacer()
                SheetButton(title: "Done", prominent: true) { state.activeSheet = nil }
            }
        }
    }
}

// MARK: - Empty / loading / error states

struct EmptyFolderView: View {
    let query: String
    let isSearch: Bool
    let onNewFolder: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Color.white.opacity(0.045)).frame(width: 92, height: 92)
                Image(systemName: isSearch ? "magnifyingglass" : "folder.badge.plus")
                    .font(.system(size: 36, weight: .light))
                    .foregroundColor(Color.white.opacity(0.55))
            }
            Text(isSearch ? (query.isEmpty ? "No Matching Items" : "No Results for “\(query)”") : "Folder Is Empty")
                .font(Theme.font(19, .semibold))
                .foregroundColor(.white.opacity(0.88))
            Text(isSearch ? "Try a different name, search area, or set of filters." : "Drop files here or create a new folder to get started.")
                .font(Theme.font(13, .regular))
                .foregroundColor(Color.white.opacity(0.45))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            if !isSearch {
                Button(action: onNewFolder) {
                    Label("New Folder", systemImage: "folder.badge.plus")
                        .font(Theme.font(13, .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .background(Capsule().fill(Theme.accent.opacity(0.85)))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LoadingView: View {
    let title: String
    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.regular)
                .scaleEffect(1.05)
            Text("Loading “\(title)”…")
                .font(Theme.font(13.5, .regular))
                .foregroundColor(Color.white.opacity(0.55))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LoadErrorView: View {
    let message: String
    let location: SidebarLocation
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Color(r: 255, g: 190, b: 80).opacity(0.12)).frame(width: 92, height: 92)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 34, weight: .regular))
                    .foregroundColor(Color(r: 255, g: 200, b: 96))
            }
            Text("Can’t Open This Folder")
                .font(Theme.font(19, .semibold))
                .foregroundColor(.white.opacity(0.90))
            Text(message)
                .font(Theme.font(13, .regular))
                .foregroundColor(Color.white.opacity(0.52))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            if location == .applications || location == .documents || location == .desktop || location == .icloud {
                Text("If macOS blocked access, allow UltraFinder in System Settings › Privacy & Security › Files and Folders (or Full Disk Access).")
                    .font(Theme.font(11.5, .regular))
                    .foregroundColor(Color.white.opacity(0.38))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 400)
            }
            HStack(spacing: 10) {
                Button(action: retry) {
                    Label("Try Again", systemImage: "arrow.clockwise")
                        .font(Theme.font(13, .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .background(Capsule().fill(Theme.accent.opacity(0.85)))
                }
                .buttonStyle(.plain)
                if location != .downloads {
                    Button {
                        AppState.shared.selectLocation(.downloads)
                    } label: {
                        Text("Open Downloads")
                            .font(Theme.font(13, .semibold))
                            .foregroundColor(Color.white.opacity(0.78))
                            .padding(.horizontal, 16)
                            .frame(height: 34)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Virtual locations (AirDrop & Network)

struct VirtualLocationView: View {
    @EnvironmentObject private var state: AppState
    let location: SidebarLocation
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        switch location {
        case .airdrop:
            AirDropView()
                .frame(width: width, height: height)
        case .network:
            NetworkView()
                .frame(width: width, height: height)
        default:
            EmptyView()
        }
    }
}

struct AirDropView: View {
    @EnvironmentObject private var state: AppState
    @State private var pulseToken = 0

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 10)
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(0..<3) { i in
                        let phase = (t / 3.3 + Double(i) / 3.0).truncatingRemainder(dividingBy: 1.0)
                        let radius = 66 + CGFloat(phase) * 112
                        Circle()
                            .stroke(Theme.accent.opacity(0.55 * (1 - phase)), lineWidth: 1.6)
                            .frame(width: radius * 2, height: radius * 2)
                    }
                    Circle()
                        .fill(Color.white.opacity(0.045))
                        .frame(width: 150, height: 150)
                    Circle()
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                        .frame(width: 150, height: 150)
                    Circle()
                        .fill(LinearGradient(colors: [Color(r: 104, g: 156, b: 255), Color(r: 112, g: 92, b: 244)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 96, height: 96)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1.5))
                        .overlay(
                            Text(initials)
                                .font(Theme.font(31, .semibold))
                                .foregroundColor(.white.opacity(0.95))
                        )
                        .shadow(color: Color(r: 90, g: 120, b: 250).opacity(0.5), radius: 22, y: 10)
                }
                .frame(width: 370, height: 300)
            }
            .frame(height: 264)

            Text("AirDrop")
                .font(Theme.font(26, .bold))
                .foregroundColor(.white.opacity(0.95))
            Text("No people found nearby")
                .font(Theme.font(15, .medium))
                .foregroundColor(Color.white.opacity(0.62))
                .padding(.top, 5)
            Text("Make sure Wi-Fi and Bluetooth are turned on, and that AirDrop is enabled in Control Center. To send real files, switch to Live Mac and use Finder’s AirDrop.")
                .font(Theme.font(12.5, .regular))
                .foregroundColor(Color.white.opacity(0.42))
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .frame(maxWidth: 430)
                .padding(.top, 8)

            HStack(spacing: 10) {
                infoChip(symbol: "person.crop.circle.badge.checkmark", title: "Visible to", value: "Contacts Only")
                infoChip(symbol: "antenna.radiowaves.left.and.right", title: "Receiver", value: "Bluetooth + Wi-Fi")
                infoChip(symbol: "lock.fill", title: "Security", value: "End-to-end encrypted")
            }
            .padding(.top, 22)

            Button {
                pulseToken += 1
                state.showToast("Looking for nearby people…", symbol: "dot.radiowaves.left.and.right")
            } label: {
                Label("Search Again", systemImage: "arrow.clockwise")
                    .font(Theme.font(13, .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .frame(height: 36)
                    .background(Capsule().fill(Color.white.opacity(0.09)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(.top, 22)
            Spacer(minLength: 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var initials: String {
        let name = NSFullUserName()
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map(String.init).joined().uppercased()
        if !letters.isEmpty { return letters }
        return String(state.homeDisplayName.prefix(2)).uppercased()
    }

    private func infoChip(symbol: String, title: String, value: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(Theme.accent)
            Text(title)
                .font(Theme.font(10.5, .semibold))
                .textCase(.uppercase)
                .kerning(0.6)
                .foregroundColor(Color.white.opacity(0.38))
            Text(value)
                .font(Theme.font(12.5, .medium))
                .foregroundColor(Color.white.opacity(0.84))
        }
        .frame(width: 136, height: 92)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}

struct NetworkView: View {
    @EnvironmentObject private var state: AppState
    @State private var snapshot: NetworkSnapshot?

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                // This Mac card
                HStack(spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(LinearGradient(colors: [Color(r: 84, g: 140, b: 255), Color(r: 54, g: 86, b: 220)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        Image(systemName: "laptopcomputer")
                            .font(.system(size: 32, weight: .medium))
                            .foregroundColor(.white.opacity(0.95))
                    }
                    .frame(width: 78, height: 78)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(snapshot?.hostName ?? "This Mac")
                            .font(Theme.font(20, .semibold))
                            .foregroundColor(.white.opacity(0.95))
                        HStack(spacing: 6) {
                            Circle().fill(Color(r: 86, g: 214, b: 120)).frame(width: 8, height: 8)
                            Text("Connected · \(snapshot?.userName ?? state.homeDisplayName)")
                                .font(Theme.font(12.5, .medium))
                                .foregroundColor(Color.white.opacity(0.60))
                        }
                        if let snapshot, !snapshot.addresses.isEmpty {
                            Text(snapshot.addresses.joined(separator: "   ·   "))
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundColor(Theme.countBlue.opacity(1.15))
                                .textSelection(.enabled)
                        }
                    }
                    Spacer()
                    Button {
                        snapshot = FileSystemService.networkSnapshot()
                        state.showToast("Network info refreshed", symbol: "network")
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                            .font(Theme.font(12.5, .semibold))
                            .foregroundColor(Color.white.opacity(0.82))
                            .padding(.horizontal, 14)
                            .frame(height: 32)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(18)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 1))

                Text("Mounted Volumes")
                    .font(Theme.font(12, .bold))
                    .textCase(.uppercase)
                    .kerning(0.8)
                    .foregroundColor(Color.white.opacity(0.40))

                if let volumes = snapshot?.volumes, !volumes.isEmpty {
                    ForEach(volumes) { volume in
                        volumeRow(volume)
                    }
                } else {
                    Text("No mounted volumes were reported.")
                        .font(Theme.font(13, .regular))
                        .foregroundColor(Color.white.opacity(0.44))
                }

                Text("Shared")
                    .font(Theme.font(12, .bold))
                    .textCase(.uppercase)
                    .kerning(0.8)
                    .foregroundColor(Color.white.opacity(0.40))
                    .padding(.top, 4)

                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(Color.white.opacity(0.06)).frame(width: 46, height: 46)
                        Image(systemName: "person.2.wave.2.fill")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(Color.white.opacity(0.6))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("No shared folders")
                            .font(Theme.font(14, .semibold))
                            .foregroundColor(.white.opacity(0.88))
                        Text("Turn on File Sharing in System Settings › General › Sharing to share folders with other people on your network.")
                            .font(Theme.font(12, .regular))
                            .foregroundColor(Color.white.opacity(0.44))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.035)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
            }
            .padding(.horizontal, 36)
            .padding(.top, 10)
            .padding(.bottom, 60)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .onAppear {
            if snapshot == nil { snapshot = FileSystemService.networkSnapshot() }
        }
    }

    private func volumeRow(_ volume: VolumeInfo) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                Image(systemName: volume.isInternal ? "internaldrive.fill" : "externaldrive.fill")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(Theme.accent)
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(volume.name)
                        .font(Theme.font(14, .semibold))
                        .foregroundColor(.white.opacity(0.92))
                    Spacer()
                    Text("\(DisplayFormat.bytes(volume.free)) free of \(DisplayFormat.bytes(volume.total))")
                        .font(Theme.font(11.5, .regular))
                        .foregroundColor(Color.white.opacity(0.46))
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.10)).frame(height: 6)
                        Capsule()
                            .fill(LinearGradient(colors: [Theme.accent, Color(r: 126, g: 112, b: 250)], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, geo.size.width * CGFloat(volume.usedFraction)), height: 6)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 8)
                Text(volume.url.path)
                    .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                    .foregroundColor(Color.white.opacity(0.34))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Button {
                if state.mode != .live { state.setMode(.live) }
                state.openLiveFolder(volume.url)
            } label: {
                Text("Browse")
                    .font(Theme.font(12, .semibold))
                    .foregroundColor(.white.opacity(0.9))
                    .padding(.horizontal, 13)
                    .frame(height: 30)
                    .background(Capsule().fill(Theme.accent.opacity(0.78)))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}
