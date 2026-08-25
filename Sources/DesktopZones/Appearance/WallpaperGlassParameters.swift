import CoreGraphics

struct WallpaperGlassParameters: Equatable, Sendable {
    static let maximumBlurRadius: CGFloat = 12
    static let maximumTintOpacity: CGFloat = 0.14

    let blurRadius: CGFloat
    let tintOpacity: CGFloat
    let saturation: CGFloat
    let brightness: CGFloat
    let edgePresence: CGFloat
    let contourWhiteComponent: CGFloat
    let contourOpacity: CGFloat
    let innerHighlightStartOpacity: CGFloat
    let innerHighlightMidOpacity: CGFloat
    let surfaceHighlightOpacity: CGFloat
    let shadowOpacity: Float
    let shadowRadius: CGFloat
    let shadowOffset: CGSize

    init(settings: AppearanceSettings) {
        let presence = CGFloat(settings.glassPresence)
        let blur = CGFloat(settings.backgroundBlur)
        let film = CGFloat(1 - settings.transparency)

        blurRadius = pow(blur, 1.35) * Self.maximumBlurRadius
        tintOpacity = film * Self.maximumTintOpacity
        saturation = 1
        brightness = 0
        edgePresence = presence
        switch settings.wallpaperTone {
        case .light:
            contourWhiteComponent = 0.18
            contourOpacity = 0.04 + presence * 0.075
            innerHighlightStartOpacity = 0.06 + presence * 0.15
            innerHighlightMidOpacity = 0.02 + presence * 0.05
        case .dark:
            contourWhiteComponent = 1
            contourOpacity = 0.04 + presence * 0.15
            innerHighlightStartOpacity = 0.10 + presence * 0.30
            innerHighlightMidOpacity = 0.03 + presence * 0.125
        }
        surfaceHighlightOpacity = min(presence * 1.25, 1) * 0.03
        shadowOpacity = 0
        shadowRadius = 0
        shadowOffset = .zero
    }

}
