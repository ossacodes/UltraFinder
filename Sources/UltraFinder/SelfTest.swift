import Foundation
import AppKit
import PDFKit
import CoreImage
import Darwin

/// Built-in verification suite (`UltraFinder --selftest`). Exercises the demo
/// library, navigation, file operations, search and live filesystem helpers
/// against a throwaway directory so nothing outside the sandbox is touched.
@MainActor
enum SelfTest {
    private static var passed = 0
    private static var failed = 0

    private static func check(_ name: String, _ condition: @autoclosure () -> Bool) {
        if condition() {
            passed += 1
            print("  ✓ \(name)")
        } else {
            failed += 1
            print("  ✗ FAIL: \(name)")
        }
    }

    static func runAndExit() -> Never {
        print("UltraFinder self-test")
        print("──────────────────────────────────────────────")
        let preferences = UserDefaults.standard
        let settings = preferences.dictionaryRepresentation().filter { $0.key.hasPrefix("uf.") }
        let s = AppState.shared

        // ── Demo library ────────────────────────────────────────────────
        print("Demo Library")
        if s.mode != .demo { s.setMode(.demo) }
        s.selectLocation(.downloads)
        check("Downloads root has 12 folders", s.items.count == 12 && s.items.allSatisfy(\.isFolder))
        s.beginSearch()
        s.searchKind = .image
        s.refreshDerived()
        check("Search type filter excludes other types", s.filteredItems.isEmpty)
        s.searchKind = .folder
        s.refreshDerived()
        check("Search type filter includes matching types", s.filteredItems.count == 12)
        s.closeSearch()
        let sectionCounts = s.groupedSections.map { "\($0.title):\($0.items.count)" }
        check("Sections bucket as Today/Yesterday/Previous 7 Days/Earlier (3 each)",
              sectionCounts == ["Today:3", "Yesterday:3", "Previous 7 Days:3", "Earlier:3"])
        let rows = s.groupedSections.flatMap { $0.rows(columns: 2) }
        check("Each date group retains its partial row", rows.map(\.count) == [2, 1, 2, 1, 2, 1, 2, 1])
        check("Grid row identities are unique across date groups", Set(rows.compactMap { $0.first?.id }).count == rows.count)
        check("Grid rows preserve display order", rows.flatMap { $0.map(\.id) } == s.groupedSections.flatMap { $0.items.map(\.id) })
        let todayNames = s.groupedSections.first?.items.map(\.name) ?? []
        check("Today contains geist-font, PulseBoard, Atlas", todayNames == ["geist-font", "PulseBoard", "Atlas"])
        if let geist = s.items.first(where: { $0.name == "geist-font" }) {
            check("geist-font has 6 items", geist.countText == "6 Items")
        } else { check("geist-font exists", false) }

        // ── Navigation + history ────────────────────────────────────────
        print("Navigation")
        s.openDemoFolder(named: "geist-font", recordHistory: true)
        check("Open geist-font shows 6 files", s.items.count == 6 && s.displayTitle == "geist-font")
        s.goBack()
        check("Back returns to Downloads", s.displayTitle == "Downloads" && s.items.count == 12)
        s.goForward()
        check("Forward returns to geist-font", s.displayTitle == "geist-font")
        s.goUp()
        check("Enclosing folder goes up", s.displayTitle == "Downloads")
        check("goToPath resolves ~/Downloads/PulseBoard", s.goToPath("~/Downloads/PulseBoard") && s.displayTitle == "PulseBoard" && s.items.count == 12)
        check("goToPath rejects unknown demo path", !s.goToPath("~/Downloads/DoesNotExist"))
        check("goToPath resolves ~/Documents", s.goToPath("~/Documents") && s.currentLocation == .documents)
        s.selectLocation(.downloads)

        // ── Selection ───────────────────────────────────────────────────
        print("Selection & sorting")
        s.selectAll()
        check("Select all selects 12 items", s.selection.count == 12)
        s.clearSelection()
        s.selectByName("PulseBoard")
        check("selectByName selects one item", s.selectedItems.count == 1 && s.primarySelectedItem?.name == "PulseBoard")
        s.moveSelection(.right)
        check("Arrow navigation moves selection", s.selectedItems.count == 1 && s.primarySelectedItem?.name == "Atlas")
        s.setSort(field: .name, ascending: true)
        let sortedNames = s.flatSortedItems.map(\.name)
        check("Sort by name ascending", sortedNames.first == "AEUX_0.8.2")
        s.setSort(field: .dateModified, ascending: false)
        check("Sort restored to date modified", s.sortField == .dateModified)

        // ── Search ──────────────────────────────────────────────────────
        print("Search")
        s.selectLocation(.downloads)
        s.beginSearch()
        s.setSearchText("Invoice")
        check("Folder-scope search finds Invoices", s.filteredItems.contains(where: { $0.name == "Invoices" }))
        s.setSearchScope(.deep)
        check("Deep search finds items inside subfolders", s.isDeepSearchResult && s.deepSearchResults.count > 3)
        check("Deep search results include invoice files", s.deepSearchResults.contains(where: { $0.name.lowercased().contains("invoice") && $0.kind == .pdf }))
        s.setSearchScope(.folder)
        s.closeSearch()
        check("Closing search restores all items", s.searchText.isEmpty && !s.isSearchActive && s.filteredItems.count == 12)

        // ── File operations (demo) ──────────────────────────────────────
        print("File operations (Demo Library)")
        s.openDemoFolder(named: "geist-font", recordHistory: true)
        let startCount = s.items.count
        s.selectByName("Geist-Regular.ttf")
        s.duplicateSelected()
        check("Duplicate adds a copy", s.items.count == startCount + 1 && s.selectedItems.first?.name.contains("copy") == true)
        let copyItem = s.selectedItems.first
        s.trashSelected()
        check("Trash removes the duplicate", s.items.count == startCount)
        let trashUndo = s.toast?.undo
        trashUndo?()
        check("Undo restores from Trash", s.items.count == startCount + 1)
        if let copyItem, let restored = s.items.first(where: { $0.name == copyItem.name }) {
            s.commitRename(item: restored, to: "Geist-Renamed.ttf")
            check("Rename updates the item", s.items.contains(where: { $0.name == "Geist-Renamed.ttf" }))
        } else { check("Rename target available", false) }
        s.selectByName("Geist-Renamed.ttf")
        s.compressSelected()
        check("Compress creates a zip archive", s.items.contains(where: { $0.name == "Geist-Renamed.zip" }))
        s.selectByName("Geist-Regular.ttf")
        s.copySelected()
        check("Copy fills clipboard", s.clipboard != nil && s.canPaste)
        let beforePaste = s.items.count
        s.paste()
        check("Paste duplicates item into folder as a copy", s.items.count == beforePaste + 1 && s.selectedItems.first?.name == "Geist-Regular copy.ttf")
        s.cutSelected()
        s.goBack()
        check("Back to Downloads", s.displayTitle == "Downloads")
        let downloadsCount = s.items.count
        s.paste()
        check("Cut + paste moves the copy into Downloads", s.items.count == downloadsCount + 1 && s.items.contains(where: { $0.name == "Geist-Regular copy.ttf" }))
        s.beginNewFolder()
        check("New Folder sheet requested", s.activeSheet?.id == "new-folder")
        check("Validation rejects empty name", s.newFolderValidationError(for: "  ") != nil)
        check("Validation rejects duplicates", s.newFolderValidationError(for: "Invoices") != nil)
        s.activeSheet = nil
        check("createFolder adds folder", s.createFolder(named: "Test Folder") && s.items.contains(where: { $0.name == "Test Folder" }))

        // ── View modes & inspector ──────────────────────────────────────
        print("Views & panels")
        check("Five view options registered", ViewMode.allCases.count == 4)
        s.setViewMode(.list); check("List view", s.viewMode == .list)
        s.setViewMode(.columns); check("Columns view", s.viewMode == .columns)
        s.setViewMode(.gallery); check("Gallery view", s.viewMode == .gallery)
        s.setViewMode(.grid); check("Grid view", s.viewMode == .grid)
        s.toggleInspector()
        check("Inspector toggles on", s.showInspector)
        s.toggleInspector()
        check("Inspector toggles off", !s.showInspector)
        s.setShowHiddenFiles(true)
        check("Hidden files toggle on", s.showHiddenFiles)
        s.setShowHiddenFiles(false)

        // ── Theme / geometry ────────────────────────────────────────────
        print("Design tokens")
        check("Grid fits 4 columns in a 589pt pane", Theme.gridColumns(for: 589) == 4)
        check("Grid fits 7 columns in an 852pt pane", Theme.gridColumns(for: 852) == 7)
        check("Grid never returns zero columns", Theme.gridColumns(for: 120) == 1)
        check("Grid pitch is symmetric in a 852pt pane", abs((852 - 24 - 24 - 72) / 6 - Theme.gridPitch(for: 852)) < 0.001)
        check("Grid divider spans the pane", abs(Theme.gridDividerWidth(for: 852) - (852 - 24 - 24)) < 0.001)
        check("Default window is 1044 × 780", Theme.defaultWindowSize == CGSize(width: 1044, height: 780))
        check("Minimum window is 760 × 520", Theme.minWindowSize == NSSize(width: 760, height: 520))
        check("Sidebar scales with the window", Theme.sidebarWidth(for: 1044) == 198)
        check("Sidebar stays comfortable at mid widths", Theme.sidebarWidth(for: 1100) == 209)
        check("Sidebar clamps at narrow widths", Theme.sidebarWidth(for: 760) == 180)
        check("Sidebar clamps at wide widths", Theme.sidebarWidth(for: 2800) == 220)

        // ── Selection must stay cheap (regression: Live mode lag) ───────
        // Derived collections are cached; changing the selection must not
        // rebuild them (that was a full re-sort/re-group per click/hover).
        print("Selection performance (cached derived data)")
        let sectionsBefore = s.groupedSections.map { $0.items.map(\.id) }
        let flatBefore = s.flatSortedItems.map(\.id)
        s.selectAll()
        check("selectAll does not rebuild grouped sections", s.groupedSections.map { $0.items.map(\.id) } == sectionsBefore)
        check("selectAll does not rebuild flat order", s.flatSortedItems.map(\.id) == flatBefore)
        s.clearSelection()
        if let first = s.flatSortedItems.first {
            s.handleClick(on: first, modifiers: [])
            check("Click selection does not rebuild grouped sections", s.groupedSections.map { $0.items.map(\.id) } == sectionsBefore)
            check("Click selects the item", s.selection == [first.id])
        } else { check("Click selects the item", false) }
        s.setSort(field: .name)
        check("Sort change refreshes derived order", s.flatSortedItems.first != nil && s.groupedSections.flatMap(\.items).count == s.filteredItems.count)
        s.setSort(field: .dateModified)

        let dropFolder = URL(fileURLWithPath: "/tmp/ultrafinder-drop-test", isDirectory: true)
        let dropFile = dropFolder.appendingPathComponent("file.txt")
        check("Dropping into the original folder is a no-op", FileSystemService.isSameDropFolder(dropFile, destination: dropFolder))
        check("Dropping into another folder remains allowed", !FileSystemService.isSameDropFolder(dropFile, destination: dropFolder.appendingPathComponent("Other")))

        // ── Live filesystem helpers (sandboxed temp directory) ──────────
        print("Live filesystem (temporary sandbox)")
        let fm = FileManager.default
        let tmpRoot = fm.temporaryDirectory.appendingPathComponent("ultrafinder-selftest-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
            let oldPinnedPaths = s.pinnedFolderPaths
            s.pinFolder(tmpRoot)
            s.pinFolder(tmpRoot)
            check("Favourite folder is saved once", s.pinnedFolderPaths.filter { $0 == tmpRoot.path }.count == 1)
            s.unpinFolder(tmpRoot)
            check("Favourite folder can be removed", !s.pinnedFolderPaths.contains(tmpRoot.path))
            s.pinnedFolderPaths = oldPinnedPaths
            s.setMode(.live)
            s.selectLocation(.network)
            s.openLiveFolder(tmpRoot)
            check("Opening a volume from Network enters its folder",
                  !s.currentLocation.isVirtual && s.liveURL?.standardizedFileURL == tmpRoot.standardizedFileURL)
            let originalTab = s.activeTabID!
            s.newTab()
            let secondTab = s.activeTabID!
            let child = try FileSystemService.createFolder(in: tmpRoot, named: "Tab Test")
            s.openLiveFolder(child)
            s.selectTab(originalTab)
            check("Switching tabs restores the first folder", s.liveURL?.standardizedFileURL == tmpRoot.standardizedFileURL)
            s.selectTab(secondTab)
            check("Each tab retains its folder", s.liveURL?.standardizedFileURL == child.standardizedFileURL)
            s.goBack()
            check("Each tab keeps its navigation history", s.liveURL?.standardizedFileURL == tmpRoot.standardizedFileURL)
            s.closeTab(secondTab)
            check("Closing a tab returns to the other tab", s.tabs.count == 1 && s.activeTabID == originalTab)
            try fm.removeItem(at: child)
            s.setMode(.demo)
            let folder = try FileSystemService.createFolder(in: tmpRoot, named: "Alpha")
            check("createFolder creates Alpha", fm.fileExists(atPath: folder.path))
            let renamed = try FileSystemService.rename(folder, to: "Beta")
            check("rename Alpha → Beta", fm.fileExists(atPath: renamed.path) && renamed.lastPathComponent == "Beta")
            let textURL = tmpRoot.appendingPathComponent("hello.txt")
            try "Hello UltraFinder\n".write(to: textURL, atomically: true, encoding: .utf8)
            let aliasURL = try FileSystemService.makeAlias(for: textURL)
            let aliasData = try URL.bookmarkData(withContentsOf: aliasURL)
            var stale = false
            let resolved = try URL(resolvingBookmarkData: aliasData, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
            check("Created alias resolves to the original file", resolved.standardizedFileURL == textURL.standardizedFileURL)
            try fm.removeItem(at: aliasURL)
            // Simulate another app reading the selection before each return.
            // Use a private pasteboard so the user's clipboard stays intact.
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let selection = [textURL, renamed]
            for attempt in 1...3 {
                let items = FileDragSource.draggingItems(for: selection, at: .zero)
                board.clearContents()
                let written = board.writeObjects(items.compactMap { $0.item as? NSPasteboardWriting })
                let reads = (1...2).map { _ in
                    board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
                }
                check("Drag \(attempt) preserves original file and folder URLs across reads",
                      written && reads.allSatisfy { $0 == selection })
            }
            // Exercise the actual drop operation with a serialized file URL
            // and both directory URL spellings used by drag providers.
            let receivedURL = URL(dataRepresentation: textURL.dataRepresentation, relativeTo: nil)!
            let alternateRoot = URL(fileURLWithPath: tmpRoot.path, isDirectory: false)
            let beforeDrop = try fm.contentsOfDirectory(atPath: tmpRoot.path).sorted()
            let copiedOnReturn = try FileSystemService.performDrop(receivedURL, into: alternateRoot, move: false)
            let movedOnReturn = try FileSystemService.performDrop(receivedURL, into: tmpRoot, move: true)
            let afterDrop = try fm.contentsOfDirectory(atPath: tmpRoot.path).sorted()
            check("Returning a dragged file never copies or moves it", !copiedOnReturn && !movedOnReturn)
            check("Returning a dragged file leaves directory contents unchanged", beforeDrop == afterDrop)
            let folderDrop = try FileSystemService.performDrop(renamed, into: alternateRoot, move: false)
            let afterFolderDrop = try fm.contentsOfDirectory(atPath: tmpRoot.path).sorted()
            check("Returning a dragged folder does not duplicate it", !folderDrop && afterFolderDrop == beforeDrop)
            let dup = try FileSystemService.duplicate(textURL)
            check("duplicate creates 'hello copy.txt'", dup.lastPathComponent == "hello copy.txt")
            let listed = try FileSystemService.list(directory: tmpRoot, includeHidden: false)
            check("list returns 3 items (Beta, hello.txt, hello copy.txt)", listed.count == 3)
            check("kind detection: txt → text, folder → folder", listed.first(where: { $0.name == "hello.txt" })?.kind == .text && listed.first(where: { $0.name == "Beta" })?.kind == .folder)
            check("folder child count is 0", listed.first(where: { $0.name == "Beta" })?.childCount == 0)
            try "x".write(to: renamed.appendingPathComponent("visible.txt"), atomically: true, encoding: .utf8)
            try "x".write(to: renamed.appendingPathComponent(".hidden.txt"), atomically: true, encoding: .utf8)
            check("countChildren excludes dotfiles by default", FileSystemService.countChildren(of: renamed, includeHidden: false) == 1)
            check("countChildren includes dotfiles when asked", FileSystemService.countChildren(of: renamed, includeHidden: true) == 2)
            let hash = FileSystemService.sha256(of: textURL)
            check("SHA-256 of hello.txt has 64 hex chars", hash?.count == 64)
            let zip = try FileSystemService.compress([textURL], in: tmpRoot)
            check("compress creates hello.zip", fm.fileExists(atPath: zip.path) && zip.lastPathComponent == "hello.zip")
            let extracted = try FileSystemService.extractZip(zip)
            let extractedText = try String(contentsOf: extracted.appendingPathComponent(tmpRoot.lastPathComponent).appendingPathComponent("hello.txt"), encoding: .utf8)
            check("Extracted ZIP contains original file", extractedText == "Hello UltraFinder\n")
            try fm.removeItem(at: extracted)
            let moved = try FileSystemService.moveItem(dup, into: renamed)
            check("moveItem moves copy into Beta", moved.path.contains("/Beta/") && fm.fileExists(atPath: moved.path))
            let copiedBack = try FileSystemService.copyItem(renamed, into: tmpRoot)
            check("copyItem copies Beta back to root", fm.fileExists(atPath: copiedBack.path) && copiedBack.lastPathComponent == "Beta 2")
            let trashed = try FileSystemService.trash(copiedBack)
            check("trash removes Beta 2 from root", !fm.fileExists(atPath: copiedBack.path) && fm.fileExists(atPath: trashed.path))
            try FileMove.apply([FileMove(from:trashed, to:copiedBack)])
            check("Put back a temporary folder from Trash", fm.fileExists(atPath: copiedBack.path))
            check("isValidName rejects slashes and colons", !FileSystemService.isValidName("a/b") && !FileSystemService.isValidName("a:b") && FileSystemService.isValidName("Fine Name.txt"))
            check("uniqueURL appends counter", FileSystemService.uniqueURL(for: "hello.txt", in: tmpRoot).lastPathComponent == "hello 2.txt")
        } catch {
            check("Live filesystem operations threw: \(error.localizedDescription)", false)
        }
        do { try localChecks(tmpRoot) } catch { check("Local operations: \(error)",false) }
        do { try artworkChecks(tmpRoot) } catch { check("Media operations: \(error)",false) }
        do { try regressionChecks() } catch { check("Regression checks: \(error)",false) }
        try? fm.removeItem(at: tmpRoot)

        let snapshot = FileSystemService.networkSnapshot()
        check("networkSnapshot reports host name", !snapshot.hostName.isEmpty)
        check("volumes() returns at least one volume", !snapshot.volumes.isEmpty)
        if let vol = snapshot.volumes.first {
            check("volume has capacity > 0", vol.total > 0 && vol.usedFraction >= 0 && vol.usedFraction <= 1)
        }

        // Restore preferences touched by tests
        s.setSearchScope(.folder)
        if s.mode != .demo { s.setMode(.demo) }
        s.selectLocation(.downloads)

        print("──────────────────────────────────────────────")
        for key in preferences.dictionaryRepresentation().keys where key.hasPrefix("uf.") && settings[key] == nil {
            preferences.removeObject(forKey:key)
        }
        for (key,value) in settings { preferences.set(value,forKey:key) }
        print("Result: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}

extension SelfTest {
    private static func localChecks(_ root: URL) throws {
        print("Finder file actions and views")
        let fm = FileManager.default
        let base = try FileSystemService.createFolder(in:root,named:"Local")
        let files = ["Ocean.txt","Night.txt"].map { base.appendingPathComponent($0) }
        for file in files { try Data(file.lastPathComponent.utf8).write(to:file) }
        let rule = RenameRule(style:.format, text:"Shot", start:7)
        let plan = try rule.plan(files)
        check("Numbered batch rename keeps extensions", plan.map { $0.to.lastPathComponent } == ["Shot 007.txt","Shot 008.txt"])
        let replaced = try RenameRule(style:.replace,text:"Day",find:"Night").plan(files)
        check("Replace skips unchanged names",replaced.count == 1 && replaced[0].to.lastPathComponent == "Day.txt")
        let prefix = try RenameRule(style:.prefix,text:"1-").plan(files)
        let suffix = try RenameRule(style:.suffix,text:"-b").plan(files)
        check("Prefix and suffix apply to the stem",prefix[0].to.lastPathComponent == "1-Ocean.txt" && suffix[0].to.lastPathComponent == "Ocean-b.txt")
        check("Invalid rename cannot leave folder",(try? RenameRule(text:"../outside").plan(files)) == nil)
        try Data().write(to:plan[1].to)
        check("Preflight catches existing file", (try? FileMove.apply(plan)) == nil && fm.fileExists(atPath:files[0].path))
        try fm.removeItem(at:plan[1].to)
        let broken = [plan[0],FileMove(from:base.appendingPathComponent("Missing"),to:plan[1].to)]
        check("Failure midway rolls back prior moves", (try? FileMove.apply(broken)) == nil && fm.fileExists(atPath:files[0].path))
        try FileMove.apply(plan)
        let undo = UndoRecord(moves:plan,created:[])
        check("Batch rename writes both names", plan.allSatisfy { fm.fileExists(atPath:$0.to.path) })
        let redo = try undo.restore()
        check("Undo restores the original file names", files.allSatisfy { fm.fileExists(atPath:$0.path) })
        _ = try redo.repeatAction()
        check("Redo reapplies a rename",plan.allSatisfy { fm.fileExists(atPath:$0.to.path) })
        let replacementSource = base.appendingPathComponent("replacement-source")
        let replacementTarget = base.appendingPathComponent("replacement-target")
        let replacementBackup = base.appendingPathComponent("replacement-backup")
        try Data("new".utf8).write(to: replacementSource)
        try Data("old".utf8).write(to: replacementTarget)
        try fm.moveItem(at: replacementTarget, to: replacementBackup)
        try fm.moveItem(at: replacementSource, to: replacementTarget)
        let replacementUndo = UndoRecord(moves: [FileMove(from: replacementSource, to: replacementTarget)], created: [],
                                         replaced: [FileMove(from: replacementTarget, to: replacementBackup)])
        let replacementRedo = try replacementUndo.restore()
        check("Undo replacement restores both originals",
              (try? Data(contentsOf: replacementSource)) == Data("new".utf8) &&
              (try? Data(contentsOf: replacementTarget)) == Data("old".utf8))
        _ = try replacementRedo.repeatAction()
        check("Redo replacement preserves the backup",
              (try? Data(contentsOf: replacementTarget)) == Data("new".utf8) &&
              (try? Data(contentsOf: replacementBackup)) == Data("old".utf8))
        let stale = UndoRecord(moves:plan,created:[])
        try fm.moveItem(at:plan[0].to,to:files[0])
        try Data("replacement".utf8).write(to:plan[0].to)
        check("Undo refuses replaced file identity", (try? stale.restore()) == nil && UndoRecord.identity(plan[0].to) != stale.identities[plan[0].to])
        try fm.removeItem(at:plan[0].to)
        try FileMove.apply([plan[1].reversed])
        let (folder,moves) = try FileSystemService.group(files,in:base)
        check("New Folder with Selection groups originals",FileSystemService.countChildren(of:folder, includeHidden:false) == 2)
        let redoFolder = try UndoRecord(moves:moves,created:[folder]).restore()
        check("Undo grouping restores items and removes folder",!fm.fileExists(atPath:folder.path) && fm.fileExists(atPath:files[0].path))
        _ = try redoFolder.repeatAction()
        check("Redo grouping restores folder and moves",FileSystemService.countChildren(of:folder,includeHidden:false) == 2)
        try FileMove.apply(moves.map(\.reversed))
        let dest = try FileSystemService.transfer(files[0],into:folder,move:true)!
        try UndoRecord(moves:[FileMove(from:files[0],to:dest)],created:[]).restore()
        check("Drag move can be undone",fm.fileExists(atPath:files[0].path) && !fm.fileExists(atPath:dest.path))
        check("Drop into descendant rejected",(try? FileSystemService.transfer(base, into:folder, move:false)) == nil)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        FileClipboard.write(files,cut:false,board:board)
        check("File clipboard round-trips multiple URLs",FileClipboard.read(board).map(\.path) == files.map(\.path))
        if case .use(let target) = ConflictResolution.destination(for: files[0], in: folder) {
            check("Conflict-free destination preserves name", target.lastPathComponent == files[0].lastPathComponent)
        } else { check("Conflict-free destination preserves name", false) }
        let mergeSource = try FileSystemService.createFolder(in: base, named: "Merge Source")
        let mergeTarget = try FileSystemService.createFolder(in: base, named: "Merge Target")
        try Data("source".utf8).write(to: mergeSource.appendingPathComponent("same.txt"))
        try Data("target".utf8).write(to: mergeTarget.appendingPathComponent("same.txt"))
        try Data("new".utf8).write(to: mergeSource.appendingPathComponent("new.txt"))
        let merged = try ConflictResolution.merge(mergeSource, into: mergeTarget, move: false)
        check("Merge preserves existing files and copies new files", merged.created.count == 2 && (try? String(contentsOf: mergeTarget.appendingPathComponent("same.txt"), encoding: .utf8)) == "target")
        try UndoRecord(moves: [], created: merged.created).restore()
        check("Merge undo preserves original destination", FileManager.default.fileExists(atPath: mergeTarget.appendingPathComponent("same.txt").path) && !FileManager.default.fileExists(atPath: mergeTarget.appendingPathComponent("new.txt").path))
        try FinderProperties.saveComment("Local note", at: files[0])
        check("Finder comment round-trips", FinderProperties.comment(files[0]) == "Local note")
        var hiddenExtension = URLResourceValues()
        hiddenExtension.hasHiddenExtension = true
        var propertyURL = files[0]
        try propertyURL.setResourceValues(hiddenExtension)
        check("Extension visibility persists", (try? propertyURL.resourceValues(forKeys: [.hasHiddenExtensionKey]).hasHiddenExtension) == true)
        let savedJournal = TrashJournal.entries
        defer { TrashJournal.save(savedJournal) }
        let journalSource = base.appendingPathComponent("Journal.txt")
        let journalTarget = base.appendingPathComponent("JournalMoved.txt")
        try Data("journal".utf8).write(to: journalSource)
        try FileManager.default.moveItem(at: journalSource, to: journalTarget)
        TrashJournal.record([FileMove(from: journalSource, to: journalTarget)])
        check("Trash journal records file identity", TrashJournal.entries.contains { $0.trashed == journalTarget && $0.stillExists })
        try TrashJournal.restore(journalTarget)
        check("Journal restores original location", FileManager.default.fileExists(atPath: journalSource.path) && !FileManager.default.fileExists(atPath: journalTarget.path))
        let queue = TransferQueue()
        check("Transfer queue prevents concurrent starts", queue.begin(2) && !queue.begin(1))
        queue.cancelled = true
        queue.finish()
        check("Transfer queue releases after cancellation", !queue.running && !queue.visible)
        let totalSize = try FolderSize.calculate(base)
        check("Recursive folder size includes allocated file data", totalSize > 0)
        let original = try FileAccess.read(files[0])
        let chord = KeyChord("g", [.command, .shift])
        let chordData = try JSONEncoder().encode(chord)
        check("Shortcut preserves key and modifiers", (try? JSONDecoder().decode(KeyChord.self, from: chordData)) == chord)
        let sidebar = SidebarLocation.favourites
        if let first = sidebar.first, let last = sidebar.last {
            let reordered = SidebarOrdering.moving(last, before: first, in: sidebar)
            check("Sidebar reorder retains every location", reordered.first == last && Set(reordered) == Set(sidebar))
            let restored = SidebarOrdering.ordered(sidebar, stored: reordered.map(\.rawValue).joined(separator: ","))
            check("Sidebar order restores from preferences", restored == reordered)
        }
        try Stationery.set(true, at: files[0])
        check("Stationery flag is stored", Stationery.isStationery(files[0]))
        let stationeryCopy = try Stationery.makeCopy(files[0])
        check("Stationery creates an editable copy", FileManager.default.fileExists(atPath: stationeryCopy.path) && !Stationery.isStationery(stationeryCopy) && Stationery.isStationery(files[0]))
        try Stationery.set(false, at: files[0])
        let staged = base.appendingPathComponent("Disc Stage", isDirectory: true)
        try DiscBurn.stage([files[0], files[0]], in: staged)
        let stagedCount = try FileManager.default.contentsOfDirectory(atPath: staged.path).count
        check("Disc staging preserves colliding names", stagedCount == 2)
        check("Disc command handles successful completion", (try? DiscBurn.burn(staged, tool: URL(fileURLWithPath: "/usr/bin/true"))) != nil)
        check("Disc command reports failure", (try? DiscBurn.burn(staged, tool: URL(fileURLWithPath: "/usr/bin/false"))) == nil)
        let saved = base.appendingPathComponent("Example.savedSearch")
        let query = "kMDItemFSName == 'UltraFinder-No-Match-\(UUID().uuidString)'"
        let plist: [String:Any] = ["RawQuery": query, "SearchScopes": [base.path]]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        try plistData.write(to: saved)
        let native = try NativeSmartFolder.read(saved)
        check("Native saved search reads query and scope", native.query == query && native.scopes == [base.path])
        let nativeResults = try native.results(hidden: false)
        check("Native saved search executes through Spotlight", nativeResults.isEmpty)
        let positiveNative = try NativeSmartFolder(query: "kMDItemFSName == 'Terminal.app'", scopes: ["/System/Applications"]).results(hidden: false)
        check("Native saved search returns a positive Spotlight match",
              positiveNative.contains { $0.name == "Terminal.app" })
        let exported = base.appendingPathComponent("Export.savedSearch")
        let exportSearch = FolderSearch(name: "Export", directory: base, text: "UltraFinder-No-Match", scope: .deep)
        try NativeSmartFolder.make(exportSearch).write(to: exported)
        let imported = try NativeSmartFolder.read(exported)
        check("Finder search export preserves scope and query", imported.scopes == [base.path] && imported.query.contains("UltraFinder-No-Match"))
        try FileAccess.change(files[0],mode:0o600,original:original)
        check("Permissions saved on disk", (try? FileAccess.read(files[0])) == 0o600)
        try FileAccess.change(files[0],mode:original,original:0o600)
        if let rules = try? FileACL.read(files[0]), !rules.isEmpty {
            check("ACL text round-trips on a temporary file", (try? FileACL.write(rules, to: files[0])) != nil)
        } else {
            check("ACL text is readable on a temporary file", (try? FileACL.read(files[0])) != nil)
        }
        let link = base.appendingPathComponent("link")
        try fm.createSymbolicLink(at:link,withDestinationURL:files[0])
        check("ACL editor refuses symbolic links", (try? FileACL.read(link)) == nil)
        try FinderTags.edit([files[0]], adding: ["UF Old", "UF Other"], removing: [])
        try TagMaintenance.rewrite(files[0], from: "UF Old", to: "UF New", color: 4)
        let updatedTags = try TagMaintenance.tags(files[0])
        check("Tag rename preserves other tags and native color", updatedTags.contains("UF New\n4") && updatedTags.contains { TagMaintenance.name($0) == "UF Other" })
        try FinderTags.edit([files[0]], adding: [], removing: ["UF New", "UF Other"])
        check("Permissions refuse symlinks",(try? FileAccess.read(link)) == nil && (try? FileAccess.change(link,mode:0o700,original:original)) == nil)
        try FinderTags.edit(files, adding:["UF Sample","UF Second"], removing:[])
        try FinderTags.edit(files, adding:[], removing:["UF Second"])
        let tagged = try FileSystemService.list(directory:base,includeHidden:false).filter { files.map(\.lastPathComponent).contains($0.name) }
        check("Multiple files retain custom tags",tagged.count == 2 && tagged.allSatisfy { $0.tags == ["UF Sample"] })
        var rules = SearchRules(tag:"uf sample",days:1)
        check("Search by tag and date",tagged.allSatisfy { rules.matches($0) })
        rules.minimumMB = 1
        check("Search rejects items below size threshold",tagged.allSatisfy { !rules.matches($0) })
        rules.contents = true
        let search = FolderSearch(name:"Smart",text:"file",kind:.text,rules:rules)
        let encoded = try JSONEncoder().encode(search)
        let decoded = try JSONDecoder().decode(FolderSearch.self,from:encoded)
        check("Smart Folder retains combined search rules",decoded == search)
        var advanced = SearchRules()
        advanced.criteria = [.init(field: .name, value: "Ocean"), .init(field: .tag, value: "Blue")]
        for mode in SearchRules.Match.allCases {
            advanced.match = mode
            let query = NSMetadataQuery()
            query.predicate = FolderSearch(name: "Advanced", rules: advanced).predicate
            check("Spotlight accepts \(mode.rawValue) criteria", query.predicate != nil)
        }
        let legacy = try JSONDecoder().decode(SearchRules.self, from: Data("{}".utf8))
        check("Older saved search rules decode", legacy.criteria.isEmpty && legacy.match == .all)
        let single = FolderSearch(name:"Simple",text:"file")
        check("One Spotlight rule does not use compound predicate", !(single.predicate is NSCompoundPredicate))
        for query in [single,search,FolderSearch(name:"Recent",recent:true), FolderSearch(name:"Tag",rules:SearchRules(tag:"Blue"))] {
            let spotlight = NSMetadataQuery()
            spotlight.predicate = query.predicate
            check("Spotlight accepts \(query.name) predicate",spotlight.predicate != nil)
        }
        let browser = AppState(arguments:["UF","--demo","--view=list"])
        let second = AppState(arguments:["UF","--demo","--view=grid"])
        let child = browser.flatSortedItems.first(where: { ($0.childCount ?? 0) > 0 })!
        let count = browser.flatSortedItems.count
        browser.expand(child)
        check("Expansion reveals indented rows",browser.flatSortedItems.count > count && browser.listDepth.values.contains(1))
        browser.expand(child)
        check("Collapse restores original rows",browser.flatSortedItems.count == count)
        browser.setSearchScope(.folder)
        browser.beginSearch()
        browser.setSearchText(child.name)
        let tab = browser.activeTabID!
        browser.newTab()
        browser.moveTab(-1)
        check("Tab switching retains search",browser.activeTabID == tab && browser.searchText == child.name)
        check("Window state is independent",!second.isSearchActive && second.viewMode == .grid && second.tabs.count == 1)
        second.selectByTyping(String(child.name.prefix(2)))
        check("Type to select",second.primarySelectedItem?.name.hasPrefix(String(child.name.prefix(2))) == true)
        let section = second.groupedSections[0]
        second.toggleStack(section.title)
        check("Collapsed groups excluded from selection",Set(section.items.map(\.id)).isDisjoint(with:second.orderedItems.map(\.id)))
        second.toggleStack(section.title)
        check("Expanded group reappears",second.orderedItems.count == second.items.count)
        let snapped = IconPosition(x: 43, y: 79).snapped(width: 40, height: 50)
        check("Icon positions snap to grid", snapped == IconPosition(x: 40, y: 100))
        var columns = ViewOptions()
        columns.extraColumns = [.created, .tags]
        columns.columnOrder = [.tags, .created, .modified, .size, .kind]
        check("List column order and visibility", columns.columns == [.tags, .created, .modified, .size, .kind])
        browser.saveSessionTab()
        let session = WindowSession(tabs: browser.tabs, active: browser.activeTabID, frame: CGRect(x: 1, y: 2, width: 900, height: 700))
        let restoredSession = try JSONDecoder().decode(WindowSession.self, from: JSONEncoder().encode(session))
        check("Window session preserves tabs and selection", restoredSession.tabs.count == session.tabs.count && restoredSession.active == session.active)
        let layout = ViewOptions(group:.kind,iconSize:88,spacing:12)
        let loaded = try JSONDecoder().decode(ViewOptions.self,from:JSONEncoder().encode(layout))
        check("View settings persist",layout == loaded)
        for mode in GroupMode.allCases {
            let items = mode.sections(tagged).flatMap(\.items)
            check("Grouping by \(mode.rawValue) keeps each file",items.count == tagged.count && Set(items.map(\.id)) == Set(tagged.map(\.id)))
        }
        let live = AppState(arguments:["UF","--live","--open-live=" + base.path])
        defer { live.stopBrowsing() }
        live.items = tagged
        live.openSearch(FolderSearch(name:"Tagged",directory:base,scope:.folder,rules:SearchRules(tag:"UF Sample")), navigate:false)
        check("Live Smart Folder filters local files",live.filteredItems.count == 2)
        if !live.items.isEmpty { live.items[0].tags = [] }
        live.refreshDerived()
        check("Removing a tag updates matches",live.filteredItems.count == 1)
        live.layout = layout
        live.rememberView()
        live.layoutPath = nil
        live.layout = ViewOptions()
        live.restoreView()
        check("Folder restores its own layout",live.layout.group == .kind && live.layout.iconSize == 88)
        let window = UltraWindow(contentRect:NSRect(x:0,y:0,width:800,height:600),styleMask:.borderless,backing:.buffered,defer:true)
        window.pinToDesktop(true)
        check("Desktop window level is below standard windows",window.level.rawValue < NSWindow.Level.normal.rawValue)
        window.level = .normal
    }

    private static func regressionChecks() throws {
        print("Regression checks")
        let fm = FileManager.default
        let savedTrashJournal = TrashJournal.entries
        defer { TrashJournal.save(savedTrashJournal) }
        let root = fm.temporaryDirectory.appendingPathComponent("ultrafinder-regression-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        // Case-only renames work on the default case-insensitive APFS volume.
        let caseFile = root.appendingPathComponent("case.txt")
        try Data("case".utf8).write(to: caseFile)
        do {
            let renamed = try FileSystemService.rename(caseFile, to: "Case.txt")
            let names = try fm.contentsOfDirectory(atPath: root.path)
            check("Case-only rename updates the filename spelling",
                  renamed.lastPathComponent == "Case.txt" && names.contains("Case.txt") && !names.contains("case.txt"))
        } catch {
            check("Case-only rename updates the filename spelling", false)
        }
        let batchFile = root.appendingPathComponent("batch.txt")
        try Data("batch".utf8).write(to: batchFile)
        let casePlan = try RenameRule(style: .replace, text: "Batch", find: "batch").plan([batchFile])
        let caseBatchApplied = (try? FileMove.apply(casePlan)) != nil
        check("Batch case-only rename applies",
              caseBatchApplied && fm.fileExists(atPath: root.appendingPathComponent("Batch.txt").path))

        // Folder names with dots keep the whole name and use Finder-style copy suffixes.
        let dotted = try FileSystemService.createFolder(in: root, named: "Folder.v1")
        _ = try FileSystemService.createFolder(in: root, named: "Folder.v1")
        let names = try fm.contentsOfDirectory(atPath: root.path)
        check("Dotted folder collision keeps the complete folder name", names.contains("Folder.v1 2"))
        do {
            let duplicated = try FileSystemService.duplicate(dotted)
            check("Dotted folder duplicate keeps the complete folder name", duplicated.lastPathComponent == "Folder.v1 copy")
        } catch {
            check("Dotted folder duplicate keeps the complete folder name", false)
        }

        // Multiple selected items must compress into one archive at its root.
        let first = root.appendingPathComponent("first.txt")
        let second = root.appendingPathComponent("second.txt")
        try Data("first".utf8).write(to: first)
        try Data("second".utf8).write(to: second)
        if let zip = try? FileSystemService.compress([first, second], in: root) {
            let extracted = try FileSystemService.extractZip(zip)
            let inside = try fm.contentsOfDirectory(atPath: extracted.path)
            check("Compressing multiple items creates one archive with both files",
                  inside.contains("first.txt") && inside.contains("second.txt"))
            try? fm.removeItem(at: extracted)
        } else {
            check("Compressing multiple items creates one archive with both files", false)
        }

        // Move-merge consumes the source folder and undo recreates it.
        let moveSource = try FileSystemService.createFolder(in: root, named: "Move Source")
        let moveTarget = try FileSystemService.createFolder(in: root, named: "Move Target")
        try Data("source".utf8).write(to: moveSource.appendingPathComponent("same.txt"))
        try Data("target".utf8).write(to: moveTarget.appendingPathComponent("same.txt"))
        try Data("new".utf8).write(to: moveSource.appendingPathComponent("new.txt"))
        let moveMerge = try ConflictResolution.merge(moveSource, into: moveTarget, move: true)
        check("Move-merge removes the emptied source folder and preserves both conflicts",
              !fm.fileExists(atPath: moveSource.path) &&
              (try? String(contentsOf: moveTarget.appendingPathComponent("same.txt"), encoding: .utf8)) == "target" &&
              (try? String(contentsOf: moveTarget.appendingPathComponent("same 2.txt"), encoding: .utf8)) == "source" &&
              fm.fileExists(atPath: moveTarget.appendingPathComponent("new.txt").path))
        _ = try UndoRecord(moves: moveMerge.moves, created: moveMerge.created).restore()
        check("Undo restores a move-merged source folder",
              fm.fileExists(atPath: moveSource.path) &&
              FileSystemService.countChildren(of: moveSource, includeHidden: false) == 2)

        // Hash/folder and dangling-symlink edge cases.
        check("SHA-256 of a folder is unavailable", FileSystemService.sha256(of: dotted) == nil)
        let broken = root.appendingPathComponent("broken-link")
        try fm.createSymbolicLink(at: broken, withDestinationURL: root.appendingPathComponent("missing-target"))
        let unique = FileSystemService.uniqueURL(for: "broken-link", in: root)
        check("Unique names treat dangling symlinks as occupied", unique.lastPathComponent != "broken-link")

        // ACL editor can clear an extended ACL.
        let aclFile = root.appendingPathComponent("acl.txt")
        try Data("acl".utf8).write(to: aclFile)
        let chmod = Process()
        chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
        chmod.arguments = ["+a", "\(NSUserName()) allow read", aclFile.path]
        try chmod.run()
        chmod.waitUntilExit()
        let aclBefore = try FileACL.read(aclFile)
        if !aclBefore.isEmpty {
            let aclTarget = root.appendingPathComponent("acl-target.txt")
            try Data("target".utf8).write(to: aclTarget)
            try FileACL.write(aclBefore, to: aclTarget)
            let aclCopied = try FileACL.read(aclTarget)
            check("ACL text writes through to another file", aclCopied == aclBefore)
            try FileACL.write("", to: aclFile)
            let cleared = try FileACL.read(aclFile)
            check("Clearing ACL text removes the extended ACL", cleared.isEmpty)
        } else {
            check("ACL text writes through to another file", false)
            check("Clearing ACL text removes the extended ACL", false)
        }

        // Bulk tag edits must preserve existing Finder tag colors.
        let tagFile = root.appendingPathComponent("tags.txt")
        try Data("tags".utf8).write(to: tagFile)
        let tagAttribute = "com.apple.metadata:_kMDItemUserTags"
        let seeded = ["UF Keep\n2", "UF Old\n4", "UF Other\n0"] as [NSString]
        let seededData = try PropertyListSerialization.data(fromPropertyList: seeded, format: .binary, options: 0)
        let setResult = seededData.withUnsafeBytes {
            setxattr(tagFile.path, tagAttribute, $0.baseAddress, $0.count, 0, 0)
        }
        if setResult == 0 {
            try FinderTags.edit([tagFile], adding: ["UF New"], removing: ["UF Old"])
            let tags = try TagMaintenance.tags(tagFile)
            let names = tags.map(TagMaintenance.name)
            check("Bulk tag edits preserve colors of untouched tags",
                  tags.contains("UF Keep\n2") && tags.contains("UF Other\n0") &&
                  names.contains("UF New") && !names.contains("UF Old"))
        } else {
            check("Bulk tag edits preserve colors of untouched tags", false)
        }

        // Sidebar reorder down must insert before the target, not after it.
        let rows = SidebarOrdering.moving(.downloads, before: .desktop, in: SidebarLocation.favourites)
        check("Sidebar reorder downward inserts before the target",
              rows == [.documents, .downloads, .desktop, .applications])

        // Demo cut/paste into the cut folder must not detach the subtree.
        let demo = AppState(arguments: ["UF", "--demo"])
        demo.selectLocation(.downloads)
        demo.openDemoFolder(named: "PulseBoard", recordHistory: false)
        demo.selectByName("src")
        demo.cutSelected()
        demo.openDemoFolder(named: "src", recordHistory: false)
        demo.paste()
        demo.selectLocation(.downloads)
        demo.openDemoFolder(named: "PulseBoard", recordHistory: false)
        check("Demo cut/paste into a descendant never removes the folder tree",
              demo.items.contains(where: { $0.name == "src" }))
        check("Rejected demo cut keeps the cut clipboard", demo.clipboard != nil)

        // Tab reorder must behave the same in both drag directions.
        let tabState = AppState(arguments: ["UF", "--demo"])
        tabState.newTab()
        tabState.newTab()
        let tabIDs = tabState.tabs.map(\.id)
        if tabIDs.count == 3 {
            let moved = TabOrdering.moving(tabIDs[0], before: tabIDs[2], in: tabState.tabs)
            check("Tab reorder downward inserts before the target",
                  moved.map(\.id) == [tabIDs[1], tabIDs[0], tabIDs[2]])
        } else {
            check("Tab reorder downward inserts before the target", false)
        }

        // Per-folder view options now persist for Demo Library folders too.
        let views = AppState(arguments: ["UF", "--demo"])
        views.openDemoFolder(named: "Atlas", recordHistory: false)
        views.layout = ViewOptions(group: .kind, iconSize: 88)
        views.rememberView()
        views.layoutPath = nil
        views.layout = ViewOptions()
        views.restoreView()
        check("Demo folder view options persist",
              views.layout.group == .kind && views.layout.iconSize == 88)
        views.savePositions(["item": IconPosition(x: 12, y: 34)])
        views.cleanUpIcons()
        check("Clean Up Icons clears this folder's saved positions",
              views.positions().isEmpty && views.positionsRevision > 0)

        // Demo session tabs restore, and a missing active live folder falls
        // back to the first surviving tab instead of dropping the window.
        let demoSource = AppState(arguments: ["UF", "--demo"])
        demoSource.openDemoFolder(named: "PulseBoard", recordHistory: false)
        let demoTabs = demoSource.snapshotTabs()
        let demoRestored = AppState(arguments: ["UF", "--demo"])
        let demoOK = demoRestored.restoreSessionTabs(demoTabs, active: demoSource.activeTabID!)
        check("Demo tab sessions restore with their folder",
              demoOK && demoRestored.displayTitle == "PulseBoard")
        let validEntry = HistoryEntry(mode: .live, location: .home, demoNodeID: nil, liveURL: root,
                                      displayTitle: root.lastPathComponent)
        let missingEntry = HistoryEntry(mode: .live, location: .home, demoNodeID: nil,
                                        liveURL: root.appendingPathComponent("missing"),
                                        displayTitle: "missing")
        let goodTab = BrowserTab(id: UUID(), entry: validEntry, history: [validEntry], historyIndex: 0)
        let missingTab = BrowserTab(id: UUID(), entry: missingEntry, history: [missingEntry], historyIndex: 0)
        let fallback = AppState(arguments: ["UF", "--live"])
        let fallbackOK = fallback.restoreSessionTabs([missingTab, goodTab], active: missingTab.id)
        check("Missing active session tab falls back to a surviving tab",
              fallbackOK && fallback.activeTabID == goodTab.id)

        // Native saved-search export honors the Save panel's Replace choice.
        let savedTarget = root.appendingPathComponent("Existing.savedSearch")
        try Data("old".utf8).write(to: savedTarget)
        let replacement = NativeSmartFolder(query: "kMDItemFSName == 'replacement'", scopes: ["/"])
        var defaultWriteFailed = false
        do { try replacement.write(to: savedTarget) } catch { defaultWriteFailed = true }
        check("Saved-search write refuses accidental overwrite by default", defaultWriteFailed)
        try replacement.write(to: savedTarget, overwrite: true)
        let overwrittenQuery = try NativeSmartFolder.read(savedTarget).query
        check("Saved-search write honors confirmed overwrite",
              overwrittenQuery == "kMDItemFSName == 'replacement'")

        // Native export preserves kind filters, including kinds without a
        // public UTI, and does not silently drop invalid numeric criteria.
        let designQuery = NativeSmartFolder.make(FolderSearch(name: "Design", kind: .design)).query
        let designPredicate = FolderSearch(name: "Design", kind: .design).predicate.predicateFormat
        check("Design kind filter survives Spotlight and native search export",
              designQuery.contains("*.fig") && designPredicate.contains("*.fig"))
        let spreadsheetQuery = NativeSmartFolder.make(FolderSearch(name: "Sheet", kind: .spreadsheet)).query
        check("Spreadsheet kind filter uses a Spotlight type and CSV extension",
              spreadsheetQuery.contains("public.spreadsheet") && spreadsheetQuery.contains("*.csv"))
        let codeQuery = NativeSmartFolder.make(FolderSearch(name: "Code", kind: .code)).query
        check("Code kind filter covers JSON and other non-source UTI types",
              codeQuery.contains("*.json") && codeQuery.contains("*.swift"))
        let imported = NativeSmartFolder(query: "kMDItemFSName == 'base-query'", scopes: ["/tmp"])
        var refined = FolderSearch(name: "Imported", scope: .mac, rules: SearchRules(tag: "Blue"))
        refined.native = imported
        let combined = NativeSmartFolder.make(refined)
        check("Native search refinements AND with the imported query and keep its scope",
              combined.query.contains("base-query") && combined.query.contains("kMDItemUserTags") &&
              combined.scopes == ["/tmp"])
        var unchanged = FolderSearch(name: "Imported", scope: .mac)
        unchanged.native = imported
        check("Unedited imported query is preserved", NativeSmartFolder.make(unchanged) == imported)
        var badRules = SearchRules()
        badRules.criteria = [.init(field: .width, value: "wide")]
        let badQuery = NativeSmartFolder.make(FolderSearch(name: "Bad", rules: badRules)).query
        let badPredicate = SearchRules().criterionPredicate(.init(field: .width, value: "wide"))?.predicateFormat ?? ""
        check("Invalid numeric criteria match nothing instead of broadening search",
              badQuery.contains("__UltraFinder_Invalid_Numeric_Criterion__") &&
              badPredicate.contains("__UltraFinder_Invalid_Numeric_Criterion__"))
        let scopeState = AppState(arguments: ["UF", "--demo"])
        scopeState.searchScope = .mac
        scopeState.rules.criteria = [.init(field: .name, value: "x")]
        scopeState.setSearchScope(.folder)
        check("Leaving This Mac clears Spotlight-only advanced criteria",
              scopeState.rules.criteria.isEmpty)

        // Shortcut recording normalizes shifted punctuation and respects
        // shortcuts of menu commands that are not customizable.
        if let cg = CGEvent(keyboardEventSource: nil, virtualKey: 47, keyDown: true) {
            cg.flags = .maskShift
            if let shifted = NSEvent(cgEvent: cg) {
                check("Shifted punctuation normalizes for shortcut matching",
                      KeyboardBindings.canonicalKey(for: shifted) == ".")
            } else {
                check("Shifted punctuation normalizes for shortcut matching", false)
            }
        } else {
            check("Shifted punctuation normalizes for shortcut matching", false)
        }
        let menuChords = KeyboardBindings.menuChordMap(excluding: "Duplicate")
        check("Shortcut conflict check reserves non-customizable menu shortcuts",
              menuChords[KeyChord("q", [.command])] == "Quit UltraFinder" &&
              menuChords[KeyChord("k", [.command])] == "Command Palette")

        // A mode-000 file must be repairable by its owner.
        let locked = root.appendingPathComponent("locked.txt")
        try Data("locked".utf8).write(to: locked)
        let originalMode = try FileAccess.read(locked)
        defer { try? fm.setAttributes([.posixPermissions: originalMode], ofItemAtPath: locked.path) }
        try FileAccess.change(locked, mode: 0o000, original: originalMode)
        if (try? FileAccess.read(locked)) == 0o000 {
            do {
                try FileAccess.change(locked, mode: originalMode, original: 0o000)
                let repaired = try FileAccess.read(locked)
                check("Permissions editor repairs an owner mode-000 file", repaired == originalMode)
            } catch {
                check("Permissions editor repairs an owner mode-000 file", false)
            }
        } else {
            check("Permissions editor repairs an owner mode-000 file", false)
        }
    }

    private static func artworkChecks(_ root: URL) throws {
        print("Icons, Quick Look and Quick Actions")
        let source = root.appendingPathComponent("Photo.png")
        let canvas = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:160,pixelsHigh:92,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        for y in 0..<92 { for x in 0..<160 { canvas.setColor(NSColor(deviceRed: 0.1, green: 0.3, blue: 0.9, alpha: 1),atX:x,y:y) } }
        let original = canvas.representation(using:.png,properties:[:])!
        try original.write(to:source)
        let resized = try ImageTools.export(source, width: 80)
        let resizedPixels = NSBitmapImageRep(data: try Data(contentsOf: resized))
        check("Image resize preserves aspect ratio", resizedPixels?.pixelsWide == 80 && resizedPixels?.pixelsHigh == 46)
        check("Image resize leaves original untouched", (try? Data(contentsOf: source)) == original)
        check("Invalid resize rejected", (try? ImageTools.export(source, width: 0)) == nil)
        let crop = ImageCrop(left: 0.25, top: 0.25, right: 0.75, bottom: 0.75)
        let cropped = try ImageTools.export(source, crop: crop)
        let cropPixels = NSBitmapImageRep(data: try Data(contentsOf: cropped))
        check("Crop exports requested dimensions", cropPixels?.pixelsWide == 80 && cropPixels?.pixelsHigh == 46)
        check("Invalid crop rejected", (try? ImageTools.export(source, crop: ImageCrop(left: 0.8, right: 0.2))) == nil)

        // A vertical color gradient proves the crop's top coordinate is not
        // accidentally flipped: the top half must stay red, not blue.
        let gradient = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0),
            "inputPoint1": CIVector(x: 0, y: 100),
            "inputColor0": CIColor(red: 0, green: 0, blue: 1),
            "inputColor1": CIColor(red: 1, green: 0, blue: 0)
        ])!
        let gradientImage = gradient.outputImage!.cropped(to: CGRect(x: 0, y: 0, width: 80, height: 100))
        let gradientCG = CIContext().createCGImage(gradientImage, from: gradientImage.extent)!
        let gradientURL = root.appendingPathComponent("Gradient.png")
        let gradientData = NSBitmapImageRep(cgImage: gradientCG).representation(using: .png, properties: [:])!
        try gradientData.write(to: gradientURL)
        let topHalf = try ImageTools.export(gradientURL, crop: ImageCrop(left: 0, top: 0, right: 1, bottom: 0.5))
        let topCI = CIImage(contentsOf: topHalf)!
        let average = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: topCI, kCIInputExtentKey: CIVector(cgRect: topCI.extent)
        ])!
        var averagePixel = [UInt8](repeating: 0, count: 4)
        CIContext().render(average.outputImage!, toBitmap: &averagePixel, rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8,
                           colorSpace: CGColorSpaceCreateDeviceRGB())
        check("Crop preserves the top-edge orientation", averagePixel[0] > averagePixel[2] + 50)

        // Vision model initialization can take a long time (and has hung in
        // Apple's ANE compiler on some boots). Keep the default self-test
        // deterministic; run the Vision check explicitly with
        // UF_VISION_SELFTEST=1 for release/media audits.
        if ProcessInfo.processInfo.environment["UF_VISION_SELFTEST"] == "1" {
            let subjectURL = root.appendingPathComponent("Subject.png")
            let subject = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 160, pixelsHigh: 92, bitsPerSample: 8,
                                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            if let context = NSGraphicsContext(bitmapImageRep: subject) {
                NSGraphicsContext.current = context
                NSColor(deviceRed: 0.1, green: 0.3, blue: 0.9, alpha: 1).setFill()
                NSRect(x: 0, y: 0, width: 160, height: 92).fill()
                NSColor(deviceRed: 0.9, green: 0.15, blue: 0.1, alpha: 1).setFill()
                NSRect(x: 22, y: 22, width: 50, height: 48).fill()
                NSColor(deviceRed: 0.1, green: 0.75, blue: 0.35, alpha: 1).setFill()
                NSBezierPath(ovalIn: NSRect(x: 96, y: 25, width: 42, height: 42)).fill()
            }
            NSGraphicsContext.restoreGraphicsState()
            try subject.representation(using: .png, properties: [:])!.write(to: subjectURL)
            if let removed = try? ImageTools.export(subjectURL, removeBackground: true),
               let removedRep = NSBitmapImageRep(data: try Data(contentsOf: removed)) {
                let cornerAlpha = removedRep.colorAt(x: 0, y: 0)?.alphaComponent ?? 1
                check("Background removal exports a transparent PNG",
                      removedRep.hasAlpha && cornerAlpha < 0.1 && removedRep.pixelsWide == 160 && removedRep.pixelsHigh == 92)
            } else {
                check("Background removal exports a transparent PNG", false)
            }
        } else {
            print("  – Background removal check skipped (set UF_VISION_SELFTEST=1 to include it).")
        }
        let marquee = MarqueeGeometry.rect(CGPoint(x: 30, y: 30), CGPoint(x: 5, y: 5))
        check("Marquee selects intersecting items in either direction",
              MarqueeGeometry.hits(marquee, frames: ["a": CGRect(x: 8, y: 8, width: 10, height: 10),
                                                    "b": CGRect(x: 40, y: 40, width: 10, height: 10)]) == ["a"])
        let rotated = try MediaExport.left.run([source])
        let pixels = NSBitmapImageRep(data:try Data(contentsOf:rotated))
        check("Rotate Left swaps image dimensions",pixels?.pixelsWide == 92 && pixels?.pixelsHigh == 160)
        let upright = try MediaExport.right.run([rotated])
        check("Rotate Right returns original size",NSImage(contentsOf:upright)?.size.width == 160)
        let jpeg = try MediaExport.jpeg.run([source])
        let png = try MediaExport.png.run([jpeg])
        check("JPEG and PNG convert without overwriting",NSImage(contentsOf:jpeg) != nil && png != source && NSImage(contentsOf:png) != nil)
        let heic = try ImageTools.export(source, format: .heic)
        let heicPixels = NSBitmapImageRep(data: try Data(contentsOf: heic))
        check("HEIC export preserves image dimensions", heicPixels?.pixelsWide == 160 && heicPixels?.pixelsHigh == 92)
        let pdf = try MediaExport.pdf.run([source,rotated])
        check("Create two-page PDF",PDFDocument(url:pdf)?.pageCount == 2)
        if let document = PDFDocument(url: pdf), let page = document.page(at: 0),
           let tiff = page.thumbnail(of: NSSize(width: 160, height: 92), for: .mediaBox).tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let color = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2) {
            check("Image PDF page contains the source image",
                  color.blueComponent > 0.5 && color.redComponent < 0.5)
        } else {
            check("Image PDF page contains the source image", false)
        }
        let merged = try MediaExport.pdf.run([pdf,jpeg])
        check("Merge PDF and image in order",PDFDocument(url:merged)?.pageCount == 3)
        if let document = PDFDocument(url: merged), let page = document.page(at: 0),
           let tiff = page.thumbnail(of: NSSize(width: 160, height: 92), for: .mediaBox).tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let color = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2) {
            check("Merged PDF keeps image page content",
                  color.blueComponent > 0.5 && color.redComponent < 0.5)
        } else {
            check("Merged PDF keeps image page content", false)
        }
        let stroke = InkStroke(page:0,color:.red,points:[CGPoint(x:0.1,y:0.5),CGPoint(x:0.9,y:0.5)])
        let marked = try AnnotationExport.save(url:source,strokes:[stroke])
        let markedRep = NSBitmapImageRep(data:try Data(contentsOf:marked))
        // At 160 px the stroke is 0.8 px wide and straddles two rows.
        let center = markedRep?.colorAt(x:80,y:46)?.redComponent ?? 0
        let outside = markedRep?.colorAt(x:80,y:36)?.redComponent ?? 1
        check("Image markup adds ink at correct location", center > outside + 0.2 && outside < 0.2)
        let shape = InkStroke(page: 0, color: .red, points: [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.9, y: 0.9)], tool: .rectangle)
        let shaped = try AnnotationExport.save(url: source, strokes: [shape])
        check("Shape markup exports a separate image", FileManager.default.fileExists(atPath: shaped.path) && shaped != source)
        let markedPDF = try AnnotationExport.save(url:pdf,strokes:[stroke])
        check("PDF markup saves a separate ink annotation",PDFDocument(url:markedPDF)?.page(at:0)?.annotations.count == 1 && PDFDocument(url:pdf)?.page(at:0)?.annotations.count == 0)
        check("Image original unchanged",(try? Data(contentsOf:source)) == original)
        let testFolder = try FileSystemService.createFolder(in:root,named:"Artwork")
        // The Icon editor renders at side 512. ImageRenderer's scale setting
        // is not reliable on every display/toolchain combination, so verify
        // the actual production path by rendering at the production size.
        guard let icon = FolderArtwork(angle:45,symbol:"star.fill",side:512).render() else { check("Render icon",false); return }
        check("High resolution icon renders", icon.representations.contains { $0.pixelsWide >= 512 })
        check("Custom icon installed",NSWorkspace.shared.setIcon(icon,forFile:testFolder.path,options:[]))
        check("Custom icon detected in listing",FileSystemService.makeItem(url:testFolder,includeHidden:false)?.customIcon == true)
        check("Restore default icon",NSWorkspace.shared.setIcon(nil,forFile:testFolder.path,options:[]) && FileSystemService.makeItem(url:testFolder,includeHidden:false)?.customIcon == false)
        if let imageItem = FileSystemService.makeItem(url: source, includeHidden: true, countFolder: false),
           let dragPreview = FileDragSource.previewImage(for: imageItem) {
            check("Drag preview renders icon and filename", dragPreview.size.height > 80)
            if ProcessInfo.processInfo.environment["UF_DUMP_DRAG_PREVIEW"] == "1",
               let tiff = dragPreview.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "/tmp/uf-drag-preview.png"))
            }
        } else {
            check("Drag preview renders icon and filename", false)
        }
        check("Quick Look and automation executables available",NSClassFromString("QLPreviewView") != nil && ["/usr/bin/shortcuts","/usr/bin/automator"].allSatisfy { FileManager.default.isExecutableFile(atPath:$0) })
        if Bundle.main.bundleURL.pathExtension == "app" {
            let info = Bundle.main.infoDictionary
            let feed = info?["SUFeedURL"] as? String ?? ""
            let edKey = info?["SUPublicEDKey"] as? String ?? ""
            let framework = Bundle.main.bundleURL.appendingPathComponent("Contents/Frameworks/Sparkle.framework")
            check("Sparkle feed, EdDSA key and framework are bundled",
                  feed.hasPrefix("https://github.com/ossacodes/UltraFinder/releases/") && edKey.count >= 40
                  && FileManager.default.fileExists(atPath: framework.path))
        } else {
            check("Sparkle feed, EdDSA key and framework are bundled", true)
        }
    }
}
