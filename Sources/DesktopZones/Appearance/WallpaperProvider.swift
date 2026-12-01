import AppKit
import CoreImage
import ImageIO
import Darwin

/// Detect same-size/same-mtime replacements and in-place changes.
struct WallpaperFileRevision: Equatable {
    let device: Int64
    let inode: UInt64
    let changedSeconds: Int64
    let changedNanoseconds: Int64

    static func read(_ url: URL) -> Self? {
        guard url.isFileURL else { return nil }
        var info = stat()
        guard stat(url.path, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else { return nil }
        return Self(device: Int64(info.st_dev), inode: UInt64(info.st_ino),
            changedSeconds: Int64(info.st_ctimespec.tv_sec), changedNanoseconds: Int64(info.st_ctimespec.tv_nsec))
    }
}

/// Cache identity includes presentation options, not just the image path.
struct WallpaperSourceState: Equatable {
    let url: URL
    let modified: Date
    let fileSize: Int
    let scaling: NSImageScaling
    let allowsClipping: Bool
    let fillColor: NSColor
    var revision: WallpaperFileRevision? = nil

    @MainActor
    static func read(for screen: NSScreen) -> Self? {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let revision = WallpaperFileRevision.read(url),
              let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
              let modified = values.contentModificationDate, let fileSize = values.fileSize else { return nil }
        let options = NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:]
        let raw = (options[.imageScaling] as? NSNumber)?.uintValue
            ?? NSImageScaling.scaleProportionallyUpOrDown.rawValue
        return Self(url: url, modified: modified, fileSize: fileSize,
            scaling: NSImageScaling(rawValue: raw) ?? .scaleProportionallyUpOrDown,
            allowsClipping: (options[.allowClipping] as? NSNumber)?.boolValue ?? true,
            fillColor: options[.fillColor] as? NSColor ?? .black, revision: revision)
    }
}

struct WallpaperSnapshot {
    let image: CGImage
    let viewportSize: CGSize
    let backingScale: CGFloat
    let sourceURL: URL
    var sourceState: WallpaperSourceState? = nil
    var staticImage: Bool = false
}

enum WallpaperLayout {
    static func destinationRect(
        imageSize: CGSize,
        viewportSize: CGSize,
        scaling: NSImageScaling,
        allowsClipping: Bool
    ) -> CGRect {
        guard imageSize.width.isFinite, imageSize.height.isFinite,
              viewportSize.width.isFinite, viewportSize.height.isFinite,
              imageSize.width > 0, imageSize.height > 0,
              viewportSize.width > 0, viewportSize.height > 0 else {
            return CGRect(origin: .zero, size: viewportSize)
        }

        let size: CGSize
        switch scaling {
        case .scaleAxesIndependently:
            size = viewportSize
        case .scaleNone:
            size = imageSize
        case .scaleProportionallyDown, .scaleProportionallyUpOrDown:
            let widthScale = viewportSize.width / imageSize.width
            let heightScale = viewportSize.height / imageSize.height
            let proportionalScale = allowsClipping
                ? max(widthScale, heightScale)
                : min(widthScale, heightScale)
            let scale = scaling == .scaleProportionallyDown
                ? min(1, proportionalScale)
                : proportionalScale
            size = CGSize(
                width: imageSize.width * scale,
                height: imageSize.height * scale
            )
        @unknown default:
            size = viewportSize
        }

        return CGRect(
            x: (viewportSize.width - size.width) / 2,
            y: (viewportSize.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }
}

@MainActor
final class WallpaperProvider {
    private let ciContext = CIContext(options: [.cacheIntermediates: false])

    struct DecodedFrame {
        let image: CGImage
        let staticImage: Bool
    }

    /// Decode exactly one bounded ImageIO frame. NSImage may create multiple
    /// representations from a multi-frame source; that is unnecessary here.
    static func decodeFrame(at url: URL, requireStatic: Bool = false) -> DecodedFrame? {
        guard url.isFileURL,
              let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let fileSize = values.fileSize, fileSize > 0, fileSize <= 512 * 1024 * 1024,
              let source = CGImageSourceCreateWithURL(url as CFURL,
                [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard (1...256).contains(count) else { return nil }
        let staticImage = count == 1 &&
            ["jpg", "jpeg", "png", "tiff", "tif", "bmp", "heic", "heif"].contains(url.pathExtension.lowercased())
        guard !requireStatic || staticImage,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight as String] as? NSNumber,
              QuickHidePolicy.rasterCost(width: width.doubleValue, height: height.doubleValue, budget: 64_000_000) != nil else { return nil }
        // Keep original pixel dimensions but respect EXIF orientation.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width.intValue, height.intValue),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              QuickHidePolicy.rasterCost(width: Double(image.width), height: Double(image.height), budget: 64_000_000) != nil else { return nil }
        return DecodedFrame(image: image, staticImage: staticImage)
    }

    func coverCrop(snapshot: WallpaperSnapshot, zone: Zone, currentSource: WallpaperSourceState?) -> CGImage? {
        // A still-readable old wallpaper file is not proof that it is the
        // current wallpaper. Never use a stale static cover after a source
        // or presentation change (including a switch to dynamic wallpaper).
        guard snapshot.staticImage, let currentSource,
              snapshot.sourceState == currentSource,
              let revision = currentSource.revision,
              WallpaperFileRevision.read(snapshot.sourceURL) == revision,
              zone.x >= 0, zone.y >= 0,
              zone.x + zone.width <= snapshot.viewportSize.width,
              zone.y + zone.height <= snapshot.viewportSize.height else { return nil }
        let sx = CGFloat(snapshot.image.width) / snapshot.viewportSize.width
        let sy = CGFloat(snapshot.image.height) / snapshot.viewportSize.height
        // CGImage cropping uses pixel coordinates relative to the image's top-left.
        let crop = CGRect(x: zone.x * sx, y: zone.y * sy,
            width: zone.width * sx, height: zone.height * sy).integral
        guard !crop.isEmpty, crop.minX >= 0, crop.minY >= 0,
              crop.maxX <= CGFloat(snapshot.image.width), crop.maxY <= CGFloat(snapshot.image.height) else { return nil }
        return snapshot.image.cropping(to: crop)
    }

    func load(for screen: NSScreen, scaleLimit: CGFloat = 1, requireStatic: Bool = false) -> WallpaperSnapshot? {
        guard let state = WallpaperSourceState.read(for: screen),
              FileManager.default.isReadableFile(atPath: state.url.path) else {
            NSLog("Desktop Zones could not access the current wallpaper file")
            return nil
        }
        let url = state.url
        guard let decoded = Self.decodeFrame(at: url, requireStatic: requireStatic) else {
            NSLog("Desktop Zones could not decode a bounded wallpaper frame")
            return nil
        }
        let sourceCGImage = decoded.image
        let viewportSize = screen.frame.size
        let backingScale = screen.backingScaleFactor * min(max(scaleLimit, 0.05), 1)
        let scaling = state.scaling
        let allowsClipping = state.allowsClipping
        let fillColor = state.fillColor
        let imageSize = CGSize(width: sourceCGImage.width, height: sourceCGImage.height)
        let destinationRect = WallpaperLayout.destinationRect(
            imageSize: imageSize,
            viewportSize: viewportSize,
            scaling: scaling,
            allowsClipping: allowsClipping
        )

        guard let rendered = render(
            sourceImage: sourceCGImage,
            viewportSize: viewportSize,
            backingScale: backingScale,
            destinationRect: destinationRect,
            fillColor: fillColor
        ) else {
            NSLog("Desktop Zones could not render a screen-aligned wallpaper snapshot")
            return nil
        }

        guard WallpaperSourceState.read(for: screen) == state else { return nil }
        return WallpaperSnapshot(
            image: rendered,
            viewportSize: viewportSize,
            backingScale: backingScale,
            sourceURL: url, sourceState: state, staticImage: decoded.staticImage
        )
    }

    func renderZones(
        snapshot: WallpaperSnapshot,
        zones: [Zone],
        settings: AppearanceSettings,
        pixelBudget: inout Int
    ) -> [String: CGImage] {
        guard pixelBudget > 0, !zones.isEmpty else { return [:] }
        let parameters = WallpaperGlassParameters(settings: settings)
        let scaleX = CGFloat(snapshot.image.width) / snapshot.viewportSize.width
        let scaleY = CGFloat(snapshot.image.height) / snapshot.viewportSize.height
        guard scaleX.isFinite, scaleY.isFinite, scaleX > 0, scaleY > 0,
              let colorSpace = snapshot.image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB) else { return [:] }
        let baseImage = CIImage(
            cgImage: snapshot.image,
            options: [.colorSpace: colorSpace]
        )
        let styledImage = baseImage
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [
                kCIInputRadiusKey: parameters.blurRadius * min(scaleX, scaleY),
            ])
            .applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: parameters.saturation,
                kCIInputBrightnessKey: parameters.brightness,
                kCIInputContrastKey: 1,
            ])
            .cropped(to: baseImage.extent)

        var result: [String: CGImage] = [:]
        for zone in zones {
            let cropRect = CGRect(
                x: zone.x * scaleX,
                y: (snapshot.viewportSize.height - zone.y - zone.height) * scaleY,
                width: zone.width * scaleX,
                height: zone.height * scaleY
            ).integral
            guard baseImage.extent.contains(cropRect),
                  let cost = QuickHidePolicy.rasterCost(width: Double(cropRect.width), height: Double(cropRect.height), budget: pixelBudget) else { continue }
            if let image = ciContext.createCGImage(
                styledImage,
                from: cropRect,
                format: .RGBA8,
                colorSpace: colorSpace
            ) {
                result[zone.id] = image
                pixelBudget -= cost
            } else {
                NSLog("Desktop Zones could not render wallpaper crop for zone \(zone.id)")
            }
        }
        if !zones.isEmpty, result.isEmpty {
            NSLog("Desktop Zones wallpaper renderer produced no zone images")
        }
        return result
    }

    private func render(
        sourceImage: CGImage,
        viewportSize: CGSize,
        backingScale: CGFloat,
        destinationRect: CGRect,
        fillColor: NSColor
    ) -> CGImage? {
        let width = (viewportSize.width * backingScale).rounded()
        let height = (viewportSize.height * backingScale).rounded()
        guard width.isFinite, height.isFinite, width > 0, height > 0,
              width <= 16_384, height <= 16_384, width * height <= 32_000_000 else { return nil }
        let pixelWidth = Int(width)
        let pixelHeight = Int(height)
        let sourceColorSpace = sourceImage.colorSpace
        guard let colorSpace = (sourceColorSpace?.model == .rgb ? sourceColorSpace : nil)
            ?? CGColorSpace(name: CGColorSpace.sRGB),
              let cgContext = CGContext(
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

        // Match the exact rounded raster dimensions; otherwise an edge pixel
        // can be unfilled on fractional-scale displays.
        cgContext.scaleBy(x: CGFloat(pixelWidth) / viewportSize.width,
                          y: CGFloat(pixelHeight) / viewportSize.height)
        cgContext.setFillColor(fillColor.cgColor)
        cgContext.fill(CGRect(origin: .zero, size: viewportSize))
        cgContext.interpolationQuality = .high
        cgContext.draw(sourceImage, in: destinationRect)
        return cgContext.makeImage()
    }

}
