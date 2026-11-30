import AppKit
import CoreGraphics

@MainActor
final class OverlayCoordinator {
    private static let lockedShadowInset: CGFloat = 52
    private let store: LayoutStore
    private let wallpaperProvider = WallpaperProvider()
    private struct DisplayState {
        var frame: NSRect
        var backingScale: CGFloat
        var wallpaper: WallpaperSnapshot?
        let editor: DesktopOverlayWindow
        let canvas: OverlayCanvasView
    }
    private var displays: [String: DisplayState] = [:]
    private var lockedWindows: [String: (DesktopOverlayWindow, ZoneView)] = [:]
    private(set) var mode: LayoutMode = .locked
    private(set) var panelsHidden = false
    private var desktopCovered = false
    private var sessionVisible = true
    var isSessionVisible: Bool { sessionVisible }
    private var appearance: AppearanceSettings

    var onModeChanged: ((LayoutMode) -> Void)?
    var onPanelVisibilityChanged: ((Bool) -> Void)?
    var onDropFiles: ((String, [URL]) -> Bool)?

    init(store: LayoutStore, appearance: AppearanceSettings) {
        self.store = store
        self.appearance = appearance
        syncDisplays()
        render()
    }

    func setMode(_ newMode: LayoutMode) {
        guard mode != newMode else { return }
        if newMode == .editing, panelsHidden { setPanelsHidden(false) }
        mode = newMode
        render()
        showCurrentMode()
        onModeChanged?(newMode)
    }

    func setPanelsHidden(_ hidden: Bool) {
        guard mode == .locked, panelsHidden != hidden else { return }
        panelsHidden = hidden
        if !hidden { render() }
        showCurrentMode()
        onPanelVisibilityChanged?(hidden)
    }

    func setDesktopCovered(_ covered: Bool) {
        desktopCovered = covered
        if !covered { render() }
        showCurrentMode()
    }

    func addZone() {
        guard let screen = DisplayIdentity.pointerScreen, let id = DisplayIdentity.id(for: screen) else { return }
        store.addZone(on: id)
        render()
    }

    func addZone(on displayID: String) {
        guard displays[displayID] != nil else { return }
        store.addZone(on: displayID)
        render()
    }

    func resetLayout() {
        store.reset()
        render()
    }

    func setSessionVisible(_ visible: Bool) {
        sessionVisible = visible
        if visible { syncDisplays(); render() }
        showCurrentMode()
    }

    func refreshScreen() {
        syncDisplays()
        render()
        showCurrentMode()
    }

    func refreshWallpaper() {
        syncDisplays(forceWallpaper: true)
        render()
    }

    func reassertOverlay() {
        guard sessionVisible else { return }
        refreshScreen()
    }

    func saveNow() { store.flushSave() }

    func updateAppearance(_ settings: AppearanceSettings) {
        appearance = settings
        render()
    }

    private func syncDisplays(forceWallpaper: Bool = false) {
        DisplayIdentity.refresh(store)
        var connected: Set<String> = []
        for screen in NSScreen.screens {
            guard let id = DisplayIdentity.id(for: screen) else { continue }
            connected.insert(id)
            if var state = displays[id] {
                if forceWallpaper || state.frame.size != screen.frame.size || state.backingScale != screen.backingScaleFactor {
                    // A stale crop from a different geometry is not safe to reuse.
                    state.wallpaper = wallpaperProvider.load(for: screen)
                }
                if state.frame != screen.frame {
                    state.editor.setFrame(screen.frame, display: true)
                    state.canvas.frame = NSRect(origin: .zero, size: screen.frame.size)
                }
                state.frame = screen.frame
                state.backingScale = screen.backingScaleFactor
                displays[id] = state
            } else {
                let editor = DesktopOverlayWindow(
                    frame: screen.frame,
                    level: NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1),
                    interactive: true
                )
                let canvas = OverlayCanvasView(frame: NSRect(origin: .zero, size: screen.frame.size))
                configureEditCallbacks(canvas)
                editor.contentView = canvas
                displays[id] = DisplayState(frame: screen.frame, backingScale: screen.backingScaleFactor,
                    wallpaper: wallpaperProvider.load(for: screen), editor: editor, canvas: canvas)
            }
        }
        for id in Array(displays.keys) where !connected.contains(id) {
            displays.removeValue(forKey: id)?.editor.orderOut(nil)
        }
    }

    private func configureEditCallbacks(_ canvas: OverlayCanvasView) {
        canvas.onMove = { [weak self] id, x, y in
            guard let self else { return }
            self.store.move(id: id, x: x, y: y)
            self.render()
        }
        canvas.onResize = { [weak self] id, width, height in
            guard let self else { return }
            self.store.resize(id: id, width: width, height: height)
            self.render()
        }
        canvas.onDelete = { [weak self] id in
            guard let self else { return }
            self.store.delete(id: id)
            self.render()
        }
        canvas.onRename = { [weak self] id in
            guard let self, let zone = self.store.zones.first(where: { $0.id == id }) else { return }
            let alert = NSAlert()
            alert.messageText = "Name Zone"
            let input = NSTextField(string: zone.name ?? "")
            input.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
            alert.accessoryView = input
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn {
                self.store.rename(id: id, name: input.stringValue)
                self.store.flushSave()
                self.render()
            }
        }
        canvas.onTransfer = { [weak self] id in
            guard let self, let zone = self.store.zones.first(where: { $0.id == id }) else { return }
            let candidates: [(id: String, name: String)] = NSScreen.screens.compactMap { screen in
                guard let display = DisplayIdentity.id(for: screen), display != zone.displayID else { return nil }
                return (display, screen.localizedName)
            }
            guard !candidates.isEmpty else { return }
            let alert = NSAlert()
            alert.messageText = "Move Zone to Display"
            let choices = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26), pullsDown: false)
            for (index, candidate) in candidates.enumerated() {
                choices.addItem(withTitle: "\(index + 1). \(candidate.name)")
            }
            alert.accessoryView = choices
            alert.addButton(withTitle: "Move")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn,
               candidates.indices.contains(choices.indexOfSelectedItem),
               self.store.transfer(id: id, to: candidates[choices.indexOfSelectedItem].id) {
                self.store.flushSave()
                self.render()
            }
        }
        canvas.onConfigure = { [weak self] id in
            guard let self, let zone = self.store.zones.first(where: { $0.id == id }) else { return }
            let alert = NSAlert()
            alert.messageText = "Zone Settings"
            alert.informativeText = "Transparency: blank for global, otherwise 0–100. Extensions: comma-separated, use <folder> for folders and <none> for extensionless files. Exclusions: exact names, comma-separated."
            let transparency = NSTextField(string: zone.transparencyOverride.map { String(Int(($0 * 100).rounded())) } ?? "")
            let extensions = NSTextField(string: zone.extensionRules?.joined(separator: ", ") ?? "")
            let exclusions = NSTextField(string: zone.excludedNames?.joined(separator: ", ") ?? "")
            let stack = NSStackView()
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 6
            for (label, field) in [("Transparency %", transparency), ("Extensions", extensions), ("Excluded names", exclusions)] {
                stack.addArrangedSubview(NSTextField(labelWithString: label))
                stack.addArrangedSubview(field)
                field.widthAnchor.constraint(equalToConstant: 280).isActive = true
            }
            stack.frame = NSRect(origin: .zero, size: stack.fittingSize)
            alert.accessoryView = stack
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            let raw = transparency.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = raw.isEmpty ? nil : Double(raw)
            guard raw.isEmpty || (value.map { $0.isFinite && (0...100).contains($0) } == true) else {
                let error = NSAlert()
                error.messageText = "Enter a transparency from 0 to 100, or leave it blank."
                error.runModal()
                return
            }
            func tokens(_ text: String) -> [String] {
                text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            }
            self.store.configure(id: id, transparency: value.map { $0 / 100 },
                extensions: tokens(extensions.stringValue), exclusions: tokens(exclusions.stringValue))
            self.store.flushSave()
            self.render()
        }
        canvas.onDropFiles = { [weak self] in self?.onDropFiles?($0, $1) ?? false }
        canvas.onOperationEnded = { [weak self] in self?.store.flushSave() }
    }

    private func render() {
        let renderer = GlassRenderer.resolved(saved: appearance.renderer)
        let renderLocked = mode == .locked && sessionVisible && !panelsHidden && !desktopCovered
        var editAppearance = appearance
        if renderer == .wallpaperGlass { editAppearance.renderer = .nativeMaterial }
        var currentIDs: Set<String> = []
        for (id, state) in displays {
            let zones = store.zones(on: id)
            currentIDs.formUnion(zones.map(\.id))
            let images: [String: CGImage]
            if renderLocked, renderer == .wallpaperGlass, let wallpaper = state.wallpaper {
                images = wallpaperProvider.renderZones(snapshot: wallpaper, zones: zones, settings: appearance)
            } else {
                images = [:]
            }
            if renderLocked { renderLockedWindows(zones: zones, frame: state.frame, wallpaperImages: images) }
            state.canvas.render(zones: zones, editing: true, appearance: editAppearance, wallpaperImages: [:])
        }
        for id in Array(lockedWindows.keys) where !currentIDs.contains(id) {
            lockedWindows.removeValue(forKey: id)?.0.orderOut(nil)
        }
    }

    private func renderLockedWindows(zones: [Zone], frame: NSRect, wallpaperImages: [String: CGImage]) {
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        for zone in zones {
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
            let windowFrame = NSRect(x: frame.minX + zone.x - inset,
                y: frame.maxY - zone.y - zone.height - inset,
                width: zone.width + inset * 2, height: zone.height + inset * 2)
            window.setFrame(windowFrame, display: true)
            window.contentView?.frame = NSRect(origin: .zero, size: windowFrame.size)
            var localZone = zone
            localZone.x = inset
            localZone.y = inset
            zoneView.update(zone: localZone, editing: false, appearance: zone.appearance(using: appearance),
                wallpaperImage: wallpaperImages[zone.id])
            if sessionVisible, mode == .locked, !panelsHidden, !desktopCovered {
                window.orderFrontRegardless()
            } else { window.orderOut(nil) }
        }
    }

    private func showCurrentMode() {
        guard sessionVisible else {
            lockedWindows.values.forEach { $0.0.orderOut(nil) }
            displays.values.forEach { $0.editor.orderOut(nil) }
            return
        }
        switch mode {
        case .locked:
            displays.values.forEach { $0.editor.orderOut(nil) }
            lockedWindows.values.forEach {
                if panelsHidden || desktopCovered { $0.0.orderOut(nil) } else { $0.0.orderFrontRegardless() }
            }
        case .editing:
            lockedWindows.values.forEach { $0.0.orderOut(nil) }
            NSApp.activate(ignoringOtherApps: true)
            displays.values.forEach { $0.editor.orderFrontRegardless() }
            if let screen = DisplayIdentity.pointerScreen, let id = DisplayIdentity.id(for: screen) {
                displays[id]?.editor.makeKeyAndOrderFront(nil)
            }
        }
    }
}
