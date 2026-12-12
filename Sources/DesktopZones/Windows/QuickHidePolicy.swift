import Foundation
import CoreGraphics

enum QuickHidePolicy {
    enum AncestryBoundary: Equatable {
        case desktop, ordinaryWindow, requiresLayerEvidence, continueTraversal
    }

    /// An AX query error or exhausted traversal is not a boundary. Only an
    /// explicitly observed application or window can terminate a fallback.
    static func ancestryBoundary(role: String, subrole: String?) -> AncestryBoundary {
        if role == "AXDesktop" || (role == "AXWindow" && subrole == "AXDesktop") {
            return .desktop
        }
        if role == "AXDialog" || role == "AXSheet" { return .ordinaryWindow }
        if role == "AXWindow" {
            return subrole == nil || subrole == "AXUnknown" ? .requiresLayerEvidence : .ordinaryWindow
        }
        if role == "AXApplication" { return .requiresLayerEvidence }
        return .continueTraversal
    }

    // The AX desktop role/subrole is required: generic Finder windows and
    // unidentified backgrounds must not trigger the gesture.
    static func acceptsDesktopHit(role: String, hasDesktopAncestor: Bool, subrole: String? = nil,
                                  hasIconAncestor: Bool = false) -> Bool {
        guard !hasIconAncestor else { return false }
        if role == "AXDesktop" || (role == "AXWindow" && subrole == "AXDesktop") { return true }
        return hasDesktopAncestor && ["AXLayoutArea", "AXScrollArea"].contains(role)
    }

    static func acceptsDesktopLayerFallback(role: String, hasOrdinaryWindowAncestor: Bool,
                                            verifiedFinderDesktopLayer: Bool,
                                            hasIconAncestor: Bool = false,
                                            subrole: String? = nil) -> Bool {
        guard verifiedFinderDesktopLayer, !hasOrdinaryWindowAncestor, !hasIconAncestor else { return false }
        if role == "AXWindow" {
            return ancestryBoundary(role: role, subrole: subrole) == .requiresLayerEvidence
        }
        return ["AXLayoutArea", "AXScrollArea"].contains(role)
    }

    /// The global monitor is asynchronous: the live mask may already reflect
    /// the next left-button transition. Track the delivered event sequence,
    /// but reject any currently held non-left buttons and non-left events.
    static func acceptsGlobalLeftEvent(buttonNumber: Int, liveButtons: Int, modified: Bool) -> Bool {
        buttonNumber == 0 && !modified && (liveButtons & ~1) == 0
    }

    // AppKit may deliver the first release after the next left press. The
    // final restore still requires all buttons released at delivery time.
    static func acceptsCoverRelease(count: Int, buttonNumber: Int, liveButtons: Int, modified: Bool) -> Bool {
        guard acceptsGlobalLeftEvent(buttonNumber: buttonNumber, liveButtons: liveButtons, modified: modified) else { return false }
        return count == 1 || (count == 2 && liveButtons == 0)
    }

    /// Downsampling wallpaper does not downsample the native window surface.
    /// Apply the full-resolution surface budget independently of the raster.
    static func admitsCoverSurfaces(_ sizes: [CGSize]) -> Bool {
        guard !sizes.isEmpty, sizes.count <= 32 else { return false }
        var budget = OverlayWindowBudget()
        return sizes.allSatisfy { budget.reserve(size: $0, scale: 1) }
    }

    static func snapshotScale(totalPixels: Double, budget: Double = 32_000_000) -> Double? {
        guard totalPixels.isFinite, budget.isFinite, totalPixels > 0, budget > 0 else { return nil }
        return min(1, sqrt(budget / totalPixels))
    }

    /// Exact raster allocation bounds after rounding. Both aggregate area
    /// and each bitmap dimension are constrained on mixed-scale displays.
    static func snapshotScale(sizes: [CGSize], budget: Int = 32_000_000) -> Double? {
        guard !sizes.isEmpty, sizes.count <= 32, budget > 0,
              sizes.allSatisfy({ $0.width.isFinite && $0.height.isFinite && $0.width > 0 && $0.height > 0 }) else { return nil }
        func fits(_ scale: Double) -> Bool {
            var remaining = budget
            for size in sizes {
                let width = (Double(size.width) * scale).rounded()
                let height = (Double(size.height) * scale).rounded()
                guard let cost = rasterCost(width: width, height: height, budget: remaining) else { return false }
                remaining -= cost
            }
            return true
        }
        // Display dimensions are normally hundreds of points or more. At
        // the lower scale limit, a zero-sized rounded raster is unsupported.
        guard fits(0.05) else { return nil }
        if fits(1) { return 1 }
        var lower = 0.05
        var upper = 1.0
        for _ in 0..<32 {
            let middle = (lower + upper) / 2
            if fits(middle) { lower = middle } else { upper = middle }
        }
        return lower
    }

    static func remainingAXTimeout(deadline: TimeInterval, now: TimeInterval,
                                   maximum: TimeInterval = 0.08) -> Float? {
        guard deadline.isFinite, now.isFinite, maximum.isFinite, maximum > 0,
              deadline > now else { return nil }
        let timeout = Float(min(maximum, deadline - now))
        return timeout.isFinite && timeout > 0 ? timeout : nil
    }

    static func eventIsFresh(timestamp: TimeInterval, now: TimeInterval, maximumAge: TimeInterval = 0.5) -> Bool {
        timestamp.isFinite && now.isFinite && maximumAge.isFinite && maximumAge >= 0 &&
            now >= timestamp && now - timestamp <= maximumAge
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
        } else if count == 2, press == nil, let first, near(first.point, point),
                  timestamp >= first.timestamp, timestamp - first.timestamp <= maximumInterval {
            press = (count, point, timestamp, maximumInterval)
        } else { reset() }
    }

    mutating func up(count: Int, point: CGPoint, eligible: Bool,
                     timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard eligible, timestamp.isFinite, let press, press.count == count, near(press.point, point),
              timestamp >= press.timestamp, timestamp - press.timestamp <= press.maximumInterval else { reset(); return false }
        self.press = nil
        // Measure the interval between presses; a long first hold cannot extend it.
        if count == 1 { first = (press.point, press.timestamp); return false }
        reset()
        return count == 2
    }

    private func near(_ a: CGPoint, _ b: CGPoint) -> Bool {
        hypot(a.x - b.x, a.y - b.y) <= 8
    }
}


// A conservative admission estimate, not a measurement of WindowServer RSS.
// Count buffered window surfaces, including retained editors and shadow insets.
struct OverlayWindowBudget {
    private(set) var remainingPixels = 128_000_000
    private(set) var remainingWindows = 256

    mutating func reserve(size: CGSize, scale: CGFloat) -> Bool {
        guard scale.isFinite, scale > 0, remainingWindows > 0,
              let cost = QuickHidePolicy.rasterCost(width: Double(size.width * scale),
                  height: Double(size.height * scale), budget: remainingPixels) else { return false }
        remainingPixels -= cost
        remainingWindows -= 1
        return true
    }
}
