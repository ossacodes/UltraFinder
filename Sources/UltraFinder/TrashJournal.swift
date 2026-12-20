import AppKit

struct TrashEntry: Codable {
    let original: URL
    let trashed: URL
    let device: UInt64
    let inode: UInt64
    let date: Date
    static func identity(_ url: URL) -> (UInt64, UInt64)? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return (UInt64(info.st_dev), UInt64(info.st_ino))
    }
    var stillExists: Bool {
        guard let id = Self.identity(trashed) else { return false }
        return id.0 == device && id.1 == inode
    }
}

enum TrashJournal {
    static let key = "uf.trashJournal"
    static var entries: [TrashEntry] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([TrashEntry].self, from: data)) ?? []
    }
    static func save(_ entries: [TrashEntry]) {
        if let data = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(data, forKey: key) }
    }
    static func record(_ moves: [FileMove]) {
        var all = entries.filter(\.stillExists)
        for move in moves {
            if let id = TrashEntry.identity(move.to) {
                all.removeAll { $0.trashed == move.to }
                all.append(TrashEntry(original: move.from, trashed: move.to, device: id.0, inode: id.1, date: Date()))
            }
        }
        save(all)
    }
    static func restore(_ url: URL) throws {
        guard let entry = entries.first(where: { $0.trashed.standardizedFileURL == url.standardizedFileURL && $0.stillExists }) else {
            throw FileSystemError.generic("The original location is unavailable.")
        }
        try FileMove.apply([FileMove(from: url, to: entry.original)])
        save(entries.filter { $0.trashed != entry.trashed })
    }
    static func expired(now: Date = Date()) -> [TrashEntry] {
        entries.filter { $0.stillExists && now.timeIntervalSince($0.date) >= 30 * 86400 }
    }
}

extension AppState {
    /// Deletes already-confirmed items and patches only the affected visible
    /// rows. The caller owns any confirmation UI.
    @discardableResult
    func deletePermanently(_ urls: [URL]) -> Int {
        var failures = 0
        var removed = [URL]()
        for url in urls {
            do {
                try FileManager.default.removeItem(at: url)
                removed.append(url)
            } catch {
                failures += 1
            }
        }
        if !removed.isEmpty, !removeVisibleLiveItems(removed) {
            refreshAfterDrop()
        }
        return failures
    }

    func deleteImmediately(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Permanently delete \(urls.count) items?"
        alert.informativeText = "This cannot be undone."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        let failures = deletePermanently(urls)
        showToast(failures == 0 ? "Items deleted" : "\(failures) items couldn’t be deleted")
    }

    func cleanExpiredTrash() {
        guard UserDefaults.standard.bool(forKey: "uf.autoTrash") else { return }
        for entry in TrashJournal.expired() {
            // Only remove tracked items inside a Trash directory.
            guard entry.trashed.deletingLastPathComponent().lastPathComponent == ".Trash" ||
                    entry.trashed.path.contains("/.Trashes/") else { continue }
            try? FileManager.default.removeItem(at: entry.trashed)
        }
        TrashJournal.save(TrashJournal.entries.filter(\.stillExists))
    }
}
