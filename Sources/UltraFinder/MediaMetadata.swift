import SwiftUI
import AVFoundation
import ImageIO

struct MediaMetadata: View {
    let url: URL
    @State private var rows: [(String, String)] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top) {
                    Text(row.0).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(row.1).textSelection(.enabled).multilineTextAlignment(.trailing)
                }.font(.caption)
            }
        }.task(id: url) {
            rows = await Self.read(url)
        }
    }

    static func read(_ url: URL) async -> [(String, String)] {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString:Any] {
            var result = [(String,String)]()
            if let width = props[kCGImagePropertyPixelWidth] as? Int,
               let height = props[kCGImagePropertyPixelHeight] as? Int {
                result.append(("Dimensions", "\(width) × \(height)"))
            }
            if let exif = props[kCGImagePropertyExifDictionary] as? [CFString:Any],
               let iso = exif[kCGImagePropertyExifISOSpeedRatings] as? [Int], let first = iso.first {
                result.append(("ISO", String(first)))
            }
            if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString:Any] {
                if let make = tiff[kCGImagePropertyTIFFMake] as? String { result.append(("Camera", make)) }
                if let model = tiff[kCGImagePropertyTIFFModel] as? String { result.append(("Model", model)) }
                if let artist = tiff[kCGImagePropertyTIFFArtist] as? String { result.append(("Artist", artist)) }
            }
            return result
        }
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration).seconds, duration.isFinite else { return [] }
        var result = [("Duration", String(format: "%.1f s", duration))]
        if let tracks = try? await asset.loadTracks(withMediaType: .video), let track = tracks.first {
            if let size = try? await track.load(.naturalSize) {
                result.append(("Video size", "\(Int(size.width)) × \(Int(size.height))"))
            }
            if let fps = try? await track.load(.nominalFrameRate) { result.append(("Frame rate", String(format: "%.2f fps", fps))) }
        }
        if let metadata = try? await asset.load(.commonMetadata) {
            for item in metadata where item.commonKey == .commonKeyArtist || item.commonKey == .commonKeyTitle {
                if let value = try? await item.load(.stringValue) {
                    result.append((item.commonKey == .commonKeyArtist ? "Artist" : "Title", value))
                }
            }
        }
        return result
    }
}
