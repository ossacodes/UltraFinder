import SwiftUI
import UniformTypeIdentifiers

enum SidebarOrdering {
    static func ordered(_ defaults: [SidebarLocation], stored: String) -> [SidebarLocation] {
        let names = stored.split(separator: ",").map(String.init)
        let preferred = names.compactMap(SidebarLocation.init(rawValue:)).filter { defaults.contains($0) }
        var seen = Set<SidebarLocation>()
        return (preferred + defaults).filter { seen.insert($0).inserted }
    }
    static func moving(_ source: SidebarLocation, before target: SidebarLocation, in rows: [SidebarLocation]) -> [SidebarLocation] {
        guard source != target, let from = rows.firstIndex(of: source), let to = rows.firstIndex(of: target) else { return rows }
        var result = rows
        result.remove(at: from)
        // Removing an earlier row shifts the target left by one; account for
        // that so both upward and downward drags insert before the target.
        result.insert(source, at: from < to ? to - 1 : to)
        return result
    }
}

/// Accepts both sidebar reorder tokens and file/folder drops in one drop
/// target. Keeping them separate let the inner text target swallow file drags
/// before the file target could accept them.
struct SidebarReorder: DropDelegate {
    let state: AppState
    let target: SidebarLocation
    let destination: URL?
    let reorder: (SidebarLocation, SidebarLocation) -> Void

    private func isFileDrop(_ info: DropInfo) -> Bool {
        if !state.fileDragSource.activeURLs.isEmpty { return true }
        return info.hasItemsConforming(to: [.fileURL])
    }

    func validateDrop(info: DropInfo) -> Bool {
        if isFileDrop(info) {
            guard let destination else { return false }
            let urls = state.fileDragSource.activeURLs
            return urls.isEmpty || urls.contains { url in
                url.deletingLastPathComponent().path != destination.path && url.path != destination.path
            }
        }
        return info.hasItemsConforming(to: [.text])
    }

    func dropEntered(info: DropInfo) {
        if isFileDrop(info), let destination { state.scheduleSpringLoad(destination) }
    }

    func dropExited(info: DropInfo) {
        if let destination { state.cancelSpringLoad(destination) }
        state.returnFromSpringLoadIfOutside()
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard isFileDrop(info) else { return nil }
        let copy = state.fileDragSource.activeURLs.isEmpty || NSEvent.modifierFlags.contains(.option)
        return DropProposal(operation: copy ? .copy : .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        if isFileDrop(info) {
            guard let destination, validateDrop(info: info) else { return false }
            state.finishSpringLoading(cancelled: false)
            let providers = state.fileDragSource.activeURLs.isEmpty ? info.itemProviders(for: [.fileURL]) : []
            return state.receiveDrop(providers, into: destination)
        }
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { value, _ in
            guard let text = value as? String, text.hasPrefix("ultrafinder-sidebar:"),
                  let source = SidebarLocation(rawValue: String(text.dropFirst("ultrafinder-sidebar:".count))) else { return }
            DispatchQueue.main.async { reorder(source, target) }
        }
        return true
    }
}
