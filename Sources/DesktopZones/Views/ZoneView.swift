import AppKit

private final class MouseTransparentVisualEffectView: NSVisualEffectView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class MouseTransparentView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class ZoneView: NSView {
    var onMove: ((String, CGFloat, CGFloat) -> Void)?
    var onResize: ((String, CGFloat, CGFloat) -> Void)?
    var onDelete: ((String) -> Void)?
    var onRename: ((String) -> Void)?
    var onTransfer: ((String) -> Void)?
    var onConfigure: ((String) -> Void)?
    var onDropFiles: ((String, [URL]) -> Bool)?
    var canAcceptDrop: ((String, [URL]) -> Bool)?
    var onToggleCollapse: ((String) -> Void)?
    var onOperationEnded: (() -> Void)?
    var canInteract: ((String) -> Bool)?

    private let effectView = MouseTransparentVisualEffectView()
    private let wallpaperGlassView = WallpaperGlassView()
    private let tintView = MouseTransparentView()
    private let deleteButton = NSButton()
    private let titleLabel = NSTextField(labelWithString: "")
    private let renameButton = NSButton()
    private let resizeHandle = ResizeHandleView()
    private var zone: Zone
    private var editing = false
    private var hoverAdmission = DropHoverAdmission()
    private var dragStartPoint: NSPoint?
    private var dragStartZone: Zone?
    private var resizeStartPoint: NSPoint?
    private var resizeStartZone: Zone?

    init(zone: Zone) {
        self.zone = zone
        super.init(frame: .zero)
        configureSubviews()
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        editing
    }

    func update(
        zone: Zone,
        editing: Bool,
        appearance: AppearanceSettings,
        wallpaperImage: CGImage?
    ) {
        if !editing || self.zone.displayID != zone.displayID || self.zone.id != zone.id { cancelInteraction() }
        if self.zone != zone || self.editing != editing { hoverAdmission.reset() }
        self.zone = zone
        self.editing = editing
        let glassStyle = GlassStyle.current(settings: appearance)
        let renderer = GlassRenderer.resolved(saved: appearance.renderer)
        let usesWallpaperGlass = renderer == .wallpaperGlass && wallpaperImage != nil
        let wallpaperParameters = WallpaperGlassParameters(settings: appearance)
        frame = NSRect(x: zone.x, y: zone.y, width: zone.width, height: zone.height)
        wallpaperGlassView.frame = bounds

        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.cornerRadius = zone.borderRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = false
        layer?.borderWidth = usesWallpaperGlass ? 0 : 1
        let baseBorderOpacity = glassStyle.resolvedBorderOpacity
        let borderOpacity = editing ? max(baseBorderOpacity, 0.38) : baseBorderOpacity
        layer?.borderColor = NSColor.white.withAlphaComponent(borderOpacity).cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = usesWallpaperGlass ? wallpaperParameters.shadowOpacity : 0
        layer?.shadowRadius = usesWallpaperGlass ? wallpaperParameters.shadowRadius : 0
        layer?.shadowOffset = usesWallpaperGlass ? wallpaperParameters.shadowOffset : .zero
        layer?.shadowPath = CGPath(
            roundedRect: bounds,
            cornerWidth: zone.borderRadius,
            cornerHeight: zone.borderRadius,
            transform: nil
        )

        for visualView in [effectView, tintView] {
            visualView.wantsLayer = true
            visualView.layer?.cornerRadius = zone.borderRadius
            visualView.layer?.cornerCurve = .continuous
            visualView.layer?.masksToBounds = true
        }

        tintView.layer?.backgroundColor = glassStyle.tintColor
            .withAlphaComponent(glassStyle.resolvedTintOpacity)
            .cgColor
        effectView.isHidden = usesWallpaperGlass
        tintView.isHidden = usesWallpaperGlass
        wallpaperGlassView.isHidden = !usesWallpaperGlass
        wallpaperGlassView.update(image: usesWallpaperGlass ? wallpaperImage : nil, zone: zone, settings: appearance)
        effectView.material = glassStyle.material
        effectView.alphaValue = glassStyle.resolvedMaterialAlpha
        titleLabel.stringValue = zone.name ?? ""
        titleLabel.isHidden = titleLabel.stringValue.isEmpty
        renameButton.isHidden = !editing
        deleteButton.isHidden = !editing
        resizeHandle.isHidden = !editing
        needsLayout = true
    }

    override func layout() {
        super.layout()
        effectView.frame = bounds
        wallpaperGlassView.frame = bounds
        tintView.frame = bounds
        deleteButton.frame = NSRect(x: bounds.width - 42, y: 12, width: 30, height: 30)
        titleLabel.frame = NSRect(x: 14, y: 10, width: max(0, bounds.width - (editing ? 105 : 28)), height: 24)
        renameButton.frame = NSRect(x: bounds.width - 80, y: 12, width: 30, height: 30)
        resizeHandle.frame = NSRect(
            x: bounds.width - 34,
            y: bounds.height - 34,
            width: 34,
            height: 34
        )
    }

    func cancelInteraction() {
        dragStartPoint = nil
        dragStartZone = nil
        resizeStartPoint = nil
        resizeStartZone = nil
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { cancelInteraction() }
        super.viewWillMove(toWindow: newWindow)
    }

    override func mouseDown(with event: NSEvent) {
        cancelInteraction()
        guard editing, canInteract?(zone.id) == true, let canvas = superview else { return }
        dragStartPoint = canvas.convert(event.locationInWindow, from: nil)
        dragStartZone = zone
    }

    override func mouseDragged(with event: NSEvent) {
        guard editing, canInteract?(zone.id) == true else { cancelInteraction(); return }
        guard
              let canvas = superview,
              let startPoint = dragStartPoint,
              let startZone = dragStartZone else { return }
        let point = canvas.convert(event.locationInWindow, from: nil)
        onMove?(
            zone.id,
            startZone.x + point.x - startPoint.x,
            startZone.y + point.y - startPoint.y
        )
    }

    override func mouseUp(with event: NSEvent) {
        guard dragStartPoint != nil else { return }
        let admitted = editing && canInteract?(zone.id) == true
        cancelInteraction()
        if admitted { onOperationEnded?() }
    }

    private func configureSubviews() {
        wantsLayer = true

        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.isEmphasized = false
        addSubview(effectView)

        addSubview(wallpaperGlassView)

        tintView.wantsLayer = true
        addSubview(tintView)

        deleteButton.title = "×"
        deleteButton.toolTip = L10n.text("Delete Zone")
        deleteButton.setAccessibilityLabel(L10n.text("Delete Zone"))
        deleteButton.font = .systemFont(ofSize: 20, weight: .medium)
        deleteButton.contentTintColor = .white
        deleteButton.isBordered = false
        deleteButton.wantsLayer = true
        deleteButton.layer?.cornerRadius = 15
        deleteButton.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.52).cgColor
        deleteButton.target = self
        deleteButton.action = #selector(deleteZone)
        addSubview(deleteButton)

        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)

        renameButton.title = "✎"
        renameButton.isBordered = false
        renameButton.toolTip = L10n.text("Rename Zone")
        renameButton.setAccessibilityLabel(L10n.text("Rename Zone"))
        renameButton.target = self
        renameButton.action = #selector(renameZone)
        addSubview(renameButton)

        resizeHandle.onBegin = { [weak self] point in
            guard let self else { return }
            self.cancelInteraction()
            guard self.editing, self.canInteract?(self.zone.id) == true else { return }
            self.resizeStartPoint = point
            self.resizeStartZone = self.zone
        }
        resizeHandle.onChange = { [weak self] point in
            guard let self else { return }
            guard self.editing, self.canInteract?(self.zone.id) == true else { self.cancelInteraction(); return }
            guard let startPoint = self.resizeStartPoint,
                  let startZone = self.resizeStartZone else { return }
            self.onResize?(
                self.zone.id,
                startZone.width + point.x - startPoint.x,
                startZone.height + point.y - startPoint.y
            )
        }
        resizeHandle.onEnd = { [weak self] in
            guard let self, self.resizeStartPoint != nil else { return }
            let admitted = self.editing && self.canInteract?(self.zone.id) == true
            self.cancelInteraction()
            if admitted { self.onOperationEnded?() }
        }
        addSubview(resizeHandle)
    }

    private func draggedURLs(_ sender: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options)?
            .compactMap { ($0 as? NSURL).map { $0 as URL } } ?? []
    }

    private func hover(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard editing, onDropFiles != nil, sender.draggingSourceOperationMask.contains(.copy) else { return [] }
        let key = DropHoverAdmission.Key(sequence: sender.draggingSequenceNumber,
            pasteboardChange: sender.draggingPasteboard.changeCount)
        if let cached = hoverAdmission.value(for: key) { return cached ? .copy : [] }
        let urls = draggedURLs(sender)
        let allowed = !urls.isEmpty && canAcceptDrop?(zone.id, urls) == true
        hoverAdmission.store(allowed, for: key)
        return allowed ? .copy : []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        hoverAdmission.reset()
        return hover(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { hover(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { hoverAdmission.reset() }
    override func concludeDragOperation(_ sender: NSDraggingInfo?) { hoverAdmission.reset() }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { hoverAdmission.reset() }
        guard editing, sender.draggingSourceOperationMask.contains(.copy) else { return false }
        let urls = draggedURLs(sender)
        guard !urls.isEmpty, canAcceptDrop?(zone.id, urls) == true else { return false }
        return onDropFiles?(zone.id, urls) ?? false
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard editing else { return nil }
        let menu = NSMenu()
        let rename = NSMenuItem(title: L10n.text("Rename Zone…"), action: #selector(renameZone), keyEquivalent: "")
        rename.target = self
        menu.addItem(rename)
        let move = NSMenuItem(title: L10n.text("Move Zone to Display…"), action: #selector(transferZone), keyEquivalent: "")
        move.target = self
        menu.addItem(move)
        let settings = NSMenuItem(title: L10n.text("Zone Settings…"), action: #selector(configureZone), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        let collapse = NSMenuItem(title: zone.collapsed == true ? L10n.text("Expand Zone When Locked") : L10n.text("Collapse Zone When Locked"),
            action: #selector(toggleCollapse), keyEquivalent: "")
        collapse.target = self
        menu.addItem(collapse)
        return menu
    }

    @objc private func toggleCollapse() { if editing { onToggleCollapse?(zone.id) } }

    @objc private func configureZone() { if editing { onConfigure?(zone.id) } }

    @objc private func transferZone() { if editing { onTransfer?(zone.id) } }

    @objc private func renameZone() { if editing { onRename?(zone.id) } }

    @objc private func deleteZone() {
        if editing { onDelete?(zone.id) }
    }
}
