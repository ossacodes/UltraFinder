import Foundation
import AppKit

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
        let s = AppState.shared

        // ── Demo library ────────────────────────────────────────────────
        print("Demo Library")
        if s.mode != .demo { s.setMode(.demo) }
        s.selectLocation(.downloads)
        check("Downloads root has 12 folders", s.items.count == 12 && s.items.allSatisfy(\.isFolder))
        let sectionCounts = s.groupedSections.map { "\($0.bucket.rawValue):\($0.items.count)" }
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
            let folder = try FileSystemService.createFolder(in: tmpRoot, named: "Alpha")
            check("createFolder creates Alpha", fm.fileExists(atPath: folder.path))
            let renamed = try FileSystemService.rename(folder, to: "Beta")
            check("rename Alpha → Beta", fm.fileExists(atPath: renamed.path) && renamed.lastPathComponent == "Beta")
            let textURL = tmpRoot.appendingPathComponent("hello.txt")
            try "Hello UltraFinder\n".write(to: textURL, atomically: true, encoding: .utf8)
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
            let moved = try FileSystemService.moveItem(dup, into: renamed)
            check("moveItem moves copy into Beta", moved.path.contains("/Beta/") && fm.fileExists(atPath: moved.path))
            let copiedBack = try FileSystemService.copyItem(renamed, into: tmpRoot)
            check("copyItem copies Beta back to root", fm.fileExists(atPath: copiedBack.path) && copiedBack.lastPathComponent == "Beta 2")
            let trashed = try FileSystemService.trash(copiedBack)
            check("trash removes Beta 2 from root", !fm.fileExists(atPath: copiedBack.path) && fm.fileExists(atPath: trashed.path))
            check("isValidName rejects slashes and colons", !FileSystemService.isValidName("a/b") && !FileSystemService.isValidName("a:b") && FileSystemService.isValidName("Fine Name.txt"))
            check("uniqueURL appends counter", FileSystemService.uniqueURL(for: "hello.txt", in: tmpRoot).lastPathComponent == "hello 2.txt")
        } catch {
            check("Live filesystem operations threw: \(error.localizedDescription)", false)
        }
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
        print("Result: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
