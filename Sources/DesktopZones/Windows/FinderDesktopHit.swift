import AppKit
import ApplicationServices
import CoreGraphics
import Dispatch

@MainActor
enum FinderDesktopHit {
    struct Result: Sendable {
        let finderPID: pid_t
        let role: String
        let subrole: String?
        let desktopAncestor: Bool
        let ordinaryWindowAncestor: Bool
        let verifiedDesktopLayer: Bool
        let hasIconAncestor: Bool
        let iconTitle: String?
        var isEmptyDesktop: Bool {
            !ordinaryWindowAncestor && (QuickHidePolicy.acceptsDesktopHit(role: role, hasDesktopAncestor: desktopAncestor,
                subrole: subrole, hasIconAncestor: hasIconAncestor) ||
            QuickHidePolicy.acceptsDesktopLayerFallback(role: role, hasOrdinaryWindowAncestor: ordinaryWindowAncestor,
                verifiedFinderDesktopLayer: verifiedDesktopLayer, hasIconAncestor: hasIconAncestor, subrole: subrole))
        }
        var isDesktopIcon: Bool {
            !ordinaryWindowAncestor && (desktopAncestor || verifiedDesktopLayer) &&
            (["AXImage", "AXCell", "AXRow", "AXIcon"].contains(role) ||
                (role == "AXStaticText" && hasIconAncestor))
        }
    }

    private nonisolated static let queue = DispatchQueue(label: "com.steven.DesktopZones.ax-hit", qos: .userInitiated)
    private static var inFlight = 0

    static func at(_ point: CGPoint, includeIconTitle: Bool = false,
                   eventTimestamp: TimeInterval? = nil) async -> Result? {
        guard inFlight < 2, AXIsProcessTrusted(), point.x.isFinite, point.y.isFinite,
              let expectedPID = try? FinderMembershipService.runningFinderPID() else { return nil }
        let deadline = min(ProcessInfo.processInfo.systemUptime + 0.20,
            eventTimestamp.map { $0 + 0.5 } ?? .infinity)
        guard deadline > ProcessInfo.processInfo.systemUptime else { return nil }
        inFlight += 1
        defer { inFlight -= 1 }
        let result: Result? = await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: Self.inspect(point, expectedPID: expectedPID,
                    includeIconTitle: includeIconTitle, deadline: deadline))
            }
        }
        guard !Task.isCancelled, AXIsProcessTrusted(),
              ProcessInfo.processInfo.systemUptime < deadline,
              (try? FinderMembershipService.runningFinderPID()) == expectedPID else { return nil }
        return result
    }

    private nonisolated static func inspect(_ point: CGPoint, expectedPID: pid_t,
                                           includeIconTitle: Bool, deadline: TimeInterval) -> Result? {
        guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
        let system = AXUIElementCreateSystemWide()
        guard configureTimeout(system, deadline: deadline) else { return nil }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              let hit else { return nil }
        guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
        guard configureTimeout(hit, deadline: deadline) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success,
              pid == expectedPID,
              let hitRole = attribute(hit, kAXRoleAttribute as CFString, deadline: deadline) as? String else { return nil }
        let hitSubrole = attribute(hit, kAXSubroleAttribute as CFString, deadline: deadline) as? String
        var ancestor: AXUIElement? = hit
        var desktop = false
        var ordinaryWindow = false
        var reachedBoundary = false
        var iconElement: AXUIElement?
        var visited: [AXUIElement] = []
        for _ in 0..<12 {
            guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
            guard let element = ancestor else { break }
            // Reject multi-element cycles, not only direct self-parenting.
            guard !visited.contains(where: { CFEqual($0, element) }) else { return nil }
            visited.append(element)
            guard configureTimeout(element, deadline: deadline) else { return nil }
            // Reuse the initial role query for the hit itself.
            var ancestorPID: pid_t = 0
            guard AXUIElementGetPid(element, &ancestorPID) == .success, ancestorPID == pid else { return nil }
            let role = CFEqual(element, hit) ? hitRole : attribute(element, kAXRoleAttribute as CFString, deadline: deadline) as? String
            let subrole = CFEqual(element, hit) ? hitSubrole : attribute(element, kAXSubroleAttribute as CFString, deadline: deadline) as? String
            guard let role else { return nil }
            if iconElement == nil && ["AXImage", "AXCell", "AXRow", "AXIcon"].contains(role) {
                iconElement = element
            }
            switch QuickHidePolicy.ancestryBoundary(role: role, subrole: subrole) {
            case .desktop:
                desktop = true
                reachedBoundary = true
            case .ordinaryWindow:
                ordinaryWindow = true
                reachedBoundary = true
            case .requiresLayerEvidence:
                reachedBoundary = true
            case .continueTraversal:
                break
            }
            if reachedBoundary { break }
            // A failed parent lookup can conceal an icon or ordinary window
            // ancestor. Never substitute window-layer evidence for a failed
            // or truncated ancestry walk.
            guard let parent = attribute(element, kAXParentAttribute as CFString, deadline: deadline),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
            let parentElement = parent as! AXUIElement
            guard !CFEqual(parentElement, element) else { return nil }
            ancestor = parentElement
        }
        guard reachedBoundary, ProcessInfo.processInfo.systemUptime < deadline else { return nil }
        let verifiedLayer = !desktop && !ordinaryWindow && confirmsDesktopLayer(point: point, finderPID: pid)
        var title: String?
        // Read a label only for drag provenance, never for Quick Hide. Do
        // not extend the AX deadline or log the returned text.
        if includeIconTitle, !ordinaryWindow, desktop || verifiedLayer,
           let iconElement, deadline - ProcessInfo.processInfo.systemUptime >= 0.08 {
            let raw = hitRole == "AXStaticText" ? attribute(hit, kAXValueAttribute as CFString, deadline: deadline) :
                attribute(iconElement, kAXTitleAttribute as CFString, deadline: deadline)
            if let text = raw as? String, !text.isEmpty, text.utf8.count <= 1024 { title = text }
        }
        guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
        return Result(finderPID: pid, role: hitRole, subrole: hitSubrole, desktopAncestor: desktop,
            ordinaryWindowAncestor: ordinaryWindow, verifiedDesktopLayer: verifiedLayer,
            hasIconAncestor: iconElement != nil, iconTitle: title)
    }

    /// Conservative fallback for versions exposing the desktop as a layout area
    /// without AXDesktop. Accept only the frontmost visible window at the point,
    /// owned by Finder and at the exact public desktop-icon layer.
    private nonisolated static func confirmsDesktopLayer(point: CGPoint, finderPID: pid_t) -> Bool {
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

    private nonisolated static func configureTimeout(_ element: AXUIElement, deadline: TimeInterval) -> Bool {
        guard let timeout = QuickHidePolicy.remainingAXTimeout(deadline: deadline,
            now: ProcessInfo.processInfo.systemUptime) else { return false }
        return AXUIElementSetMessagingTimeout(element, timeout) == .success
    }

    private nonisolated static func attribute(_ element: AXUIElement, _ name: CFString,
                                  deadline: TimeInterval) -> CFTypeRef? {
        guard configureTimeout(element, deadline: deadline) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name, &value) == .success,
              ProcessInfo.processInfo.systemUptime < deadline else { return nil }
        return value
    }
}
