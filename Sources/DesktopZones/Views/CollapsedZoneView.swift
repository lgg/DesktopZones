import AppKit

/// Temporary static-wallpaper cover with a small interactive title bar.
/// It does not change Finder visibility or move files.
final class CollapsedZoneView: NSView {
    private var wallpaper: NSImage
    private var zone: Zone
    private var title: String { zone.name ?? L10n.text("Zone") }
    var onExpand: (() -> Bool)?
    private var gesture = DesktopDoubleClickState()

    init(frame: NSRect, image: CGImage, zone: Zone) {
        self.wallpaper = NSImage(cgImage: image, size: frame.size)
        self.zone = zone
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(L10n.text("Expand ") + title)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(image: CGImage, zone: Zone, geometryChanged: Bool) {
        if self.zone != zone || geometryChanged { gesture.reset() }
        self.zone = zone
        wallpaper = NSImage(cgImage: image, size: bounds.size)
        setAccessibilityLabel(L10n.text("Expand ") + title)
        needsDisplay = true
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { gesture.reset() }
        super.viewWillMove(toWindow: newWindow)
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        wallpaper.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1,
            respectFlipped: true, hints: nil)
        let header = NSRect(x: 0, y: 0, width: bounds.width, height: min(32, bounds.height))
        NSColor.windowBackgroundColor.withAlphaComponent(0.9).setFill()
        NSBezierPath(roundedRect: header, xRadius: 8, yRadius: 8).fill()
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        ("▸ " + title as NSString).draw(in: header.insetBy(dx: 10, dy: 7),
            withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: NSColor.labelColor, .paragraphStyle: style])
    }

    func resetGesture() { gesture.reset() }

    private func eligible(_ event: NSEvent) -> Bool {
        let local = convert(event.locationInWindow, from: nil)
        return bounds.contains(local) && local.y <= 32 &&
            QuickHidePolicy.eventIsFresh(timestamp: event.timestamp, now: ProcessInfo.processInfo.systemUptime) &&
            event.modifierFlags.intersection([.shift, .control, .option, .command]).isEmpty
    }

    override func mouseDown(with event: NSEvent) {
        gesture.down(count: event.clickCount, point: event.locationInWindow,
            eligible: QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: event.buttonNumber,
                liveButtons: NSEvent.pressedMouseButtons, modified: false) && eligible(event),
            timestamp: event.timestamp, maximumInterval: NSEvent.doubleClickInterval)
    }

    override func mouseDragged(with event: NSEvent) { gesture.reset() }
    override func rightMouseDown(with event: NSEvent) { gesture.reset() }
    override func otherMouseDown(with event: NSEvent) { gesture.reset() }

    override func mouseUp(with event: NSEvent) {
        if gesture.up(count: event.clickCount, point: event.locationInWindow,
            eligible: QuickHidePolicy.acceptsCoverRelease(count: event.clickCount,
                buttonNumber: event.buttonNumber, liveButtons: NSEvent.pressedMouseButtons,
                modified: false) && eligible(event), timestamp: event.timestamp) { _ = onExpand?() }
    }

    override func accessibilityPerformPress() -> Bool {
        onExpand?() == true
    }
}
