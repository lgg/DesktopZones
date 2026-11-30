import AppKit

final class WallpaperGlassView: NSView {
    private struct EdgeMaskKey: Equatable {
        let pixelWidth: Int
        let pixelHeight: Int
        let radiusInPixels: Int
    }

    private let contourLayer = CAShapeLayer()
    private let innerHighlightLayer = CAGradientLayer()
    private let innerHighlightMask = CALayer()
    private var wallpaperImage: NSImage?
    private var tintOpacity: CGFloat = 0
    private var surfaceHighlightOpacity: CGFloat = 0
    private var contourOpacity: CGFloat = 0
    private var contourWhiteComponent: CGFloat = 1
    private var innerHighlightStartOpacity: CGFloat = 0
    private var innerHighlightMidOpacity: CGFloat = 0
    private var borderRadius: CGFloat = 0
    private var edgeMaskKey: EdgeMaskKey?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.masksToBounds = true
        innerHighlightLayer.startPoint = CGPoint(x: 0, y: 1)
        innerHighlightLayer.endPoint = CGPoint(x: 1, y: 0)
        innerHighlightLayer.locations = [0, 0.55, 1]
        innerHighlightLayer.mask = innerHighlightMask
        layer?.addSublayer(innerHighlightLayer)

        contourLayer.fillColor = NSColor.clear.cgColor
        contourLayer.lineCap = .round
        contourLayer.lineJoin = .round
        layer?.addSublayer(contourLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(
        image: CGImage?,
        zone: Zone,
        settings: AppearanceSettings
    ) {
        let parameters = WallpaperGlassParameters(settings: settings)
        wallpaperImage = image.map {
            NSImage(cgImage: $0, size: NSSize(width: zone.width, height: zone.height))
        }
        if image == nil {
            innerHighlightMask.contents = nil
            edgeMaskKey = nil
            needsDisplay = true
            return
        }
        layer?.cornerRadius = zone.borderRadius
        layer?.cornerCurve = .continuous
        tintOpacity = parameters.tintOpacity
        surfaceHighlightOpacity = parameters.surfaceHighlightOpacity
        borderRadius = zone.borderRadius
        contourOpacity = parameters.contourOpacity
        contourWhiteComponent = parameters.contourWhiteComponent
        innerHighlightStartOpacity = parameters.innerHighlightStartOpacity
        innerHighlightMidOpacity = parameters.innerHighlightMidOpacity
        updateEdgeColors()
        needsDisplay = true
        needsLayout = true
        layoutSubtreeIfNeeded()
        displayIfNeeded()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        wallpaperImage?.draw(
            in: bounds,
            from: .zero,
            operation: .copy,
            fraction: 1,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
        NSColor.white.withAlphaComponent(tintOpacity).setFill()
        bounds.fill(using: .screen)

        if let gradient = NSGradient(
            starting: NSColor.white.withAlphaComponent(surfaceHighlightOpacity),
            ending: NSColor.white.withAlphaComponent(0)
        ) {
            gradient.draw(in: bounds, angle: -90)
        }

    }

    override func layout() {
        super.layout()
        guard wallpaperImage != nil else { return }
        contourLayer.frame = bounds
        innerHighlightLayer.frame = bounds
        innerHighlightMask.frame = bounds
        let backingScale = max(1, window?.backingScaleFactor ?? 2)
        contourLayer.contentsScale = backingScale
        innerHighlightLayer.contentsScale = backingScale
        innerHighlightMask.contentsScale = backingScale

        let contourWidth = 1 / backingScale
        let inset = contourWidth / 2
        let rect = bounds.insetBy(dx: inset, dy: inset)
        let radius = min(
            max(0, borderRadius - inset),
            min(rect.width, rect.height) / 2
        )
        let roundedPath = CGPath(
            roundedRect: rect,
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        )
        contourLayer.lineWidth = contourWidth
        contourLayer.path = roundedPath

        // A bounded lower-resolution edge mask is sufficient for a subtle highlight.
        let pixels = Double(bounds.width * bounds.height * backingScale * backingScale)
        // The highlight mask never needs more pixels than the retained crop.
        // This ties total mask memory to the coordinator's aggregate crop budget.
        guard let wallpaperImage, let representation = wallpaperImage.representations.first,
              let factor = QuickHidePolicy.snapshotScale(totalPixels: pixels,
                budget: min(1_000_000, Double(representation.pixelsWide) * Double(representation.pixelsHigh))) else {
            innerHighlightMask.contents = nil
            edgeMaskKey = nil
            return
        }
        let maskScale = backingScale * CGFloat(factor)
        let pixelWidth = max(1, (bounds.width * maskScale).rounded(.down))
        let pixelHeight = max(1, (bounds.height * maskScale).rounded(.down))
        guard QuickHidePolicy.rasterCost(width: Double(pixelWidth), height: Double(pixelHeight), budget: 1_000_000) != nil else {
            innerHighlightMask.contents = nil
            edgeMaskKey = nil
            return
        }
        let key = EdgeMaskKey(pixelWidth: Int(pixelWidth), pixelHeight: Int(pixelHeight),
            radiusInPixels: max(0, Int((borderRadius * maskScale).rounded())))
        if key != edgeMaskKey {
            let mask = makeEdgeDistanceMask(
                pixelWidth: key.pixelWidth,
                pixelHeight: key.pixelHeight,
                radiusInPixels: key.radiusInPixels,
                backingScale: maskScale
            )
            innerHighlightMask.contents = mask
            edgeMaskKey = mask == nil ? nil : key
        }
    }

    private func updateEdgeColors() {
        contourLayer.strokeColor = NSColor(
            deviceWhite: contourWhiteComponent,
            alpha: contourOpacity
        )
            .cgColor
        innerHighlightLayer.colors = [
            NSColor.white.withAlphaComponent(innerHighlightStartOpacity).cgColor,
            NSColor.white.withAlphaComponent(innerHighlightMidOpacity).cgColor,
            NSColor.white.withAlphaComponent(0).cgColor,
        ]
    }

    private func makeEdgeDistanceMask(
        pixelWidth: Int,
        pixelHeight: Int,
        radiusInPixels: Int,
        backingScale: CGFloat
    ) -> CGImage? {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: pixelWidth * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.scaleBy(x: backingScale, y: backingScale)
        let size = CGSize(
            width: CGFloat(pixelWidth) / backingScale,
            height: CGFloat(pixelHeight) / backingScale
        )
        let rect = CGRect(origin: .zero, size: size)
        let radius = CGFloat(radiusInPixels) / backingScale
        let path = CGPath(
            roundedRect: rect,
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        )
        context.addPath(path)
        context.clip()

        let strokes: [(physicalWidth: CGFloat, alpha: CGFloat)] = [
            (12, 0.08),
            (8, 0.12),
            (5, 0.22),
            (2, 0.55),
        ]
        for stroke in strokes {
            context.addPath(path)
            context.setLineWidth(stroke.physicalWidth / backingScale)
            context.setStrokeColor(NSColor.white.withAlphaComponent(stroke.alpha).cgColor)
            context.strokePath()
        }
        return context.makeImage()
    }
}
