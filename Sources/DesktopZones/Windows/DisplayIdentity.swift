import AppKit
import CoreGraphics

@MainActor
enum DisplayIdentity {
    static func id(for screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        let displayID = CGDirectDisplayID(number.uint32Value)
        if let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() {
            return CFUUIDCreateString(nil, uuid) as String
        }
        // Never persist a transient screen index as identity.
        return nil
    }

    static var primary: NSScreen? {
        NSScreen.screens.first
    }

    static func refresh(_ store: LayoutStore) {
        guard let primary, let primaryID = id(for: primary) else { return }
        var sizes: [String: CGSize] = [:]
        for screen in NSScreen.screens {
            if let key = id(for: screen) { sizes[key] = screen.frame.size }
        }
        store.updateDisplays(sizes, primary: primaryID)
    }

    static var pointerScreen: NSScreen? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(point) } ?? primary
    }
}
