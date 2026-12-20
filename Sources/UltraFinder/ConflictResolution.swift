import AppKit

@MainActor
enum ConflictResolution {
    enum Decision { case use(URL), replace(URL), merge(URL), skip }
    static func destination(for source: URL, in directory: URL) -> Decision {
        let target = directory.appendingPathComponent(source.lastPathComponent)
        guard FileManager.default.fileExists(atPath: target.path) else { return .use(target) }
        let alert = NSAlert()
        alert.messageText = "An item named “\(source.lastPathComponent)” already exists."
        alert.informativeText = "Choose Keep Both to use a numbered name, or Skip to leave this item alone."
        let sourceDirectory = (try? source.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]))
        let targetDirectory = (try? target.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]))
        let canMerge = sourceDirectory?.isDirectory == true && sourceDirectory?.isPackage != true &&
            targetDirectory?.isDirectory == true && targetDirectory?.isPackage != true
        if canMerge { alert.addButton(withTitle: "Merge") }
        alert.addButton(withTitle: "Keep Both")
        alert.addButton(withTitle: "Skip")
        alert.addButton(withTitle: "Replace").hasDestructiveAction = true
        let response = alert.runModal()
        let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        if canMerge && index == 0 { return .merge(target) }
        let action = index - (canMerge ? 1 : 0)
        switch action {
        case 0: return .use(FileSystemService.uniqueURL(for: source.lastPathComponent, in: directory))
        case 2: return .replace(target)
        default: return .skip
        }
    }
}

extension ConflictResolution {
    struct Changes {
        var moves = [FileMove]()
        var created = [URL]()
    }

    /// Merge children individually so conflicts retain the same choices as paste.
    static func merge(_ source: URL, into destination: URL, move: Bool) throws -> Changes {
        let src = source.resolvingSymlinksInPath().standardizedFileURL.path
        let dst = destination.resolvingSymlinksInPath().standardizedFileURL.path
        guard src != dst, !dst.hasPrefix(src + "/"), !src.hasPrefix(dst + "/") else {
            throw FileSystemError.generic("A folder cannot be merged into itself.")
        }
        var changes = Changes()
        let manager = FileManager.default
        do {
        for child in try manager.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) {
            let target = destination.appendingPathComponent(child.lastPathComponent)
            if manager.fileExists(atPath: target.path) {
                // Preserve both existing items during a merge.
                let unique = FileSystemService.uniqueURL(for: child.lastPathComponent, in: destination)
                if move {
                    try manager.moveItem(at: child, to: unique)
                    changes.moves.append(FileMove(from: child, to: unique))
                } else {
                    try manager.copyItem(at: child, to: unique)
                    changes.created.append(unique)
                }
            } else if move {
                try manager.moveItem(at: child, to: target)
                changes.moves.append(FileMove(from: child, to: target))
            } else {
                try manager.copyItem(at: child, to: target)
                changes.created.append(target)
            }
        }
        // A move-merge consumes the source folder. Trash the emptied folder so
        // undo and Put Back can recreate it instead of leaving an empty folder
        // behind.
        if move, let remaining = try? manager.contentsOfDirectory(atPath: source.path), remaining.isEmpty {
            let backup = try FileSystemService.trash(source)
            changes.moves.append(FileMove(from: source, to: backup))
            TrashJournal.record([FileMove(from: source, to: backup)])
        }
        } catch {
            do {
                if move { try FileMove.apply(changes.moves.reversed().map(\.reversed)) }
                else { for url in changes.created { _ = try FileSystemService.trash(url) } }
            } catch { throw FileSystemError.generic("Merge interrupted. Check both folders for remaining items.") }
            throw error
        }
        return changes
    }
}
