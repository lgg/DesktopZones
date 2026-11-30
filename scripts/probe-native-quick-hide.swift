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
    print("Finder running instances: \(finders.count)")
    // Finder windows may remain present while WindowManager covers them.
    // Report ordered system desktop-layer windows, not only their count.
    // No names/titles/IDs belonging to other applications are printed.
    let desktopLayer = Int(CGWindowLevelForKey(.desktopIconWindow))
    if let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] {
        let desktop = windows.filter {
            guard let pid = $0[kCGWindowOwnerPID as String] as? NSNumber,
                  let layer = $0[kCGWindowLayer as String] as? NSNumber else { return false }
            return finders.contains(pid.int32Value) && layer.intValue == desktopLayer
        }
        print("Finder desktop-layer windows on screen: \(desktop.count)")
        let screenRects: [CGRect] = NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return CGDisplayBounds(CGDirectDisplayID(number.uint32Value))
        }
        for (index, rect) in screenRects.enumerated() {
            print("Display \(index + 1) desktop-window order (front to back):")
            for window in windows {
                guard let owner = window[kCGWindowOwnerName as String] as? String,
                      let pid = window[kCGWindowOwnerPID as String] as? NSNumber,
                      let layer = window[kCGWindowLayer as String] as? NSNumber,
                      let bounds = window[kCGWindowBounds as String] as? [String: Any],
                      let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                      frame.intersects(rect) else { continue }
                let match = abs(frame.minX - rect.minX) <= 2 && abs(frame.minY - rect.minY) <= 2 &&
                    abs(frame.width - rect.width) <= 2 && abs(frame.height - rect.height) <= 2
                let role: String
                if finders.contains(pid.int32Value), layer.intValue == desktopLayer { role = "Finder desktop" }
                else if owner == "WindowManager", layer.intValue == desktopLayer { role = "WindowManager desktop candidate" }
                else if owner == "Dock", layer.intValue == 18, match { role = "Dock reveal candidate (layer 18; undocumented)" }
                else { continue }
                print("  \(role), covers display: \(match), layer: \(layer.intValue)")
            }
        }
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
