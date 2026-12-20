import Foundation

enum FolderSize {
    static func calculate(_ root: URL) throws -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileAllocatedSizeKey, .fileSizeKey]
        var failure: Error?
        guard let iterator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), errorHandler: { _, error in
            failure = error
            return false
        }) else { throw FileSystemError.notFound }
        var total: Int64 = 0
        while let url = iterator.nextObject() as? URL {
            if Task.isCancelled { throw CancellationError() }
            let values = try url.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true { iterator.skipDescendants(); continue }
            if values.isRegularFile == true { total += Int64(values.fileAllocatedSize ?? values.fileSize ?? 0) }
        }
        if let failure { throw failure }
        return total
    }
}

import SwiftUI

struct FolderSizeView: View {
    let url: URL
    @State private var size: Int64?
    @State private var calculating = false
    @State private var error = ""
    @State private var job: Task<Void, Never>?
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let size { Text(DisplayFormat.bytes(size)).font(.caption).foregroundStyle(.secondary) }
            else if calculating {
                HStack {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { job?.cancel() }
                }
            } else {
                Button("Calculate Folder Size") {
                    calculating = true
                    error = ""
                    job = Task {
                        let worker = Task.detached(priority: .utility) { try FolderSize.calculate(url) }
                        do {
                            size = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                        } catch is CancellationError { }
                        catch { self.error = error.localizedDescription }
                        calculating = false
                    }
                }
            }
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.orange) }
        }.onDisappear { job?.cancel() }
    }
}
