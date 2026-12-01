import AppKit

final class OverlayCanvasView: NSView {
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

    private var zoneViews: [String: ZoneView] = [:]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
    }

    func cancelInteractions() {
        zoneViews.values.forEach { $0.cancelInteraction() }
    }

    private func owns(_ view: ZoneView?, id: String) -> Bool {
        guard let view else { return false }
        return zoneViews[id] === view && view.superview === self
    }

    func render(
        zones: [Zone],
        editing: Bool,
        appearance: AppearanceSettings,
        wallpaperImages: [String: CGImage]
    ) {
        let currentIDs = Set(zones.map(\.id))
        let removedIDs = zoneViews.keys.filter { !currentIDs.contains($0) }
        for id in removedIDs {
            if let removed = zoneViews.removeValue(forKey: id) {
                removed.cancelInteraction()
                removed.removeFromSuperview()
            }
        }

        for zone in zones {
            let zoneView: ZoneView
            if let existing = zoneViews[zone.id] {
                zoneView = existing
            } else {
                zoneView = ZoneView(zone: zone)
                zoneView.canInteract = { [weak self, weak zoneView] id in
                    guard let self, self.owns(zoneView, id: id) else { return false }
                    return self.canInteract?(id) == true
                }
                zoneView.onMove = { [weak self, weak zoneView] id, x, y in
                    guard let self, self.owns(zoneView, id: id) else { return }
                    self.onMove?(id, x, y)
                }
                zoneView.onResize = { [weak self, weak zoneView] id, width, height in
                    guard let self, self.owns(zoneView, id: id) else { return }
                    self.onResize?(id, width, height)
                }
                zoneView.onDelete = { [weak self, weak zoneView] id in
                    guard let self, self.owns(zoneView, id: id) else { return }
                    self.onDelete?(id)
                }
                zoneView.onRename = { [weak self, weak zoneView] id in
                    guard let self, self.owns(zoneView, id: id) else { return }
                    self.onRename?(id)
                }
                zoneView.onTransfer = { [weak self, weak zoneView] id in
                    guard let self, self.owns(zoneView, id: id) else { return }
                    self.onTransfer?(id)
                }
                zoneView.onConfigure = { [weak self, weak zoneView] id in
                    guard let self, self.owns(zoneView, id: id) else { return }
                    self.onConfigure?(id)
                }
                zoneView.onDropFiles = { [weak self, weak zoneView] id, urls in
                    guard let self, self.owns(zoneView, id: id) else { return false }
                    return self.onDropFiles?(id, urls) == true
                }
                zoneView.canAcceptDrop = { [weak self, weak zoneView] id, urls in
                    guard let self, self.owns(zoneView, id: id) else { return false }
                    return self.canAcceptDrop?(id, urls) == true
                }
                zoneView.onToggleCollapse = { [weak self, weak zoneView] id in
                    guard let self, self.owns(zoneView, id: id) else { return }
                    self.onToggleCollapse?(id)
                }
                let id = zone.id
                zoneView.onOperationEnded = { [weak self, weak zoneView] in
                    guard let self, self.owns(zoneView, id: id) else { return }
                    self.onOperationEnded?()
                }
                zoneViews[zone.id] = zoneView
                addSubview(zoneView)
            }
            zoneView.update(
                zone: zone,
                editing: editing,
                appearance: zone.appearance(using: appearance),
                wallpaperImage: wallpaperImages[zone.id]
            )
        }
    }
}
