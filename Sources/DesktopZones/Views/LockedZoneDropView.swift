import AppKit

/// An explicit, small drop target. The zone body remains click-through.
/// Advertising copy never requests Finder to move or delete the original.
final class LockedZoneDropView: NSView {
    private let title: NSTextField
    var onDrop: (([URL]) -> Bool)?
    var canAccept: (([URL]) -> Bool)?

    init(frame: NSRect, name: String) {
        title = NSTextField(labelWithString: name)
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 6
        title.font = .systemFont(ofSize: 11, weight: .medium)
        title.textColor = .labelColor
        title.lineBreakMode = .byTruncatingTail
        title.alignment = .center
        title.frame = bounds.insetBy(dx: 4, dy: 3)
        title.autoresizingMask = [.width, .height]
        addSubview(title)
        toolTip = L10n.text("Drop existing Desktop items here to arrange them in this zone.")
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(L10n.text("Drop existing Desktop items here to arrange them in this zone."))
        registerForDraggedTypes([.fileURL])
        updateHighlight(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(name: String, geometryChanged: Bool) {
        if title.stringValue != name {
            title.stringValue = name
            updateHighlight(false)
        } else if geometryChanged { updateHighlight(false) }
    }

    private func urls(_ sender: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options)?
            .compactMap { ($0 as? NSURL).map { $0 as URL } } ?? []
    }

    private func updateHighlight(_ value: Bool) {
        layer?.backgroundColor = (value ? NSColor.controlAccentColor.withAlphaComponent(0.75) :
            NSColor.windowBackgroundColor.withAlphaComponent(0.90)).cgColor
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let allowed = sender.draggingSourceOperationMask.contains(.copy) && canAccept?(urls(sender)) == true
        updateHighlight(allowed)
        return allowed ? .copy : []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { updateHighlight(false) }
    override func concludeDragOperation(_ sender: NSDraggingInfo?) { updateHighlight(false) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { updateHighlight(false) }
        let items = urls(sender)
        guard sender.draggingSourceOperationMask.contains(.copy), canAccept?(items) == true else { return false }
        return onDrop?(items) == true
    }
}
