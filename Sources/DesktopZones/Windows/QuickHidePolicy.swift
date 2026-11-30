import Foundation
import CoreGraphics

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

    static func rasterCost(width: Double, height: Double, budget: Int) -> Int? {
        guard width.isFinite, height.isFinite, width > 0, height > 0, budget > 0,
              width <= 16_384, height <= 16_384 else { return nil }
        let pixels = ceil(width) * ceil(height)
        guard pixels <= Double(budget) else { return nil }
        return Int(pixels)
    }

    static func acceptsClick(count: Int, modified: Bool) -> Bool {
        count == 2 && !modified
    }
}

/// Both clicks must be eligible, start and finish near the same point, and
/// contain no drag. The system click count supplies the user's timing preference.
struct DesktopDoubleClickState {
    private var first: (point: CGPoint, timestamp: TimeInterval)?
    private var press: (count: Int, point: CGPoint, timestamp: TimeInterval, maximumInterval: TimeInterval)?
    var hasPendingPress: Bool { press != nil }

    mutating func reset() { first = nil; press = nil }

    mutating func down(count: Int, point: CGPoint, eligible: Bool,
                       timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime,
                       maximumInterval: TimeInterval = 1) {
        guard eligible, point.x.isFinite, point.y.isFinite, timestamp.isFinite,
              maximumInterval.isFinite, maximumInterval > 0 else { reset(); return }
        if count == 1 {
            reset()
            press = (count, point, timestamp, maximumInterval)
        } else if count == 2, let first, near(first.point, point),
                  timestamp >= first.timestamp, timestamp - first.timestamp <= maximumInterval {
            press = (count, point, timestamp, maximumInterval)
        } else { reset() }
    }

    mutating func up(count: Int, point: CGPoint, eligible: Bool,
                     timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard eligible, timestamp.isFinite, let press, press.count == count, near(press.point, point),
              timestamp >= press.timestamp, timestamp - press.timestamp <= press.maximumInterval else { reset(); return false }
        self.press = nil
        if count == 1 { first = (point, timestamp); return false }
        reset()
        return count == 2
    }

    private func near(_ a: CGPoint, _ b: CGPoint) -> Bool {
        hypot(a.x - b.x, a.y - b.y) <= 8
    }
}
