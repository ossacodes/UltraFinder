import Foundation
import Darwin

/// Watches the displayed directory and periodically checks child metadata,
/// which can change without producing an event on the parent directory.
@MainActor
final class LiveFolderMonitor {
    private var source: DispatchSourceFileSystemObject?
    private var periodic: Task<Void, Never>?

    func start(url: URL, onChange: @escaping @MainActor () -> Void) {
        stop()
        let descriptor = open(url.path, O_EVTONLY)
        if descriptor >= 0 {
            let watcher = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor,
                eventMask: [.write, .delete, .rename, .attrib, .extend, .link, .revoke],
                queue: .main
            )
            watcher.setEventHandler { onChange() }
            watcher.setCancelHandler { close(descriptor) }
            source = watcher
            watcher.resume()
        }
        periodic = Task {
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 5_000_000_000) }
                catch { return }
                guard !Task.isCancelled else { return }
                onChange()
            }
        }
    }

    func stop() {
        source?.cancel()
        source = nil
        periodic?.cancel()
        periodic = nil
    }
}
