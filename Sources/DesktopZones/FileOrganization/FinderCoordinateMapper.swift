import Foundation
import CoreGraphics

/// AppKit display frames use a bottom-left origin. Finder's desktop position
/// is assumed to use primary-display top-left logical coordinates; multi-display
/// writes remain opt-in until this assumption is verified on native hardware.
enum FinderCoordinateMapper {
    static func screenRect(_ screen: LayoutTopology.Screen, primary: LayoutTopology.Screen) -> CGRect {
        CGRect(x: screen.x - primary.x, y: primary.y + primary.height - screen.y - screen.height,
            width: screen.width, height: screen.height)
    }

    static func map(zones: [Zone], topology: LayoutTopology) -> [Zone]? {
        guard let primary = topology.screens.first(where: { $0.id == topology.primaryID }),
              Set(topology.screens.map(\.id)).count == topology.screens.count,
              topology.screens.allSatisfy({ $0.x.isFinite && $0.y.isFinite &&
                  $0.width.isFinite && $0.height.isFinite && $0.width > 0 && $0.height > 0 }) else { return nil }
        var result: [Zone] = []
        for zone in zones {
            guard let display = topology.screens.first(where: { $0.id == zone.displayID }) else { return nil }
            let frame = screenRect(display, primary: primary)
            let local = CGRect(x: zone.x, y: zone.y, width: zone.width, height: zone.height)
            let clipped = local.intersection(CGRect(origin: .zero, size: frame.size))
            guard !clipped.isNull, clipped.width >= ZoneLayout.minimumWidth,
                  clipped.height >= ZoneLayout.minimumHeight else { return nil }
            var converted = zone
            converted.x = frame.minX + clipped.minX
            converted.y = frame.minY + clipped.minY
            converted.width = clipped.width
            converted.height = clipped.height
            result.append(converted)
        }
        return result
    }

    static func accepts(position: [Int], topology: LayoutTopology) -> Bool {
        guard position.count == 2, let primary = topology.screens.first(where: { $0.id == topology.primaryID }) else { return false }
        let point = CGPoint(x: position[0], y: position[1])
        return topology.screens.contains { screenRect($0, primary: primary).contains(point) }
    }
}
