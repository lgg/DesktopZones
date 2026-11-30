import CoreGraphics
import Foundation

enum ZoneLayout {
    static let minimumWidth: CGFloat = 160
    static let minimumHeight: CGFloat = 120
    static let minimumVisible: CGFloat = 40
    static let edgeInset: CGFloat = 20
    static let cascadeOffset: CGFloat = 24

    static let defaultZoneSize = CGSize(width: 360, height: 420)
    static let newZoneSize = CGSize(width: 320, height: 360)
    static let defaultBorderRadius: CGFloat = 32
    static let defaultOpacity = 0.16

    static func defaultZones(in viewport: CGSize) -> [Zone] {
        let zone = Zone(
            id: "zone-1",
            x: max(edgeInset, viewport.width - defaultZoneSize.width - edgeInset),
            y: 210,
            width: defaultZoneSize.width,
            height: defaultZoneSize.height,
            borderRadius: defaultBorderRadius,
            opacity: defaultOpacity
        )
        return [clamp(zone, to: viewport)]
    }

    static func newZone(existing: [Zone], in viewport: CGSize, offsetIndex: Int) -> (Zone, Int) {
        let centeredX = max(edgeInset, (viewport.width - newZoneSize.width) / 2)
        let centeredY = max(edgeInset, (viewport.height - newZoneSize.height) / 2)
        var offset = CGFloat(offsetIndex) * cascadeOffset

        if centeredX + offset + newZoneSize.width > viewport.width - edgeInset
            || centeredY + offset + newZoneSize.height > viewport.height - edgeInset {
            offset = 0
        }

        let zone = Zone(
            id: uniqueID(existing: existing),
            x: centeredX + offset,
            y: centeredY + offset,
            width: newZoneSize.width,
            height: newZoneSize.height,
            borderRadius: defaultBorderRadius,
            opacity: defaultOpacity
        )
        return (clamp(zone, to: viewport), offset == 0 ? 1 : offsetIndex + 1)
    }

    static func clamp(_ zone: Zone, to viewport: CGSize) -> Zone {
        var result = zone
        result.width = bounded(
            zone.width,
            minimum: minimumWidth,
            maximum: max(minimumWidth, viewport.width)
        )
        result.height = bounded(
            zone.height,
            minimum: minimumHeight,
            maximum: max(minimumHeight, viewport.height)
        )
        result = move(result, toX: zone.x, y: zone.y, in: viewport)
        // Clamping a position must not implicitly resize a partially visible zone.
        // Otherwise each successive drag update or render shrinks it at the right/bottom edge.
        result.borderRadius = min(max(0, result.borderRadius), min(result.width, result.height) / 2)
        result.opacity = min(max(result.opacity, 0), 1)
        return result
    }

    static func move(_ zone: Zone, toX x: CGFloat, y: CGFloat, in viewport: CGSize) -> Zone {
        var result = zone
        result.x = bounded(
            x,
            minimum: minimumVisible - zone.width,
            maximum: viewport.width - minimumVisible
        )
        result.y = bounded(
            y,
            minimum: 0,
            maximum: viewport.height - minimumVisible
        )
        return result
    }

    static func resize(_ zone: Zone, width: CGFloat, height: CGFloat, in viewport: CGSize) -> Zone {
        var result = zone
        result.width = bounded(
            width,
            minimum: minimumWidth,
            maximum: max(minimumWidth, min(viewport.width, viewport.width - zone.x))
        )
        result.height = bounded(
            height,
            minimum: minimumHeight,
            maximum: max(minimumHeight, viewport.height - zone.y)
        )
        // Resizing a zone with a negative origin must not make it entirely
        // inaccessible. Clamp the radius to the new dimensions as well.
        result = move(result, toX: result.x, y: result.y, in: viewport)
        result.borderRadius = min(max(0, result.borderRadius), min(result.width, result.height) / 2)
        return result
    }

    /// Place small optional drop strips in unoccupied panel geometry, never
    /// using the previous frame of a window as a placement input.
    static func lockedDropRects(zones: [Zone], viewport: CGSize, limit: Int = 64) -> [String: CGRect] {
        guard LayoutValidation.valid(zones), viewport.width.isFinite, viewport.height.isFinite,
              viewport.width > 0, viewport.height > 0, limit > 0 else { return [:] }
        let bounds = CGRect(origin: .zero, size: viewport)
        let occupied = zones.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        var result: [String: CGRect] = [:]
        for zone in zones.sorted(by: { $0.id < $1.id }) where zone.collapsed != true {
            guard result.count < limit, zone.width >= 100, zone.y >= 28 else { continue }
            let candidate = CGRect(x: zone.x, y: zone.y - 26, width: min(zone.width, 160), height: 24)
            guard bounds.contains(candidate), !occupied.contains(where: { $0.intersects(candidate) }),
                  !result.values.contains(where: { $0.intersects(candidate) }) else { continue }
            result[zone.id] = candidate
        }
        return result
    }

    private static func uniqueID(existing: [Zone]) -> String {
        let existingIDs = Set(existing.map(\.id))
        var id: String
        repeat {
            id = "zone-\(UUID().uuidString.lowercased())"
        } while existingIDs.contains(id)
        return id
    }

    private static func bounded(_ value: CGFloat, minimum: CGFloat, maximum: CGFloat) -> CGFloat {
        guard value.isFinite, minimum.isFinite, maximum.isFinite else { return 0 }
        return min(max(value, minimum), max(minimum, maximum))
    }
}
