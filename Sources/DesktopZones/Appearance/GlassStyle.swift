import AppKit
import Foundation

enum GlassMaterialChoice: String, CaseIterable, Sendable {
    case hudWindow
    case underWindowBackground
    case sidebar
    case contentBackground

    var material: NSVisualEffectView.Material {
        switch self {
        case .hudWindow:
            .hudWindow
        case .underWindowBackground:
            .underWindowBackground
        case .sidebar:
            .sidebar
        case .contentBackground:
            .contentBackground
        }
    }
}

enum GlassPreset: String, CaseIterable, Sendable {
    case clear
    case standard
    case strong

    var materialAlpha: CGFloat {
        switch self {
        case .clear: 0.42
        case .standard: 0.58
        case .strong: 0.76
        }
    }

    var tintOpacity: CGFloat {
        switch self {
        case .clear: 0.015
        case .standard: 0.035
        case .strong: 0.065
        }
    }

    var borderOpacity: CGFloat {
        switch self {
        case .clear: 0.09
        case .standard: 0.13
        case .strong: 0.19
        }
    }
}

struct GlassStyle {
    static let defaultMaterial: GlassMaterialChoice = .underWindowBackground
    static let defaultPreset: GlassPreset = .standard

    let materialChoice: GlassMaterialChoice
    let preset: GlassPreset
    let tintColor: NSColor

    var material: NSVisualEffectView.Material { materialChoice.material }
    var materialAlpha: CGFloat { preset.materialAlpha }
    var tintOpacity: CGFloat { preset.tintOpacity }
    var borderOpacity: CGFloat { preset.borderOpacity }

    private var settings: AppearanceSettings?

    var resolvedMaterialAlpha: CGFloat {
        settings.map { min(CGFloat($0.glassPresence) * 1.25, 1) * 0.90 } ?? materialAlpha
    }

    var resolvedTintOpacity: CGFloat {
        settings.map { CGFloat(1 - $0.transparency) * 0.16 } ?? tintOpacity
    }

    var resolvedBorderOpacity: CGFloat {
        settings.map { 0.10 + min(CGFloat($0.glassPresence) * 1.25, 1) * 0.08 }
            ?? borderOpacity
    }

    static func current(
        settings: AppearanceSettings = .default,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> GlassStyle {
        let material = environment["DESKTOP_ZONES_GLASS_MATERIAL"]
            .flatMap(GlassMaterialChoice.init(rawValue:))
            ?? defaultMaterial
        if let preset = environment["DESKTOP_ZONES_GLASS_PRESET"]
            .flatMap(GlassPreset.init(rawValue:)) {
            return GlassStyle(
                materialChoice: material,
                preset: preset,
                tintColor: .white,
                settings: nil
            )
        }
        return GlassStyle(
            materialChoice: material,
            preset: defaultPreset,
            tintColor: .white,
            settings: settings
        )
    }
}
