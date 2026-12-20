import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

enum MediaTrim {
    static func export(_ url: URL, start: Double, end: Double, audioOnly: Bool) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard start >= 0, end > start, end <= duration + 0.01 else { throw FileSystemError.invalidName }
        let ext = audioOnly ? "m4a" : "mov"
        let target = FileSystemService.uniqueURL(for: url.deletingPathExtension().lastPathComponent + " Trimmed." + ext, in: url.deletingLastPathComponent())
        guard let session = AVAssetExportSession(asset: asset, presetName: audioOnly ? AVAssetExportPresetAppleM4A : AVAssetExportPresetHighestQuality) else {
            throw FileSystemError.generic("This media format cannot be exported.")
        }
        session.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), end: CMTime(seconds: end, preferredTimescale: 600))
        session.outputURL = target
        session.outputFileType = audioOnly ? .m4a : .mov
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { continuation.resume() }
        }
        guard session.status == .completed else { throw session.error ?? FileSystemError.generic("Export failed.") }
        return target
    }
}

struct MediaTrimEditor: View {
    let url: URL
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var duration = 0.0
    @State private var start = 0.0
    @State private var end = 0.0
    @State private var audioOnly = false
    @State private var busy = false
    @State private var error = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Trim Media", systemImage: "scissors").font(.title3.bold())
            Text(url.lastPathComponent).foregroundStyle(.secondary).lineLimit(1)
            if duration > 0 {
                Text("Start · \(start, specifier: "%.1f") s")
                Slider(value: $start, in: 0...max(0, end - 0.1))
                Text("End · \(end, specifier: "%.1f") s")
                Slider(value: $end, in: min(duration, start + 0.1)...duration)
                Toggle("Export audio only", isOn: $audioOnly)
            } else if error.isEmpty {
                ProgressView()
            }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.disabled(busy)
                Button(busy ? "Exporting…" : "Save a Copy") {
                    busy = true
                    Task {
                        do {
                            let result = try await MediaTrim.export(url, start: start, end: end, audioOnly: audioOnly)
                            state.recordMoves(created: [result])
                            if !state.upsertLiveItems([result]) { state.refreshAfterDrop() }
                            dismiss()
                        } catch { self.error = error.localizedDescription; busy = false }
                    }
                }.disabled(duration <= 0 || end <= start || busy).buttonStyle(.borderedProminent)
            }
        }.padding(22).frame(width: 400).interactiveDismissDisabled(busy)
        .task {
            do {
                let time = try await AVURLAsset(url: url).load(.duration).seconds
                guard time.isFinite, time > 0 else { throw FileSystemError.invalidName }
                duration = time
                end = time
            } catch { self.error = error.localizedDescription }
        }
    }
}
