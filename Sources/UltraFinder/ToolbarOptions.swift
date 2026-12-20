import SwiftUI

struct ToolbarOptions: View {
    @AppStorage("uf.toolbarSearch") private var search = true
    @AppStorage("uf.toolbarViews") private var views = false
    @AppStorage("uf.toolbarInfo") private var info = false
    @AppStorage("uf.toolbarActions") private var actions = true
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Customize Toolbar", systemImage: "slider.horizontal.3").font(.title3.bold())
            Toggle("Search", isOn: $search)
            Toggle("View controls", isOn: $views)
            Toggle("Inspector", isOn: $info)
            Toggle("More actions", isOn: $actions)
            HStack {
                Button("Restore Defaults") { search = true; views = false; info = false; actions = true }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 340)
    }
}
