import SwiftUI
import UniformTypeIdentifiers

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
                guard let from = state.tabs.firstIndex(where: { $0.id == id }),
                      let to = state.tabs.firstIndex(where: { $0.id == target }), from != to else { return }
                let tab = state.tabs.remove(at: from)
                state.tabs.insert(tab, at: to)
            }
        }
        return true
    }
}
