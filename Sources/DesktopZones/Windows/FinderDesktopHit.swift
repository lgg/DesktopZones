import AppKit
import ApplicationServices
import CoreGraphics

@MainActor
enum FinderDesktopHit {
    struct Result {
        let role: String
        let subrole: String?
        let desktopAncestor: Bool
        let ordinaryWindowAncestor: Bool
        let verifiedDesktopLayer: Bool
        var isEmptyDesktop: Bool {
            !ordinaryWindowAncestor && (QuickHidePolicy.acceptsDesktopHit(role: role, hasDesktopAncestor: desktopAncestor, subrole: subrole) ||
            QuickHidePolicy.acceptsDesktopLayerFallback(role: role, hasOrdinaryWindowAncestor: ordinaryWindowAncestor,
                verifiedFinderDesktopLayer: verifiedDesktopLayer))
        }
        var isDesktopIcon: Bool {
            !ordinaryWindowAncestor && (desktopAncestor || verifiedDesktopLayer) &&
            ["AXImage", "AXCell", "AXRow", "AXIcon"].contains(role)
        }
    }

    static func at(_ point: CGPoint) -> Result? {
        guard AXIsProcessTrusted(), point.x.isFinite, point.y.isFinite else { return nil }
        let system = AXUIElementCreateSystemWide()
        // Avoid indefinitely waiting for an unresponsive accessibility server.
        _ = AXUIElementSetMessagingTimeout(system, 0.08)
        let deadline = ProcessInfo.processInfo.systemUptime + 0.20
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              let hit else { return nil }
        guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
        _ = AXUIElementSetMessagingTimeout(hit, 0.08)
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success,
              NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.finder",
              let role = attribute(hit, kAXRoleAttribute as CFString) as? String else { return nil }
        let subrole = attribute(hit, kAXSubroleAttribute as CFString) as? String
        var ancestor: AXUIElement? = hit
        var desktop = false
        var ordinaryWindow = false
        for _ in 0..<12 {
            guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
            guard let element = ancestor else { break }
            _ = AXUIElementSetMessagingTimeout(element, 0.08)
            // Reuse the initial role query for the hit itself.
            let elementRole = CFEqual(element, hit) ? role : attribute(element, kAXRoleAttribute as CFString) as? String
            let elementSubrole = CFEqual(element, hit) ? subrole : attribute(element, kAXSubroleAttribute as CFString) as? String
            let role = elementRole
            let subrole = elementSubrole
            if role == "AXDesktop" || subrole == "AXDesktop" { desktop = true; break }
            if role == "AXWindow" || role == "AXDialog" || role == "AXSheet" {
                // Unknown Finder windows require the independent exact desktop
                // layer check; standard windows, dialogs and sheets never qualify.
                if role != "AXWindow" || subrole == "AXStandardWindow" || subrole == "AXDialog" {
                    ordinaryWindow = true
                }
                break
            }
            guard let parent = attribute(element, kAXParentAttribute as CFString),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            ancestor = (parent as! AXUIElement)
        }
        guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
        return Result(role: role, subrole: subrole, desktopAncestor: desktop,
            ordinaryWindowAncestor: ordinaryWindow,
            verifiedDesktopLayer: !desktop && !ordinaryWindow && confirmsDesktopLayer(point: point, finderPID: pid))
    }

    /// Conservative fallback for versions exposing the desktop as a layout area
    /// without AXDesktop. Accept only the frontmost visible window at the point,
    /// owned by Finder and at the exact public desktop-icon layer.
    private static func confirmsDesktopLayer(point: CGPoint, finderPID: pid_t) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else { return false }
        let desktopLayer = Int(CGWindowLevelForKey(.desktopIconWindow))
        for window in windows {
            guard let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  !rect.isNull, !rect.isInfinite else { return false }
            guard rect.contains(point) else { continue }
            guard let alpha = window[kCGWindowAlpha as String] as? NSNumber,
                  alpha.doubleValue.isFinite else { return false }
            if alpha.doubleValue <= 0 { continue }
            guard let owner = window[kCGWindowOwnerPID as String] as? NSNumber,
                  let layer = window[kCGWindowLayer as String] as? NSNumber else { return false }
            return owner.int32Value == finderPID && layer.intValue == desktopLayer
        }
        return false
    }

    private static func attribute(_ element: AXUIElement, _ name: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name, &value) == .success else { return nil }
        return value
    }
}
