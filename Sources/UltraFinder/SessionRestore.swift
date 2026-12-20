import AppKit

struct WindowSession: Codable {
    var tabs: [BrowserTab]
    var active: UUID?
    var frame: CGRect
}

enum SessionStore {
    static let key = "uf.windowSessions"
    static func read() -> [WindowSession] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([WindowSession].self, from: data)) ?? []
    }
    static func save(_ sessions: [WindowSession]) throws {
        UserDefaults.standard.set(try JSONEncoder().encode(sessions), forKey: key)
    }
}

extension AppDelegate {
    func saveSessions() {
        guard UserDefaults.standard.bool(forKey: "uf.restoreWindows") else { return }
        let sessions = windows.compactMap { window -> WindowSession? in
            guard let browser = window.browser else { return nil }
            browser.saveSessionTab()
            return WindowSession(tabs: browser.tabs, active: browser.activeTabID, frame: window.frame)
        }
        // Always write the current set. Writing only non-empty sessions left
        // stale windows in UserDefaults after demo-only or empty quits.
        try? SessionStore.save(sessions)
    }

    func restoreSessions() -> Bool {
        guard UserDefaults.standard.bool(forKey: "uf.restoreWindows") else { return false }
        var restored = false
        for session in SessionStore.read() {
            let tabs = session.tabs.filter { tab in
                guard tab.entry.mode == .live else { return true }
                guard let url = tab.entry.liveURL else { return false }
                return FileManager.default.fileExists(atPath: url.path)
            }
            // If the active tab's folder vanished, keep the window and choose
            // the first surviving tab instead of discarding the whole window.
            guard let selected = tabs.first(where: { $0.id == session.active }) ?? tabs.first else { continue }
            let args: [String]
            if selected.entry.mode == .live, let url = selected.entry.liveURL {
                args = ["UltraFinder", "--live", "--open-live=" + url.path]
            } else {
                args = ["UltraFinder", "--demo"]
            }
            let browser = AppState(arguments: args)
            guard browser.restoreSessionTabs(session.tabs, active: selected.id) else { continue }
            openMainWindow(args: args, browser: browser)
            if let window = windows.last {
                window.setFrame(constrainedFrame(session.frame), display: true)
            }
            restored = true
        }
        return restored
    }

    private func constrainedFrame(_ frame: CGRect) -> CGRect {
        guard !frame.isNull, !frame.isEmpty else { return frame }
        if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) { return frame }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return frame }
        let size = NSSize(width: min(frame.width, screen.visibleFrame.width),
                          height: min(frame.height, screen.visibleFrame.height))
        let visible = screen.visibleFrame
        return CGRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                      width: size.width, height: size.height)
    }
}
