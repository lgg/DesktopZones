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
    private let defaults: UserDefaults
    private let enabledKey = "DesktopZonesDoubleClickQuickHide"
    var fallback: QuickHideFallback = .refuse
    var onGestureUnavailable: (() -> Void)?
    var canHide: (() -> Bool)?
    var onVisibilityChanged: ((Bool) -> Void)?
    var isHidden: Bool { !coverWindows.isEmpty }
    var gestureEnabled: Bool { monitor != nil }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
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
        if isHidden { restore(); return true }
        guard canHide?() == true, let baseline = DisplayIdentity.topology else { return false }
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return false }
        let pixels = screens.reduce(0.0) { total, screen in
            total + Double(screen.frame.width * screen.frame.height * screen.backingScaleFactor * screen.backingScaleFactor)
        }
        guard let scale = QuickHidePolicy.snapshotScale(totalPixels: pixels), scale >= 0.05 else { return false }
        var snapshots: [(NSScreen, WallpaperSnapshot?)] = []
        for screen in screens {
            let snapshot: WallpaperSnapshot?
            if let url = NSWorkspace.shared.desktopImageURL(for: screen), WallpaperProvider.isStaticImage(url),
               let loaded = wallpaperProvider.load(for: screen, scaleLimit: CGFloat(scale)),
               loaded.sourceURL == url, NSWorkspace.shared.desktopImageURL(for: screen) == url {
                snapshot = loaded
            } else { snapshot = nil }
            guard snapshot != nil || fallback == .solid else { return false }
            snapshots.append((screen, snapshot))
        }
        guard DisplayIdentity.topology == baseline, canHide?() == true else { return false }
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        for (screen, snapshot) in snapshots {
            let window = DesktopOverlayWindow(frame: screen.frame, level: level, interactive: true, keyable: false)
            let cover = QuickHideCoverView(frame: NSRect(origin: .zero, size: screen.frame.size))
            if let snapshot { cover.image = NSImage(cgImage: snapshot.image, size: screen.frame.size) }
            else { cover.wantsLayer = true; cover.layer?.backgroundColor = NSColor.darkGray.cgColor }
            cover.imageScaling = .scaleAxesIndependently
            cover.onDoubleClick = { [weak self] in self?.restore() }
            window.backgroundColor = .black
            window.isOpaque = true
            window.contentView = cover
            coverWindows.append(window)
        }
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

    func stop() {
        restore()
        stopMonitor()
    }

    private func startMonitor() {
        guard monitor == nil else { return }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated { self?.gesture.reset() }
            return event
        }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handle(event)
            }
        }
        if monitor == nil { stopMonitor() }
    }

    private func stopMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        localMonitor = nil
        monitor = nil
        gesture.reset()
    }

    private func handle(_ event: NSEvent) {
        guard !isHidden, canHide?() == true else { gesture.reset(); return }
        guard AXIsProcessTrusted() else { stopMonitor(); onGestureUnavailable?(); return }
        let modifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command]
        let modified = !event.modifierFlags.intersection(modifiers).isEmpty
        guard let point = event.cgEvent?.location else { gesture.reset(); return }
        switch event.type {
        case .leftMouseDown:
            let empty = !modified && (event.clickCount == 1 || event.clickCount == 2) &&
                FinderDesktopHit.at(point)?.isEmptyDesktop == true
            gesture.down(count: event.clickCount, point: point, eligible: empty,
                timestamp: event.timestamp, maximumInterval: NSEvent.doubleClickInterval)
        case .leftMouseDragged:
            gesture.reset()
        case .leftMouseUp:
            let empty = !modified && gesture.hasPendingPress && FinderDesktopHit.at(point)?.isEmptyDesktop == true
            if gesture.up(count: event.clickCount, point: point, eligible: empty, timestamp: event.timestamp) { _ = toggle() }
        default: gesture.reset()
        }
    }

}

private final class QuickHideCoverView: NSImageView {
    var onDoubleClick: (() -> Void)?
    private var gesture = DesktopDoubleClickState()
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        let modifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command]
        gesture.down(count: event.clickCount, point: event.locationInWindow,
            eligible: event.modifierFlags.intersection(modifiers).isEmpty,
            timestamp: event.timestamp, maximumInterval: NSEvent.doubleClickInterval)
    }
    override func mouseDragged(with event: NSEvent) { gesture.reset() }
    override func mouseUp(with event: NSEvent) {
        let modifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command]
        if gesture.up(count: event.clickCount, point: event.locationInWindow,
            eligible: event.modifierFlags.intersection(modifiers).isEmpty, timestamp: event.timestamp) {
            onDoubleClick?()
        }
    }
}
