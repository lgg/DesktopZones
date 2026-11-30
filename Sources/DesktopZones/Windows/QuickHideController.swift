import AppKit
import ApplicationServices
import CoreGraphics
import ImageIO

/// A temporary visual cover, not a Finder preference change. Windows disappear
/// automatically if the process exits, so no recovery of user settings is needed.
@MainActor
final class QuickHideController {
    private let wallpaperProvider = WallpaperProvider()
    private var coverWindows: [DesktopOverlayWindow] = []
    private var monitor: Any?
    private let defaults: UserDefaults
    private let enabledKey = "DesktopZonesDoubleClickQuickHide"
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
        guard canHide?() == true else { return false }
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return false }
        var snapshots: [(NSScreen, WallpaperSnapshot)] = []
        var pixels: Double = 0
        for screen in screens {
            // Accept only a single-frame readable image; no dynamic/video snapshot.
            guard let url = NSWorkspace.shared.desktopImageURL(for: screen),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  CGImageSourceGetCount(source) == 1,
                  ["jpg", "jpeg", "png", "tiff", "tif", "bmp", "heic", "heif"].contains(url.pathExtension.lowercased()) else { return false }
            pixels += Double(screen.frame.width * screen.frame.height * screen.backingScaleFactor * screen.backingScaleFactor)
            // Bound transient cover memory to about 128 MiB of RGBA pixels.
            guard pixels.isFinite, pixels <= 32_000_000,
                  let snapshot = wallpaperProvider.load(for: screen) else { return false }
            snapshots.append((screen, snapshot))
        }
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        for (screen, snapshot) in snapshots {
            let window = DesktopOverlayWindow(frame: screen.frame, level: level, interactive: true, keyable: false)
            let cover = QuickHideCoverView(frame: NSRect(origin: .zero, size: screen.frame.size))
            cover.image = NSImage(cgImage: snapshot.image, size: screen.frame.size)
            cover.imageScaling = .scaleAxesIndependently
            cover.onDoubleClick = { [weak self] in self?.restore() }
            window.backgroundColor = .black
            window.isOpaque = true
            window.contentView = cover
            coverWindows.append(window)
        }
        coverWindows.forEach { $0.orderFrontRegardless() }
        onVisibilityChanged?(true)
        return true
    }

    func restore() {
        guard isHidden else { return }
        coverWindows.forEach { $0.orderOut(nil) }
        coverWindows.removeAll()
        onVisibilityChanged?(false)
    }

    func stop() {
        restore()
        stopMonitor()
    }

    private func startMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handle(event)
            }
        }
    }

    private func stopMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) {
        guard !isHidden, canHide?() == true else { return }
        guard AXIsProcessTrusted() else { stopMonitor(); return }
        let modifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command]
        guard QuickHidePolicy.acceptsClick(count: event.clickCount,
            modified: !event.modifierFlags.intersection(modifiers).isEmpty),
              let point = event.cgEvent?.location else { return }
        let system = AXUIElementCreateSystemWide()
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              let hit else { return }
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success,
              NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.finder",
              let role = attribute(hit, kAXRoleAttribute as CFString) as? String else { return }
        // Only accept a known desktop container. Never treat a file, generic
        // Finder window, menu or an inaccessible element as empty desktop.
        var ancestor: AXUIElement? = hit
        var desktop = false
        for _ in 0..<12 {
            guard let element = ancestor else { break }
            let role = attribute(element, kAXRoleAttribute as CFString) as? String
            let subrole = attribute(element, kAXSubroleAttribute as CFString) as? String
            if role == "AXDesktop" || subrole == "AXDesktop" {
                desktop = true
                break
            }
            guard let parent = attribute(element, kAXParentAttribute as CFString),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            ancestor = (parent as! AXUIElement)
        }
        guard QuickHidePolicy.acceptsDesktopHit(role: role, hasDesktopAncestor: desktop) else { return }
        _ = toggle()
    }

    private func attribute(_ element: AXUIElement, _ name: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name, &value) == .success else { return nil }
        return value
    }
}

private final class QuickHideCoverView: NSImageView {
    var onDoubleClick: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        let modifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command]
        if QuickHidePolicy.acceptsClick(count: event.clickCount,
            modified: !event.modifierFlags.intersection(modifiers).isEmpty) {
            onDoubleClick?()
        }
    }
}
