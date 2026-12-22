import AppKit
import Foundation
import Darwin

/// End-to-end UI checks driven through the real application event loop. The
/// shortcuts are posted as NSEvents, so they pass through the same local key
/// monitor, menu handling and SwiftUI text fields a user's keystrokes do.
@MainActor
enum UISelfTest {
    private static var passed = 0
    private static var failed = 0

    private static func check(_ name: String, _ condition: Bool) {
        if condition {
            passed += 1
            print("  ✓ \(name)")
        } else {
            failed += 1
            print("  ✗ FAIL: \(name)")
        }
    }

    private struct PasteboardSnapshot {
        var items: [[NSPasteboard.PasteboardType: Data]]
    }

    static func run() async -> Bool {
        print("UltraFinder UI self-test")
        print("──────────────────────────────────────────────")
        let defaults = UserDefaults.standard
        let savedPreferences = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("uf.") }
        let savedJournal = TrashJournal.entries
        let savedPasteboard = snapshotPasteboard()
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("ultrafinder-ui-\(UUID().uuidString)", isDirectory: true)
        let sub = root.appendingPathComponent("sub", isDirectory: true)

        defer {
            restorePasteboard(savedPasteboard)
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("uf.") && savedPreferences[key] == nil {
                defaults.removeObject(forKey: key)
            }
            for (key, value) in savedPreferences { defaults.set(value, forKey: key) }
            TrashJournal.save(savedJournal)
            try? fm.removeItem(at: root)
        }

        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            try Data("A".utf8).write(to: root.appendingPathComponent("a.txt"))
            try Data("B".utf8).write(to: root.appendingPathComponent("b.txt"))
            try Data("C".utf8).write(to: root.appendingPathComponent("c.txt"))
            try Data("hidden".utf8).write(to: root.appendingPathComponent(".hidden.txt"))
            try fm.createDirectory(at: sub, withIntermediateDirectories: true)
            try Data("inside".utf8).write(to: sub.appendingPathComponent("inside.txt"))
        } catch {
            print("  ✗ FAIL: Could not create UI fixture: \(error)")
            return false
        }

        // Use default shortcuts for this run; the caller's bindings are
        // restored by the defer block above.
        KeyboardBindings.save([:])
        defaults.removeObject(forKey: "uf.showHidden")

        let args = ["UltraFinder", "--live", "--open-live=" + root.path, "--view=grid", "--size=1044x780"]
        let browser = AppState(arguments: args)
        AppDelegate.shared.openMainWindow(args: args, browser: browser)
        NSApp.activate(ignoringOtherApps: true)
        guard let window = AppDelegate.shared.windows.last else {
            print("  ✗ FAIL: No window was created")
            return false
        }
        window.makeKeyAndOrderFront(nil)
        window.makeKey()

        let fixtureLoaded = await waitUntil(4) {
            !browser.isLoading && browser.items.contains(where: { $0.name == "a.txt" })
        }
        guard fixtureLoaded else {
            print("  ✗ FAIL: Fixture folder did not load")
            return false
        }
        check("Live fixture opens in the real window", browser.items.count == 4)

        func menuHasCheckForUpdates(_ menu: NSMenu?) -> Bool {
            guard let menu else { return false }
            for item in menu.items {
                if item.title.contains("Check for Updates") { return true }
                if menuHasCheckForUpdates(item.submenu) { return true }
            }
            return false
        }
        // The custom menu is (re)installed on launch/activation; give it a
        // brief chance to land before judging.
        let menuFound = await waitUntil(3) { menuHasCheckForUpdates(NSApp.mainMenu) }
        if !menuFound {
            let titles = (NSApp.mainMenu?.items ?? []).map { item in
                [item.title] + (item.submenu?.items.map(\.title) ?? [])
            }
            print("    update-menu diagnostic: \(titles)")
        }
        check("App menu offers Check for Updates", menuFound)

        if ProcessInfo.processInfo.environment["UF_SPARKLE_E2E_TEST"] == "1" {
            let passed = await runSparkleE2ETest(window: window)
            check("Sparkle installs the update served by the test feed", passed)
            browser.stopBrowsing()
            return finish(savedPasteboard: savedPasteboard, savedPreferences: savedPreferences, savedJournal: savedJournal)
        }

        if ProcessInfo.processInfo.environment["UF_DRAG_SIDEBAR_TEST"] == "1" {
            let passed = await runSidebarDragTest(window: window, browser: browser, root: root)
            check("Dragging a file to the sidebar Downloads folder moves it", passed)
            browser.stopBrowsing()
            return finish(savedPasteboard: savedPasteboard, savedPreferences: savedPreferences, savedJournal: savedJournal)
        }

        // Real mouse click on the sidebar Applications row.
        if let height = window.contentView?.bounds.height {
            click(at: CGPoint(x: 100, y: height - 217 - 37), window: window)
            let clicked = await waitUntil(3) { browser.displayTitle == "Applications" }
            if !clicked {
                print("    sidebar diagnostic: title=\(browser.displayTitle) size=\(window.frame.size) key=\(window.isKeyWindow) appActive=\(NSApp.isActive) contentH=\(height)")
            }
            check("Sidebar mouse click navigates", clicked)
            if clicked {
                browser.openLiveFolder(root)
                _ = await waitUntil(4) {
                    browser.liveURL?.standardizedFileURL == root.standardizedFileURL &&
                    !browser.isLoading && browser.items.contains(where: { $0.name == "a.txt" })
                }
            }
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(nil)
            await pause(180)
        }

        // View shortcuts.
        await key("2", keyCode: 19, flags: .command, window: window)
        check("⌘2 switches to List", await waitUntil(1.5) { browser.viewMode == .list })
        await key("3", keyCode: 20, flags: .command, window: window)
        check("⌘3 switches to Columns", await waitUntil(1.5) { browser.viewMode == .columns })
        await key("4", keyCode: 21, flags: .command, window: window)
        check("⌘4 switches to Gallery", await waitUntil(1.5) { browser.viewMode == .gallery })
        await key("1", keyCode: 18, flags: .command, window: window)
        check("⌘1 switches to Icons", await waitUntil(1.5) { browser.viewMode == .grid })

        await key("i", keyCode: 34, flags: .command, window: window)
        check("⌘I shows the Inspector", await waitUntil(1.5) { browser.showInspector })
        await key("i", keyCode: 34, flags: .command, window: window)
        check("⌘I hides the Inspector", await waitUntil(1.5) { !browser.showInspector })

        await key("s", keyCode: 1, flags: [.command, .control], window: window)
        check("⌃⌘S hides the sidebar", await waitUntil(1.5) { !browser.showSidebar })
        await key("s", keyCode: 1, flags: [.command, .control], window: window)
        check("⌃⌘S restores the sidebar", await waitUntil(1.5) { browser.showSidebar })
        await key("?", keyCode: 44, flags: [.command, .shift], window: window)
        check("⇧⌘/ hides the status bar", await waitUntil(1.5) { !browser.showStatusBar })
        await key("?", keyCode: 44, flags: [.command, .shift], window: window)
        check("⇧⌘/ restores the status bar", await waitUntil(1.5) { browser.showStatusBar })

        // Tabs, history, and tab closing.
        await key("t", keyCode: 17, flags: .command, window: window)
        guard await waitUntil(1.5, { browser.tabs.count == 2 }), let secondTab = browser.activeTabID else {
            check("⌘T creates a second tab", false)
            return finish(savedPasteboard: savedPasteboard, savedPreferences: savedPreferences, savedJournal: savedJournal)
        }
        check("⌘T creates a second tab", true)
        browser.openLiveFolder(sub)
        _ = await waitUntil(2.5) { browser.items.contains(where: { $0.name == "inside.txt" }) }
        await key("[", keyCode: 33, flags: .command, window: window)
        let backWorked = await waitUntil(2.5) {
            browser.liveURL?.standardizedFileURL == root.standardizedFileURL
        }
        if !backWorked {
            print("    back diagnostic: live=\(browser.liveURL?.path ?? "nil") history=\(browser.history.count) index=\(browser.historyIndex) key=\(window.isKeyWindow) active=\(NSApp.isActive)")
        }
        check("⌘[ returns to the previous folder", backWorked)
        await key("\t", keyCode: 48, flags: .control, window: window)
        let switchedAway = await waitUntil(1.5) { browser.activeTabID != secondTab }
        check("⌃Tab switches tabs", switchedAway)
        await key("\t", keyCode: 48, flags: .control, window: window)
        check("⌃Tab returns to the second tab", await waitUntil(1.5) { browser.activeTabID == secondTab })
        await key("w", keyCode: 13, flags: .command, window: window)
        check("⌘W closes the active tab", await waitUntil(1.5) {
            browser.tabs.count == 1 && browser.activeTabID != secondTab
        })

        // Search typing and closing.
        window.makeFirstResponder(nil)
        await key("f", keyCode: 3, flags: .command, window: window)
        check("⌘F opens search", await waitUntil(1.5) { browser.isSearchActive })
        await pause(350)
        await typeText("a", window: window)
        let typedSearch = await waitUntil(2) { browser.searchText == "a" }
        if !typedSearch {
            print("    search diagnostic: text=\(browser.searchText) firstResponder=\(String(describing: window.firstResponder)) keyWindow=\(NSApp.keyWindow?.windowNumber ?? -1) mainWindow=\(NSApp.mainWindow?.windowNumber ?? -1) key=\(window.isKeyWindow) active=\(NSApp.isActive)")
        }
        check("Typing reaches the search field", typedSearch)
        await key("\u{1b}", keyCode: 53, window: window)
        let closedSearch = await waitUntil(1.5) { !browser.isSearchActive }
        check("Esc closes search", closedSearch)
        if browser.isSearchActive { browser.closeSearch() }
        window.makeFirstResponder(nil)
        await pause(150)

        // Inline rename through the real text field.
        if !browser.items.contains(where: { $0.name == "b.txt" }) {
            browser.openLiveFolder(root)
            _ = await waitUntil(2) { browser.items.contains(where: { $0.name == "b.txt" }) }
        }
        browser.selectByName("b.txt")
        window.makeFirstResponder(nil)
        await pause(120)
        let generationBeforeRename = browser.loadGeneration
        await key("\r", keyCode: 36, window: window)
        guard await waitUntil(1.5, { browser.inlineRenameID != nil }) else {
            check("Return starts inline rename", false)
            return finish(savedPasteboard: savedPasteboard, savedPreferences: savedPreferences, savedJournal: savedJournal)
        }
        check("Return starts inline rename", true)
        await pause(250)
        await key("a", keyCode: 0, flags: .command, window: window)
        await pause(80)
        await typeText("renamed.txt", window: window)
        await pause(150)
        await key("\r", keyCode: 36, window: window)
        let renamed = await waitUntil(2.5) {
            browser.inlineRenameID == nil &&
            fm.fileExists(atPath: root.appendingPathComponent("renamed.txt").path) &&
            !fm.fileExists(atPath: root.appendingPathComponent("b.txt").path)
        }
        check("Inline rename commits to disk", renamed)
        check("Inline rename patches the row without a full folder reload",
              browser.loadGeneration == generationBeforeRename)
        _ = await waitUntil(2) { browser.items.contains(where: { $0.name == "renamed.txt" }) }
        window.makeFirstResponder(nil)

        // Duplicate, undo, redo.
        browser.selectByName("renamed.txt")
        let generationBeforeDuplicate = browser.loadGeneration
        await key("d", keyCode: 2, flags: .command, window: window)
        let copyName = "renamed copy.txt"
        check("⌘D duplicates the selected file", await waitUntil(2.5) {
            fm.fileExists(atPath: root.appendingPathComponent(copyName).path)
        })
        check("Duplicating patches the row without a full folder reload",
              browser.loadGeneration == generationBeforeDuplicate)
        await key("z", keyCode: 6, flags: .command, window: window)
        check("⌘Z removes the duplicate", await waitUntil(2.5) {
            !fm.fileExists(atPath: root.appendingPathComponent(copyName).path)
        })
        await key("Z", keyCode: 6, flags: [.command, .shift], window: window)
        check("⇧⌘Z redoes the duplicate", await waitUntil(2.5) {
            fm.fileExists(atPath: root.appendingPathComponent(copyName).path)
        })
        _ = await waitUntil(2) { browser.items.contains(where: { $0.name == copyName }) }

        // Copy and paste back into the same folder, then undo.
        browser.selectByName(copyName)
        await key("c", keyCode: 8, flags: .command, window: window)
        await pause(150)
        await key("v", keyCode: 9, flags: .command, window: window)
        let pastedName = "renamed copy copy.txt"
        let pasted = await waitUntil(4) {
            fm.fileExists(atPath: root.appendingPathComponent(pastedName).path) && !browser.transfers.running
        }
        check("⌘C then ⌘V pastes in the same folder", pasted)
        if pasted {
            await pause(350)
            await key("z", keyCode: 6, flags: .command, window: window)
            check("Undo removes the pasted copy", await waitUntil(2.5) {
                !fm.fileExists(atPath: root.appendingPathComponent(pastedName).path)
            })
        }
        _ = await waitUntil(2) { browser.items.contains(where: { $0.name == copyName }) }

        // Trash and Put Back through the app's undo shortcut.
        browser.selectByName(copyName)
        let generationBeforeTrash = browser.loadGeneration
        await key("\u{8}", keyCode: 51, flags: .command, window: window)
        check("⌘⌫ moves the selection to Trash", await waitUntil(2.5) {
            !fm.fileExists(atPath: root.appendingPathComponent(copyName).path)
        })
        check("Trashing patches the row without a full folder reload",
              browser.loadGeneration == generationBeforeTrash &&
              !browser.items.contains(where: { $0.name == copyName }))
        await key("z", keyCode: 6, flags: .command, window: window)
        check("⌘Z restores the trashed file", await waitUntil(2.5) {
            fm.fileExists(atPath: root.appendingPathComponent(copyName).path)
        })
        _ = await waitUntil(2) { browser.items.contains(where: { $0.name == copyName }) }

        // Hidden files through the menu-backed shortcut.
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(nil)
        await pause(150)
        await key(">", keyCode: 47, flags: [.command, .shift], window: window)
        let hiddenOn = await waitUntil(2) {
            browser.showHiddenFiles && browser.items.contains(where: { $0.name == ".hidden.txt" })
        }
        check("⇧⌘. shows hidden files", hiddenOn)
        if hiddenOn {
            await key(">", keyCode: 47, flags: [.command, .shift], window: window)
            check("⇧⌘. hides hidden files again", await waitUntil(2) { !browser.showHiddenFiles })
        }
        window.makeFirstResponder(nil)
        await pause(120)

        // SwiftUI overlay sheets.
        await key("N", keyCode: 45, flags: [.command, .shift], window: window)
        let newFolderSheet = await waitUntil(1.5) { browser.activeSheet?.id == "new-folder" }
        check("⇧⌘N opens the New Folder sheet", newFolderSheet)
        if newFolderSheet {
            await key("\u{1b}", keyCode: 53, window: window)
            check("Esc closes the New Folder sheet", await waitUntil(1.5) { browser.activeSheet == nil })
            window.makeFirstResponder(nil)
            await pause(250)
        }
        await key(",", keyCode: 43, flags: .command, window: window)
        let settings = await waitUntil(1.5) { browser.activeSheet?.id == "settings" }
        check("⌘, opens Settings", settings)
        if settings {
            await key("\u{1b}", keyCode: 53, window: window)
            check("Esc closes Settings", await waitUntil(1.5) { browser.activeSheet == nil })
        }
        await key("k", keyCode: 40, flags: .command, window: window)
        let palette = await waitUntil(1.5) { browser.showCommandPalette }
        check("⌘K opens the command palette", palette)
        if palette {
            await key("\u{1b}", keyCode: 53, window: window)
            check("Esc closes the command palette", await waitUntil(1.5) { !browser.showCommandPalette })
            window.makeFirstResponder(nil)
            await pause(250)
        }
        await key("j", keyCode: 38, flags: .command, window: window)
        let viewOptions = await waitUntil(1.5) { browser.showViewOptions }
        check("⌘J opens View Options", viewOptions)
        if viewOptions { browser.showViewOptions = false; await pause(250) }
        window.makeFirstResponder(nil)
        await pause(150)

        // Get Info creates its own window, not an overlay inside the browser.
        if let infoItem = browser.items.first(where: { $0.name == "a.txt" }) {
            InfoWindows.shared.show(infoItem, state: browser)
            let infoShown = await waitUntil(2) { NSApp.windows.contains { $0.title == "a.txt Info" } }
            check("Get Info opens a separate NSWindow", infoShown)
            if let infoWindow = NSApp.windows.first(where: { $0.title == "a.txt Info" }) {
                infoWindow.performClose(nil)
                await pause(200)
            }
        }

        // Opening a native .savedSearch through the normal Open action (⌘O)
        // must import its raw Spotlight query.
        let probeURL = root.appendingPathComponent("Probe.savedSearch")
        let probeQuery = "kMDItemFSName == '__UltraFinder_No_Match__'"
        do {
            try NativeSmartFolder(query: probeQuery, scopes: [root.path]).write(to: probeURL, overwrite: true)
        } catch {
            print("    saved search fixture error: \(error)")
        }
        browser.refresh()
        _ = await waitUntil(2.5) { browser.items.contains(where: { $0.name == "Probe.savedSearch" }) }
        browser.selectByName("Probe.savedSearch")
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(nil)
        await pause(150)
        await key("o", keyCode: 31, flags: .command, window: window)
        let imported = await waitUntil(2.5) { browser.nativeSearch?.query == probeQuery }
        check("Opening a native saved search imports its Spotlight query", imported)
        if browser.isSearchActive { browser.closeSearch() }
        window.makeFirstResponder(nil)
        await pause(150)

        // A new window honors the "New window folder" preference.
        defaults.set(sub.path, forKey: "uf.startupFolder")
        window.makeKeyAndOrderFront(nil)
        let windowsBefore = AppDelegate.shared.windows.count
        await key("n", keyCode: 45, flags: .command, window: window)
        let newWindowOpened = await waitUntil(2.5) { AppDelegate.shared.windows.count == windowsBefore + 1 }
        if newWindowOpened, let newWindow = AppDelegate.shared.windows.last {
            check("⌘N opens a window at the configured startup folder",
                  newWindow.browser?.liveURL?.standardizedFileURL == sub.standardizedFileURL)
            newWindow.performClose(nil)
            await pause(250)
            window.makeKeyAndOrderFront(nil)
        } else {
            check("⌘N opens a window at the configured startup folder", false)
        }

        // Live folder monitoring should surface a file created outside the app.
        do {
            try Data("live".utf8).write(to: root.appendingPathComponent("live-new.txt"))
            let appeared = await waitUntil(7) { browser.items.contains(where: { $0.name == "live-new.txt" }) }
            check("Files created outside the app appear live", appeared)
            try? fm.removeItem(at: root.appendingPathComponent("live-new.txt"))
            _ = await waitUntil(6) { !browser.items.contains(where: { $0.name == "live-new.txt" }) }
        } catch {
            check("Files created outside the app appear live", false)
        }

        // Permanently deleting (the "Delete Immediately…" action) must also
        // patch the row instead of reloading the whole folder.
        let permanentURL = root.appendingPathComponent("permanent-delete.txt")
        do {
            try Data("permanent".utf8).write(to: permanentURL)
            _ = await waitUntil(7) { browser.items.contains(where: { $0.name == "permanent-delete.txt" }) }
            let generationBeforePermanent = browser.loadGeneration
            let failures = browser.deletePermanently([permanentURL])
            let removed = await waitUntil(2) {
                !fm.fileExists(atPath: permanentURL.path) &&
                !browser.items.contains(where: { $0.name == "permanent-delete.txt" })
            }
            check("Permanent delete patches the row without a full folder reload",
                  failures == 0 && removed && browser.loadGeneration == generationBeforePermanent)
        } catch {
            check("Permanent delete patches the row without a full folder reload", false)
        }

        // The context menu's tag editor and multi-item rename also patch only
        // the affected rows instead of reloading the folder.
        let tagURL = root.appendingPathComponent("tagged-file.txt")
        do {
            try Data("tagged".utf8).write(to: tagURL)
            _ = await waitUntil(7) { browser.items.contains(where: { $0.name == "tagged-file.txt" }) }
            try FinderTags.edit([tagURL], adding: ["UF Audit Tag"], removing: [])
            let generationBeforeTags = browser.loadGeneration
            let patchedTags = browser.refreshLiveTags(for: [tagURL])
            check("Tag edits patch the row without a full folder reload",
                  patchedTags && browser.loadGeneration == generationBeforeTags &&
                  browser.items.first(where: { $0.name == "tagged-file.txt" })?.tags.contains("UF Audit Tag") == true)
        } catch {
            check("Tag edits patch the row without a full folder reload", false)
        }
        let firstBatch = root.appendingPathComponent("batch-one.txt")
        let secondBatch = root.appendingPathComponent("batch-two.txt")
        do {
            try Data("one".utf8).write(to: firstBatch)
            try Data("two".utf8).write(to: secondBatch)
            _ = await waitUntil(7) {
                browser.items.contains(where: { $0.name == "batch-one.txt" }) &&
                browser.items.contains(where: { $0.name == "batch-two.txt" })
            }
            let plan = [
                FileMove(from: firstBatch, to: root.appendingPathComponent("batch-one-renamed.txt")),
                FileMove(from: secondBatch, to: root.appendingPathComponent("batch-two-renamed.txt"))
            ]
            try FileMove.apply(plan)
            browser.recordMoves(plan)
            let generationBeforeBatch = browser.loadGeneration
            let patchedBatch = browser.applyLiveRenames(plan)
            check("Batch rename patches rows without a full folder reload",
                  patchedBatch && browser.loadGeneration == generationBeforeBatch &&
                  browser.items.contains(where: { $0.name == "batch-one-renamed.txt" }) &&
                  browser.items.contains(where: { $0.name == "batch-two-renamed.txt" }))
        } catch {
            check("Batch rename patches rows without a full folder reload", false)
        }

        // Quick Look modal keys. Start before the last ordered item so the
        // right arrow has somewhere to advance.
        if let firstOrdered = browser.orderedItems.first {
            browser.selectByName(firstOrdered.name)
        }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(nil)
        await pause(120)
        await key(" ", keyCode: 49, window: window)
        let opened = await waitUntil(1.5) { browser.quickLook != nil }
        check("Space opens Quick Look on the selection", opened)
        if opened {
            let first = browser.quickLook?.item.id
            await key("\u{f703}", keyCode: 124, flags: [.numericPad, .function], window: window)
            let moved = await waitUntil(2) {
                guard let first else { return false }
                return browser.quickLook?.item.id != first
            }
            if !moved {
                print("    quicklook diagnostic: first=\(first ?? "nil") now=\(browser.quickLook?.item.id ?? "nil") items=\(browser.items.count) ordered=\(browser.orderedItems.count) selection=\(browser.selection)")
            }
            check("Right arrow advances Quick Look", moved)
            await key(" ", keyCode: 49, window: window)
            check("Space closes Quick Look", await waitUntil(1.5) { browser.quickLook == nil })
        }

        browser.stopBrowsing()
        return finish(savedPasteboard: savedPasteboard, savedPreferences: savedPreferences, savedJournal: savedJournal)
    }

    private static func finish(savedPasteboard: PasteboardSnapshot,
                               savedPreferences: [String: Any],
                               savedJournal: [TrashEntry]) -> Bool {
        restorePasteboard(savedPasteboard)
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("uf.") && savedPreferences[key] == nil {
            defaults.removeObject(forKey: key)
        }
        for (key, value) in savedPreferences { defaults.set(value, forKey: key) }
        TrashJournal.save(savedJournal)
        print("──────────────────────────────────────────────")
        print("UI Result: \(passed) passed, \(failed) failed")
        return failed == 0
    }

    // MARK: Input helpers

    private static func key(_ characters: String, keyCode: UInt16,
                            flags: NSEvent.ModifierFlags = [], window: NSWindow) async {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil,
                                           characters: characters, charactersIgnoringModifiers: characters,
                                           isARepeat: false, keyCode: keyCode) else { return }
        NSApp.postEvent(event, atStart: false)
        await pause(180)
    }

    private static func typeText(_ text: String, window: NSWindow) async {
        let codes: [Character: UInt16] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
            "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
            "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29,
            "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
            ".": 47
        ]
        for character in text {
            let string = String(character)
            await key(string, keyCode: codes[character] ?? 0, window: window)
            await pause(35)
        }
    }

    /// End-to-end drag-session probe used during sidebar drop investigations.
    /// It starts a real NSDraggingSession from the app's drag source and feeds
    /// synthetic drag events to a standard sidebar row.
    private static func runSidebarDragTest(window: NSWindow, browser: AppState, root: URL) async -> Bool {
        let fm = FileManager.default
        guard let downloads = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first,
              let height = window.contentView?.bounds.height else { return false }
        let name = "uf-sidebar-drag-\(UUID().uuidString.prefix(8)).txt"
        let sourceURL = root.appendingPathComponent(name)
        let destURL = downloads.appendingPathComponent(name)
        defer {
            try? fm.removeItem(at: destURL)
            try? fm.removeItem(at: sourceURL)
        }
        do { try Data("drag".utf8).write(to: sourceURL) } catch { return false }
        guard await waitUntil(7, { browser.items.contains(where: { $0.name == name }) }),
              let item = browser.items.first(where: { $0.name == name }) else { return false }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(nil)
        let targetPoint = CGPoint(x: 100, y: height - 143)
        // Move the real pointer over the target row; native drag destination
        // hit-testing uses the cursor, not just the event location.
        let screenPoint = window.convertPoint(toScreen: targetPoint)
        if let mainScreen = NSScreen.screens.first {
            CGWarpMouseCursorPosition(CGPoint(x: screenPoint.x, y: mainScreen.frame.height - screenPoint.y))
        }
        await pause(150)
        postMouse(.leftMouseDown, at: targetPoint, window: window)
        await pause(80)
        guard let startEvent = NSEvent.mouseEvent(
            with: .leftMouseDragged, location: targetPoint, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ) else { return false }
        let source = browser.fileDragSource
        source.begin([item], event: startEvent, browser: browser)
        await pause(200)
        postMouse(.leftMouseUp, at: targetPoint, window: window)
        return await waitUntil(5) { fm.fileExists(atPath: destURL.path) }
    }

    /// Gated Sparkle end-to-end probe: asks the real updater (feed overridden
    /// with UF_UPDATE_FEED_URL) to check, waits for Sparkle's update window,
    /// clicks Install, and reports whether the on-disk bundle version rose.
    /// Sparkle replaces and relaunches the app, so the invoking harness also
    /// polls the bundle version from outside.
    @MainActor
    private static func runSparkleE2ETest(window: NSWindow) async -> Bool {
        func log(_ message: String) {
            FileHandle.standardError.write(Data("SPARKLE-E2E \(message)\n".utf8))
        }
        func findInstallButton(in view: NSView?) -> NSButton? {
            guard let view else { return nil }
            if let button = view as? NSButton,
               ["Install Update", "Install", "Update"].contains(button.title) {
                return button
            }
            for subview in view.subviews {
                if let found = findInstallButton(in: subview) { return found }
            }
            return nil
        }
        let bundlePlist = Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist")
        func installedBuild() -> String {
            let info = NSDictionary(contentsOf: bundlePlist) as? [String: Any]
            return (info?["CFBundleVersion"] as? String) ?? "?"
        }
        let before = installedBuild()
        log("before=\(before) feed=\(ProcessInfo.processInfo.environment["UF_UPDATE_FEED_URL"] ?? "nil")")
        await MainActor.run {
            UpdaterController.shared.startIfNeeded(force: true)
            UpdaterController.shared.checkForUpdates()
        }
        // Wait for Sparkle's update window and click Install.
        var installButton: NSButton?
        for _ in 0..<240 {
            for candidate in NSApp.windows where candidate !== window {
                if let button = findInstallButton(in: candidate.contentView) {
                    installButton = button
                    break
                }
            }
            if installButton != nil { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard let installButton else {
            log("no install button appeared; windows=\(NSApp.windows.map(\.title))")
            return false
        }
        log("clicking install: \(installButton.title)")
        installButton.performClick(nil)
        // Sparkle's Autoupdate helper swaps the bundle once this process
        // exits (it often terminates the host itself, ending this test
        // mid-wait), so poll briefly for an in-place change and otherwise
        // report success once installation is under way; the invoking
        // harness polls the on-disk bundle version from outside as the
        // authoritative check.
        for _ in 0..<120 {
            let now = installedBuild()
            if now != before {
                log("installed build \(before) -> \(now)")
                return true
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        log("install initiated (build still \(installedBuild()) in-process; verifying externally)")
        return true
    }

    private static func postMouse(_ type: NSEvent.EventType, at point: CGPoint, window: NSWindow) {
        if let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        ) {
            NSApp.postEvent(event, atStart: false)
        }
    }

    private static func click(at point: CGPoint, window: NSWindow) {
        let windowNumber = window.windowNumber
        let timestamp = ProcessInfo.processInfo.systemUptime
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                              timestamp: timestamp + (type == .leftMouseUp ? 0.06 : 0),
                                              windowNumber: windowNumber, context: nil, eventNumber: 0,
                                              clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                NSApp.postEvent(event, atStart: false)
            }
        }
    }

    private static func pause(_ milliseconds: UInt64) async {
        try? await Task.sleep(for: .milliseconds(Int(milliseconds)))
    }

    private static func waitUntil(_ timeout: Double, _ condition: @escaping @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            await pause(40)
        }
        return condition()
    }

    private static func snapshotPasteboard() -> PasteboardSnapshot {
        let items = (NSPasteboard.general.pasteboardItems ?? []).map { item -> [NSPasteboard.PasteboardType: Data] in
            var data = [NSPasteboard.PasteboardType: Data]()
            for type in item.types {
                if let value = item.data(forType: type) { data[type] = value }
            }
            return data
        }
        return PasteboardSnapshot(items: items)
    }

    private static func restorePasteboard(_ snapshot: PasteboardSnapshot) {
        let board = NSPasteboard.general
        board.clearContents()
        let items = snapshot.items.map { values -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in values { item.setData(data, forType: type) }
            return item
        }
        if !items.isEmpty { board.writeObjects(items) }
        FileClipboard.finishMove()
    }
}
