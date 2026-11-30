import Foundation

enum QuickHidePolicy {
    // The AX desktop role/subrole is required: generic Finder windows and
    // unidentified backgrounds must not trigger the gesture.
    static func acceptsDesktopHit(role: String, hasDesktopAncestor: Bool, subrole: String? = nil) -> Bool {
        if role == "AXDesktop" || (role == "AXWindow" && subrole == "AXDesktop") { return true }
        return hasDesktopAncestor && ["AXLayoutArea", "AXScrollArea"].contains(role)
    }

    static func acceptsDesktopLayerFallback(role: String, hasOrdinaryWindowAncestor: Bool,
                                            verifiedFinderDesktopLayer: Bool) -> Bool {
        verifiedFinderDesktopLayer && !hasOrdinaryWindowAncestor &&
        ["AXLayoutArea", "AXScrollArea"].contains(role)
    }

    static func snapshotScale(totalPixels: Double, budget: Double = 32_000_000) -> Double? {
        guard totalPixels.isFinite, budget.isFinite, totalPixels > 0, budget > 0 else { return nil }
        return min(1, sqrt(budget / totalPixels))
    }

    static func acceptsClick(count: Int, modified: Bool) -> Bool {
        count == 2 && !modified
    }
}
