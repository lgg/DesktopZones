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
    private let defaults: UserDefaults
    private let enabledKey = "DesktopZonesDoubleClickQuickHide"
    enum Failure: String {
        case unavailable, displayChanged, wallpaperUnavailable, rasterBudget
    }
    private(set) var lastFailure: Failure?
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
    func toggle() -> Bool {
        lastFailure = nil
        if isHidden { restore(); return true }
        guard canHide?() == true else { lastFailure = .unavailable; return false }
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
               let loaded = wallpaperProvider.load(for: screen, scaleLimit: CGFloat(scale), requireStatic: true), loaded.staticImage,
               loaded.sourceURL == url, let source = loaded.sourceState,
               WallpaperSourceState.read(for: screen) == source {
                snapshot = loaded
            } else { snapshot = nil }
            guard snapshot != nil || fallback == .solid else { lastFailure = .wallpaperUnavailable; return false }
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
        guard DisplayIdentity.topology == baseline, canHide?() == true,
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

    func restore() {
        gesture.reset()
        guard isHidden else { return }
        coverWindows.forEach { $0.orderOut(nil) }
        coverWindows.removeAll()
        gesture.reset()
        onVisibilityChanged?(false)
    }

    func cancelGestures() {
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
        if isHidden {
            // Global events belong to another window/application, not our
            // covers. They invalidate an incomplete local double-click.
            cancelGestures()
            return
        }
        guard canHide?() == true,
              QuickHidePolicy.eventIsFresh(timestamp: event.timestamp, now: ProcessInfo.processInfo.systemUptime) else {
            gesture.reset(); return
        }
        if event.type == .keyDown || event.type == .rightMouseDown || event.type == .otherMouseDown || event.type == .flagsChanged {
            gesture.reset()
            return
        }
        let modifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command]
        let modified = !event.modifierFlags.intersection(modifiers).isEmpty
        guard let point = event.cgEvent?.location else { gesture.reset(); return }
        switch event.type {
        case .leftMouseDown:
            let empty = !modified && NSEvent.pressedMouseButtons == 1 && (event.clickCount == 1 || event.clickCount == 2) &&
                FinderDesktopHit.at(point)?.isEmptyDesktop == true
            gesture.down(count: event.clickCount, point: point, eligible: empty,
                timestamp: event.timestamp, maximumInterval: NSEvent.doubleClickInterval)
        case .leftMouseDragged:
            gesture.reset()
        case .leftMouseUp:
            let empty = !modified && NSEvent.pressedMouseButtons == 0 && gesture.hasPendingPress && FinderDesktopHit.at(point)?.isEmptyDesktop == true
            if gesture.up(count: event.clickCount, point: point, eligible: empty, timestamp: event.timestamp),
               NSEvent.pressedMouseButtons == 0 { _ = toggle() }
        default: gesture.reset()
        }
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
            eligible: NSEvent.pressedMouseButtons == 1 &&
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
            eligible: NSEvent.pressedMouseButtons == 0 &&
                QuickHidePolicy.eventIsFresh(timestamp: event.timestamp, now: ProcessInfo.processInfo.systemUptime) &&
                bounds.contains(convert(event.locationInWindow, from: nil)) &&
                event.modifierFlags.intersection(modifiers).isEmpty, timestamp: event.timestamp) {
            _ = onDoubleClick?()
        }
    }
}
