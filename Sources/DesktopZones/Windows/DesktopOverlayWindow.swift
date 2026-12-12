import AppKit

final class DesktopOverlayWindow: NSWindow {
    private let interactive: Bool
    private let keyable: Bool

    init(frame: NSRect, level: NSWindow.Level, interactive: Bool, keyable: Bool? = nil) {
        self.interactive = interactive
        self.keyable = keyable ?? interactive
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

    /// Permanently discard an owned presentation; hiding for later reuse
    /// still uses orderOut alone.
    func retire() {
        orderOut(nil)
        close()
    }

    override var canBecomeKey: Bool { keyable }
    override var canBecomeMain: Bool { false }
}
