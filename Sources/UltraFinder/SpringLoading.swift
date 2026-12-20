import AppKit

extension AppState {
    func scheduleSpringLoad(_ url: URL) {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: "uf.springLoading") as? Bool ?? true else { return }
        let target = url.standardizedFileURL
        guard target != liveURL?.standardizedFileURL,
              !fileDragSource.activeURLs.contains(where: { target.path == $0.standardizedFileURL.path || target.path.hasPrefix($0.standardizedFileURL.path + "/") }) else { return }
        springTask?.cancel()
        springTarget = target
        let delay = min(3, max(0.3, defaults.object(forKey: "uf.springDelay") as? Double ?? 0.8))
        springTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self, self.springTarget == target else { return }
            self.springTarget = nil
            if self.springOrigin == nil { self.springOrigin = self.liveURL }
            self.openLiveFolder(target, recordHistory: false)
            self.watchForCancelledSpringLoad()
        }
    }

    func cancelSpringLoad(_ url: URL) {
        guard springTarget == url.standardizedFileURL else { return }
        springTask?.cancel()
        springTask = nil
        springTarget = nil
    }

    /// A drag has no reliable "ended" callback in the destination window when
    /// it came from Finder or ended over another app. Once the mouse button is
    /// released without a drop, restore the folder that was spring-loaded.
    private func watchForCancelledSpringLoad() {
        springWatchTask?.cancel()
        springWatchTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
                guard let self, self.springOrigin != nil else { return }
                guard NSEvent.pressedMouseButtons == 0 else { continue }
                // Let a real drop complete before treating the release as a
                // cancellation.
                do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
                guard self.springOrigin != nil, NSEvent.pressedMouseButtons == 0 else { continue }
                self.finishSpringLoading(cancelled: true)
                return
            }
        }
    }

    func finishSpringLoading(cancelled: Bool) {
        springTask?.cancel()
        springTask = nil
        springWatchTask?.cancel()
        springWatchTask = nil
        springTarget = nil
        guard let origin = springOrigin else { return }
        springOrigin = nil
        if cancelled { openLiveFolder(origin, recordHistory: false) }
        else { pushHistory() }
    }

    func returnFromSpringLoadIfOutside() {
        guard let origin = springOrigin else { return }
        Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            guard let self, self.springOrigin == origin else { return }
            let pointer = NSEvent.mouseLocation
            let inside = NSApp.windows.contains { window in
                guard let browser = (window as? UltraWindow)?.browser, browser === self else { return false }
                return window.isVisible && window.frame.contains(pointer)
            }
            if !inside { self.finishSpringLoading(cancelled: true) }
        }
    }
}
