import AppKit
import CoreGraphics

@MainActor
final class OverlayCoordinator {
    private static let lockedShadowInset: CGFloat = 52
    private let store: LayoutStore
    private let wallpaperProvider = WallpaperProvider()
    private let editCanvas = OverlayCanvasView()

    private var lockedWindows: [String: (DesktopOverlayWindow, ZoneView)] = [:]
    private var editWindow: DesktopOverlayWindow?
    private(set) var mode: LayoutMode = .locked
    private var sessionVisible = true
    private var appearance: AppearanceSettings
    private var wallpaper: WallpaperSnapshot?
    private var lastViewportSize: CGSize?
    private var lastBackingScale: CGFloat?

    var onModeChanged: ((LayoutMode) -> Void)?

    init(store: LayoutStore, appearance: AppearanceSettings) {
        self.store = store
        self.appearance = appearance
        configureEditCallbacks()
        rebuildWindows()
        render()
    }

    func setMode(_ newMode: LayoutMode) {
        guard mode != newMode else { return }
        mode = newMode
        showCurrentMode()
        render()
        onModeChanged?(newMode)
    }

    func addZone() {
        store.addZone()
        render()
    }

    func resetLayout() {
        store.reset()
        render()
    }

    func setSessionVisible(_ visible: Bool) {
        sessionVisible = visible
        if visible {
            refreshGeometryUsingCachedWallpaper()
            showCurrentMode()
        } else {
            lockedWindows.values.forEach { $0.0.orderOut(nil) }
            editWindow?.orderOut(nil)
        }
    }

    func refreshScreen() {
        refreshGeometryUsingCachedWallpaper()
    }

    func refreshWallpaper() {
        guard let screen = NSScreen.main else { return }
        if let updatedWallpaper = wallpaperProvider.load(for: screen) {
            wallpaper = updatedWallpaper
        }
        render()
    }

    func reassertOverlay() {
        guard sessionVisible else { return }
        refreshGeometryUsingCachedWallpaper()
        showCurrentMode()
    }

    func saveNow() {
        store.flushSave()
    }

    func updateAppearance(_ settings: AppearanceSettings) {
        appearance = settings
        render()
    }

    private func rebuildWindows() {
        guard let screen = NSScreen.main else { return }
        wallpaper = wallpaperProvider.load(for: screen)
        lastViewportSize = screen.frame.size
        lastBackingScale = screen.backingScaleFactor

        let editingLevel = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)

        let editor = DesktopOverlayWindow(
            frame: screen.frame,
            level: editingLevel,
            interactive: true
        )
        editCanvas.frame = NSRect(origin: .zero, size: screen.frame.size)
        editor.contentView = editCanvas
        editWindow = editor

        showCurrentMode()
    }

    private func refreshGeometryUsingCachedWallpaper() {
        guard let screen = NSScreen.main else { return }
        let geometryChanged = lastViewportSize != screen.frame.size
            || lastBackingScale != screen.backingScaleFactor
        if geometryChanged, let updatedWallpaper = wallpaperProvider.load(for: screen) {
            wallpaper = updatedWallpaper
        }
        lastViewportSize = screen.frame.size
        lastBackingScale = screen.backingScaleFactor
        store.updateViewport(screen.frame.size)
        editWindow?.setFrame(screen.frame, display: true)
        editCanvas.frame = NSRect(origin: .zero, size: screen.frame.size)
        render()
    }

    private func configureEditCallbacks() {
        editCanvas.onMove = { [weak self] id, x, y in
            guard let self else { return }
            self.store.move(id: id, x: x, y: y)
            self.render()
        }
        editCanvas.onResize = { [weak self] id, width, height in
            guard let self else { return }
            self.store.resize(id: id, width: width, height: height)
            self.render()
        }
        editCanvas.onDelete = { [weak self] id in
            guard let self else { return }
            self.store.delete(id: id)
            self.render()
        }
        editCanvas.onOperationEnded = { [weak self] in
            self?.store.flushSave()
        }
    }

    private func render() {
        let renderer = GlassRenderer.resolved(saved: appearance.renderer)
        let wallpaperImages: [String: CGImage]
        if renderer == .wallpaperGlass, let wallpaper {
            wallpaperImages = wallpaperProvider.renderZones(
                snapshot: wallpaper,
                zones: store.zones,
                settings: appearance
            )
        } else {
            wallpaperImages = [:]
        }
        renderLockedWindows(wallpaperImages: wallpaperImages)

        var editAppearance = appearance
        if renderer == .wallpaperGlass {
            editAppearance.renderer = .nativeMaterial
        }
        editCanvas.render(
            zones: store.zones,
            editing: true,
            appearance: editAppearance,
            wallpaperImages: [:]
        )
    }

    private func renderLockedWindows(wallpaperImages: [String: CGImage]) {
        guard let screen = NSScreen.main else { return }
        let currentIDs = Set(store.zones.map(\.id))
        for id in Array(lockedWindows.keys) where !currentIDs.contains(id) {
            lockedWindows.removeValue(forKey: id)?.0.orderOut(nil)
        }

        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        for zone in store.zones {
            let window: DesktopOverlayWindow
            let zoneView: ZoneView
            if let existing = lockedWindows[zone.id] {
                (window, zoneView) = existing
            } else {
                window = DesktopOverlayWindow(frame: .zero, level: level, interactive: false)
                zoneView = ZoneView(zone: zone)
                let container = NSView(frame: .zero)
                container.wantsLayer = true
                container.layer?.backgroundColor = NSColor.clear.cgColor
                container.addSubview(zoneView)
                window.contentView = container
                lockedWindows[zone.id] = (window, zoneView)
            }

            let inset = Self.lockedShadowInset
            let windowFrame = NSRect(
                x: screen.frame.minX + zone.x - inset,
                y: screen.frame.maxY - zone.y - zone.height - inset,
                width: zone.width + inset * 2,
                height: zone.height + inset * 2
            )
            window.setFrame(windowFrame, display: true)
            window.contentView?.frame = NSRect(origin: .zero, size: windowFrame.size)
            let localZone = Zone(
                id: zone.id,
                x: inset,
                y: inset,
                width: zone.width,
                height: zone.height,
                borderRadius: zone.borderRadius,
                opacity: zone.opacity
            )
            zoneView.update(
                zone: localZone,
                editing: false,
                appearance: appearance,
                wallpaperImage: wallpaperImages[zone.id]
            )
            if sessionVisible, mode == .locked {
                window.orderFrontRegardless()
            }
        }
    }

    private func showCurrentMode() {
        guard sessionVisible else { return }
        switch mode {
        case .locked:
            editWindow?.orderOut(nil)
            lockedWindows.values.forEach { $0.0.orderFrontRegardless() }
        case .editing:
            lockedWindows.values.forEach { $0.0.orderOut(nil) }
            NSApp.activate(ignoringOtherApps: true)
            editWindow?.makeKeyAndOrderFront(nil)
        }
    }
}
