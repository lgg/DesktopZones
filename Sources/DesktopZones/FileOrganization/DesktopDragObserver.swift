import AppKit
import ApplicationServices

/// Observes native Finder desktop drags without consuming events or moving files.
/// Only confirmed desktop-icon to desktop gestures schedule a read-only rescan.
@MainActor
final class DesktopDragObserver {
    private var monitor: Any?
    private var localMonitor: Any?
    private var startPoint: CGPoint?
    private var startTimestamp: TimeInterval?
    private var monitorGeneration = 0
    private var checkedSource = false
    private var sourceWasDesktopIcon = false
    private var baseline: NativeDragBaseline?
    private var sourceName: String?
    private var pending: DispatchWorkItem?
    private var captureTask: Task<Void, Never>?
    private var completionTask: Task<Void, Never>?
    private var generation = 0
    var canObserve: (() -> Bool)?
    var onBeginDesktopDrag: (@MainActor () async -> NativeDragBaseline?)?
    var onDesktopDrag: (@MainActor (NativeDragBaseline, NativeDragEvidence) async -> Void)?
    var isTracking: Bool {
        if pending != nil || captureTask != nil || completionTask != nil { return true }
        guard startPoint != nil, let startTimestamp else { return false }
        let age = ProcessInfo.processInfo.systemUptime - startTimestamp
        return age >= 0 && age <= 60
    }
    var onInvalidated: (() -> Void)?
    var onGestureEnded: (() -> Void)?
    var enabled: Bool { monitor != nil }

    @discardableResult
    func revalidatePermission() -> Bool {
        guard enabled else { return true }
        guard AXIsProcessTrusted() else {
            stop()
            onInvalidated?()
            return false
        }
        return true
    }

    func start() -> Bool {
        guard monitor == nil else { return true }
        guard AXIsProcessTrusted() else { return false }
        monitorGeneration += 1
        let token = monitorGeneration
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.monitorGeneration == token else { return }
                if event.type != .flagsChanged || !event.modifierFlags.intersection([.option, .control]).isEmpty {
                    self.cancelPending()
                }
            }
            return event
        }
        guard localMonitor != nil else { stop(); return false }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .otherMouseDown, .keyDown, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.monitorGeneration == token else { return }
                self.handle(event)
            }
        }
        if monitor == nil { stop() }
        return monitor != nil
    }

    func stop() {
        monitorGeneration += 1
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        localMonitor = nil
        monitor = nil
        reset()
        cancelPending()
    }

    func cancelPending() {
        generation += 1
        pending?.cancel()
        pending = nil
        completionTask?.cancel()
        completionTask = nil
        reset()
    }

    private func reset() {
        captureTask?.cancel()
        captureTask = nil
        startPoint = nil
        startTimestamp = nil
        checkedSource = false
        sourceWasDesktopIcon = false
        baseline = nil
        sourceName = nil
    }

    private func handle(_ event: NSEvent) {
        guard revalidatePermission() else { return }
        // A key press (including Escape) or another button interrupts the
        // gesture even if the event has no meaningful mouse location.
        if event.type == .keyDown || event.type == .rightMouseDown || event.type == .otherMouseDown {
            cancelPending()
            return
        }
        if event.type == .flagsChanged {
            if !event.modifierFlags.intersection([.option, .control]).isEmpty { cancelPending() }
            return
        }
        // A newly delivered click after the previous asynchronous completion
        // began must invalidate that completion even if the controller is busy.
        if event.type == .leftMouseDown { cancelPending() }
        guard QuickHidePolicy.eventIsFresh(timestamp: event.timestamp, now: ProcessInfo.processInfo.systemUptime) else {
            cancelPending()
            return
        }
        // Reject stale gestures and modifier-copy even when a release event
        // is missing. This never intercepts the underlying Finder drag.
        if event.type == .leftMouseDragged || event.type == .leftMouseUp {
            guard let startTimestamp, event.timestamp.isFinite,
                  event.timestamp >= startTimestamp, event.timestamp - startTimestamp <= 60,
                  event.modifierFlags.intersection([.option, .control]).isEmpty else { cancelPending(); return }
        }
        // Avoid remapping display/zone geometry on every mouseDragged event.
        if event.type == .leftMouseDragged, checkedSource || startPoint == nil { return }
        guard canObserve?() == true,
              let point = event.cgEvent?.location else { cancelPending(); return }
        switch event.type {
        case .leftMouseDown:
            // Establish the original hit before Finder can move the drag
            // image. Finder focus itself is checked at the drag threshold.
            guard event.modifierFlags.intersection([.option, .control]).isEmpty else { return }
            sourceWasDesktopIcon = FinderDesktopHit.at(point)?.isDesktopIcon == true
            guard sourceWasDesktopIcon else { return }
            guard event.timestamp.isFinite else { return }
            startPoint = point
            startTimestamp = event.timestamp
        case .leftMouseDragged:
            guard let startPoint, !checkedSource,
                  hypot(point.x - startPoint.x, point.y - startPoint.y) >= 8 else { return }
            checkedSource = true
            guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else { return }
            guard sourceWasDesktopIcon,
                  event.modifierFlags.intersection([.option, .control]).isEmpty else { return }
            let token = generation
            captureTask = Task { @MainActor [weak self] in
                guard let self, self.generation == token else { return }
                defer {
                    if self.generation == token {
                        self.captureTask = nil
                        self.onGestureEnded?()
                    }
                }
                guard !Task.isCancelled, NSEvent.pressedMouseButtons == 1 else { return }
                guard let captured = await self.onBeginDesktopDrag?(),
                      self.generation == token, !Task.isCancelled,
                      self.startPoint == startPoint, self.checkedSource,
                      self.canObserve?() == true, AXIsProcessTrusted(),
                      NSEvent.pressedMouseButtons == 1,
                      NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder",
                      let matched = NativeDragEvidence.matchSource(at: startPoint, in: captured.snapshot,
                        selectedNames: captured.selectedNames) else { return }
                self.baseline = captured
                self.sourceName = matched
            }
        case .leftMouseUp:
            defer {
                reset()
                if pending == nil { onGestureEnded?() }
            }
            guard let baseline, let sourceName, let startPoint,
                  event.modifierFlags.intersection([.option, .control]).isEmpty,
                  NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder",
                  let hit = FinderDesktopHit.at(point), hit.isEmptyDesktop || hit.isDesktopIcon else { return }
            let evidence = NativeDragEvidence(sourceName: sourceName, start: startPoint, end: point)
            pending?.cancel()
            generation += 1
            let token = generation
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.generation == token else { return }
                    self.pending = nil
                    guard AXIsProcessTrusted() else { self.stop(); self.onInvalidated?(); return }
                    guard self.canObserve?() == true,
                          NSEvent.pressedMouseButtons == 0,
                          NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else {
                        self.onGestureEnded?()
                        return
                    }
                    self.completionTask = Task { @MainActor [weak self] in
                        guard let self, self.generation == token, !Task.isCancelled else { return }
                        defer {
                            if self.generation == token {
                                self.completionTask = nil
                                self.onGestureEnded?()
                            }
                        }
                        guard self.canObserve?() == true, AXIsProcessTrusted(),
                              NSEvent.pressedMouseButtons == 0,
                              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else { return }
                        await self.onDesktopDrag?(baseline, evidence)
                    }
                }
            }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        default: cancelPending()
        }
    }
}
