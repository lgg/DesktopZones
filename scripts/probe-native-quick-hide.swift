// Read-only diagnostic. Run manually on macOS only after native testing is approved.
// No preference writes, AX prompts, screenshots, file names or Finder relaunches.
import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

@MainActor
func probe() {
    let domain = "com.apple.WindowManager" as CFString
    let key = "StandardHideDesktopIcons" as CFString
    func value(host: CFString) -> String {
        guard let raw = CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, host) else { return "absent" }
        guard CFGetTypeID(raw) == CFBooleanGetTypeID(), let flag = raw as? Bool else { return "unexpected type" }
        return flag ? "true" : "false"
    }
    print("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
    print("WindowManager hide desktop icons, current user / any host: \(value(host: kCFPreferencesAnyHost))")
    print("WindowManager hide desktop icons, current user / current host: \(value(host: kCFPreferencesCurrentHost))")
    print("Displays: \(NSScreen.screens.count)")
    for screen in NSScreen.screens {
        print("  frame=\(screen.frame), scale=\(screen.backingScaleFactor)")
    }
    let finders = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").map(\.processIdentifier))
    let desktopLayer = Int(CGWindowLevelForKey(.desktopIconWindow))
    if let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] {
        let desktop = windows.filter {
            guard let pid = $0[kCGWindowOwnerPID as String] as? NSNumber,
                  let layer = $0[kCGWindowLayer as String] as? NSNumber else { return false }
            return finders.contains(pid.int32Value) && layer.intValue == desktopLayer
        }
        print("Finder desktop-layer windows on screen: \(desktop.count)")
    } else {
        print("Window list unavailable")
    }
    print("Accessibility authorized: \(AXIsProcessTrusted())")
    guard AXIsProcessTrusted(), let point = CGEvent(source: nil)?.location else { return }
    let system = AXUIElementCreateSystemWide()
    _ = AXUIElementSetMessagingTimeout(system, 0.1)
    var hit: AXUIElement?
    guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
          let hit else { print("AX hit unavailable"); return }
    _ = AXUIElementSetMessagingTimeout(hit, 0.1)
    var pid: pid_t = 0
    guard AXUIElementGetPid(hit, &pid) == .success else { print("AX owner unavailable"); return }
    print("AX hit owned by Finder: \(finders.contains(pid))")
    for attribute in [kAXRoleAttribute, kAXSubroleAttribute] {
        var result: CFTypeRef?
        if AXUIElementCopyAttributeValue(hit, attribute as CFString, &result) == .success,
           let role = result as? String { print("  \(attribute): \(role)") }
    }
}

probe()
