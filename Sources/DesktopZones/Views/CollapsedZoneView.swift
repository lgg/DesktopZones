import AppKit

/// Temporary static-wallpaper cover with a small interactive title bar.
/// It does not change Finder visibility or move files.
final class CollapsedZoneView: NSView {
    private let wallpaper: NSImage
    private let title: String
    var onExpand: (() -> Void)?

    init(frame: NSRect, image: CGImage, title: String) {
        self.wallpaper = NSImage(cgImage: image, size: frame.size)
        self.title = title
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(L10n.text("Expand ") + title)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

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

    override func mouseUp(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard event.clickCount == 2, local.y >= 0, local.y <= 32 else { return }
        onExpand?()
    }

    override func accessibilityPerformPress() -> Bool {
        guard let onExpand else { return false }
        onExpand()
        return true
    }
}
