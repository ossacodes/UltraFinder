import AppKit
import SwiftUI

@MainActor
enum FileClipboard {
    private static var cutChange: Int?
    static func write(_ urls: [URL], cut: Bool, board: NSPasteboard = .general) {
        guard !urls.isEmpty else { return }
        board.clearContents()
        if board.writeObjects(urls.map { $0 as NSURL }) && board.name == NSPasteboard.general.name {
            cutChange = cut ? board.changeCount : nil
        }
    }
    static func read(_ board: NSPasteboard = .general) -> [URL] {
        board.readObjects(forClasses:[NSURL.self], options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []
    }
    static var isCut: Bool { cutChange == NSPasteboard.general.changeCount }
    static func finishMove() { cutChange = nil }
    static func clear(_ board: NSPasteboard = .general) {
        board.clearContents()
        if board.name == NSPasteboard.general.name { cutChange = nil }
    }
}

extension FileSystemService {
    static func group(_ urls: [URL], in directory: URL) throws -> (URL,[FileMove]) {
        guard !urls.isEmpty, urls.allSatisfy({ isSameDropFolder($0, destination: directory) }) else {
            throw FileSystemError.generic("Choose items from one folder.")
        }
        let folder = try createFolder(in: directory, named: "New Folder")
        let moves = urls.map { FileMove(from: $0, to: folder.appendingPathComponent($0.lastPathComponent, isDirectory: $0.hasDirectoryPath)) }
        do { try FileMove.apply(moves) }
        catch {
            // rmdir only removes the empty directory if rollback succeeded.
            _ = rmdir(folder.path)
            throw error
        }
        return (folder,moves)
    }
}

extension AppState {
    func groupSelection() {
        guard mode == .live, let destination = currentBrowsingURL else { return }
        do {
            let (folder, moves) = try FileSystemService.group(selectedItems.compactMap(\.url), in: destination)
            recordMoves(moves, created: [folder])
            _ = removeVisibleLiveItems(moves.map(\.from))
            if !upsertLiveItems([folder]) { loadCurrent() }
            showToast("Moved \(moves.count) items into \(folder.lastPathComponent)")
        } catch { showToast(error.localizedDescription, symbol: "exclamationmark.triangle") }
    }

    func moveTab(_ delta: Int) {
        guard let index = tabs.firstIndex(where: { $0.id == activeTabID }), tabs.count > 1 else { return }
        let next = (index + delta + tabs.count) % tabs.count
        selectTab(tabs[next].id)
    }

    func selectByTyping(_ input: String) {
        guard !input.isEmpty, input.first?.isLetter == true || input.first?.isNumber == true else { return }
        let now = Date()
        typePrefix = now.timeIntervalSince(lastTypeDate) < 0.9 ? typePrefix + input : input
        lastTypeDate = now
        if let found = orderedItems.first(where: { $0.name.localizedLowercase.hasPrefix(typePrefix.localizedLowercase) }) {
            selectOnly(found)
            scrollTarget = found.id
        }
    }

    func toggleStack(_ title: String) {
        if !collapsedGroups.insert(title).inserted { collapsedGroups.remove(title) }
        refreshDerived()
        selection.formIntersection(Set(orderedItems.map(\.id)))
    }
}

extension AppDelegate {
    func desktopWindow() {
        guard let url = SidebarLocation.desktop.liveURL(home: FileManager.default.homeDirectoryForCurrentUser) else { return }
        let args = ["UltraFinder","--live","--open-live=" + url.path,"--view=grid"]
        let browser = AppState(arguments:args)
        browser.viewMode = .grid
        browser.layout.group = .kind
        browser.refreshDerived()
        openMainWindow(args:args, browser:browser)
        windows.last?.pinToDesktop(true)
    }
}

extension UltraWindow {
    func pinToDesktop(_ flag: Bool) {
        if flag {
            level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            browser?.showToast("On Desktop · Use Window to unpin", symbol:"desktopcomputer")
        } else {
            level = .normal
            collectionBehavior = [.fullScreenPrimary]
            makeKeyAndOrderFront(nil)
        }
    }
}
