import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Overlay computed when a logo or built-in shape is baked directly into the QR module grid.
struct QRBakedModuleOverlay: Sendable {
    let size: Int
    /// Flat indices (`y * size + x`) that must render as dark QR modules (the logo silhouette).
    let bakedDark: Set<Int>
    /// Flat indices (`y * size + x`) cleared to light background (logo interior light pixels + 1-module breathing halo).
    let cleared: Set<Int>

    func effectiveDark(matrix: QRMatrix, x: Int, y: Int) -> Bool {
        guard x >= 0, x < size, y >= 0, y < size else { return false }
        let idx = y * size + x
        if bakedDark.contains(idx) { return true }
        if cleared.contains(idx) { return false }
        return matrix.isDark(x: x, y: y)
    }
}

/// Pure CoreGraphics image & vector-shape processor for aspect-ratio detection,
/// crisp two-tone logo stenciling, and module-grid baking.
enum QRBadgeProcessor {
    static func decodeCGImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func aspectRatio(of data: Data) -> Double {
        guard let image = decodeCGImage(from: data), image.height > 0 else {
            return 1.0
        }
        return Double(image.width) / Double(image.height)
    }

    /// Computes a crisp two-tone RGBA `CGImage` tinted with `foreground` on transparent background.
    /// Automatically detects transparent single-color logos (including white-on-transparent PNGs)
    /// as well as opaque logos on white/light backgrounds.
    static func twoToneImage(
        from data: Data,
        foreground: QRRGBColor,
        threshold: Double = 0.5,
        invert: Bool = false,
        maxDimension: Int = 512
    ) -> CGImage? {
        guard let source = decodeCGImage(from: data),
              source.width > 0, source.height > 0 else {
            return nil
        }

        let scale = min(1.0, Double(maxDimension) / Double(max(source.width, source.height)))
        let w = max(1, Int(round(Double(source.width) * scale)))
        let h = max(1, Int(round(Double(source.height) * scale)))

        guard let rgba = renderRGBA(source, width: w, height: h) else { return nil }
        let mask = classifyInkMask(rgba: rgba, width: w, height: h, threshold: threshold, invert: invert)

        var out = [UInt8](repeating: 0, count: w * h * 4)
        let fgR = UInt8(clamping: Int(round(foreground.red * 255)))
        let fgG = UInt8(clamping: Int(round(foreground.green * 255)))
        let fgB = UInt8(clamping: Int(round(foreground.blue * 255)))

        for i in 0..<(w * h) {
            if mask[i] {
                let p = i * 4
                out[p] = fgR
                out[p + 1] = fgG
                out[p + 2] = fgB
                out[p + 3] = 255
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        return out.withUnsafeMutableBytes { ptr -> CGImage? in
            guard let ctx = CGContext(
                data: ptr.baseAddress,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return nil
            }
            return ctx.makeImage()
        }
    }

    static func twoTonePNGData(
        from data: Data,
        foreground: QRRGBColor,
        threshold: Double = 0.5,
        invert: Bool = false,
        maxDimension: Int = 512
    ) -> Data? {
        guard let image = twoToneImage(
            from: data,
            foreground: foreground,
            threshold: threshold,
            invert: invert,
            maxDimension: maxDimension
        ) else {
            return nil
        }
        let mutable = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutable, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutable as Data
    }

    /// Computes the module-baked silhouette overlay (dark logo modules + 1-module halo)
    /// when `style.isBakedIntoModules` is active.
    static func bakedOverlay(
        matrix: QRMatrix,
        style: QRStyleConfiguration
    ) -> QRBakedModuleOverlay? {
        guard style.isBakedIntoModules,
              let cutout = matrix.centerCutout(
                badgeFraction: style.effectiveBadgeFraction,
                aspectRatio: style.effectiveBadgeAspectRatio,
                allowFinderCorners: true
              ) else {
            return nil
        }

        let cols = cutout.width
        let rows = cutout.height
        let logoMask: [Bool]

        switch style.badgeKind {
        case .shape:
            logoMask = sampleBuiltInShape(
                style.badgeBuiltInShape,
                cols: cols,
                rows: rows,
                invert: style.badgeInvert
            )
        case .image:
            guard let data = style.badgeImageData else { return nil }
            logoMask = sampleImageMask(
                data: data,
                cols: cols,
                rows: rows,
                threshold: style.badgeThreshold,
                invert: style.badgeInvert
            )
        case .none, .text:
            return nil
        }

        return buildBakedOverlay(matrix: matrix, cutout: cutout, logoMask: logoMask)
    }

    /// Builds a module-baked overlay from an explicit cutout rectangle and binary logo mask,
    /// protecting all QR functional modules (including alignment patterns) while preserving
    /// a 1-module halo around dark logo modules. Mirrors `buildBakedOverlayFromMask` in `docs/qr-renderer.js`.
    static func buildBakedOverlay(
        matrix: QRMatrix,
        cutout: QRCutoutRect,
        logoMask: [Bool]
    ) -> QRBakedModuleOverlay {
        let cols = cutout.width
        let rows = cutout.height
        var bakedDark = Set<Int>()
        var cleared = Set<Int>()

        func isProtected(_ x: Int, _ y: Int) -> Bool {
            let role = matrix.role(x: x, y: y)
            return role == .finder
                || role == .separator
                || role == .alignment
                || role == .format
                || role == .timing
                || role == .version
        }

        // First mark dark logo modules inside the cutout, skipping all protected function modules.
        for dy in 0..<rows {
            for dx in 0..<cols {
                let gx = cutout.minX + dx
                let gy = cutout.minY + dy
                guard !isProtected(gx, gy) else { continue }
                let idx = gy * matrix.size + gx
                if logoMask[dy * cols + dx] {
                    bakedDark.insert(idx)
                }
            }
        }

        // Add a clean 1-module light halo around every dark logo module (including protected
        // alignment modules that are already dark and overlap the logo silhouette) so the contour
        // pops clearly while leaving all protected function modules untouched.
        for dy in 0..<rows {
            for dx in 0..<cols {
                guard logoMask[dy * cols + dx] else { continue }
                let gx = cutout.minX + dx
                let gy = cutout.minY + dy
                guard !isProtected(gx, gy) || matrix.isDark(x: gx, y: gy) else { continue }
                for oy in -1...1 {
                    for ox in -1...1 {
                        let nx = gx + ox
                        let ny = gy + oy
                        guard nx >= 0, nx < matrix.size, ny >= 0, ny < matrix.size else { continue }
                        guard !isProtected(nx, ny) else { continue }
                        let nIdx = ny * matrix.size + nx
                        if !bakedDark.contains(nIdx) {
                            cleared.insert(nIdx)
                        }
                    }
                }
            }
        }

        return QRBakedModuleOverlay(size: matrix.size, bakedDark: bakedDark, cleared: cleared)
    }

    // MARK: - Built-in Vector Shapes (100×100 normalized space)

    static func builtInSwiftUIPath(for shape: QRBuiltInShape, in rect: CGRect) -> Path {
        let cgPath = builtInCGPath(for: shape)
        let sx = rect.width / 100.0
        let sy = rect.height / 100.0
        var transform = CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: sx, y: sy)
        if let transformed = cgPath.copy(using: &transform) {
            return Path(transformed)
        }
        return Path(cgPath)
    }

    static func builtInCGPath(for shape: QRBuiltInShape) -> CGPath {
        let p = CGMutablePath()
        switch shape {
        case .heart:
            addHeartContour(to: p)
        case .pulse:
            addHeartContour(to: p)
            // ECG pulse cutout (even-odd)
            p.move(to: CGPoint(x: 16, y: 44))
            p.addLine(to: CGPoint(x: 35, y: 44))
            p.addLine(to: CGPoint(x: 42, y: 29))
            p.addLine(to: CGPoint(x: 51, y: 60))
            p.addLine(to: CGPoint(x: 59, y: 38))
            p.addLine(to: CGPoint(x: 65, y: 44))
            p.addLine(to: CGPoint(x: 84, y: 44))
            p.addLine(to: CGPoint(x: 84, y: 51))
            p.addLine(to: CGPoint(x: 62, y: 51))
            p.addLine(to: CGPoint(x: 58, y: 47))
            p.addLine(to: CGPoint(x: 50, y: 71))
            p.addLine(to: CGPoint(x: 41, y: 42))
            p.addLine(to: CGPoint(x: 38, y: 51))
            p.addLine(to: CGPoint(x: 16, y: 51))
            p.closeSubpath()
        case .cross:
            p.addPath(CGPath(roundedRect: CGRect(x: 32, y: 12, width: 36, height: 76), cornerWidth: 6, cornerHeight: 6, transform: nil))
            p.addPath(CGPath(roundedRect: CGRect(x: 12, y: 32, width: 76, height: 36), cornerWidth: 6, cornerHeight: 6, transform: nil))
        case .star:
            let pts: [CGPoint] = [
                CGPoint(x: 50, y: 8), CGPoint(x: 61, y: 36), CGPoint(x: 91, y: 38),
                CGPoint(x: 68, y: 57), CGPoint(x: 75, y: 87), CGPoint(x: 50, y: 71),
                CGPoint(x: 25, y: 87), CGPoint(x: 32, y: 57), CGPoint(x: 9, y: 38),
                CGPoint(x: 39, y: 36)
            ]
            p.addLines(between: pts)
            p.closeSubpath()
        case .shield:
            p.move(to: CGPoint(x: 50, y: 8))
            p.addLine(to: CGPoint(x: 84, y: 21))
            p.addLine(to: CGPoint(x: 84, y: 48))
            p.addCurve(to: CGPoint(x: 50, y: 92), control1: CGPoint(x: 84, y: 70), control2: CGPoint(x: 69, y: 85))
            p.addCurve(to: CGPoint(x: 16, y: 48), control1: CGPoint(x: 31, y: 85), control2: CGPoint(x: 16, y: 70))
            p.addLine(to: CGPoint(x: 16, y: 21))
            p.closeSubpath()
        case .sparkle:
            p.move(to: CGPoint(x: 50, y: 6))
            p.addQuadCurve(to: CGPoint(x: 94, y: 50), control: CGPoint(x: 54, y: 46))
            p.addQuadCurve(to: CGPoint(x: 50, y: 94), control: CGPoint(x: 54, y: 54))
            p.addQuadCurve(to: CGPoint(x: 6, y: 50), control: CGPoint(x: 46, y: 54))
            p.addQuadCurve(to: CGPoint(x: 50, y: 6), control: CGPoint(x: 46, y: 46))
            p.closeSubpath()
        case .leaf:
            p.move(to: CGPoint(x: 84, y: 14))
            p.addCurve(to: CGPoint(x: 16, y: 76), control1: CGPoint(x: 46, y: 14), control2: CGPoint(x: 16, y: 34))
            p.addCurve(to: CGPoint(x: 22, y: 84), control1: CGPoint(x: 16, y: 80), control2: CGPoint(x: 18, y: 84))
            p.addCurve(to: CGPoint(x: 84, y: 14), control1: CGPoint(x: 64, y: 84), control2: CGPoint(x: 86, y: 56))
            p.closeSubpath()
            // Vein cutout
            p.move(to: CGPoint(x: 26, y: 74))
            p.addCurve(to: CGPoint(x: 70, y: 30), control1: CGPoint(x: 38, y: 58), control2: CGPoint(x: 52, y: 44))
            p.addLine(to: CGPoint(x: 74, y: 34))
            p.addCurve(to: CGPoint(x: 30, y: 78), control1: CGPoint(x: 56, y: 48), control2: CGPoint(x: 42, y: 62))
            p.closeSubpath()
        case .wifi:
            p.addEllipse(in: CGRect(x: 42, y: 70, width: 16, height: 16))
            for (rOuter, rInner) in [(27.0, 17.0), (45.0, 35.0), (61.0, 51.0)] {
                let start = CGFloat(-Double.pi * 0.75)
                let end = CGFloat(-Double.pi * 0.25)
                let center = CGPoint(x: 50, y: 78)
                p.move(to: CGPoint(x: center.x + cos(start) * rOuter, y: center.y + sin(start) * rOuter))
                p.addArc(center: center, radius: rOuter, startAngle: start, endAngle: end, clockwise: false)
                p.addLine(to: CGPoint(x: center.x + cos(end) * rInner, y: center.y + sin(end) * rInner))
                p.addArc(center: center, radius: rInner, startAngle: end, endAngle: start, clockwise: true)
                p.closeSubpath()
            }
        }
        return p
    }

    private static func addHeartContour(to p: CGMutablePath) {
        p.move(to: CGPoint(x: 50, y: 88))
        p.addCurve(to: CGPoint(x: 10, y: 34), control1: CGPoint(x: 47, y: 85), control2: CGPoint(x: 10, y: 61))
        p.addCurve(to: CGPoint(x: 34, y: 10), control1: CGPoint(x: 10, y: 19), control2: CGPoint(x: 21, y: 10))
        p.addCurve(to: CGPoint(x: 50, y: 20), control1: CGPoint(x: 42, y: 10), control2: CGPoint(x: 47, y: 14))
        p.addCurve(to: CGPoint(x: 66, y: 10), control1: CGPoint(x: 53, y: 14), control2: CGPoint(x: 58, y: 10))
        p.addCurve(to: CGPoint(x: 90, y: 34), control1: CGPoint(x: 79, y: 10), control2: CGPoint(x: 90, y: 19))
        p.addCurve(to: CGPoint(x: 50, y: 88), control1: CGPoint(x: 90, y: 61), control2: CGPoint(x: 53, y: 85))
        p.closeSubpath()
    }

    // MARK: - Internal Sampling

    private static func sampleBuiltInShape(
        _ shape: QRBuiltInShape,
        cols: Int,
        rows: Int,
        invert: Bool
    ) -> [Bool] {
        let superScale = 8
        let w = cols * superScale
        let h = rows * superScale
        var pixels = [UInt8](repeating: 0, count: w * h)

        let colorSpace = CGColorSpaceCreateDeviceGray()
        pixels.withUnsafeMutableBytes { ptr in
            guard let ctx = CGContext(
                data: ptr.baseAddress,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return }

            // Flip Y so 100×100 path coords match top-left SVG coordinates
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: CGFloat(w) / 100.0, y: -CGFloat(h) / 100.0)
            ctx.setFillColor(gray: 1.0, alpha: 1.0)
            ctx.addPath(builtInCGPath(for: shape))
            ctx.fillPath(using: shape == .pulse || shape == .leaf ? .evenOdd : .winding)
        }

        var result = [Bool](repeating: false, count: cols * rows)
        for ry in 0..<rows {
            for rx in 0..<cols {
                var sum = 0
                for sy in 0..<superScale {
                    for sx in 0..<superScale {
                        sum += Int(pixels[(ry * superScale + sy) * w + (rx * superScale + sx)])
                    }
                }
                let coverage = Double(sum) / Double(superScale * superScale * 255)
                let isDark = coverage >= 0.38
                result[ry * cols + rx] = invert ? !isDark : isDark
            }
        }
        return result
    }

    private static func sampleImageMask(
        data: Data,
        cols: Int,
        rows: Int,
        threshold: Double,
        invert: Bool
    ) -> [Bool] {
        guard let source = decodeCGImage(from: data) else {
            return [Bool](repeating: false, count: cols * rows)
        }
        let superScale = 4
        let w = cols * superScale
        let h = rows * superScale
        guard let rgba = renderRGBA(source, width: w, height: h) else {
            return [Bool](repeating: false, count: cols * rows)
        }
        let fineMask = classifyInkMask(rgba: rgba, width: w, height: h, threshold: threshold, invert: invert)

        var result = [Bool](repeating: false, count: cols * rows)
        for ry in 0..<rows {
            for rx in 0..<cols {
                var hits = 0
                for sy in 0..<superScale {
                    for sx in 0..<superScale {
                        if fineMask[(ry * superScale + sy) * w + (rx * superScale + sx)] {
                            hits += 1
                        }
                    }
                }
                result[ry * cols + rx] = Double(hits) / Double(superScale * superScale) >= 0.42
            }
        }
        return result
    }

    private static func renderRGBA(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ok = buffer.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(
                data: ptr.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            ctx.interpolationQuality = .high
            // Aspect-fit inside target buffer so proportions are never distorted
            let imgAspect = Double(image.width) / Double(max(image.height, 1))
            let dstAspect = Double(width) / Double(max(height, 1))
            let drawRect: CGRect
            if imgAspect > dstAspect {
                let dh = Double(width) / imgAspect
                drawRect = CGRect(x: 0, y: (Double(height) - dh) / 2, width: Double(width), height: dh)
            } else {
                let dw = Double(height) * imgAspect
                drawRect = CGRect(x: (Double(width) - dw) / 2, y: 0, width: dw, height: Double(height))
            }
            ctx.draw(image, in: drawRect)
            return true
        }
        return ok ? buffer : nil
    }

    private static func classifyInkMask(
        rgba: [UInt8],
        width: Int,
        height: Int,
        threshold: Double,
        invert: Bool
    ) -> [Bool] {
        let count = width * height
        var hasTransparency = false
        var minOpaqueLum = 1.0
        var maxOpaqueLum = 0.0
        var opaqueCount = 0

        for i in 0..<count {
            let p = i * 4
            let a = Double(rgba[p + 3]) / 255.0
            if a < 0.78 {
                hasTransparency = true
            }
            if a >= 0.5 {
                // Un-premultiply RGB
                let r = min(1.0, Double(rgba[p]) / 255.0 / a)
                let g = min(1.0, Double(rgba[p + 1]) / 255.0 / a)
                let b = min(1.0, Double(rgba[p + 2]) / 255.0 / a)
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                minOpaqueLum = min(minOpaqueLum, lum)
                maxOpaqueLum = max(maxOpaqueLum, lum)
                opaqueCount += 1
            }
        }

        let isFlatTransparentSilhouette = hasTransparency && opaqueCount > 0 && (maxOpaqueLum - minOpaqueLum) < 0.25
        let clampedThresh = min(max(threshold, 0.08), 0.92)
        var mask = [Bool](repeating: false, count: count)

        for i in 0..<count {
            let p = i * 4
            let a = Double(rgba[p + 3]) / 255.0
            let isInk: Bool
            if isFlatTransparentSilhouette {
                isInk = a >= clampedThresh
            } else if hasTransparency {
                if a < 0.35 {
                    isInk = false
                } else {
                    let r = min(1.0, Double(rgba[p]) / 255.0 / a)
                    let g = min(1.0, Double(rgba[p + 1]) / 255.0 / a)
                    let b = min(1.0, Double(rgba[p + 2]) / 255.0 / a)
                    let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                    isInk = (1.0 - lum) >= clampedThresh
                }
            } else {
                let r = Double(rgba[p]) / 255.0
                let g = Double(rgba[p + 1]) / 255.0
                let b = Double(rgba[p + 2]) / 255.0
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                isInk = (1.0 - lum) >= clampedThresh
            }
            mask[i] = invert ? !isInk : isInk
        }
        return mask
    }
}
