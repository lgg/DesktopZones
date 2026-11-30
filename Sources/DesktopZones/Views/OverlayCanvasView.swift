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

    func render(
        zones: [Zone],
        editing: Bool,
        appearance: AppearanceSettings,
        wallpaperImages: [String: CGImage]
    ) {
        let currentIDs = Set(zones.map(\.id))
        let removedIDs = zoneViews.keys.filter { !currentIDs.contains($0) }
        for id in removedIDs {
            zoneViews.removeValue(forKey: id)?.removeFromSuperview()
        }

        for zone in zones {
            let zoneView: ZoneView
            if let existing = zoneViews[zone.id] {
                zoneView = existing
            } else {
                zoneView = ZoneView(zone: zone)
                zoneView.onMove = { [weak self] in self?.onMove?($0, $1, $2) }
                zoneView.onResize = { [weak self] in self?.onResize?($0, $1, $2) }
                zoneView.onDelete = { [weak self] in self?.onDelete?($0) }
                zoneView.onRename = { [weak self] in self?.onRename?($0) }
                zoneView.onTransfer = { [weak self] in self?.onTransfer?($0) }
                zoneView.onConfigure = { [weak self] in self?.onConfigure?($0) }
                zoneView.onDropFiles = { [weak self] in self?.onDropFiles?($0, $1) ?? false }
                zoneView.canAcceptDrop = { [weak self] in self?.canAcceptDrop?($0, $1) ?? false }
                zoneView.onToggleCollapse = { [weak self] in self?.onToggleCollapse?($0) }
                zoneView.onOperationEnded = { [weak self] in self?.onOperationEnded?() }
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
