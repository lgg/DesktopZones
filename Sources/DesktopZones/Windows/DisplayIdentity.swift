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
        guard let topology else { return }
        apply(topology, to: store)
    }

    static func apply(_ topology: LayoutTopology, to store: LayoutStore) {
        guard topology.isValid else { return }
        let sizes = Dictionary(uniqueKeysWithValues: topology.screens.map { ($0.id, CGSize(width: $0.width, height: $0.height)) })
        store.updateDisplays(sizes, primary: topology.primaryID)
    }

    struct Snapshot {
        let topology: LayoutTopology
        let screens: [NSScreen]
    }

    static var topology: LayoutTopology? { capture()?.topology }

    static func capture() -> Snapshot? {
        // Derive the primary and every frame from the same screen snapshot.
        // Mixing separate NSScreen.screens reads can pair a previous primary
        // with a new arrangement when a display is connected or removed.
        let snapshot = NSScreen.screens
        let screens = snapshot.compactMap { screen -> LayoutTopology.Screen? in
            guard let key = id(for: screen) else { return nil }
            let frame = screen.frame
            return LayoutTopology.Screen(id: key, x: frame.minX, y: frame.minY,
                width: frame.width, height: frame.height, scale: screen.backingScaleFactor)
        }
        guard screens.count == snapshot.count, let primaryID = screens.first?.id,
              Set(screens.map(\.id)).count == screens.count else { return nil }
        let result = LayoutTopology(primaryID: primaryID, screens: screens)
        return result.isValid ? Snapshot(topology: result, screens: snapshot) : nil
    }

    static var pointerScreen: NSScreen? {
        let point = NSEvent.mouseLocation
        let screens = NSScreen.screens
        return screens.first { $0.frame.contains(point) } ?? screens.first
    }
}
