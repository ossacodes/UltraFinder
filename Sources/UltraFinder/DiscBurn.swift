import AppKit
import SwiftUI

enum DiscBurn {
    static func stage(_ urls: [URL], in folder: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.resolvingSymlinksInPath().standardizedFileURL.path
        for url in urls {
            let source = url.resolvingSymlinksInPath().standardizedFileURL.path
            guard destination != source, !destination.hasPrefix(source + "/"), source != "/" else {
                throw FileSystemError.generic("A source contains the staging folder.")
            }
            let target = FileSystemService.uniqueURL(for: url.lastPathComponent, in: folder)
            try manager.copyItem(at: url, to: target)
        }
    }

    static func burn(_ folder: URL, tool: URL = URL(fileURLWithPath: "/usr/bin/drutil")) throws {
        let process = Process()
        process.executableURL = tool
        process.arguments = ["burn", folder.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw FileSystemError.generic(message.isEmpty ? "Disc burning failed. Check the drive and media." : message)
        }
    }
}

struct DiscBurnEditor: View {
    let urls: [URL]
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Untitled Disc"
    @State private var busy = false
    @State private var message = ""
    @State private var complete = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Burn to Disc", systemImage: "opticaldiscdrive").font(.title3.bold())
            Text("\(urls.count) selected items").foregroundStyle(.secondary)
            TextField("Disc name", text: $name).textFieldStyle(.roundedBorder)
            Text("Insert a writable disc. Burning changes the disc permanently.")
                .font(.callout).foregroundStyle(.secondary)
            if busy { ProgressView().controlSize(.small); Text("Preparing or burning the disc…").font(.caption) }
            if !message.isEmpty { Text(message).font(.caption).textSelection(.enabled) }
            HStack {
                Spacer()
                Button(complete ? "Done" : "Cancel") { dismiss() }.disabled(busy)
                if !complete {
                    Button("Burn Disc") { run() }.buttonStyle(.borderedProminent).disabled(busy || !FileSystemService.isValidName(name))
                }
            }
        }.padding(22).frame(width: 400).interactiveDismissDisabled(busy)
    }
    private func run() {
        busy = true
        message = ""
        let title = name, sources = urls
        Task {
            do {
                try await Task.detached {
                    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                    defer { try? FileManager.default.removeItem(at: temporary) }
                    let folder = temporary.appendingPathComponent(title, isDirectory: true)
                    try DiscBurn.stage(sources, in: folder)
                    try DiscBurn.burn(folder)
                }.value
                message = "Disc burned successfully."
                complete = true
            } catch { message = error.localizedDescription }
            busy = false
        }
    }
}
