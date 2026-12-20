import AppKit
import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct FileMove {
    let from: URL
    let to: URL
    var reversed: FileMove { FileMove(from: to, to: from) }

    static func apply(_ moves: [FileMove]) throws {
        let manager = FileManager.default
        var destinations = Set<String>()
        let sources = Set(moves.map { $0.from.standardizedFileURL.path })
        for move in moves {
            let path = move.to.standardizedFileURL.path
            guard FileSystemService.isValidName(move.to.lastPathComponent) else { throw FileSystemError.invalidName }
            guard destinations.insert(path.lowercased()).inserted,
                  !FileSystemService.pathExists(move.to) || FileSystemService.sameFile(move.from, move.to) else {
                throw FileSystemError.generic("“\(move.to.lastPathComponent)” already exists or is used twice.")
            }
            var parent = move.from.deletingLastPathComponent().standardizedFileURL
            while parent.path != "/" && !parent.path.isEmpty {
                guard !sources.contains(parent.path) else { throw FileSystemError.generic("Select a folder or its contents separately.") }
                parent.deleteLastPathComponent()
            }
        }
        var completed: [FileMove] = []
        do {
            for move in moves {
                try manager.moveItem(at: move.from, to: move.to)
                completed.append(move)
            }
        } catch {
            var failed = 0
            for move in completed.reversed() {
                do { try manager.moveItem(at: move.to, to: move.from) } catch { failed += 1 }
            }
            if failed > 0 { throw FileSystemError.generic("Operation interrupted. \(failed) items could not be restored.") }
            throw error
        }
    }
}

struct RenameRule {
    enum Style: String, CaseIterable { case format = "Numbered", replace = "Replace", prefix = "Prefix", suffix = "Suffix" }
    var style = Style.format
    var text = ""
    var find = ""
    var start = 1
    func plan(_ urls: [URL]) throws -> [FileMove] {
        guard style != .replace || !find.isEmpty, style == .replace || !text.isEmpty,
              !text.contains("/"), !text.contains(":"), !text.contains("\0") else { throw FileSystemError.invalidName }
        return try urls.enumerated().compactMap { index,url in
            let folder = url.hasDirectoryPath
            let stem = folder ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
            let ext = folder || url.pathExtension.isEmpty ? "" : "." + url.pathExtension
            let name: String
            switch style {
            case .format: name = text + " " + String(format: "%03d", start + index)
            case .replace: name = stem.replacingOccurrences(of: find, with: text)
            case .prefix: name = text + stem
            case .suffix: name = stem + text
            }
            guard FileSystemService.isValidName(name) else { throw FileSystemError.invalidName }
            if stem == name { return nil }
            return FileMove(from: url, to: url.deletingLastPathComponent().appendingPathComponent(name + ext, isDirectory: folder))
        }
    }
}

struct RenameGroup: View {
    let urls: [URL]
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var rule = RenameRule()
    @State private var error = ""
    var body: some View {
        let plan = (try? rule.plan(urls)) ?? []
        VStack(alignment: .leading, spacing: 14) {
            Label("Rename \(urls.count) items", systemImage: "pencil.line").font(.title3.bold())
            Picker("Method", selection: $rule.style) {
                ForEach(RenameRule.Style.allCases, id:\.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            HStack {
                if rule.style == .replace { TextField("Find", text: $rule.find) }
                TextField(rule.style == .format ? "Base name" : "New text", text: $rule.text)
                if rule.style == .format { Stepper("Start at \(rule.start)", value: $rule.start, in: 0...99999) }
            }
            ScrollView {
                LazyVStack(spacing: 9) {
                    ForEach(plan, id: \.from) { move in
                        HStack {
                            Text(move.from.lastPathComponent).foregroundStyle(.secondary).frame(width: 175, alignment: .leading)
                            Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                            Text(move.to.lastPathComponent)
                            Spacer()
                        }.lineLimit(1).truncationMode(.middle)
                    }
                }
            }.frame(height: 160).padding(12).background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Text("\(plan.count) changes").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Rename") {
                    do {
                        try FileMove.apply(plan)
                        state.recordMoves(plan)
                        if !state.applyLiveRenames(plan) { state.loadCurrent() }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.disabled(plan.isEmpty).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 490)
    }
}

struct UndoRecord {
    let id: UUID
    var moves: [FileMove]
    var created: [URL]
    var replaced: [FileMove]
    var identities: [URL: AnyHashable]
    static func identity(_ url: URL) -> AnyHashable? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let device = attrs[.systemNumber] as? NSNumber, let serial = attrs[.systemFileNumber] as? NSNumber else { return nil }
        return "\(device):\(serial)"
    }
    init(moves: [FileMove], created: [URL], replaced: [FileMove] = [], id: UUID = UUID()) {
        self.id = id
        self.moves = moves
        self.created = created
        self.replaced = replaced
        identities = [:]
        for url in moves.map(\.to) + created + replaced.map(\.to) { identities[url] = Self.identity(url) }
    }
    @discardableResult func restore() throws -> RedoRecord {
        for url in moves.map(\.to) + created + replaced.map(\.to) {
            guard let original = identities[url], Self.identity(url) == original else {
                throw FileSystemError.generic("“\(url.lastPathComponent)” was moved or replaced.")
            }
        }
        try FileMove.apply(moves.reversed().map(\.reversed))
        var trashed = [FileMove]()
        do {
            for url in created {
                let trash = try FileSystemService.trash(url)
                trashed.append(FileMove(from:trash,to:url))
            }
            try FileMove.apply(replaced.reversed().map(\.reversed))
        } catch {
            do { try FileMove.apply(trashed + moves) }
            catch { throw FileSystemError.generic("Undo was interrupted. Check the original folder and Trash.") }
            throw error
        }
        return RedoRecord(original:self, trashed:trashed)
    }
}

struct RedoRecord {
    var original: UndoRecord
    var trashed: [FileMove]

    func repeatAction() throws -> UndoRecord {
        for backup in original.replaced {
            guard let identifier = original.identities[backup.to], UndoRecord.identity(backup.from) == identifier else {
                throw FileSystemError.generic("The replaced item was moved or changed.")
            }
        }
        for move in original.moves {
            guard let identifier = original.identities[move.to], UndoRecord.identity(move.from) == identifier else {
                throw FileSystemError.generic("“\(move.from.lastPathComponent)” was moved or replaced.")
            }
        }
        for move in trashed {
            guard let identifier = original.identities[move.to], UndoRecord.identity(move.from) == identifier else {
                throw FileSystemError.generic("This item is no longer in Trash.")
            }
        }
        try FileMove.apply(original.replaced)
        do { try FileMove.apply(trashed + original.moves) }
        catch {
            try? FileMove.apply(original.replaced.reversed().map(\.reversed))
            throw error
        }
        return UndoRecord(moves:original.moves,created:original.created,replaced:original.replaced)
    }
}

extension AppState {
    @discardableResult
    func recordMoves(_ moves: [FileMove] = [], created: [URL] = [], replaced: [FileMove] = []) -> UndoRecord? {
        guard !moves.isEmpty || !created.isEmpty || !replaced.isEmpty else { return nil }
        redoHistory.removeAll()
        let record = UndoRecord(moves: moves, created: created, replaced: replaced)
        fileHistory.append(record)
        if fileHistory.count > 40 { fileHistory.removeFirst() }
        return record
    }

    func undoFileAction(recordID: UUID? = nil) {
        if mode == .demo { performUndoFromToast(); return }
        guard let action = fileHistory.last else { return }
        if let recordID, action.id != recordID {
            showToast("That action can no longer be undone because newer actions occurred.", symbol: "info.circle.fill")
            return
        }
        do {
            redoHistory.append(try action.restore())
            fileHistory.removeLast()
            refreshAfterHistoryChange()
            showToast("Undone")
        } catch { showToast(error.localizedDescription, symbol: "exclamationmark.triangle") }
    }

    func redoFileAction() {
        guard mode == .live, let action = redoHistory.last else { return }
        do {
            fileHistory.append(try action.repeatAction())
            redoHistory.removeLast()
            refreshAfterHistoryChange()
            showToast("Redone")
        } catch { showToast(error.localizedDescription, symbol: "exclamationmark.triangle") }
    }

    var trashRoot: URL { homeURL.appendingPathComponent(".Trash", isDirectory: true) }
    var inTrash: Bool { currentBrowsingURL?.standardizedFileURL.path == trashRoot.path }
    func showTrash() {
        if (try? trashRoot.checkResourceIsReachable()) == true,
           (try? FileManager.default.contentsOfDirectory(atPath: trashRoot.path)) != nil {
            openLiveFolder(trashRoot)
        } else { NSWorkspace.shared.open(trashRoot) }
    }

    func moveToBin(_ urls: [URL]) {
        guard mode == .live else { return }
        var changes = [FileMove]()
        for url in urls {
            guard !FileSystemService.isSameDropFolder(url, destination: trashRoot),
                  let target = try? FileSystemService.trash(url) else { continue }
            changes.append(FileMove(from: url, to: target))
        }
        guard !changes.isEmpty else { showToast("Couldn’t move items to Trash", symbol: "exclamationmark.triangle"); return }
        TrashJournal.record(changes)
        let record = recordMoves(changes)
        let removedURLs = changes.map(\.from)
        if !removeVisibleLiveItems(removedURLs) {
            refreshAfterDrop()
        }
        showToast("Moved \(changes.count) of \(urls.count) to Trash", symbol: "trash", undo: { [weak self] in
            self?.undoFileAction(recordID: record?.id)
        })
    }

    func putBack(_ url: URL) {
        if let entry = TrashJournal.entries.first(where: { $0.trashed.standardizedFileURL == url.standardizedFileURL && $0.stillExists }) {
            do {
                try TrashJournal.restore(url)
                for index in fileHistory.indices.reversed() {
                    fileHistory[index].moves.removeAll { $0.to.standardizedFileURL == url.standardizedFileURL }
                    fileHistory[index].identities[url] = nil
                    if fileHistory[index].moves.isEmpty && fileHistory[index].created.isEmpty { fileHistory.remove(at: index) }
                }
                patchTrashMove(from: url, to: entry.original)
                return
            }
            catch { showToast(error.localizedDescription, symbol: "exclamationmark.triangle"); return }
        }
        guard let record = fileHistory.last(where: { $0.moves.contains(where: { $0.to.standardizedFileURL.path == url.standardizedFileURL.path }) }),
              let move = record.moves.first(where: { $0.to.standardizedFileURL.path == url.standardizedFileURL.path }),
              let id = record.identities[move.to], UndoRecord.identity(url) == id else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return
        }
        do {
            try FileMove.apply([move.reversed])
            if let index = fileHistory.lastIndex(where: { $0.identities[move.to] == id }) {
                fileHistory[index].moves.removeAll { $0.to == move.to }
                fileHistory[index].identities[move.to] = nil
                if fileHistory[index].moves.isEmpty && fileHistory[index].created.isEmpty { fileHistory.remove(at: index) }
            }
            patchTrashMove(from: url, to: move.from)
        }
        catch { showToast(error.localizedDescription, symbol: "exclamationmark.triangle") }
    }

    func emptyTrash() {
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(at: trashRoot, includingPropertiesForKeys: nil).filter({$0.lastPathComponent != ".DS_Store"}) else {
            showTrash()
            return
        }
        guard !files.isEmpty else { showToast("Trash is empty"); return }
        let alert = NSAlert()
        alert.messageText = "Permanently delete \(files.count) items from your Mac’s Trash?"
        alert.informativeText = "This cannot be undone."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Empty Trash").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        var failed = 0
        var removed = [URL]()
        for file in files {
            do { try manager.removeItem(at: file); removed.append(file) } catch { failed += 1 }
        }
        if inTrash, !removed.isEmpty {
            _ = removeVisibleLiveItems(removed)
        }
        showToast(failed == 0 ? "Trash emptied" : "\(failed) items couldn’t be deleted")
    }

    func eject(_ volume: VolumeInfo) {
        guard !volume.isInternal && volume.url.path.hasPrefix("/Volumes/") else { return }
        Task {
            do {
                try await Task.detached { try NSWorkspace.shared.unmountAndEjectDevice(at: volume.url) }.value
                if liveURL?.path.hasPrefix(volume.url.path + "/") == true || liveURL?.path == volume.url.path { openLiveFolder(homeURL) }
                showToast("Ejected \(volume.name)")
            } catch { showToast(error.localizedDescription, symbol: "exclamationmark.triangle") }
        }
    }
}
