import AppKit

final class DesktopOverlayWindow: NSWindow {
    private let interactive: Bool

    init(frame: NSRect, level: NSWindow.Level, interactive: Bool) {
        self.interactive = interactive
        super.init(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        self.level = level
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = !interactive
        acceptsMouseMovedEvents = interactive
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        canBecomeVisibleWithoutLogin = false
        isExcludedFromWindowsMenu = true
    }

    override var canBecomeKey: Bool { interactive }
    override var canBecomeMain: Bool { false }
}
