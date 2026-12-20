import SwiftUI
import PDFKit

struct InkStroke {
    var page: Int
    var color: NSColor
    var points: [CGPoint]
    static func width(_ size: CGSize) -> CGFloat { max(size.width, size.height) * 0.005 }
    func path(_ size: CGSize) -> NSBezierPath {
        let result = NSBezierPath()
        result.lineWidth = Self.width(size)
        result.lineCapStyle = .round
        result.lineJoinStyle = .round
        for (index,p) in points.enumerated() {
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
            for line in strokes { line.color.setStroke(); line.path(canvas.size).stroke() }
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
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
                    .overlay {
                        GeometryReader { geo in
                            Canvas { context,size in
                                for stroke in strokes + [line].compactMap({$0}) where stroke.page == page {
                                    var path = Path()
                                    path.addLines(stroke.points.map { CGPoint(x:$0.x*size.width,y:$0.y*size.height) })
                                    context.stroke(path,with:.color(Color(nsColor:stroke.color)),
                                                   style:StrokeStyle(lineWidth:InkStroke.width(size),lineCap:.round,lineJoin:.round))
                                }
                            }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 1)
                                .onChanged { value in
                                    if line == nil { line = InkStroke(page:page,color:NSColor(color),points:[]) }
                                    line?.points.append(CGPoint(x:min(1,max(0,value.location.x/geo.size.width)),y:min(1,max(0,value.location.y/geo.size.height))))
                                }.onEnded { _ in
                                    if let line, line.points.count > 1 { strokes.append(line) }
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
                        state.refreshAfterDrop()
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
