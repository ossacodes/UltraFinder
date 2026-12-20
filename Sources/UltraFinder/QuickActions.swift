import AppKit
import SwiftUI
import PDFKit
import CoreImage
import Quartz
import UniformTypeIdentifiers

struct DefaultAppMenu: View {
    let url: URL
    @EnvironmentObject var state: AppState
    var body: some View {
        Menu("Set Default App") {
            ForEach(NSWorkspace.shared.urlsForApplications(toOpen: url), id: \.self) { app in
                Menu(FileManager.default.displayName(atPath: app.path)) {
                    Button("For This File") { change(app, all: false) }
                    Button("For All Files of This Type…") { change(app, all: true) }
                }
            }
        }
    }
    private func change(_ app: URL, all: Bool) {
        let done: (Error?) -> Void = { error in
            DispatchQueue.main.async {
                state.showToast(error?.localizedDescription ?? "Default app changed", symbol: error == nil ? "checkmark" : "exclamationmark.triangle")
            }
        }
        if all {
            let alert = NSAlert()
            alert.messageText = "Open all files of this type with \(FileManager.default.displayName(atPath: app.path))?"
            alert.informativeText = "This changes your Mac’s default for files of the same type as \(url.lastPathComponent)."
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Change All")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            NSWorkspace.shared.setDefaultApplication(at: app, toOpenContentTypeOfFileAt: url, completion: done)
        } else {
            NSWorkspace.shared.setDefaultApplication(at: app, toOpenFileAt: url, completion: done)
        }
    }
}

struct SystemPreview: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> NSView {
        guard let view = QLPreviewView(frame: .zero, style: .normal) else {
            // QLPreviewView can fail to initialize while Quick Look services
            // are busy or restarting. Do not crash the browser; show a fallback.
            let label = NSTextField(labelWithString: "Preview unavailable")
            label.alignment = .center
            label.textColor = .secondaryLabelColor
            return label
        }
        view.autostarts = false
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {
        guard let preview = view as? QLPreviewView else { return }
        if preview.previewItem?.previewItemURL != url { preview.previewItem = url as NSURL }
    }
    static func dismantleNSView(_ view: NSView, coordinator: ()) {
        (view as? QLPreviewView)?.close()
    }
}

enum MediaExport: String, CaseIterable {
    case pdf = "Create PDF", left = "Rotate Left", right = "Rotate Right", png = "Convert to PNG", jpeg = "Convert to JPEG"
    var icon: String {
        switch self {
        case .pdf: return "doc.richtext"
        case .left: return "rotate.left"
        case .right: return "rotate.right"
        case .png, .jpeg: return "photo.on.rectangle"
        }
    }
    private func imagePage(_ url: URL) -> PDFPage? {
        guard let input = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]),
              let pixels = CIContext().createCGImage(input, from: input.extent) else { return nil }
        // Build the page directly with PDFKit. Extracting a page with
        // PDFPage.copy() from a CGPDFContext-generated document produced a
        // valid page count but dropped the image content, yielding a blank
        // white PDF.
        let image = NSImage(cgImage: pixels, size: NSSize(width: pixels.width, height: pixels.height))
        return PDFPage(image: image)
    }

    func run(_ urls: [URL]) throws -> URL {
        guard let first = urls.first else { throw FileSystemError.invalidName }
        let directory = first.deletingLastPathComponent()
        let name = first.deletingPathExtension().lastPathComponent
        let output: String
        let data: Data?
        if self == .pdf {
            let document = PDFDocument()
            for url in urls {
                if url.pathExtension.lowercased() == "pdf" {
                    guard let source = PDFDocument(url: url), !source.isLocked, source.allowsCopying, source.pageCount > 0 else {
                        throw FileSystemError.generic("Cannot read or copy \(url.lastPathComponent).")
                    }
                    for index in 0..<source.pageCount {
                        guard let page = source.page(at: index)?.copy() as? PDFPage else { throw FileSystemError.invalidName }
                        document.insert(page, at: document.pageCount)
                    }
                } else {
                    guard let page = imagePage(url) else {
                        throw FileSystemError.generic("Cannot convert \(url.lastPathComponent).")
                    }
                    document.insert(page, at: document.pageCount)
                }
            }
            data = document.dataRepresentation()
            output = name + (urls.count > 1 ? " Combined" : "") + ".pdf"
        } else {
            guard var source = CIImage(contentsOf: first, options: [.applyOrientationProperty:true]) else {
                throw FileSystemError.generic("Image could not be opened.")
            }
            if self == .left || self == .right { source = source.oriented(self == .left ? .left : .right) }
            let context = CIContext()
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            if self == .jpeg {
                data = context.jpegRepresentation(of: source, colorSpace: space)
                output = name + ".jpg"
            } else {
                data = context.pngRepresentation(of: source, format: .RGBA8, colorSpace: space)
                output = name + (self == .png ? "" : " Rotated") + ".png"
            }
        }
        guard let data else { throw FileSystemError.generic("Couldn’t export this selection.") }
        let destination = FileSystemService.uniqueURL(for: output, in: directory)
        try data.write(to: destination, options: .withoutOverwriting)
        return destination
    }
}

extension AppState {
    func export(_ action: MediaExport, urls: [URL]) {
        Task {
            var outputs = [URL]()
            do {
                let batches = action == .pdf ? [urls] : urls.map { [$0] }
                for batch in batches {
                    let result = try await Task.detached(priority: .userInitiated) { try action.run(batch) }.value
                    outputs.append(result)
                }
                showToast(outputs.count == 1 ? "Created \(outputs[0].lastPathComponent)" : "Created \(outputs.count) files")
            } catch { showToast(error.localizedDescription, symbol: "exclamationmark.triangle") }
            recordMoves(created: outputs)
            if !upsertLiveItems(outputs) { refreshAfterDrop() }
        }
    }
}

struct QuickActionsMenu: View {
    let items: [FileItem]
    @EnvironmentObject var state: AppState
    var body: some View {
        let urls = items.compactMap(\.url)
        Menu {
            if items.count == 1, let item = items.first, [.video, .audio].contains(item.kind), let url = item.url {
                Button { state.itemEditor = .trim(url) } label: { Label("Trim…", systemImage: "scissors") }
            }
            if items.allSatisfy({ $0.kind == .image || $0.kind == .pdf }), let first = urls.first {
                if items.count == 1 {
                    if items[0].kind == .image {
                        Button { state.itemEditor = .imageTools(first) } label: { Label("Resize & Remove Background…", systemImage: "crop") }
                    }
                    Button { state.itemEditor = .markup(first) } label: { Label("Markup…", systemImage: "pencil.tip") }
                }
                ForEach(MediaExport.allCases, id:\.self) { action in
                    if action == .pdf || items.allSatisfy({ $0.kind == .image }) {
                        Button { state.export(action, urls: urls) } label: {
                            Label(action.rawValue + ([.left,.right].contains(action) ? " as Copy" : ""), systemImage: action.icon)
                        }
                    }
                }
                Divider()
            }
            Button { state.itemEditor = .automation(urls) } label: {
                Label("Run Shortcut or Workflow…", systemImage: "square.stack.3d.up")
            }
            Button { NSWorkspace.shared.activateFileViewerSelecting(urls) } label: {
                Label("Finder Extension Actions…", systemImage: "puzzlepiece.extension")
            }
        } label: { Label("Quick Actions", systemImage: "wand.and.stars") }
        .disabled(urls.isEmpty)
    }
}

enum LocalAutomation {
    static func run(_ program: String, arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/" + program)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw FileSystemError.generic("Couldn’t run \(program). Check its permissions and input.") }
        return String(decoding: output, as: UTF8.self)
    }
}

struct AutomationPicker: View {
    let urls: [URL]
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var names = [String]()
    @State private var selection = ""
    @State private var workflow: URL?
    @State private var message = "Looking for shortcuts…"
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Run with \(urls.count) selected", systemImage: "square.stack.3d.up").font(.title3.bold())
            if let workflow {
                Text(workflow.lastPathComponent).lineLimit(1)
                Button("Use Shortcuts") { self.workflow = nil }
            } else {
                if !names.isEmpty {
                    Picker("Shortcut", selection: $selection) {
                        Text("Choose…").tag("")
                        ForEach(names, id:\.self) { Text($0).tag($0) }
                    }
                }
                if urls.count == 1 {
                    Button("Choose Automator Workflow…") {
                        let panel = NSOpenPanel()
                        if let type = UTType(filenameExtension:"workflow") { panel.allowedContentTypes = [type] }
                        if panel.runModal() == .OK { workflow = panel.url; message = "" }
                    }
                }
            }
            if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary) }
            Text("Only run workflows you trust. They can change files and perform other actions on your Mac.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(busy ? "Running…" : "Run") {
                    busy = true
                    let name = selection, input = urls.map(\.path), work = workflow
                    Task {
                        do {
                            _ = try await Task.detached {
                                if let work { return try LocalAutomation.run("automator", arguments: ["-i",input[0],work.path]) }
                                return try LocalAutomation.run("shortcuts", arguments: ["run",name,"--input-path"] + input)
                            }.value
                            state.refreshAfterDrop()
                            dismiss()
                        } catch { message = error.localizedDescription; busy = false }
                    }
                }.disabled(selection.isEmpty && workflow == nil).buttonStyle(.borderedProminent)
            }
        }.padding(22).frame(width:390).disabled(busy).interactiveDismissDisabled(busy)
        .task {
            do {
                let result = try await Task.detached { try LocalAutomation.run("shortcuts", arguments: ["list"]) }.value
                names = Set(result.split(separator:"\n").map(String.init)).sorted()
                message = names.isEmpty ? "No shortcuts available." : ""
            } catch { message = error.localizedDescription }
        }
    }
}
