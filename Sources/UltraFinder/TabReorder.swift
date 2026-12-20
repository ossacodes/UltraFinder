import SwiftUI
import UniformTypeIdentifiers

enum TabOrdering {
    static func moving(_ source: UUID, before target: UUID, in tabs: [BrowserTab]) -> [BrowserTab] {
        guard source != target,
              let from = tabs.firstIndex(where: { $0.id == source }),
              let to = tabs.firstIndex(where: { $0.id == target }) else { return tabs }
        var result = tabs
        let tab = result.remove(at: from)
        result.insert(tab, at: from < to ? to - 1 : to)
        return result
    }
}

struct TabReorderDelegate: DropDelegate {
    let state: AppState
    let target: UUID
    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.text]) }
    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { value, _ in
            guard let value = value as? String, value.hasPrefix("ultrafinder-tab:"),
                  let id = UUID(uuidString: String(value.dropFirst("ultrafinder-tab:".count))) else { return }
            Task { @MainActor in
                state.tabs = TabOrdering.moving(id, before: target, in: state.tabs)
            }
        }
        return true
    }
}
