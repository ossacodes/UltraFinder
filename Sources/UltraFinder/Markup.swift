import SwiftUI
import PDFKit

enum MarkupTool: String, CaseIterable {
    case pen = "Pen", line = "Line", rectangle = "Rectangle", ellipse = "Ellipse", text = "Text", signature = "Signature"
}

struct InkStroke {
    var page: Int
    var color: NSColor
    var points: [CGPoint]
    var tool: MarkupTool = .pen
    var text = ""
    static func width(_ size: CGSize) -> CGFloat { max(size.width, size.height) * 0.005 }
    func path(_ size: CGSize) -> NSBezierPath {
        let result = NSBezierPath()
        result.lineWidth = Self.width(size)
        result.lineCapStyle = .round
        result.lineJoinStyle = .round
        if let first = points.first, let last = points.last, [.rectangle, .ellipse].contains(tool) {
            let a = CGPoint(x: first.x * size.width, y: (1-first.y) * size.height)
            let b = CGPoint(x: last.x * size.width, y: (1-last.y) * size.height)
            let rect = CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(a.x-b.x), height: abs(a.y-b.y))
            let shape = tool == .rectangle ? NSBezierPath(rect: rect) : NSBezierPath(ovalIn: rect)
            shape.lineWidth = result.lineWidth
            return shape
        }
        let vertices = tool == .line ? [points.first, points.last].compactMap { $0 } : points
        for (index,p) in vertices.enumerated() {
            let translated = CGPoint(x: p.x * size.width, y: (1-p.y) * size.height)
            if index == 0 { result.move(to: translated) } else { result.line(to: translated) }
        }
        return result
    }
}

enum AnnotationExport {
    static func save(url: URL, strokes: [InkStroke]) throws -> URL {
        let pdf = url.pathExtension.lowercased() == "pdf"
        let data: Data?
        if pdf {
            guard let document = PDFDocument(url: url), document.allowsCommenting else {
                throw FileSystemError.generic("This document doesn’t allow annotations.")
            }
            for line in strokes {
                guard let page = document.page(at: line.page), page.rotation == 0 else {
                    throw FileSystemError.generic("Open rotated pages in Preview to mark them up.")
                }
                let bounds = page.bounds(for: .cropBox)
                if [.text, .signature].contains(line.tool), let point = line.points.first {
                    let rect = CGRect(x: bounds.minX + point.x * bounds.width, y: bounds.minY + (1-point.y) * bounds.height - 24, width: min(220, bounds.width * 0.5), height: 24)
                    let annotation = PDFAnnotation(bounds: rect, forType: .freeText, withProperties: nil)
                    annotation.contents = line.text
                    annotation.font = line.tool == .signature ? NSFont(name: "SnellRoundhand", size: 18) : NSFont.systemFont(ofSize: 16)
                    annotation.fontColor = line.color
                    annotation.color = .clear
                    page.addAnnotation(annotation)
                    continue
                }
                let annotation = PDFAnnotation(bounds: bounds, forType:.ink,withProperties:nil)
                annotation.color = line.color
                let border = PDFBorder()
                border.lineWidth = InkStroke.width(bounds.size)
                annotation.border = border
                annotation.add(line.path(bounds.size))
                page.addAnnotation(annotation)
            }
            data = document.dataRepresentation()
        } else {
            guard let image = NSImage(contentsOf: url), let source = image.cgImage(forProposedRect: nil, context: nil, hints:nil),
                  let canvas = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:source.width, pixelsHigh:source.height, bitsPerSample:8,
                                              samplesPerPixel:4, hasAlpha:true, isPlanar:false, colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0),
                  let context = NSGraphicsContext(bitmapImageRep: canvas) else {
                throw FileSystemError.generic("This image is unavailable.")
            }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            context.cgContext.draw(source, in: CGRect(origin:.zero, size:canvas.size))
            for line in strokes {
                if [.text, .signature].contains(line.tool), let point = line.points.first {
                    let font = line.tool == .signature ? (NSFont(name: "SnellRoundhand", size: 24) ?? .systemFont(ofSize: 24)) : .systemFont(ofSize: 22)
                    (line.text as NSString).draw(at: CGPoint(x: point.x * canvas.size.width, y: (1-point.y) * canvas.size.height - 24),
                                                 withAttributes: [.font: font, .foregroundColor: line.color])
                } else { line.color.setStroke(); line.path(canvas.size).stroke() }
            }
            NSGraphicsContext.restoreGraphicsState()
            data = canvas.representation(using:.png,properties:[:])
        }
        guard let data else { throw FileSystemError.generic("Unable to save the marked copy.") }
        let name = url.deletingPathExtension().lastPathComponent + " Marked" + (pdf ? ".pdf" : ".png")
        let result = FileSystemService.uniqueURL(for: name, in: url.deletingLastPathComponent())
        try data.write(to:result,options:.withoutOverwriting)
        return result
    }
}

struct MarkupEditor: View {
    let url: URL
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var image: NSImage?
    @State private var strokes = [InkStroke]()
    @State private var line: InkStroke?
    @State private var page = 0
    @State private var pages = 1
    @State private var color = Color.red
    @State private var tool = MarkupTool.pen
    @State private var labelText = ""
    @State private var error = ""
    var body: some View {
        VStack(spacing: 15) {
            HStack(spacing: 14) {
                Label("Markup", systemImage:"pencil.tip").font(.headline)
                ColorPicker("Ink", selection: $color, supportsOpacity: false).labelsHidden()
                Button { _ = strokes.popLast() } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(strokes.isEmpty).help("Undo stroke")
                Spacer()
                if pages > 1 {
                    Button { page -= 1; loadPage() } label: { Image(systemName: "chevron.left") }.disabled(page == 0)
                    Text("\(page+1) of \(pages)").monospacedDigit()
                    Button { page += 1; loadPage() } label: { Image(systemName: "chevron.right") }.disabled(page+1 == pages)
                }
            }
            HStack {
                Picker("Tool", selection: $tool) {
                    ForEach(MarkupTool.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
            }
            if [.text, .signature].contains(tool) {
                TextField(tool == .signature ? "Signature name" : "Text to place", text: $labelText).textFieldStyle(.roundedBorder)
            }
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
                    .overlay {
                        GeometryReader { geo in
                            Canvas { context,size in
                                for stroke in strokes + [line].compactMap({$0}) where stroke.page == page {
                                    let points = stroke.points.map { CGPoint(x:$0.x*size.width,y:$0.y*size.height) }
                                    if let first = points.first, [.text, .signature].contains(stroke.tool) {
                                        context.draw(Text(stroke.text).font(stroke.tool == .signature ? .custom("SnellRoundhand", size: 24) : .system(size: 20)).foregroundColor(Color(nsColor: stroke.color)), at: first, anchor: .topLeading)
                                    } else {
                                        var path = Path()
                                        if let a = points.first, let b = points.last, [.rectangle, .ellipse].contains(stroke.tool) {
                                            let rect = CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(a.x-b.x), height: abs(a.y-b.y))
                                            path = stroke.tool == .rectangle ? Path(rect) : Path(ellipseIn: rect)
                                        } else if stroke.tool == .line, let a = points.first, let b = points.last {
                                            path.addLines([a,b])
                                        } else { path.addLines(points) }
                                        context.stroke(path,with:.color(Color(nsColor:stroke.color)),
                                                       style:StrokeStyle(lineWidth:InkStroke.width(size),lineCap:.round,lineJoin:.round))
                                    }
                                }
                            }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    if line == nil { line = InkStroke(page:page,color:NSColor(color),points:[],tool:tool,text:labelText) }
                                    line?.points.append(CGPoint(x:min(1,max(0,value.location.x/geo.size.width)),y:min(1,max(0,value.location.y/geo.size.height))))
                                }.onEnded { _ in
                                    if let line, line.points.count > 1 || ([.text, .signature].contains(line.tool) && !line.text.isEmpty) { strokes.append(line) }
                                    line = nil
                                })
                        }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(.black.opacity(0.22),in: RoundedRectangle(cornerRadius:12))
            } else { Spacer() }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Button("Open in Preview") {
                    if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") {
                        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save a Copy") {
                    do {
                        let result = try AnnotationExport.save(url:url,strokes:strokes)
                        state.recordMoves(created:[result])
                        if !state.upsertLiveItems([result]) { state.refreshAfterDrop() }
                        state.showToast("Saved \(result.lastPathComponent)")
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.disabled(strokes.isEmpty).keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width:650,height:500).onAppear { loadPage() }
    }

    private func loadPage() {
        if url.pathExtension.lowercased() == "pdf", let document = PDFDocument(url:url), let sheet = document.page(at:page) {
            pages = document.pageCount
            image = sheet.thumbnail(of: CGSize(width:1200,height:1200),for:.cropBox)
        } else { image = NSImage(contentsOf:url) }
        error = image == nil ? "Preview unavailable." : ""
    }
}
