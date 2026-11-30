import Foundation
import Dispatch
import Darwin

/// Watches directory entries, not individual file contents. No polling.
@MainActor
final class DesktopDirectoryWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private var generation = 0
    private var debounceGeneration = 0
    var onChange: (() -> Void)?
    var onInvalidated: (() -> Void)?
    var running: Bool { source != nil }

    @discardableResult
    func start(url: URL) -> Bool {
        guard source == nil else { return true }
        let fd = open(url.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return false }
        let watch = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .revoke], queue: .main)
        generation += 1
        let token = generation
        watch.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == token, let current = self.source else { return }
                if !current.data.intersection([.rename, .delete, .revoke]).isEmpty {
                    self.stop()
                    self.onInvalidated?()
                } else {
                    self.debounce(token: token)
                }
            }
        }
        watch.setCancelHandler { _ = close(fd) }
        source = watch
        watch.resume()
        return true
    }

    private func debounce(token: Int) {
        pending?.cancel()
        debounceGeneration += 1
        let debounceToken = debounceGeneration
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == token, self.debounceGeneration == debounceToken else { return }
                self.pending = nil
                self.onChange?()
            }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    func cancelPending() {
        debounceGeneration += 1
        pending?.cancel()
        pending = nil
    }

    func stop() {
        generation += 1
        cancelPending()
        source?.cancel()
        source = nil
    }
}
