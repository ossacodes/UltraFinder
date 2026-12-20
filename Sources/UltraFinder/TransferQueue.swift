import AppKit
import SwiftUI

@MainActor
final class TransferQueue: ObservableObject {
    @Published var total = 0
    @Published var completed = 0
    @Published var current = ""
    @Published var paused = false
    @Published var cancelled = false
    @Published var visible = false
    var running = false

    func begin(_ count: Int) -> Bool {
        guard !running else { return false }
        total = count
        completed = 0
        paused = false
        cancelled = false
        running = true
        visible = true
        return true
    }
    func checkpoint(_ name: String) async -> Bool {
        current = name
        while paused && !cancelled {
            try? await Task.sleep(for: .milliseconds(150))
        }
        return !cancelled
    }
    func finish() { running = false; visible = false }
}

struct TransferPanel: View {
    @ObservedObject var queue: TransferQueue
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("File Transfer", systemImage: "arrow.left.arrow.right").font(.title3.bold())
            ProgressView(value: Double(queue.completed), total: Double(max(1, queue.total)))
            Text("\(queue.completed) of \(queue.total) items").foregroundStyle(.secondary)
            Text(queue.current).lineLimit(1).truncationMode(.middle)
            Text("Pause takes effect between items.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(queue.paused ? "Resume" : "Pause") { queue.paused.toggle() }
                Spacer()
                Button("Cancel") { queue.cancelled = true; queue.paused = false }
            }
        }.padding(20).frame(width: 360)
    }
}

struct TransferPresentation: View {
    @ObservedObject var queue: TransferQueue
    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .sheet(isPresented: Binding(get: { queue.visible }, set: { _ in })) {
                TransferPanel(queue: queue).interactiveDismissDisabled()
            }
    }
}
