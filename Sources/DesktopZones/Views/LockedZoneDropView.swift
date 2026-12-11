import AppKit

struct DropHoverAdmission {
    struct Key: Equatable {
        let sequence: Int
        let pasteboardChange: Int
    }

    private var cached: (key: Key, allowed: Bool)?

    func value(for key: Key) -> Bool? {
        guard let cached, cached.key == key else { return nil }
        return cached.allowed
    }

    mutating func store(_ allowed: Bool, for key: Key) {
        cached = (key, allowed)
    }

    mutating func reset() { cached = nil }
}

/// An explicit, small drop target. The zone body remains click-through.
/// Advertising copy never requests Finder to move or delete the original.
final class LockedZoneDropView: NSView {
    private let title: NSTextField
    private var hoverAdmission = DropHoverAdmission()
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
            hoverAdmission.reset()
            updateHighlight(false)
        } else if geometryChanged {
            hoverAdmission.reset()
            updateHighlight(false)
        }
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

    private func hover(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSourceOperationMask.contains(.copy) else {
            updateHighlight(false)
            return []
        }
        let key = DropHoverAdmission.Key(sequence: sender.draggingSequenceNumber,
            pasteboardChange: sender.draggingPasteboard.changeCount)
        let allowed: Bool
        if let cached = hoverAdmission.value(for: key) { allowed = cached }
        else {
            allowed = canAccept?(urls(sender)) == true
            hoverAdmission.store(allowed, for: key)
        }
        updateHighlight(allowed)
        return allowed ? .copy : []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        hoverAdmission.reset()
        return hover(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { hover(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) {
        hoverAdmission.reset()
        updateHighlight(false)
    }
    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        hoverAdmission.reset()
        updateHighlight(false)
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        // The hover hint admits the copy-only callback; the receiver
        // rechecks the context and verifies the actual files off-main.
        defer { hoverAdmission.reset(); updateHighlight(false) }
        guard hover(sender) == .copy else { return false }
        let items = urls(sender)
        return !items.isEmpty && onDrop?(items) == true
    }
}
