import AppKit
import ApplicationServices
import CoreGraphics

/// A temporary visual cover, not a Finder preference change. Windows disappear
/// automatically if the process exits, so no recovery of user settings is needed.
@MainActor
final class QuickHideController {
    private let wallpaperProvider = WallpaperProvider()
    private var coverWindows: [DesktopOverlayWindow] = []
    private var monitor: Any?
    private var localMonitor: Any?
    private var gesture = DesktopDoubleClickState()
    private var monitorGeneration = 0
    private var preparationGeneration: UInt64 = 0
    private var preparationActive = false
    private var preparationRequested = false
    private let defaults: UserDefaults
    private let enabledKey = "DesktopZonesDoubleClickQuickHide"
    enum Failure: String {
        case unavailable, displayChanged, wallpaperUnavailable, rasterBudget
    }
    private(set) var lastFailure: Failure?
    private(set) var lastSecondDown = "not observed"
    private(set) var lastSecondUp = "not observed"
    var fallback: QuickHideFallback = .refuse
    var onGestureUnavailable: (() -> Void)?
    var canHide: (() -> Bool)?
    var onVisibilityChanged: ((Bool) -> Void)?
    var isHidden: Bool { !coverWindows.isEmpty }
    var gestureEnabled: Bool { monitor != nil }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    @discardableResult
    func revalidateGesturePermission() -> Bool {
        guard gestureEnabled else { return true }
        guard AXIsProcessTrusted() else {
            restore()
            stopMonitor()
            onGestureUnavailable?()
            return false
        }
        return true
    }

    func restoreGesturePreference() {
        if defaults.bool(forKey: enabledKey), AXIsProcessTrusted() {
            startMonitor()
        }
    }

    func toggleGesture() {
        if gestureEnabled {
            restore()
            stopMonitor()
            defaults.set(false, forKey: enabledKey)
            return
        }
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            // User can enable again after granting Accessibility.
            return
        }
        startMonitor()
        defaults.set(gestureEnabled, forKey: enabledKey)
    }

    @discardableResult
    func toggle(requiresGesturePermission: Bool = false) async -> Bool {
        lastFailure = nil
        if isHidden { restore(); return true }
        if preparationRequested { cancelPreparation(); return true }
        guard !preparationActive, canHide?() == true else { lastFailure = .unavailable; return false }
        preparationGeneration &+= 1
        let generation = preparationGeneration
        preparationActive = true
        preparationRequested = true
        defer { preparationActive = false; preparationRequested = false }
        let requestedFallback = fallback
        guard let displaySnapshot = DisplayIdentity.capture() else { lastFailure = .displayChanged; return false }
        let baseline = displaySnapshot.topology
        let screens = displaySnapshot.screens
        guard !screens.isEmpty else { lastFailure = .displayChanged; return false }
        let sizes = screens.map { CGSize(width: $0.frame.width * $0.backingScaleFactor,
            height: $0.frame.height * $0.backingScaleFactor) }
        guard let scale = QuickHidePolicy.snapshotScale(sizes: sizes) else {
            lastFailure = .rasterBudget; return false
        }
        var snapshots: [(NSScreen, WallpaperSnapshot?)] = []
        var remainingPixels = 32_000_000
        for screen in screens {
            let snapshot: WallpaperSnapshot?
            if let url = NSWorkspace.shared.desktopImageURL(for: screen),
               let loaded = await wallpaperProvider.load(for: screen, scaleLimit: CGFloat(scale), requireStatic: true), loaded.staticImage,
               loaded.sourceURL == url, let source = loaded.sourceState,
               WallpaperSourceState.read(for: screen) == source {
                snapshot = loaded
            } else { snapshot = nil }
            guard preparationGeneration == generation, preparationRequested, !Task.isCancelled else { return true }
            guard canHide?() == true, fallback == requestedFallback,
                  DisplayIdentity.topology == baseline else { lastFailure = .unavailable; return false }
            guard snapshot != nil || requestedFallback == .solid else { lastFailure = .wallpaperUnavailable; return false }
            if let snapshot {
                guard let cost = QuickHidePolicy.rasterCost(width: Double(snapshot.image.width),
                    height: Double(snapshot.image.height), budget: remainingPixels) else {
                    lastFailure = .rasterBudget
                    return false
                }
                remainingPixels -= cost
            }
            snapshots.append((screen, snapshot))
        }
        guard DisplayIdentity.topology == baseline else { lastFailure = .displayChanged; return false }
        // Earlier displays can change while subsequent snapshots are rendered.
        guard snapshots.allSatisfy({ screen, snapshot in
            guard let snapshot else { return true }
            guard let source = snapshot.sourceState else { return false }
            return WallpaperSourceState.read(for: screen) == source
        }) else { lastFailure = .wallpaperUnavailable; return false }
        guard canHide?() == true else { lastFailure = .unavailable; return false }
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        var preparedWindows: [DesktopOverlayWindow] = []
        for (screen, snapshot) in snapshots {
            let window = DesktopOverlayWindow(frame: screen.frame, level: level, interactive: true, keyable: false)
            let cover = QuickHideCoverView(frame: NSRect(origin: .zero, size: screen.frame.size))
            if let snapshot { cover.image = NSImage(cgImage: snapshot.image, size: screen.frame.size) }
            else { cover.wantsLayer = true; cover.layer?.backgroundColor = NSColor.darkGray.cgColor }
            cover.imageScaling = .scaleAxesIndependently
            cover.setAccessibilityElement(true)
            cover.setAccessibilityRole(.button)
            cover.setAccessibilityLabel(L10n.text("Restore desktop icons and zones"))
            cover.onDoubleClick = { [weak self, weak cover] in
                // An accessibility reference to a retired cover must not
                // restore a different, subsequently created presentation.
                guard let self, let cover,
                      self.coverWindows.contains(where: { $0.contentView === cover && $0.isVisible }) else { return false }
                self.restore()
                return true
            }
            window.backgroundColor = .black
            window.isOpaque = true
            window.contentView = cover
            preparedWindows.append(window)
        }
        guard preparationGeneration == generation, preparationRequested, !Task.isCancelled,
              NSEvent.pressedMouseButtons == 0,
              !requiresGesturePermission || (gestureEnabled && AXIsProcessTrusted()),
              DisplayIdentity.topology == baseline, canHide?() == true,
              snapshots.allSatisfy({ screen, snapshot in
                  guard let snapshot else { return true }
                  guard let source = snapshot.sourceState else { return false }
                  return WallpaperSourceState.read(for: screen) == source
              }) else {
            lastFailure = .displayChanged
            return false
        }
        coverWindows = preparedWindows
        gesture.reset()
        coverWindows.forEach { $0.orderFrontRegardless() }
        onVisibilityChanged?(true)
        return true
    }

    func cancelPreparation() {
        if preparationRequested {
            preparationGeneration &+= 1
            preparationRequested = false
        }
    }

    func restore() {
        cancelPreparation()
        gesture.reset()
        guard isHidden else { return }
        coverWindows.forEach { $0.orderOut(nil) }
        coverWindows.removeAll()
        gesture.reset()
        onVisibilityChanged?(false)
    }

    func cancelGestures() {
        cancelPreparation()
        gesture.reset()
        for window in coverWindows { (window.contentView as? QuickHideCoverView)?.resetGesture() }
    }

    func stop() {
        restore()
        stopMonitor()
    }

    private func startMonitor() {
        guard monitor == nil else { return }
        monitorGeneration += 1
        let token = monitorGeneration
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.monitorGeneration == token else { return }
                self.cancelPreparation()
                self.gesture.reset()
                for window in self.coverWindows where event.type != .leftMouseDown || event.window !== window {
                    (window.contentView as? QuickHideCoverView)?.resetGesture()
                }
                if !AXIsProcessTrusted() {
                    self.restore()
                    self.stopMonitor()
                    self.onGestureUnavailable?()
                }
            }
            return event
        }
        guard localMonitor != nil else { stopMonitor(); return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .otherMouseDown, .keyDown, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.monitorGeneration == token else { return }
                self.handle(event)
            }
        }
        if monitor == nil { stopMonitor() }
    }

    private func stopMonitor() {
        monitorGeneration += 1
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        localMonitor = nil
        monitor = nil
        gesture.reset()
    }

    private func handle(_ event: NSEvent) {
        guard revalidateGesturePermission() else { return }
        if preparationRequested {
            cancelPreparation()
            gesture.reset()
            return
        }
        if isHidden {
            // Global events belong to another window/application, not our
            // covers. They invalidate an incomplete local double-click.
            cancelGestures()
            return
        }
        let secondDown = event.type == .leftMouseDown && event.clickCount == 2
        let secondUp = event.type == .leftMouseUp && event.clickCount == 2
        let allowed = canHide?() == true
        let fresh = QuickHidePolicy.eventIsFresh(timestamp: event.timestamp, now: ProcessInfo.processInfo.systemUptime)
        guard allowed, fresh else {
            let reason = allowed ? "stale event" : "hide context unavailable"
            if secondDown { lastSecondDown = reason }
            if secondUp { lastSecondUp = reason }
            gesture.reset(); return
        }
        if event.type == .keyDown || event.type == .rightMouseDown || event.type == .otherMouseDown || event.type == .flagsChanged {
            gesture.reset()
            return
        }
        let modifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command]
        let modified = !event.modifierFlags.intersection(modifiers).isEmpty
        guard let point = event.cgEvent?.location else {
            if secondDown { lastSecondDown = "no event location" }
            if secondUp { lastSecondUp = "no event location" }
            gesture.reset(); return
        }
        // The global monitor delivers queued events. pressedMouseButtons is
        // a current device snapshot, not the state at event.timestamp.
        // Never require its left bit to match an intermediate down/up event.
        switch event.type {
        case .leftMouseDown:
            let inputAllowed = QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: event.buttonNumber,
                liveButtons: NSEvent.pressedMouseButtons, modified: modified)
            let hit = inputAllowed && (event.clickCount == 1 || event.clickCount == 2)
                ? FinderDesktopHit.at(point) : nil
            let empty = inputAllowed && hit?.isEmptyDesktop == true
            gesture.down(count: event.clickCount, point: point, eligible: empty,
                timestamp: event.timestamp, maximumInterval: NSEvent.doubleClickInterval)
            if secondDown {
                lastSecondDown = !inputAllowed ? "modified or other button" :
                    (empty ? (gesture.hasPendingPress ? "accepted" : "first click missing or out of sequence") :
                        Self.hitDiagnostic(hit))
            }
        case .leftMouseDragged:
            gesture.reset()
        case .leftMouseUp:
            let inputAllowed = QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: event.buttonNumber,
                liveButtons: NSEvent.pressedMouseButtons, modified: modified)
            let pending = gesture.hasPendingPress
            let hit = inputAllowed && pending ? FinderDesktopHit.at(point) : nil
            let empty = inputAllowed && pending && hit?.isEmptyDesktop == true
            let complete = gesture.up(count: event.clickCount, point: point, eligible: empty, timestamp: event.timestamp)
            if secondUp {
                lastSecondUp = !inputAllowed ? "modified or other button" :
                    (!pending ? "no accepted press" : (!empty ? Self.hitDiagnostic(hit) :
                        (complete ? "accepted" : "sequence rejected")))
            }
            if complete {
                // Still require every button released at the actual hide.
                if NSEvent.pressedMouseButtons == 0 {
                    lastSecondUp = "preparing desktop cover"
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        let accepted = await self.toggle(requiresGesturePermission: true)
                        self.lastSecondUp = self.isHidden ? "desktop hidden" :
                            (accepted ? "hide cancelled" : "hide refused: " + (self.lastFailure?.rawValue ?? "unknown"))
                    }
                } else { lastSecondUp = "button held at hide" }
            }
        default: gesture.reset()
        }
    }

    private static func hitDiagnostic(_ hit: FinderDesktopHit.Result?) -> String {
        guard let hit else { return "Finder AX hit unavailable" }
        return "AX hit rejected: " + hit.role + "/" + (hit.subrole ?? "none") +
            ", desktop=" + String(hit.desktopAncestor) + ", layer=" + String(hit.verifiedDesktopLayer) +
            ", window=" + String(hit.ordinaryWindowAncestor) + ", icon=" + String(hit.hasIconAncestor)
    }

}

private final class QuickHideCoverView: NSImageView {
    var onDoubleClick: (() -> Bool)?
    private var gesture = DesktopDoubleClickState()
    func resetGesture() { gesture.reset() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        let modifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command]
        gesture.down(count: event.clickCount, point: event.locationInWindow,
            eligible: QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: event.buttonNumber,
                liveButtons: NSEvent.pressedMouseButtons, modified: !event.modifierFlags.intersection(modifiers).isEmpty) &&
                bounds.contains(convert(event.locationInWindow, from: nil)) &&
                QuickHidePolicy.eventIsFresh(timestamp: event.timestamp, now: ProcessInfo.processInfo.systemUptime) &&
                event.modifierFlags.intersection(modifiers).isEmpty,
            timestamp: event.timestamp, maximumInterval: NSEvent.doubleClickInterval)
    }
    override func accessibilityPerformPress() -> Bool {
        guard let onDoubleClick else { return false }
        gesture.reset()
        return onDoubleClick()
    }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { gesture.reset() }
        super.viewWillMove(toWindow: newWindow)
    }
    override func mouseDragged(with event: NSEvent) { gesture.reset() }
    override func rightMouseDown(with event: NSEvent) { gesture.reset() }
    override func otherMouseDown(with event: NSEvent) { gesture.reset() }
    override func mouseUp(with event: NSEvent) {
        let modifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command]
        if gesture.up(count: event.clickCount, point: event.locationInWindow,
            eligible: QuickHidePolicy.acceptsCoverRelease(count: event.clickCount, buttonNumber: event.buttonNumber,
                liveButtons: NSEvent.pressedMouseButtons, modified: !event.modifierFlags.intersection(modifiers).isEmpty) &&
                QuickHidePolicy.eventIsFresh(timestamp: event.timestamp, now: ProcessInfo.processInfo.systemUptime) &&
                bounds.contains(convert(event.locationInWindow, from: nil)) &&
                event.modifierFlags.intersection(modifiers).isEmpty, timestamp: event.timestamp) {
            _ = onDoubleClick?()
        }
    }
}
