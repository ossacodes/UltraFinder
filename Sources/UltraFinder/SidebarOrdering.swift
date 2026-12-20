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

struct SidebarReorder: DropDelegate {
    let target: SidebarLocation
    let reorder: (SidebarLocation, SidebarLocation) -> Void
    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.text]) }
    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { value, _ in
            guard let text = value as? String, text.hasPrefix("ultrafinder-sidebar:"),
                  let source = SidebarLocation(rawValue: String(text.dropFirst("ultrafinder-sidebar:".count))) else { return }
            DispatchQueue.main.async { reorder(source, target) }
        }
        return true
    }
}
