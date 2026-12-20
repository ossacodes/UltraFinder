import SwiftUI

struct InlineFilename: View {
    @EnvironmentObject var state: AppState
    let item: FileItem
    @State private var name = ""
    @FocusState private var focused: Bool
    var body: some View {
        if state.inlineRenameID == item.id {
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onAppear { name = item.name; focused = true }
                .onSubmit {
                    state.commitRename(item: item, to: name)
                    state.inlineRenameID = nil
                }
                .onExitCommand { state.inlineRenameID = nil }
        } else {
            Text(item.displayName(showExtension: state.showExtensions))
        }
    }
}
