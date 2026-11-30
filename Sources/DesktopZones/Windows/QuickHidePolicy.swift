import Foundation

enum QuickHidePolicy {
    // The AX desktop role/subrole is required: generic Finder windows and
    // unidentified backgrounds must not trigger the gesture.
    static func acceptsDesktopHit(role: String, hasDesktopAncestor: Bool) -> Bool {
        if role == "AXDesktop" { return true }
        return hasDesktopAncestor && ["AXLayoutArea", "AXScrollArea", "AXGroup"].contains(role)
    }

    static func acceptsClick(count: Int, modified: Bool) -> Bool {
        count == 2 && !modified
    }
}
