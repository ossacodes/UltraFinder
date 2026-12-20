import SwiftUI
import AppKit
import PDFKit

extension AppState {
    func stepQuickLook(_ delta: Int) {
        guard let current = quickLook else { return }
        let order = orderedItems
        guard !order.isEmpty else { return }
        var idx = order.firstIndex(where: { $0.id == current.item.id }) ?? 0
        idx = max(0, min(order.count - 1, idx + delta))
        let next = order[idx]
        selection = [next.id]
        lastSelectedID = next.id
        quickLook = QuickLookPayload(item: next)
    }

    func toggleQuickLookForSelection() {
        if quickLook != nil { quickLook = nil; return }
        guard let item = selectedItems.first else { return }
        quickLook = QuickLookPayload(item: item)
    }
}

// MARK: - Deterministic RNG for demo artwork

struct SeededRNG {
    private var state: UInt64
    init(seed: String) {
        var h: UInt64 = 1469598103934665603
        for b in seed.utf8 {
            h ^= UInt64(b)
            h = h &* 1099511628211
        }
        state = h == 0 ? 0x9E3779B97F4A7C15 : h
    }
    mutating func next() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        return Double(z >> 11) / Double(1 << 53)
    }
    mutating func range(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        lo + CGFloat(next()) * (hi - lo)
    }
}

struct ProceduralArtView: View {
    let seedText: String

    var body: some View {
        Canvas { context, size in
            var rng = SeededRNG(seed: seedText)
            let palettes: [[Color]] = [
                [Color(r: 58, g: 62, b: 140), Color(r: 236, g: 120, b: 150), Color(r: 250, g: 196, b: 120), Color(r: 60, g: 32, b: 96)],
                [Color(r: 18, g: 76, b: 96), Color(r: 64, g: 200, b: 178), Color(r: 242, g: 226, b: 150), Color(r: 16, g: 36, b: 68)],
                [Color(r: 92, g: 42, b: 132), Color(r: 250, g: 132, b: 92), Color(r: 255, g: 214, b: 140), Color(r: 30, g: 22, b: 68)],
                [Color(r: 24, g: 48, b: 112), Color(r: 112, g: 168, b: 255), Color(r: 236, g: 244, b: 255), Color(r: 96, g: 56, b: 152)]
            ]
            let pal = palettes[abs(seedText.hashValue) % palettes.count]
            let full = CGRect(origin: .zero, size: size)
            context.fill(Path(full), with: .linearGradient(Gradient(colors: [pal[0], pal[3]]),
                                                           startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            // Soft colour blobs
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: 38))
                for i in 0..<5 {
                    let c = pal[1 + (i % 2)]
                    let r = rng.range(size.width * 0.22, size.width * 0.5)
                    let x = rng.range(-r * 0.2, size.width)
                    let y = rng.range(-r * 0.2, size.height)
                    layer.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)),
                               with: .color(c.opacity(0.72)))
                }
            }
            // Crisp geometric accents
            for i in 0..<3 {
                let r = rng.range(40, 130)
                let x = rng.range(20, max(30, size.width - r - 20))
                let y = rng.range(20, max(30, size.height - r - 20))
                let ring = Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r))
                context.stroke(ring, with: .color(Color.white.opacity(0.35 + Double(i) * 0.12)), lineWidth: 2.2)
            }
            // Glassy card
            let cardW = size.width * 0.46
            let cardH = size.height * 0.52
            let cardRect = CGRect(x: size.width * 0.08, y: size.height - cardH - size.height * 0.1, width: cardW, height: cardH)
            let card = Path(roundedRect: cardRect, cornerRadius: 22, style: .continuous)
            context.fill(card, with: .color(Color.white.opacity(0.16)))
            context.stroke(card, with: .color(Color.white.opacity(0.38)), lineWidth: 1.4)
            let title = Text(seedText.replacingOccurrences(of: ".png", with: "").replacingOccurrences(of: "-", with: " "))
                .font(.system(size: max(15, min(26, size.width * 0.05)), weight: .bold, design: .rounded))
                .foregroundColor(.white)
            context.draw(title, at: CGPoint(x: cardRect.minX + 18, y: cardRect.minY + 22), anchor: .topLeading)
            let sub = Text("ULTRAFINDER GALLERY")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundColor(.white.opacity(0.7))
            context.draw(sub, at: CGPoint(x: cardRect.minX + 19, y: cardRect.maxY - 20), anchor: .bottomLeading)
        }
        .clipped()
    }
}

// MARK: - PDF view (live files)

struct PDFPreviewView: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.backgroundColor = NSColor(calibratedRed: 0.14, green: 0.14, blue: 0.16, alpha: 0.55)
        view.document = PDFDocument(url: url)
        return view
    }
    func updateNSView(_ nsView: PDFView, context: Context) {
        if nsView.document?.documentURL != url {
            nsView.document = PDFDocument(url: url)
        }
    }
}

// MARK: - Quick Look overlay

struct QuickLookOverlay: View {
    @EnvironmentObject private var state: AppState
    let payload: QuickLookPayload
    @State private var indexSheet = false
    @State private var slideshow = false
    @State private var fullscreen = false
    private var previews: [FileItem] {
        let selected = state.selectedItems
        return selected.count > 1 ? selected : state.orderedItems
    }

    private var item: FileItem { payload.item }

    var body: some View {
        GeometryReader { geo in
            let cardW = fullscreen ? geo.size.width - 16 : min(760, max(420, geo.size.width - 56))
            let cardH = fullscreen ? geo.size.height - 16 : min(664, max(360, geo.size.height - 56))
            ZStack {
                Color.black.opacity(0.48)
                    .onTapGesture { state.quickLook = nil }

                VStack(spacing: 0) {
                    header
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                    Group {
                        if indexSheet {
                            ScrollView {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 18) {
                                    ForEach(previews) { file in
                                        Button {
                                            state.quickLook = QuickLookPayload(item: file)
                                            state.selection = [file.id]
                                            state.lastSelectedID = file.id
                                            indexSheet = false
                                        } label: {
                                            VStack(spacing: 8) {
                                                ItemVisual(item: file, folderWidth: 65, glyphSize: 52)
                                                Text(file.name).lineLimit(2).font(.caption)
                                            }.frame(height: 95)
                                        }.buttonStyle(.plain)
                                    }
                                }.padding()
                            }
                        } else { previewBody }
                    }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(22)
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                    footer
                }
                .frame(width: cardW, height: cardH)
                .background(
                    ZStack {
                        VisualEffectView(material: .hudWindow, blending: .withinWindow, state: .active)
                        Color(r: 27, g: 28, b: 31).opacity(0.86)
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [Color.white.opacity(0.26), Color.white.opacity(0.06), Color.black.opacity(0.3)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 1.1
                        )
                )
                .shadow(color: Color.black.opacity(0.55), radius: 50, x: 0, y: 26)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .onExitCommand { state.quickLook = nil }
        .task(id: slideshow) {
            guard slideshow else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
                let order = state.orderedItems
                guard let current = state.quickLook?.item.id, let index = order.firstIndex(where: { $0.id == current }), !order.isEmpty else { return }
                let next = order[(index + 1) % order.count]
                state.selection = [next.id]
                state.lastSelectedID = next.id
                state.quickLook = QuickLookPayload(item: next)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ItemMiniIcon(item: item, size: 36)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(Theme.font(16.5, .semibold))
                    .foregroundColor(.white.opacity(0.96))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.kind == .folder ? (item.countText ?? "Folder") : "\(item.kindText) · \(DisplayFormat.bytes(item.size))")
                    .font(Theme.font(12, .regular))
                    .foregroundColor(Color.white.opacity(0.52))
            }
            Spacer()
            HStack(spacing: 6) {
                headerButton(indexSheet ? "list.bullet" : "square.grid.2x2", help: "Toggle index sheet") { indexSheet.toggle(); slideshow = false }
                headerButton(slideshow ? "pause.fill" : "play.fill", help: "Toggle slideshow") { slideshow.toggle(); indexSheet = false }
                headerButton("arrow.up.left.and.arrow.down.right", help: "Expand preview") { fullscreen.toggle() }
                headerButton("chevron.left", help: "Previous (←)") { state.stepQuickLook(-1) }
                headerButton("chevron.right", help: "Next (→)") { state.stepQuickLook(1) }
            }
            if item.kind == .folder || item.kind == .application {
                Button {
                    state.open(item)
                    state.quickLook = nil
                } label: {
                    Text("Open")
                        .font(Theme.font(12.5, .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(Capsule().fill(Theme.accent.opacity(0.88)))
                }
                .buttonStyle(.plain)
            } else if state.mode == .live, let url = item.url {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Text("Open")
                        .font(Theme.font(12.5, .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(Capsule().fill(Theme.accent.opacity(0.88)))
                }
                .buttonStyle(.plain)
            }
            if item.url != nil {
                QuickActionsMenu(items: [item]).fixedSize()
            }
            headerButton("xmark", help: "Close (Esc)") { state.quickLook = nil }
        }
        .padding(.horizontal, 20)
        .frame(height: 68)
    }

    private func headerButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(.white.opacity(0.72))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.white.opacity(0.075)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(help))
        .help(help)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text("Modified \(DisplayFormat.listDate(item.modifiedAt))")
                .font(Theme.font(11.5, .regular))
                .foregroundColor(Color.white.opacity(0.46))
            if !item.tags.isEmpty {
                Text("·").foregroundColor(Color.white.opacity(0.25))
                ForEach(item.tags.prefix(3), id: \.self) { tag in
                    TagChip(tag: tag)
                }
            }
            Spacer()
            Text("Space / Esc to close")
                .font(Theme.font(11.5, .regular))
                .foregroundColor(Color.white.opacity(0.34))
        }
        .padding(.horizontal, 20)
        .frame(height: 46)
    }

    // MARK: Preview body per kind

    @ViewBuilder
    private var previewBody: some View {
        if let url = item.url, !item.isFolder {
            SystemPreview(url: url).id(url)
        } else {
        switch item.kind {
        case .folder:
            folderPreview
        case .image:
            imagePreview
        case .pdf:
            pdfPreview
        case .text, .code:
            textPreview
        case .audio:
            audioPreview
        case .video:
            videoPreview
        case .font:
            fontPreview
        case .spreadsheet:
            spreadsheetPreview
        case .presentation:
            presentationPreview
        case .document:
            documentPreview
        case .application, .archive, .design, .other:
            genericPreview
        }
        }
    }

    private var folderPreview: some View {
        let children: [FileItem] = {
            if let nodeID = item.demoNodeID, let root = state.demoRoots[state.currentLocation],
               let node = DemoTree.find(nodeID, in: root) {
                return state.sortItems(DemoTree.items(from: node.children))
            }
            if let url = item.url {
                return state.sortItems((try? FileSystemService.list(directory: url, includeHidden: state.showHiddenFiles)) ?? [])
            }
            return []
        }()
        return VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white.opacity(0.045))
                if children.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "folder")
                            .font(.system(size: 44, weight: .light))
                            .foregroundColor(Color.white.opacity(0.35))
                        Text("This folder is empty")
                            .font(Theme.font(14, .regular))
                            .foregroundColor(Color.white.opacity(0.5))
                    }
                } else {
                    let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: cols, spacing: 12) {
                            ForEach(children.prefix(24)) { child in
                                VStack(spacing: 6) {
                                    ItemVisual(item: child, folderWidth: 68, glyphSize: 54)
                                    Text(child.name)
                                        .font(Theme.font(11.5, .regular))
                                        .foregroundColor(Color.white.opacity(0.82))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .frame(maxWidth: 170)
                                    if let count = child.countText {
                                        Text(count)
                                            .font(Theme.font(10.5, .regular))
                                            .foregroundColor(Theme.countBlue)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.035)))
                            }
                        }
                        .padding(14)
                    }
                }
            }
        }
    }

    private var imagePreview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.black.opacity(0.28))
            if state.mode == .live, let url = item.url {
                ThumbnailView(url: url, side: 520, corner: 16, modifiedAt: item.modifiedAt)
                    .frame(maxWidth: 520, maxHeight: 500)
                    .aspectRatio(contentMode: .fit)
                    .padding(14)
            } else {
                ProceduralArtView(seedText: item.name)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(14)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var pdfPreview: some View {
        Group {
            if state.mode == .live, let url = item.url, PDFDocument(url: url) != nil {
                PDFPreviewView(url: url)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                paperPreview(title: item.name, accent: Color(r: 232, g: 86, b: 74), badge: "PDF",
                             lines: ["Prepared for the UltraFinder library", "Document preview — generated demo content",
                                     "1. Overview", "This document is part of the curated demo workspace used to showcase",
                                     "the browsing experience without touching real files on disk.",
                                     "2. Highlights", "• Crisp typography and rich metadata", "• Instant Quick Look previews",
                                     "• Tags, checksums and live search", "3. Notes", "Switch to Live Mac in the sidebar to preview real PDF documents."])
            }
        }
    }

    private var textPreview: some View {
        let content: String = {
            if state.mode == .live, let url = item.url {
                if let handle = try? FileHandle(forReadingFrom: url) {
                    let data = (try? handle.read(upToCount: 120_000)) ?? Data()
                    try? handle.close()
                    if let text = String(data: data, encoding: .utf8) { return text }
                }
                return "This file isn’t plain UTF-8 text, so there’s no preview to show."
            }
            return demoTextSnippet(for: item)
        }()
        return ScrollView(.vertical, showsIndicators: true) {
            Text(content.isEmpty ? "(Empty file)" : content)
                .font(.system(size: item.kind == .code ? 12.5 : 13.5, weight: .regular, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.86))
                .lineSpacing(4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(20)
        }
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(r: 18, g: 19, b: 23).opacity(0.78))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func demoTextSnippet(for item: FileItem) -> String {
        let stem = (item.name as NSString).deletingPathExtension
        let ext = (item.name as NSString).pathExtension.lowercased()
        switch ext {
        case "json":
            return """
            {
              "name": "\(stem)",
              "generatedBy": "UltraFinder Demo Library",
              "version": "1.0.0",
              "features": [
                "grid", "list", "columns", "gallery",
                "quickLook", "inspector", "commandPalette"
              ],
              "shortcuts": {
                "search": "⌘F",
                "commandPalette": "⌘K",
                "quickLook": "Space",
                "inspector": "⌘I"
              },
              "active": true
            }
            """
        case "js", "ts":
            return """
            // \(item.name)
            // Part of the PulseBoard project — a realtime metrics dashboard.

            export function createBoard(name, widgets = []) {
              const state = { name, widgets, updatedAt: Date.now() };
              return {
                name: state.name,
                add(widget) {
                  state.widgets.push({ ...widget, id: crypto.randomUUID() });
                  return this;
                },
                render(ctx) {
                  ctx.clearRect(0, 0, ctx.canvas.width, ctx.canvas.height);
                  for (const widget of state.widgets) drawWidget(ctx, widget);
                },
              };
            }
            """
        case "css":
            return """
            /* \(item.name) */
            :root {
              --bg: #14161a;
              --panel: rgba(255, 255, 255, 0.06);
              --accent: #5b8dfb;
              --text: rgba(255, 255, 255, 0.92);
              --radius: 18px;
            }

            .board {
              display: grid;
              grid-template-columns: repeat(3, minmax(0, 1fr));
              gap: 16px;
              padding: 24px;
              border-radius: var(--radius);
              background: var(--panel);
              backdrop-filter: blur(24px);
            }
            """
        case "swift":
            return """
            // \(item.name)
            import SwiftUI

            struct BoardView: View {
                @State private var query = ""

                var body: some View {
                    VStack(spacing: 16) {
                        Text("PulseBoard")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        TextField("Search metrics…", text: $query)
                            .textFieldStyle(.roundedBorder)
                    }
                    .padding(24)
                }
            }
            """
        case "md":
            return """
            # \(stem)

            > Part of the curated UltraFinder demo library.

            ## Summary
            - **Owner:** Design Systems team
            - **Status:** In progress
            - **Updated:** Today

            ## Notes
            1. Keep the glass surfaces layered and calm.
            2. Use a single accent colour for selection and counts.
            3. Every action should be reversible — try moving this item to the
               Trash and then press **Undo** in the toast.

            ## Next steps
            - [x] Draft the layout
            - [x] Add keyboard navigation
            - [ ] Ship it
            """
        case "csv":
            return """
            Date,Metric,Value,Delta
            2026-01-06,Active Users,12840,+4.2%
            2026-01-13,Active Users,13502,+5.2%
            2026-01-20,Retention,68.4%,+1.1%
            2026-01-27,Retention,70.2%,+1.8%
            2026-02-03,Revenue,"$48,210",+3.9%
            """
        case "html", "htm":
            return """
            <!doctype html>
            <html lang="en">
              <head>
                <meta charset="utf-8" />
                <title>\(stem)</title>
                <style>
                  body { background:#121316; color:#f2f2f4; font-family:-apple-system; }
                  .card { padding:32px; border-radius:20px; background:rgba(255,255,255,.06); }
                </style>
              </head>
              <body>
                <main class="card">
                  <h1>\(stem)</h1>
                  <p>Demo HTML document from the UltraFinder library.</p>
                </main>
              </body>
            </html>
            """
        default:
            return """
            \(stem)
            \(String(repeating: "─", count: 46))

            This is a demo text document inside the UltraFinder curated library.
            Switch the sidebar toggle to “Live Mac” to browse, preview and edit
            real files on this Mac.

            • Created for showcasing Quick Look previews
            • Safe to rename, duplicate, compress or trash
            • Every destructive action can be undone from the toast
            """
        }
    }

    private func paperPreview(title: String, accent: Color, badge: String, lines: [String]) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(accent)
                        .frame(width: 56, height: 26)
                        .overlay(Text(badge).font(.system(size: 11, weight: .heavy)).foregroundColor(.white))
                    Spacer()
                    Text(DisplayFormat.shortDate(item.modifiedAt))
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundColor(Color(white: 0.42))
                }
                Text(title.replacingOccurrences(of: ".pdf", with: ""))
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                    .foregroundColor(Color(r: 28, g: 32, b: 44))
                Rectangle().fill(accent.opacity(0.55)).frame(height: 3).frame(maxWidth: 120)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    let isHeading = line.first.map { "0123456789•".contains($0) == false && line.hasSuffix(".") == false && line.count < 34 } ?? false
                    Text(line)
                        .font(.system(size: isHeading ? 15 : 13, weight: isHeading ? .semibold : .regular))
                        .foregroundColor(isHeading ? Color(r: 34, g: 38, b: 52) : Color(r: 78, g: 84, b: 98))
                        .lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 0)
            }
            .padding(34)
            .frame(maxWidth: 520)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.985), Color(white: 0.94)], startPoint: .top, endPoint: .bottom))
            )
            .shadow(color: Color.black.opacity(0.45), radius: 22, x: 0, y: 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
        }
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.black.opacity(0.26))
        )
    }

    private var audioPreview: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 0)
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(LinearGradient(colors: [Color(r: 255, g: 128, b: 180), Color(r: 132, g: 92, b: 244)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 156, height: 156)
                FileGlyph(kind: .audio, size: 116)
                    .hidden()
                Image(systemName: "waveform")
                    .font(.system(size: 58, weight: .medium))
                    .foregroundColor(.white.opacity(0.94))
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
            }
            .shadow(color: Color(r: 180, g: 100, b: 230).opacity(0.45), radius: 26, y: 14)
            Text((item.name as NSString).deletingPathExtension)
                .font(Theme.font(20, .semibold))
                .foregroundColor(.white.opacity(0.95))
            Text("Audio Track · \(DisplayFormat.bytes(item.size))")
                .font(Theme.font(12.5, .regular))
                .foregroundColor(Color.white.opacity(0.5))
            WaveformView(seedText: item.name, progress: 0.0)
                .frame(height: 62)
                .padding(.horizontal, 46)
            HStack(spacing: 26) {
                Image(systemName: "backward.fill").font(.system(size: 17)).foregroundColor(Color.white.opacity(0.6))
                ZStack {
                    Circle().fill(Theme.accent).frame(width: 52, height: 52)
                    Image(systemName: "play.fill").font(.system(size: 20, weight: .bold)).foregroundColor(.white).offset(x: 2)
                }
                Image(systemName: "forward.fill").font(.system(size: 17)).foregroundColor(Color.white.opacity(0.6))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color(r: 40, g: 28, b: 58).opacity(0.6), Color(r: 20, g: 20, b: 26).opacity(0.6)],
                                     startPoint: .top, endPoint: .bottom))
        )
    }

    private var videoPreview: some View {
        VStack(spacing: 0) {
            ZStack {
                if state.mode == .demo {
                    ProceduralArtView(seedText: item.name)
                        .overlay(Color.black.opacity(0.28))
                } else {
                    Color(r: 16, g: 17, b: 22).opacity(0.85)
                }
                ZStack {
                    Circle().fill(Color.white.opacity(0.16)).frame(width: 92, height: 92)
                    Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 1.5).frame(width: 92, height: 92)
                    Image(systemName: "play.fill").font(.system(size: 34, weight: .bold)).foregroundColor(.white).offset(x: 3)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))

            HStack(spacing: 12) {
                Image(systemName: "play.fill").font(.system(size: 12)).foregroundColor(Color.white.opacity(0.75))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.16)).frame(height: 4)
                        Capsule().fill(Theme.accent).frame(width: geo.size.width * 0.34, height: 4)
                        Circle().fill(Color.white).frame(width: 11, height: 11).offset(x: geo.size.width * 0.34 - 5)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 16)
                Text("01:12 / 03:28")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundColor(Color.white.opacity(0.55))
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 12)).foregroundColor(Color.white.opacity(0.6))
            }
            .padding(.top, 14)
            .padding(.horizontal, 6)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.black.opacity(0.30)))
    }

    private var fontPreview: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)
            Text("Aa")
                .font(.system(size: 112, weight: .semibold, design: .rounded))
                .foregroundColor(.white.opacity(0.96))
                .shadow(color: Theme.accent.opacity(0.6), radius: 24, y: 8)
            Text((item.name as NSString).deletingPathExtension)
                .font(Theme.font(20, .semibold))
                .foregroundColor(.white.opacity(0.92))
            Text("ABCDEFGHIJKLMNOPQRSTUVWXYZ\nabcdefghijklmnopqrstuvwxyz\n0123456789 & @ # % ( ) { }")
                .font(.system(size: 16, weight: .regular, design: .monospaced))
                .multilineTextAlignment(.center)
                .foregroundColor(Color.white.opacity(0.7))
                .lineSpacing(6)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color(r: 48, g: 52, b: 74).opacity(0.65), Color(r: 22, g: 23, b: 30).opacity(0.65)],
                                     startPoint: .top, endPoint: .bottom))
        )
    }

    private var spreadsheetPreview: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(["A", "B", "C", "D"], id: \.self) { col in
                    Text(col)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.55))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 28)
            .background(Color.white.opacity(0.07))
            ForEach(0..<11, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { col in
                        let value = spreadsheetCell(row: row, col: col)
                        Text(value)
                            .font(.system(size: 12, weight: row == 0 ? .semibold : .regular, design: .monospaced))
                            .foregroundColor(row == 0 ? Theme.accent : Color.white.opacity(0.82))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                    }
                }
                .frame(height: 32)
                .background(row % 2 == 0 ? Color.white.opacity(0.025) : Color.clear)
                Rectangle().fill(Color.white.opacity(0.055)).frame(height: 1)
            }
            Spacer(minLength: 0)
        }
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(r: 20, g: 21, b: 25).opacity(0.72)))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
    }

    private func spreadsheetCell(row: Int, col: Int) -> String {
        let rows: [[String]] = [
            ["Month", "Revenue", "Costs", "Margin"],
            ["January", "$48,210", "$21,400", "55.6%"],
            ["February", "$51,860", "$22,050", "57.5%"],
            ["March", "$56,340", "$23,900", "57.6%"],
            ["April", "$61,905", "$24,310", "60.7%"],
            ["May", "$64,120", "$25,800", "59.8%"],
            ["June", "$69,480", "$26,150", "62.4%"],
            ["July", "$72,310", "$27,020", "62.6%"],
            ["August", "$75,940", "$27,880", "63.3%"],
            ["September", "$80,215", "$28,450", "64.5%"],
            ["October", "$84,760", "$29,100", "65.7%"]
        ]
        guard row < rows.count, col < rows[row].count else { return "" }
        return rows[row][col]
    }

    private var presentationPreview: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if state.mode == .demo {
                    ProceduralArtView(seedText: item.name)
                } else {
                    LinearGradient(colors: [Color(r: 48, g: 54, b: 110), Color(r: 22, g: 24, b: 48)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("QUARTERLY REVIEW")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .kerning(2.2)
                        .foregroundColor(.white.opacity(0.75))
                    Text((item.name as NSString).deletingPathExtension)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text("Design Systems · 2026")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.7))
                }
                .padding(26)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))

            HStack(spacing: 8) {
                ForEach(0..<6, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(i == 0 ? Theme.accent : Color.white.opacity(0.14))
                        .frame(width: 52, height: 34)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                }
                Spacer()
                Text("Slide 1 of 6")
                    .font(Theme.font(11.5, .regular))
                    .foregroundColor(Color.white.opacity(0.46))
            }
            .padding(.top, 14)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.black.opacity(0.28)))
    }

    private var documentPreview: some View {
        paperPreview(title: item.name, accent: Color(r: 79, g: 143, b: 234), badge: (item.name as NSString).pathExtension.uppercased(),
                     lines: ["Overview", "This document belongs to the \(state.displayTitle) folder in the UltraFinder demo library.",
                             "Discussion", "The preview shows a rendered page instead of a raw file icon, giving you a quick glance at the content before opening.",
                             "Details", "• Word count: 284", "• Pages: 3", "• Author: UltraFinder Demo", "Next Steps", "Use the arrow keys to flip through neighbouring files, or press Space to dismiss Quick Look."])
    }

    private var genericPreview: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            FileGlyph(kind: item.kind, size: 150)
                .shadow(color: Color.black.opacity(0.4), radius: 22, y: 12)
            Text(item.name)
                .font(Theme.font(20, .semibold))
                .foregroundColor(.white.opacity(0.94))
            Text(item.kind == .application
                 ? (state.mode == .live ? "Application bundle" : "Demo application bundle")
                 : "\(item.kindText) · \(DisplayFormat.bytes(item.size))")
                .font(Theme.font(13, .regular))
                .foregroundColor(Color.white.opacity(0.52))
            Text(item.kind == .application
                 ? (state.mode == .live
                    ? "Open the application to launch it, or inspect its details in the Inspector."
                    : "Switch to Live Mac to launch real applications. In the Demo Library, apps are represented as sample items.")
                 : "No rich preview is available for this type. You can still inspect its metadata, tags and checksum in the Inspector.")
                .font(Theme.font(12.5, .regular))
                .foregroundColor(Color.white.opacity(0.42))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.03)))
    }
}

// MARK: - Waveform

struct WaveformView: View {
    let seedText: String
    var progress: Double = 0

    var body: some View {
        Canvas { context, size in
            var rng = SeededRNG(seed: seedText)
            let count = 54
            let gap: CGFloat = 3
            let barW = (size.width - gap * CGFloat(count - 1)) / CGFloat(count)
            for i in 0..<count {
                let t = Double(i) / Double(count)
                let envelope = 0.35 + 0.65 * sin(t * .pi)
                let h = max(6, CGFloat((0.25 + 0.75 * rng.next()) * envelope) * size.height)
                let x = CGFloat(i) * (barW + gap)
                let rect = CGRect(x: x, y: (size.height - h) / 2, width: barW, height: h)
                let played = t < progress
                context.fill(Path(roundedRect: rect, cornerRadius: barW / 2),
                             with: .color(played ? Color.white : Color.white.opacity(0.36)))
            }
        }
    }
}
