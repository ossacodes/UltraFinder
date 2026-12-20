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
            guard let browser = window.browser, browser.mode == .live else { return nil }
            browser.saveSessionTab()
            return WindowSession(tabs: browser.tabs, active: browser.activeTabID, frame: window.frame)
        }
        if !sessions.isEmpty { try? SessionStore.save(sessions) }
    }

    func restoreSessions() -> Bool {
        guard UserDefaults.standard.bool(forKey: "uf.restoreWindows") else { return false }
        var restored = false
        for session in SessionStore.read() {
            guard let tab = session.tabs.first(where: { $0.id == session.active }),
                  let url = tab.entry.liveURL, FileManager.default.fileExists(atPath: url.path) else { continue }
            let args = ["UltraFinder", "--live", "--open-live=" + url.path]
            let browser = AppState(arguments: args)
            browser.restoreSessionTabs(session.tabs, active: tab.id)
            openMainWindow(args: args, browser: browser)
            windows.last?.setFrame(session.frame, display: true)
            restored = true
        }
        return restored
    }
}
