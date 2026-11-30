import AppKit
import ApplicationServices

@MainActor
enum FinderDesktopHit {
    struct Result {
        let role: String
        let subrole: String?
        let desktopAncestor: Bool
        var isEmptyDesktop: Bool {
            QuickHidePolicy.acceptsDesktopHit(role: role, hasDesktopAncestor: desktopAncestor, subrole: subrole)
        }
        var isDesktopIcon: Bool {
            desktopAncestor && ["AXImage", "AXCell", "AXRow", "AXIcon"].contains(role)
        }
    }

    static func at(_ point: CGPoint) -> Result? {
        guard AXIsProcessTrusted(), point.x.isFinite, point.y.isFinite else { return nil }
        let system = AXUIElementCreateSystemWide()
        // Avoid indefinitely waiting for an unresponsive accessibility server.
        _ = AXUIElementSetMessagingTimeout(system, 0.25)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              let hit else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success,
              NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.finder",
              let role = attribute(hit, kAXRoleAttribute as CFString) as? String else { return nil }
        let subrole = attribute(hit, kAXSubroleAttribute as CFString) as? String
        var ancestor: AXUIElement? = hit
        var desktop = false
        for _ in 0..<12 {
            guard let element = ancestor else { break }
            let role = attribute(element, kAXRoleAttribute as CFString) as? String
            let subrole = attribute(element, kAXSubroleAttribute as CFString) as? String
            if role == "AXDesktop" || subrole == "AXDesktop" { desktop = true; break }
            guard let parent = attribute(element, kAXParentAttribute as CFString),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            ancestor = (parent as! AXUIElement)
        }
        return Result(role: role, subrole: subrole, desktopAncestor: desktop)
    }

    private static func attribute(_ element: AXUIElement, _ name: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name, &value) == .success else { return nil }
        return value
    }
}
