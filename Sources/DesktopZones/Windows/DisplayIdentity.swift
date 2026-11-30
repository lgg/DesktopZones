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

    static var topology: LayoutTopology? {
        guard let primary, let primaryID = id(for: primary) else { return nil }
        let screens = NSScreen.screens.compactMap { screen -> LayoutTopology.Screen? in
            guard let key = id(for: screen) else { return nil }
            let frame = screen.frame
            return LayoutTopology.Screen(id: key, x: frame.minX, y: frame.minY,
                width: frame.width, height: frame.height, scale: screen.backingScaleFactor)
        }
        guard screens.count == NSScreen.screens.count, Set(screens.map(\.id)).count == screens.count else { return nil }
        return LayoutTopology(primaryID: primaryID, screens: screens)
    }

    static var pointerScreen: NSScreen? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(point) } ?? primary
    }
}
