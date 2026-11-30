import Foundation

enum GlassRenderer: String, CaseIterable, Sendable {
    case nativeMaterial
    case wallpaperGlass

    var displayName: String {
        switch self {
        case .nativeMaterial: L10n.text("Native")
        case .wallpaperGlass: L10n.text("Wallpaper Glass")
        }
    }

    static func resolved(
        saved: GlassRenderer,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> GlassRenderer {
        switch environment["DESKTOP_ZONES_GLASS_RENDERER"] {
        case "native", "nativeMaterial": .nativeMaterial
        case "custom", "wallpaper", "wallpaperGlass": .wallpaperGlass
        default: saved
        }
    }
}

enum WallpaperTone: String, CaseIterable, Sendable {
    case light
    case dark

    var displayName: String {
        switch self {
        case .light: L10n.text("Light Wallpaper")
        case .dark: L10n.text("Dark Wallpaper")
        }
    }
}

struct AppearanceSettings: Equatable, Sendable {
    static let `default` = AppearanceSettings(
        renderer: .wallpaperGlass,
        wallpaperTone: .dark,
        transparency: 0.88,
        glassPresence: 0.44,
        backgroundBlur: 0.30
    )

    var renderer: GlassRenderer
    var wallpaperTone: WallpaperTone
    var transparency: Double
    var glassPresence: Double
    var backgroundBlur: Double

    init(
        renderer: GlassRenderer = .wallpaperGlass,
        wallpaperTone: WallpaperTone = .dark,
        transparency: Double,
        glassPresence: Double,
        backgroundBlur: Double
    ) {
        self.renderer = renderer
        self.wallpaperTone = wallpaperTone
        self.transparency = Self.clamp(transparency)
        self.glassPresence = Self.clamp(glassPresence)
        self.backgroundBlur = Self.clamp(backgroundBlur)
    }

    private static func clamp(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }
}

@MainActor
final class AppearanceStore {
    private enum Key {
        static let renderer = "appearance.v1.renderer"
        static let transparency = "appearance.v1.transparency"
        static let legacyGlassPresence = "appearance.v2.glassPresence"
        static let glassPresence = "appearance.v4.glassPresence"
        static let backgroundBlur = "appearance.v2.backgroundBlur"
        static let wallpaperTone = "appearance.v3.wallpaperTone"
        static let legacyGlassStrength = "appearance.v1.glassStrength"
    }

    private let defaults: UserDefaults
    private(set) var settings: AppearanceSettings
    var onChange: ((AppearanceSettings) -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let fallback = AppearanceSettings.default
        let savedRenderer = defaults.string(forKey: Key.renderer)
        let renderer: GlassRenderer
        if savedRenderer == "customThinGlass" {
            renderer = .wallpaperGlass
            defaults.set(renderer.rawValue, forKey: Key.renderer)
        } else {
            renderer = savedRenderer.flatMap(GlassRenderer.init(rawValue:)) ?? fallback.renderer
        }
        let transparency = defaults.object(forKey: Key.transparency) == nil
            ? fallback.transparency
            : defaults.double(forKey: Key.transparency)
        let wallpaperTone = defaults.string(forKey: Key.wallpaperTone)
            .flatMap(WallpaperTone.init(rawValue:)) ?? fallback.wallpaperTone
        let glassPresence: Double
        if defaults.object(forKey: Key.glassPresence) != nil {
            glassPresence = defaults.double(forKey: Key.glassPresence)
        } else if defaults.object(forKey: Key.legacyGlassPresence) != nil {
            glassPresence = defaults.double(forKey: Key.legacyGlassPresence) * 0.8
        } else {
            glassPresence = fallback.glassPresence
        }
        let backgroundBlur: Double
        if defaults.object(forKey: Key.backgroundBlur) != nil {
            backgroundBlur = defaults.double(forKey: Key.backgroundBlur)
        } else if defaults.object(forKey: Key.legacyGlassStrength) != nil {
            backgroundBlur = defaults.double(forKey: Key.legacyGlassStrength)
        } else {
            backgroundBlur = fallback.backgroundBlur
        }
        settings = AppearanceSettings(
            renderer: renderer,
            wallpaperTone: wallpaperTone,
            transparency: transparency,
            glassPresence: glassPresence,
            backgroundBlur: backgroundBlur
        )
        save()
    }

    func update(
        renderer: GlassRenderer? = nil,
        wallpaperTone: WallpaperTone? = nil,
        transparency: Double? = nil,
        glassPresence: Double? = nil,
        backgroundBlur: Double? = nil
    ) {
        guard [transparency, glassPresence, backgroundBlur].compactMap({ $0 }).allSatisfy(\.isFinite) else { return }
        let updated = AppearanceSettings(
            renderer: renderer ?? settings.renderer,
            wallpaperTone: wallpaperTone ?? settings.wallpaperTone,
            transparency: transparency ?? settings.transparency,
            glassPresence: glassPresence ?? settings.glassPresence,
            backgroundBlur: backgroundBlur ?? settings.backgroundBlur
        )
        guard updated != settings else { return }
        settings = updated
        save()
        onChange?(updated)
    }

    func reset() {
        settings = .default
        save()
        onChange?(settings)
    }

    private func save() {
        defaults.set(settings.renderer.rawValue, forKey: Key.renderer)
        defaults.set(settings.wallpaperTone.rawValue, forKey: Key.wallpaperTone)
        defaults.set(settings.transparency, forKey: Key.transparency)
        defaults.set(settings.glassPresence, forKey: Key.glassPresence)
        defaults.set(settings.backgroundBlur, forKey: Key.backgroundBlur)
    }
}
