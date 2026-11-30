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
