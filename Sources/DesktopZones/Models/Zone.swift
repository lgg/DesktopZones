import CoreGraphics
import Foundation

struct Zone: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat
    var borderRadius: CGFloat
    // Retained for layout v1 compatibility. Native rendering now uses the
    // global GlassStyle so every Zone has one consistent visual language.
    var opacity: Double
    // Optional for compatibility with existing v1 documents; nil is migrated once.
    var displayID: String? = nil
    var name: String? = nil
    var transparencyOverride: Double? = nil
    var extensionRules: [String]? = nil
    var excludedNames: [String]? = nil
    var collapsed: Bool? = nil

    func appearance(using global: AppearanceSettings) -> AppearanceSettings {
        guard let value = transparencyOverride else { return global }
        var result = global
        result.transparency = min(max(value, 0), 1)
        return result
    }
}

enum LayoutValidation {
    static func valid(_ zones: [Zone]) -> Bool {
        guard zones.count <= 512, Set(zones.map(\.id)).count == zones.count else { return false }
        return zones.allSatisfy { zone in
            !zone.id.isEmpty && zone.id.count <= 256 &&
            zone.x.isFinite && abs(zone.x) <= 100_000 &&
            zone.y.isFinite && abs(zone.y) <= 100_000 &&
            zone.width.isFinite && zone.width > 0 && zone.width <= 100_000 &&
            zone.height.isFinite && zone.height > 0 && zone.height <= 100_000 &&
            zone.borderRadius.isFinite && zone.borderRadius >= 0 && zone.borderRadius <= 100_000 &&
            zone.opacity.isFinite && (0...1).contains(zone.opacity) &&
            (zone.transparencyOverride.map { $0.isFinite && (0...1).contains($0) } ?? true) &&
            (zone.displayID.map { !$0.isEmpty && $0.count <= 256 } ?? true) &&
            (zone.name?.count ?? 0) <= 256 &&
            validTokens(zone.extensionRules) && validTokens(zone.excludedNames)
        }
    }

    private static func validTokens(_ values: [String]?) -> Bool {
        guard let values else { return true }
        return values.count <= 256 && values.allSatisfy { !$0.isEmpty && $0.count <= 1024 }
    }
}

struct LayoutDocument: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version: Int
    var zones: [Zone]
}

enum LayoutMode: Sendable {
    case locked
    case editing
}
