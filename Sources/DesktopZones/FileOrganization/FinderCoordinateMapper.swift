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

    // All coordinate entry points must reject an ambiguous desktop, including
    // callers validating a single anchor or footprint without mapping zones.
    private static func unambiguousFrames(_ topology: LayoutTopology) -> [String: CGRect]? {
        guard topology.isValid,
              let primary = topology.screens.first(where: { $0.id == topology.primaryID }) else { return nil }
        let frames = topology.screens.map { screenRect($0, primary: primary) }
        for (index, frame) in frames.enumerated() {
            guard !frames.dropFirst(index + 1).contains(where: { other in
                let intersection = frame.intersection(other)
                return !intersection.isNull && intersection.width > 0 && intersection.height > 0
            }) else { return nil }
        }
        return Dictionary(uniqueKeysWithValues: zip(topology.screens.map(\.id), frames))
    }

    static func map(zones: [Zone], topology: LayoutTopology) -> [Zone]? {
        guard LayoutValidation.valid(zones), let frames = unambiguousFrames(topology) else { return nil }
        var result: [Zone] = []
        for zone in zones {
            guard let displayID = zone.displayID, let frame = frames[displayID] else { return nil }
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

    static func containsFootprint(position: [Int], metrics: FinderIconMetrics, topology: LayoutTopology) -> Bool {
        guard let footprint = metrics.estimatedFootprint(at: position),
              let frames = unambiguousFrames(topology) else { return false }
        return frames.values.contains { $0.contains(footprint) }
    }

    static func accepts(position: [Int], topology: LayoutTopology) -> Bool {
        guard position.count == 2, let frames = unambiguousFrames(topology) else { return false }
        let point = CGPoint(x: position[0], y: position[1])
        return frames.values.contains { $0.contains(point) }
    }
}
