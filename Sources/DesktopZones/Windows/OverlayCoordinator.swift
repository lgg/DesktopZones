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
        var snapshotScale: CGFloat
        var wallpaperSource: WallpaperSourceState?
        var wallpaper: WallpaperSnapshot?
        var wallpaperRevision: UInt64
        var attemptedWallpaper: Bool
        let editor: DesktopOverlayWindow
        let canvas: OverlayCanvasView
    }
    private var displays: [String: DisplayState] = [:]
    private var renderedTopology: LayoutTopology?
    private var lockedGeometry: [Zone] = []
    private var wallpaperRevision: UInt64 = 0
    private var wallpaperLoading = false
    private struct CropKey: Equatable {
        let displayID: String
        let revision: UInt64
        let zones: [Zone]
        let appearance: AppearanceSettings
    }
    private var cropKey: [CropKey]?
    private var desiredCropKey: [CropKey] = []
    private var cropImages: [String: [String: CGImage]] = [:]
    private var cropLoading = false
    private var cropGeneration: UInt64 = 0
    private var lockedWindows: [String: (DesktopOverlayWindow, ZoneView)] = [:]
    private var collapsedWindows: [String: DesktopOverlayWindow] = [:]
    private var dropWindows: [String: DesktopOverlayWindow] = [:]
    private var lockedDropTargets = false
    private(set) var presentationBudgetExceeded = false
    private(set) var mode: LayoutMode = .locked
    private(set) var panelsHidden = false
    private var desktopCovered = false
    private var sessionVisible = true
    private var editContextGeneration: UInt64 = 0
    var isSessionVisible: Bool { sessionVisible }

    func matchesTopology(_ topology: LayoutTopology) -> Bool {
        renderedTopology == topology && Set(displays.keys) == topology.displayIDs
    }
    private var appearance: AppearanceSettings

    var onModeChanged: ((LayoutMode) -> Void)?
    var onPanelVisibilityChanged: ((Bool) -> Void)?
    var onDropFiles: ((String, [URL]) -> Bool)?
    var canAcceptDrop: ((String, [URL]) -> Bool)?
    var canMutateLayout: (() -> Bool)?

    init(store: LayoutStore, appearance: AppearanceSettings) {
        self.store = store
        self.appearance = appearance
        syncDisplays()
        render()
    }

    func setLockedDropTargets(_ enabled: Bool) {
        guard lockedDropTargets != enabled else { return }
        lockedDropTargets = enabled
        render()
    }

    func setMode(_ newMode: LayoutMode) {
        guard mode != newMode else {
            if newMode == .editing { showCurrentMode(activateEditor: true) }
            return
        }
        if newMode == .editing, panelsHidden {
            panelsHidden = false
            onPanelVisibilityChanged?(false)
        }
        cancelEditInteractions()
        mode = newMode
        render()
        showCurrentMode(activateEditor: newMode == .editing)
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
        guard sessionVisible, canMutateLayout?() != false, store.confirmDiskBaseline(),
              let topology = DisplayIdentity.topology, matchesTopology(topology),
              let screen = DisplayIdentity.pointerScreen, let id = DisplayIdentity.id(for: screen),
              displays[id] != nil else { return }
        store.addZone(on: id)
        render()
    }

    func addZone(on displayID: String) {
        guard sessionVisible, canMutateLayout?() != false, store.confirmDiskBaseline(),
              let topology = DisplayIdentity.topology, matchesTopology(topology), displays[displayID] != nil else { return }
        store.addZone(on: displayID)
        render()
    }

    func setSessionVisible(_ visible: Bool) {
        guard sessionVisible != visible else { return }
        sessionVisible = visible
        if !visible {
            for id in Array(displays.keys) {
                guard var state = displays[id], state.wallpaper == nil else { continue }
                wallpaperRevision &+= 1
                state.wallpaperRevision = wallpaperRevision
                state.attemptedWallpaper = false
                displays[id] = state
            }
        }
        cancelEditInteractions()
        if visible { syncDisplays(); render() }
        showCurrentMode()
    }

    func cancelEditInteractions() {
        editContextGeneration &+= 1
        displays.values.forEach { $0.canvas.cancelInteractions() }
        cancelCollapsedGestures()
    }

    func cancelCollapsedGestures() {
        collapsedWindows.values.forEach { ($0.contentView as? CollapsedZoneView)?.resetGesture() }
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
        guard appearance != settings else { return }
        appearance = settings
        render()
    }

    private func discardDisplayPresentation() {
        cancelEditInteractions()
        displays.values.forEach { $0.editor.orderOut(nil); $0.editor.close() }
        displays.removeAll()
        renderedTopology = nil
        discardLockedPresentation()
    }

    private func syncDisplays(forceWallpaper: Bool = false) {
        guard let snapshot = DisplayIdentity.capture() else {
            discardDisplayPresentation()
            return
        }
        let topology = snapshot.topology
        var editorBudget = OverlayWindowBudget()
        guard snapshot.screens.allSatisfy({ editorBudget.reserve(size: $0.frame.size, scale: $0.backingScaleFactor) }) else {
            discardDisplayPresentation()
            presentationBudgetExceeded = true
            return
        }
        if topology != renderedTopology {
            // Release old editor and locked windows before allocating new
            // surfaces; no old/new topology overlap in the owned window set.
            discardDisplayPresentation()
        }
        var connected: Set<String> = []
        let screens = snapshot.screens
        let sizes = screens.map { CGSize(width: $0.frame.width * $0.backingScaleFactor,
            height: $0.frame.height * $0.backingScaleFactor) }
        let snapshotScale = CGFloat(QuickHidePolicy.snapshotScale(sizes: sizes) ?? 0)
        for screen in screens {
            guard let id = DisplayIdentity.id(for: screen),
                  topology.displayIDs.contains(id), connected.insert(id).inserted else {
                discardDisplayPresentation()
                return
            }
            let source = WallpaperSourceState.read(for: screen)
            if var state = displays[id] {
                if forceWallpaper || state.frame.size != screen.frame.size || state.backingScale != screen.backingScaleFactor ||
                    state.snapshotScale != snapshotScale || state.wallpaperSource != source {
                    wallpaperRevision &+= 1
                    state.wallpaperRevision = wallpaperRevision
                    state.wallpaper = nil
                    state.attemptedWallpaper = false
                }
                state.snapshotScale = snapshotScale
                state.wallpaperSource = source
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
                configureEditCallbacks(canvas, displayID: id)
                editor.contentView = canvas
                wallpaperRevision &+= 1
                displays[id] = DisplayState(frame: screen.frame, backingScale: screen.backingScaleFactor,
                    snapshotScale: snapshotScale, wallpaperSource: source, wallpaper: nil,
                    wallpaperRevision: wallpaperRevision, attemptedWallpaper: false,
                    editor: editor, canvas: canvas)
            }
        }
        for id in Array(displays.keys) where !connected.contains(id) {
            displays.removeValue(forKey: id)?.editor.orderOut(nil)
        }
        guard connected == topology.displayIDs, DisplayIdentity.topology == topology else {
            discardDisplayPresentation()
            return
        }
        DisplayIdentity.apply(topology, to: store)
        renderedTopology = topology
        scheduleWallpaperLoad()
    }

    private func scheduleWallpaperLoad() {
        guard sessionVisible, !wallpaperLoading,
              let topology = renderedTopology, DisplayIdentity.topology == topology,
              let id = displays.keys.sorted().first(where: { key in
                  guard let state = displays[key] else { return false }
                  return !state.attemptedWallpaper && state.wallpaperSource != nil && state.snapshotScale >= 0.05
              }), var state = displays[id],
              let screen = NSScreen.screens.first(where: { DisplayIdentity.id(for: $0) == id }) else { return }
        state.attemptedWallpaper = true
        displays[id] = state
        let revision = state.wallpaperRevision
        let scale = state.snapshotScale
        wallpaperLoading = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            let loaded = await self.wallpaperProvider.load(for: screen, scaleLimit: scale)
            self.wallpaperLoading = false
            if self.sessionVisible, self.renderedTopology == topology, DisplayIdentity.topology == topology,
               var current = self.displays[id], current.wallpaperRevision == revision,
               let loaded, loaded.sourceState == current.wallpaperSource {
                var budget = 32_000_000
                for (otherID, other) in self.displays where otherID != id {
                    if let image = other.wallpaper?.image {
                        budget -= image.width * image.height
                    }
                }
                if QuickHidePolicy.rasterCost(width: Double(loaded.image.width),
                    height: Double(loaded.image.height), budget: budget) != nil {
                    self.wallpaperRevision &+= 1
                    current.wallpaperRevision = self.wallpaperRevision
                    current.wallpaper = loaded
                    self.displays[id] = current
                    self.render()
                }
            }
            self.scheduleWallpaperLoad()
        }
    }

    private func currentCropKey() -> [CropKey] {
        guard mode == .locked, sessionVisible, !panelsHidden, !desktopCovered,
              !presentationBudgetExceeded,
              GlassRenderer.resolved(saved: appearance.renderer) == .wallpaperGlass else { return [] }
        return displays.keys.sorted().compactMap { id in
            guard let state = displays[id], state.wallpaper != nil else { return nil }
            let zones = store.zones(on: id).filter { $0.collapsed != true }
            guard !zones.isEmpty else { return nil }
            return CropKey(displayID: id, revision: state.wallpaperRevision,
                zones: zones, appearance: appearance)
        }
    }

    private func scheduleCropRender() {
        let key = currentCropKey()
        if desiredCropKey != key {
            desiredCropKey = key
            cropGeneration &+= 1
            cropKey = nil
            cropImages.removeAll()
        }
        guard !key.isEmpty, cropKey != key, !cropLoading else { return }
        cropLoading = true
        let generation = cropGeneration
        Task { @MainActor [weak self] in
            guard let self else { return }
            var budget = 16_000_000
            var images: [String: [String: CGImage]] = [:]
            for request in key {
                guard self.cropGeneration == generation, self.currentCropKey() == key,
                      let snapshot = self.displays[request.displayID]?.wallpaper else { break }
                let result = await self.wallpaperProvider.renderZonesAsync(snapshot: snapshot,
                    zones: request.zones, settings: request.appearance, pixelBudget: budget)
                budget = result.remaining
                images[request.displayID] = result.images
            }
            self.cropLoading = false
            if self.cropGeneration == generation, self.currentCropKey() == key {
                self.cropKey = key
                self.cropImages = images
                self.render()
            } else {
                self.scheduleCropRender()
            }
        }
    }

    private func isCurrentCanvas(_ canvas: OverlayCanvasView?, displayID: String, zoneID: String) -> Bool {
        guard let canvas, displays[displayID]?.canvas === canvas,
              let topology = DisplayIdentity.topology, matchesTopology(topology),
              store.zones.contains(where: { $0.id == zoneID && $0.displayID == displayID }) else { return false }
        return mode == .editing && sessionVisible
    }

    private func canEdit(_ zone: Zone, canvas: OverlayCanvasView?, displayID: String, verifyDisk: Bool = true) -> Bool {
        isCurrentCanvas(canvas, displayID: displayID, zoneID: zone.id) && !store.writesBlocked &&
            canMutateLayout?() != false && (!verifyDisk || store.confirmDiskBaseline()) &&
            store.zones.first(where: { $0.id == zone.id }) == zone
    }

    private func configureEditCallbacks(_ canvas: OverlayCanvasView, displayID: String) {
        canvas.canInteract = { [weak self, weak canvas] id in
            guard let self, let zone = self.store.zones.first(where: { $0.id == id }) else { return false }
            return self.canEdit(zone, canvas: canvas, displayID: displayID, verifyDisk: false)
        }
        canvas.onMove = { [weak self, weak canvas] id, x, y in
            guard let self, let zone = self.store.zones.first(where: { $0.id == id }), self.canEdit(zone, canvas: canvas, displayID: displayID, verifyDisk: false) else { return }
            self.store.move(id: id, x: x, y: y)
            self.render()
        }
        canvas.onResize = { [weak self, weak canvas] id, width, height in
            guard let self, let zone = self.store.zones.first(where: { $0.id == id }), self.canEdit(zone, canvas: canvas, displayID: displayID, verifyDisk: false) else { return }
            self.store.resize(id: id, width: width, height: height)
            self.render()
        }
        canvas.onDelete = { [weak self, weak canvas] id in
            guard let self, let zone = self.store.zones.first(where: { $0.id == id }), self.canEdit(zone, canvas: canvas, displayID: displayID) else { return }
            self.store.delete(id: id)
            self.render()
        }
        canvas.onRename = { [weak self, weak canvas] id in
            guard let self, let zone = self.store.zones.first(where: { $0.id == id }), self.canEdit(zone, canvas: canvas, displayID: displayID) else { return }
            let generation = self.editContextGeneration
            let alert = NSAlert()
            alert.messageText = L10n.text("Name Zone")
            let input = NSTextField(string: zone.name ?? "")
            input.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
            alert.accessoryView = input
            alert.addButton(withTitle: L10n.text("Save"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            if alert.runModal() == .alertFirstButtonReturn, generation == self.editContextGeneration,
               self.canEdit(zone, canvas: canvas, displayID: displayID) {
                self.store.rename(id: id, name: input.stringValue)
                self.store.flushSave()
                self.render()
            }
        }
        canvas.onTransfer = { [weak self, weak canvas] id in
            guard let self, let zone = self.store.zones.first(where: { $0.id == id }), self.canEdit(zone, canvas: canvas, displayID: displayID) else { return }
            let candidates: [(id: String, name: String)] = NSScreen.screens.compactMap { screen in
                guard let display = DisplayIdentity.id(for: screen), display != zone.displayID else { return nil }
                return (display, screen.localizedName)
            }
            guard !candidates.isEmpty else { return }
            let generation = self.editContextGeneration
            let alert = NSAlert()
            alert.messageText = L10n.text("Move Zone to Display")
            let choices = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26), pullsDown: false)
            for (index, candidate) in candidates.enumerated() {
                choices.addItem(withTitle: "\(index + 1). \(candidate.name)")
            }
            alert.accessoryView = choices
            alert.addButton(withTitle: L10n.text("Move"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            if alert.runModal() == .alertFirstButtonReturn, generation == self.editContextGeneration,
               self.canEdit(zone, canvas: canvas, displayID: displayID), DisplayIdentity.topology?.displayIDs.contains(candidates.indices.contains(choices.indexOfSelectedItem) ? candidates[choices.indexOfSelectedItem].id : "") == true,
               candidates.indices.contains(choices.indexOfSelectedItem),
               self.store.transfer(id: id, to: candidates[choices.indexOfSelectedItem].id) {
                self.store.flushSave()
                self.render()
            }
        }
        canvas.onConfigure = { [weak self, weak canvas] id in
            guard let self, let zone = self.store.zones.first(where: { $0.id == id }), self.canEdit(zone, canvas: canvas, displayID: displayID) else { return }
            let generation = self.editContextGeneration
            let alert = NSAlert()
            alert.messageText = L10n.text("Zone Settings")
            alert.informativeText = L10n.text("Transparency: blank for global, otherwise 0–100. Extensions: comma-separated, use <folder> for folders and <none> for extensionless files. Exclusions: exact names, comma-separated.")
            let transparency = NSTextField(string: zone.transparencyOverride.map { String(Int(($0 * 100).rounded())) } ?? "")
            let extensions = NSTextField(string: zone.extensionRules?.joined(separator: ", ") ?? "")
            let exclusions = NSTextField(string: zone.excludedNames?.joined(separator: ", ") ?? "")
            let stack = NSStackView()
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 6
            for (label, field) in [(L10n.text("Transparency %"), transparency), (L10n.text("Extensions"), extensions), (L10n.text("Excluded names"), exclusions)] {
                stack.addArrangedSubview(NSTextField(labelWithString: label))
                stack.addArrangedSubview(field)
                field.widthAnchor.constraint(equalToConstant: 280).isActive = true
            }
            stack.frame = NSRect(origin: .zero, size: stack.fittingSize)
            alert.accessoryView = stack
            alert.addButton(withTitle: L10n.text("Save"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn, generation == self.editContextGeneration,
                  self.canEdit(zone, canvas: canvas, displayID: displayID) else { return }
            let raw = transparency.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = raw.isEmpty ? nil : Double(raw)
            guard raw.isEmpty || (value.map { $0.isFinite && (0...100).contains($0) } == true) else {
                let error = NSAlert()
                error.messageText = L10n.text("Enter a transparency from 0 to 100, or leave it blank.")
                error.runModal()
                return
            }
            func tokens(_ text: String) -> [String] {
                text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            }
            guard self.store.configure(id: id, transparency: value.map { $0 / 100 },
                extensions: tokens(extensions.stringValue), exclusions: tokens(exclusions.stringValue)) else {
                self.showPersistenceError()
                return
            }
            self.store.flushSave()
            self.showPersistenceError()
            self.render()
        }
        canvas.onToggleCollapse = { [weak self, weak canvas] id in
            guard let self, let zone = self.store.zones.first(where: { $0.id == id }), self.canEdit(zone, canvas: canvas, displayID: displayID) else { return }
            let generation = self.editContextGeneration
            if zone.collapsed != true {
                let alert = NSAlert()
                alert.messageText = L10n.text("Collapse this zone in Locked Layout?")
                alert.informativeText = L10n.text("A temporary wallpaper cover hides icons within the zone. Double-click its title to expand. Requires a static wallpaper and a non-overlapping zone wholly on one display.")
                alert.addButton(withTitle: L10n.text("Collapse"))
                alert.addButton(withTitle: L10n.text("Cancel"))
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            guard generation == self.editContextGeneration,
                  self.canEdit(zone, canvas: canvas, displayID: displayID) else { return }
            self.store.setCollapsed(id: id, collapsed: zone.collapsed != true)
            self.store.flushSave()
            self.render()
        }
        canvas.onDropFiles = { [weak self, weak canvas] id, urls in
            guard let self, self.isCurrentCanvas(canvas, displayID: displayID, zoneID: id) else { return false }
            return self.onDropFiles?(id, urls) == true
        }
        canvas.canAcceptDrop = { [weak self, weak canvas] id, urls in
            guard let self, self.isCurrentCanvas(canvas, displayID: displayID, zoneID: id) else { return false }
            return self.canAcceptDrop?(id, urls) == true
        }
        canvas.onOperationEnded = { [weak self, weak canvas] in
            guard let self, let canvas, self.displays[displayID]?.canvas === canvas else { return }
            self.store.flushSave()
        }
    }

    private func showPersistenceError() {
        guard let message = store.lastPersistenceError else { return }
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
    }

    private func fitsLockedPresentationBudget() -> Bool {
        var budget = OverlayWindowBudget()
        var zoneCount = 0
        var maxScale: CGFloat = 1
        for id in displays.keys.sorted() {
            guard let state = displays[id] else { continue }
            maxScale = max(maxScale, state.backingScale)
            guard budget.reserve(size: state.frame.size, scale: state.backingScale) else { return false }
            for zone in store.zones(on: id) {
                zoneCount += 1
                let padding = Self.lockedShadowInset * 2
                // Even a collapsed zone can fall back to a normal locked window.
                guard budget.reserve(size: CGSize(width: zone.width + padding, height: zone.height + padding),
                                     scale: state.backingScale) else { return false }
            }
        }
        // Reserve the worst-case drop strips irrespective of the current toggle;
        // the presentation must not oscillate when the menu disables drops.
        for _ in 0..<min(zoneCount, 64) {
            guard budget.reserve(size: CGSize(width: 160, height: 24), scale: maxScale) else { return false }
        }
        return true
    }

    private func render() {
        let renderer = GlassRenderer.resolved(saved: appearance.renderer)
        let wantsLocked = mode == .locked && sessionVisible && !panelsHidden && !desktopCovered
        let exceeded = renderedTopology == nil || !fitsLockedPresentationBudget()
        if exceeded && !presentationBudgetExceeded {
            NSLog("Desktop Zones locked presentation exceeds the window budget; layout retained for editing.")
        }
        presentationBudgetExceeded = exceeded
        let renderLocked = wantsLocked && !exceeded
        let geometry = displays.keys.sorted().flatMap { store.zones(on: $0) }
        if !renderLocked || geometry != lockedGeometry {
            // Retire stale surfaces before creating or resizing replacements.
            discardLockedPresentation()
        }
        if renderLocked { lockedGeometry = geometry }
        var editAppearance = appearance
        if renderer == .wallpaperGlass { editAppearance.renderer = .nativeMaterial }
        var currentIDs: Set<String> = []
        var collapsedIDs: Set<String> = []
        var dropIDs: Set<String> = []
        // Compute the exact strip set before allocating any new ones, so
        // stale strips never consume the next configuration's slots.
        var plannedDrops: [String: [String: CGRect]] = [:]
        if renderLocked && lockedDropTargets {
            var remaining = 64
            for id in displays.keys.sorted() {
                guard let state = displays[id] else { continue }
                let rects = ZoneLayout.lockedDropRects(zones: store.zones(on: id),
                    viewport: state.frame.size, limit: remaining)
                plannedDrops[id] = rects
                remaining -= rects.count
            }
        }
        let admittedDrops = Set(plannedDrops.values.flatMap { $0.keys })
        for id in Array(dropWindows.keys) where !admittedDrops.contains(id) {
            if let old = dropWindows.removeValue(forKey: id) { old.orderOut(nil); old.close() }
        }
        scheduleCropRender()
        var collapseBudget = 16_000_000
        for id in displays.keys.sorted() {
            guard let state = displays[id] else { continue }
            let zones = store.zones(on: id)
            currentIDs.formUnion(zones.map(\.id))
            let images: [String: CGImage]
            if renderLocked, renderer == .wallpaperGlass {
                images = cropImages[id] ?? [:]
            } else {
                images = [:]
            }
            if renderLocked {
                // Capture current source once per display when collapse
                // covers are requested. Ordinary glass rendering continues
                // to use its cached snapshot; opaque covers fail closed.
                let currentCoverSource: WallpaperSourceState?
                if zones.contains(where: { $0.collapsed == true }),
                   let screen = NSScreen.screens.first(where: { DisplayIdentity.id(for: $0) == id }) {
                    currentCoverSource = WallpaperSourceState.read(for: screen)
                } else {
                    currentCoverSource = nil
                }
                var expanded: [Zone] = []
                for zone in zones {
                    if zone.collapsed == true,
                       let wallpaper = state.wallpaper,
                       !zones.contains(where: { other in
                           other.id != zone.id && CGRect(x: other.x, y: other.y, width: other.width, height: other.height)
                               .intersects(CGRect(x: zone.x, y: zone.y, width: zone.width, height: zone.height))
                       }),
                       let crop = wallpaperProvider.coverCrop(snapshot: wallpaper, zone: zone, currentSource: currentCoverSource),
                       let cost = QuickHidePolicy.rasterCost(width: Double(crop.width), height: Double(crop.height), budget: collapseBudget) {
                        collapseBudget -= cost
                        collapsedIDs.insert(zone.id)
                        if let drop = dropWindows.removeValue(forKey: zone.id) { drop.orderOut(nil); drop.close() }
                        if let old = lockedWindows.removeValue(forKey: zone.id)?.0 { old.orderOut(nil); old.close() }
                        renderCollapsed(zone: zone, frame: state.frame, image: crop)
                    } else {
                        if let old = collapsedWindows.removeValue(forKey: zone.id) { old.orderOut(nil); old.close() }
                        expanded.append(zone)
                    }
                }
                renderLockedWindows(zones: expanded, frame: state.frame, wallpaperImages: images)
                if lockedDropTargets {
                    let rects = plannedDrops[id] ?? [:]
                    for zone in expanded {
                        guard let header = rects[zone.id] else { continue }
                        dropIDs.insert(zone.id)
                        renderDropTarget(zone: zone, rect: NSRect(x: state.frame.minX + header.minX,
                            y: state.frame.maxY - header.maxY, width: header.width, height: header.height))
                    }
                }
            }
            if mode == .editing && sessionVisible {
                state.canvas.render(zones: zones, editing: true, appearance: editAppearance, wallpaperImages: [:])
            }
        }
        for id in Array(dropWindows.keys) where !dropIDs.contains(id) {
            dropWindows.removeValue(forKey: id)?.orderOut(nil)
        }
        for id in Array(collapsedWindows.keys) where !currentIDs.contains(id) || (renderLocked && !collapsedIDs.contains(id)) {
            collapsedWindows.removeValue(forKey: id)?.orderOut(nil)
        }
        for id in Array(lockedWindows.keys) where !currentIDs.contains(id) {
            lockedWindows.removeValue(forKey: id)?.0.orderOut(nil)
        }
    }

    private func renderDropTarget(zone: Zone, rect: NSRect) {
        guard dropWindows[zone.id] != nil || dropWindows.count < 64 else { return }
        let window = dropWindows[zone.id] ?? DesktopOverlayWindow(frame: rect,
            level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1),
            interactive: true, keyable: false)
        let changedFrame = window.frame != rect
        if changedFrame { window.setFrame(rect, display: true) }
        let name = "↓ " + (zone.name ?? L10n.text("Zone"))
        let view: LockedZoneDropView
        if let existing = window.contentView as? LockedZoneDropView {
            view = existing
            view.update(name: name, geometryChanged: changedFrame)
        } else {
            view = LockedZoneDropView(frame: NSRect(origin: .zero, size: rect.size), name: name)
            window.contentView = view
        }
        view.canAccept = { [weak self, weak view] urls in
            guard let self, let view, self.isCurrentLockedDrop(view, zone: zone) else { return false }
            return self.canAcceptDrop?(zone.id, urls) == true
        }
        view.onDrop = { [weak self, weak view] urls in
            guard let self, let view, self.isCurrentLockedDrop(view, zone: zone) else { return false }
            return self.onDropFiles?(zone.id, urls) == true
        }
        dropWindows[zone.id] = window
        if !window.isVisible { window.orderFrontRegardless() }
    }

    private func isCurrentLockedDrop(_ view: LockedZoneDropView, zone: Zone) -> Bool {
        guard let topology = DisplayIdentity.topology, matchesTopology(topology),
              mode == .locked, sessionVisible, !panelsHidden, !desktopCovered, lockedDropTargets,
              dropWindows[zone.id]?.contentView === view, dropWindows[zone.id]?.isVisible == true,
              let displayID = zone.displayID else { return false }
        return store.zones(on: displayID).contains(zone)
    }

    private func renderCollapsed(zone: Zone, frame: NSRect, image: CGImage) {
        let rect = NSRect(x: frame.minX + zone.x, y: frame.maxY - zone.y - zone.height,
            width: zone.width, height: zone.height)
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        let window: DesktopOverlayWindow
        if let existing = collapsedWindows[zone.id] { window = existing }
        else {
            window = DesktopOverlayWindow(frame: rect, level: level, interactive: true, keyable: false)
            window.backgroundColor = .black
            window.isOpaque = true
            collapsedWindows[zone.id] = window
        }
        let changedFrame = window.frame != rect
        if changedFrame { window.setFrame(rect, display: true) }
        let view: CollapsedZoneView
        if let existing = window.contentView as? CollapsedZoneView {
            view = existing
            view.update(image: image, zone: zone, geometryChanged: changedFrame)
        } else {
            view = CollapsedZoneView(frame: NSRect(origin: .zero, size: rect.size), image: image, zone: zone)
            window.contentView = view
        }
        view.onExpand = { [weak self, weak view] in
            guard let self, let view, self.mode == .locked, self.sessionVisible,
                  let topology = DisplayIdentity.topology, self.matchesTopology(topology),
                  self.collapsedWindows[zone.id]?.contentView === view,
                  self.collapsedWindows[zone.id]?.isVisible == true,
                  !self.panelsHidden, !self.desktopCovered, self.canMutateLayout?() != false,
                  self.store.confirmDiskBaseline(),
                  self.store.zones(on: zone.displayID ?? "").contains(zone) else { return false }
            self.store.setCollapsed(id: zone.id, collapsed: false)
            self.store.flushSave()
            self.render()
            return self.store.lastPersistenceError == nil
        }
        if !window.isVisible { window.orderFrontRegardless() }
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
            if window.frame != windowFrame {
                window.setFrame(windowFrame, display: true)
                window.contentView?.frame = NSRect(origin: .zero, size: windowFrame.size)
            }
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

    private func discardLockedPresentation() {
        lockedGeometry = []
        if !desiredCropKey.isEmpty || cropKey != nil {
            cropGeneration &+= 1
            desiredCropKey = []
            cropKey = nil
            cropImages.removeAll()
        }
        lockedWindows.values.forEach { $0.0.orderOut(nil); $0.0.close() }
        collapsedWindows.values.forEach { $0.orderOut(nil); $0.close() }
        lockedWindows.removeAll()
        collapsedWindows.removeAll()
        dropWindows.values.forEach { $0.orderOut(nil); $0.close() }
        dropWindows.removeAll()
    }

    private func showCurrentMode(activateEditor: Bool = false) {
        guard sessionVisible else {
            discardLockedPresentation()
            displays.values.forEach { $0.editor.orderOut(nil) }
            return
        }
        switch mode {
        case .locked:
            displays.values.forEach { $0.editor.orderOut(nil) }
            if panelsHidden || desktopCovered {
                discardLockedPresentation()
            } else {
                lockedWindows.values.forEach { $0.0.orderFrontRegardless() }
                collapsedWindows.values.forEach { $0.orderFrontRegardless() }
                dropWindows.values.forEach { $0.orderFrontRegardless() }
            }
        case .editing:
            discardLockedPresentation()
            displays.values.forEach { $0.editor.orderFrontRegardless() }
            if activateEditor { NSApp.activate(ignoringOtherApps: true) }
            if activateEditor, let screen = DisplayIdentity.pointerScreen, let id = DisplayIdentity.id(for: screen) {
                displays[id]?.editor.makeKeyAndOrderFront(nil)
            }
        }
    }
}
