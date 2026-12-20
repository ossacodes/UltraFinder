import AppKit
import SwiftUI
import Vision
import CoreImage
import ImageIO
import UniformTypeIdentifiers

struct ImageCrop: Equatable {
    var left: Double = 0
    var top: Double = 0
    var right: Double = 1
    var bottom: Double = 1

    func rect(in extent: CGRect) throws -> CGRect {
        guard left >= 0, top >= 0, right <= 1, bottom <= 1,
              right > left, bottom > top else { throw FileSystemError.invalidName }
        return CGRect(x: extent.minX + extent.width * left,
                      y: extent.minY + extent.height * (1 - bottom),
                      width: extent.width * (right - left),
                      height: extent.height * (bottom - top)).integral.intersection(extent)
    }
}

enum ImageTools {
    static func export(_ url: URL, width: Int? = nil, format: UTType = .png, removeBackground: Bool = false, crop: ImageCrop? = nil) throws -> URL {
        guard var image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
            throw FileSystemError.generic("Unable to read image.")
        }
        if removeBackground {
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(ciImage: image)
            try handler.perform([request])
            guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
                throw FileSystemError.generic("No foreground subject was found.")
            }
            let buffer = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
            let mask = CIImage(cvPixelBuffer: buffer)
            image = image.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: image.extent),
                kCIInputMaskImageKey: mask
            ])
        }
        if let crop {
            image = image.cropped(to: try crop.rect(in: image.extent))
        }
        if let width {
            guard (1...16384).contains(width), image.extent.width > 0 else { throw FileSystemError.invalidName }
            let scale = CGFloat(width) / image.extent.width
            image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        let context = CIContext()
        guard let pixels = context.createCGImage(image, from: image.extent) else { throw FileSystemError.invalidName }
        let ext = format.preferredFilenameExtension ?? "png"
        let name = url.deletingPathExtension().lastPathComponent + " Edited." + ext
        let target = FileSystemService.uniqueURL(for: name, in: url.deletingLastPathComponent())
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.identifier as CFString, 1, nil) else {
            throw FileSystemError.generic("This image format is unavailable.")
        }
        CGImageDestinationAddImage(destination, pixels, nil)
        guard CGImageDestinationFinalize(destination) else { throw FileSystemError.generic("Image export failed.") }
        try (data as Data).write(to: target, options: .withoutOverwriting)
        return target
    }
}

struct ImageToolsEditor: View {
    let url: URL
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var width = 1200
    @State private var resize = false
    @State private var background = false
    @State private var cropping = false
    @State private var crop = ImageCrop()
    @State private var format = "PNG"
    @State private var error = ""
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label("Image Tools", systemImage: "photo.on.rectangle.angled").font(.title3.bold())
            Text(url.lastPathComponent).lineLimit(1).foregroundStyle(.secondary)
            Toggle("Crop image", isOn: $cropping)
            if cropping {
                if let image = NSImage(contentsOf: url) {
                    GeometryReader { geometry in
                        let ratio = min(geometry.size.width / max(1, image.size.width), geometry.size.height / max(1, image.size.height))
                        let w = image.size.width * ratio, h = image.size.height * ratio
                        ZStack {
                            Image(nsImage: image).resizable().scaledToFit()
                            Rectangle().strokeBorder(.white, lineWidth: 2)
                                .frame(width: w * (crop.right - crop.left), height: h * (crop.bottom - crop.top))
                                .position(x: geometry.size.width / 2 + w * ((crop.left + crop.right) / 2 - 0.5),
                                          y: geometry.size.height / 2 + h * ((crop.top + crop.bottom) / 2 - 0.5))
                        }
                    }.frame(height: 120)
                }
                cropSlider("Left", value: $crop.left, range: 0...max(0, crop.right - 0.01))
                cropSlider("Top", value: $crop.top, range: 0...max(0, crop.bottom - 0.01))
                cropSlider("Right", value: $crop.right, range: min(1, crop.left + 0.01)...1)
                cropSlider("Bottom", value: $crop.bottom, range: min(1, crop.top + 0.01)...1)
                Button("Reset Crop") { crop = ImageCrop() }.font(.caption)
            }
            Toggle("Resize image", isOn: $resize)
            if resize { Stepper("Width: \(width) px", value: $width, in: 1...16384, step: 100) }
            Toggle("Remove background", isOn: $background)
            Picker("Format", selection: $format) {
                Text("PNG").tag("PNG")
                if !background { Text("HEIC").tag("HEIC"); Text("JPEG").tag("JPEG") }
            }.pickerStyle(.segmented)
            Text("Exports a new file beside the original.").font(.caption).foregroundStyle(.secondary)
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.disabled(busy)
                Button(busy ? "Exporting…" : "Export") {
                    busy = true
                    let selected = format
                    let type: UTType = selected == "HEIC" ? .heic : selected == "JPEG" ? .jpeg : .png
                    let size = resize ? width : nil
                    let remove = background
                    let region = cropping ? crop : nil
                    Task {
                        do {
                            let result = try await Task.detached { try ImageTools.export(url, width: size, format: remove ? .png : type, removeBackground: remove, crop: region) }.value
                            state.recordMoves(created: [result])
                            state.refreshAfterDrop()
                            dismiss()
                        } catch { self.error = error.localizedDescription; busy = false }
                    }
                }.buttonStyle(.borderedProminent).disabled(busy)
            }
        }.padding(22).frame(width: 380)
        .onChange(of: background) { _, value in if value { format = "PNG" } }
    }
    private func cropSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).frame(width: 48, alignment: .leading)
            Slider(value: value, in: range)
            Text("\(Int(value.wrappedValue * 100))%").monospacedDigit().frame(width: 38, alignment: .trailing)
        }.font(.caption)
    }
}
