// Read-only diagnostic. Run manually on macOS only after native testing is approved.
// No preference writes, AX prompts, screenshots, file names or Finder relaunches.
// With --watch-seconds, perform the System Settings changes manually while
// observing the bounded timeline; never infer actual icon visibility from a layer alone.
import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

private struct Sample: Equatable {
    let finderIDs: Set<pid_t>
    let displayIDs: [CGDirectDisplayID]
    let lines: [String]
}

@MainActor
private func sample(includeAX: Bool) -> Sample {
    let domain = "com.apple.WindowManager" as CFString
    let key = "StandardHideDesktopIcons" as CFString
    func value(_ raw: CFPropertyList?) -> String {
        guard let raw else { return "absent" }
        guard CFGetTypeID(raw) == CFBooleanGetTypeID(), let flag = raw as? Bool else { return "unexpected type" }
        return flag ? "true" : "false"
    }
    var lines = [
        "WindowManager hide desktop icons, current user / any host: \(value(CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)))",
        "WindowManager hide desktop icons, current user / current host: \(value(CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)))",
        "WindowManager hide desktop icons, effective: \(value(CFPreferencesCopyAppValue(key, domain)))"
    ]
    let screens = NSScreen.screens
    let ids = screens.compactMap { screen -> CGDirectDisplayID? in
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        return CGDirectDisplayID(number.uint32Value)
    }
    lines.append("Displays: \(screens.count)")
    for screen in screens {
        lines.append("  frame=\(screen.frame), scale=\(screen.backingScaleFactor)")
    }
    let finders = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")
        .filter { !$0.isTerminated }.map(\.processIdentifier))
    lines.append("Finder running instances: \(finders.count)")
    let desktopLayer = Int(CGWindowLevelForKey(.desktopIconWindow))
    let screenRects = ids.map { CGDisplayBounds($0) }
    if ids.count != screens.count || Set(ids).count != ids.count || ids.isEmpty {
        lines.append("Display identity incomplete; no per-display conclusion")
    } else if let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] {
        let desktop = windows.filter {
            guard let pid = $0[kCGWindowOwnerPID as String] as? NSNumber,
                  let layer = $0[kCGWindowLayer as String] as? NSNumber else { return false }
            return finders.contains(pid.int32Value) && layer.intValue == desktopLayer
        }
        lines.append("Finder desktop-layer windows on screen: \(desktop.count)")
        for (index, rect) in screenRects.enumerated() {
            lines.append("Display \(index + 1) desktop-window order (front to back):")
            for window in windows {
                guard let pid = window[kCGWindowOwnerPID as String] as? NSNumber,
                      let layer = window[kCGWindowLayer as String] as? NSNumber else {
                    lines.append("  window metadata incomplete")
                    continue
                }
                let owner = window[kCGWindowOwnerName as String] as? String
                let role: String
                if finders.contains(pid.int32Value), layer.intValue == desktopLayer { role = "Finder desktop" }
                else if owner == "WindowManager", layer.intValue == desktopLayer { role = "WindowManager desktop candidate" }
                else if owner == "Dock", layer.intValue == 18 { role = "Dock reveal candidate (layer 18; undocumented)" }
                else { continue }
                guard let bounds = window[kCGWindowBounds as String] as? [String: Any],
                      let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                      !frame.isNull, !frame.isInfinite,
                      let alpha = window[kCGWindowAlpha as String] as? NSNumber,
                      alpha.doubleValue.isFinite, (0...1).contains(alpha.doubleValue) else {
                    lines.append("  \(role): evidence incomplete")
                    continue
                }
                guard frame.intersects(rect) else { continue }
                let match = abs(frame.minX - rect.minX) <= 2 && abs(frame.minY - rect.minY) <= 2 &&
                    abs(frame.width - rect.width) <= 2 && abs(frame.height - rect.height) <= 2
                lines.append("  \(role), covers display: \(match), layer: \(layer.intValue), alpha: \(alpha.doubleValue)")
            }
        }
        let currentIDs = NSScreen.screens.compactMap { screen -> CGDirectDisplayID? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return CGDirectDisplayID(number.uint32Value)
        }
        if currentIDs != ids || currentIDs.map({ CGDisplayBounds($0) }) != screenRects {
            lines.append("Display topology changed during sample; discard per-display evidence")
        }
    } else {
        lines.append("Window list unavailable")
    }
    lines.append("Accessibility authorized: \(AXIsProcessTrusted())")
    if includeAX && AXIsProcessTrusted(), let point = CGEvent(source: nil)?.location {
        let system = AXUIElementCreateSystemWide()
        _ = AXUIElementSetMessagingTimeout(system, 0.1)
        var hit: AXUIElement?
        if AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
           let hit {
            _ = AXUIElementSetMessagingTimeout(hit, 0.1)
            var pid: pid_t = 0
            if AXUIElementGetPid(hit, &pid) == .success {
                lines.append("AX hit owned by Finder: \(finders.contains(pid))")
                for attribute in [kAXRoleAttribute, kAXSubroleAttribute] {
                    var result: CFTypeRef?
                    if AXUIElementCopyAttributeValue(hit, attribute as CFString, &result) == .success,
                       let role = result as? String { lines.append("  \(attribute): \(role)") }
                }
                // Read-only capability check, not an assertion that a setter
                // is safe or that it controls the desktop rather than the app.
                if finders.contains(pid) {
                    for attribute in ["AXHidden", "AXMinimized"] {
                        var settable = DarwinBoolean(false)
                        let status = AXUIElementIsAttributeSettable(hit, attribute as CFString, &settable)
                        lines.append("  \(attribute) settable: \(status == .success ? String(settable.boolValue) : "unavailable")")
                    }
                }
            } else { lines.append("AX owner unavailable") }
        } else { lines.append("AX hit unavailable") }
    }
    return Sample(finderIDs: finders, displayIDs: ids, lines: lines)
}

private func emit(_ lines: [String]) {
    FileHandle.standardOutput.write(Data((lines.joined(separator: "\n") + "\n").utf8))
}

@MainActor
private func run() {
    let args = Array(CommandLine.arguments.dropFirst())
    if !args.isEmpty && (args.count != 2 || args[0] != "--watch-seconds" ||
        Int(args[1]).map({ !(1...60).contains($0) }) != false) {
        FileHandle.standardError.write(Data("Usage: swift scripts/probe-native-quick-hide.swift [--watch-seconds 1...60]\n".utf8))
        exit(64)
    }
    emit(["macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)",
        "Read-only evidence; confirm actual icon visibility by observation."])
    guard !args.isEmpty, let seconds = Int(args[1]) else {
        emit(sample(includeAX: true).lines)
        return
    }
    emit(["Timeline: manual toggle/restore in System Settings; bounded to \(seconds) seconds.",
        "Preference reads may be cached; layer changes are independent evidence."])
    let start = ProcessInfo.processInfo.systemUptime
    let deadline = start + Double(seconds)
    let initial = sample(includeAX: false)
    var previous = initial
    var lastOutput = start
    emit(["t=0.000s (baseline)"] + initial.lines)
    while ProcessInfo.processInfo.systemUptime < deadline {
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0 else { break }
        Thread.sleep(forTimeInterval: min(0.25, remaining))
        let current = sample(includeAX: false)
        let now = ProcessInfo.processInfo.systemUptime
        if current != previous || now - lastOutput >= 2 {
            emit([String(format: "t=%.3fs", now - start),
                "Finder identity changed since baseline: \(current.finderIDs != initial.finderIDs)",
                "Display identities changed since baseline: \(current.displayIDs != initial.displayIDs)"] + current.lines)
            lastOutput = now
        }
        previous = current
    }
    let final = sample(includeAX: false)
    emit([String(format: "t=%.3fs (final)", ProcessInfo.processInfo.systemUptime - start),
        "Finder identity changed since baseline: \(final.finderIDs != initial.finderIDs)",
        "Display identities changed since baseline: \(final.displayIDs != initial.displayIDs)"] + final.lines)
}

run()
