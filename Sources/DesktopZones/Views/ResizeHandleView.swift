import AppKit

final class ResizeHandleView: NSView {
    private static let diagonalResizeCursor: NSCursor = {
        guard let image = NSImage(
            systemSymbolName: "arrow.up.left.and.arrow.down.right",
            accessibilityDescription: "Resize"
        ) else {
            return .crosshair
        }
        image.size = NSSize(width: 18, height: 18)
        return NSCursor(image: image, hotSpot: NSPoint(x: 9, y: 9))
    }()

    var onBegin: ((NSPoint) -> Void)?
    var onChange: ((NSPoint) -> Void)?
    var onEnd: (() -> Void)?

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: Self.diagonalResizeCursor)
    }

    override func mouseDown(with event: NSEvent) {
        onBegin?(pointInZone(for: event))
    }

    override func mouseDragged(with event: NSEvent) {
        onChange?(pointInZone(for: event))
    }

    override func mouseUp(with event: NSEvent) {
        onEnd?()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor.white.withAlphaComponent(0.88).setStroke()
        for inset in stride(from: CGFloat(7), through: 19, by: 6) {
            let path = NSBezierPath()
            path.lineWidth = 1.5
            path.move(to: NSPoint(x: bounds.maxX - inset, y: bounds.maxY - 3))
            path.line(to: NSPoint(x: bounds.maxX - 3, y: bounds.maxY - inset))
            path.stroke()
        }
    }

    private func pointInZone(for event: NSEvent) -> NSPoint {
        // The zone origin can move while resizing a partially offscreen panel.
        superview?.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
    }
}
