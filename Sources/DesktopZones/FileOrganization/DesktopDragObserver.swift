import AppKit
import ApplicationServices

/// Observes native Finder desktop drags without consuming events or moving files.
/// Only confirmed desktop-icon to desktop gestures schedule a read-only rescan.
@MainActor
final class DesktopDragObserver {
    private var monitor: Any?
    private var startPoint: CGPoint?
    private var checkedSource = false
    private var sourceIsIcon = false
    private var pending: DispatchWorkItem?
    private var generation = 0
    var canObserve: (() -> Bool)?
    var onDesktopDrag: (() -> Void)?
    var onInvalidated: (() -> Void)?
    var enabled: Bool { monitor != nil }

    func start() -> Bool {
        guard monitor == nil else { return true }
        guard AXIsProcessTrusted() else { return false }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        return monitor != nil
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        reset()
        cancelPending()
    }

    func cancelPending() {
        generation += 1
        pending?.cancel()
        pending = nil
        reset()
    }

    private func reset() {
        startPoint = nil
        checkedSource = false
        sourceIsIcon = false
    }

    private func handle(_ event: NSEvent) {
        guard AXIsProcessTrusted() else { stop(); onInvalidated?(); return }
        guard canObserve?() == true,
              let point = event.cgEvent?.location else { reset(); return }
        switch event.type {
        case .leftMouseDown:
            reset()
            // Finder may receive focus after the mouse down; verify on first drag.
            startPoint = point
        case .leftMouseDragged:
            guard let startPoint, !checkedSource,
                  hypot(point.x - startPoint.x, point.y - startPoint.y) >= 8 else { return }
            checkedSource = true
            guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else { return }
            sourceIsIcon = FinderDesktopHit.at(startPoint)?.isDesktopIcon == true
        case .leftMouseUp:
            defer { reset() }
            guard sourceIsIcon, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder",
                  let hit = FinderDesktopHit.at(point), hit.isEmptyDesktop || hit.isDesktopIcon else { return }
            pending?.cancel()
            generation += 1
            let token = generation
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.generation == token, self.canObserve?() == true else { return }
                    self.pending = nil
                    self.onDesktopDrag?()
                }
            }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        default: break
        }
    }
}
