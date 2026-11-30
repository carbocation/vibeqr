import CoreGraphics
import ImageIO
import SwiftUI

/// Helper to decode raw image bytes (PNG/JPEG/HEIC/WebP/GIF) into a platform-neutral `CGImage`.
enum BadgeImageDecoder {
    static func decodeCGImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

/// High-precision native SwiftUI view that renders a styled QR code matching `QRSVGRenderer` 1:1.
struct QRCodeCanvasView: View {
    let matrix: QRMatrix
    let style: QRStyleConfiguration

    var body: some View {
        let metrics = QRSVGRenderer.layout(for: matrix, style: style)
        let aspect = metrics.canvasWidth / max(metrics.canvasHeight, 1)

        GeometryReader { proxy in
            let scale = min(
                proxy.size.width / max(metrics.canvasWidth, 1),
                proxy.size.height / max(metrics.canvasHeight, 1)
            )
            let renderWidth = metrics.canvasWidth * scale
            let renderHeight = metrics.canvasHeight * scale
            let badgeCGImage = style.badgeKind == .image
                ? style.badgeImageData.flatMap(BadgeImageDecoder.decodeCGImage(from:))
                : nil

            ZStack {
                Canvas { context, size in
                    drawQRCode(
                        in: &context,
                        size: size,
                        metrics: metrics,
                        badgeImage: badgeCGImage
                    )
                }
                .frame(width: renderWidth, height: renderHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(aspect, contentMode: .fit)
    }

    private func drawQRCode(
        in context: inout GraphicsContext,
        size: CGSize,
        metrics: QRSVGRenderer.LayoutMetrics,
        badgeImage: CGImage?
    ) {
        let scaleX = size.width / metrics.canvasWidth
        let scaleY = size.height / metrics.canvasHeight
        let unit = 10.0
        let cutout = matrix.centerCutoutRange(badgeFraction: style.effectiveBadgeFraction)

        context.scaleBy(x: scaleX, y: scaleY)

        let canvasRect = CGRect(x: 0, y: 0, width: metrics.canvasWidth, height: metrics.canvasHeight)
        let fgShading = foregroundShading(in: canvasRect)
        let eyeShading: GraphicsContext.Shading = style.useCustomEyeColor
            ? .color(style.eyeColor.swiftUIColor)
            : fgShading

        // Background & Frame
        if style.frameStyle == .none {
            if !style.transparentBackground {
                context.fill(Path(canvasRect), with: .color(style.backgroundColor.swiftUIColor))
            }
        } else {
            let cardRect = canvasRect.insetBy(dx: 1.5, dy: 1.5)
            let cardPath = Path(roundedRect: cardRect, cornerRadius: metrics.cornerRadius, style: .continuous)
            context.fill(cardPath, with: .color(style.backgroundColor.swiftUIColor))
            context.stroke(
                cardPath,
                with: .color(style.foregroundColor.swiftUIColor.opacity(0.18)),
                lineWidth: 3
            )

            if style.frameStyle == .banner {
                let pillPadX = metrics.cardPadding
                let pillY = metrics.canvasHeight - metrics.bannerHeight
                let pillW = metrics.canvasWidth - pillPadX * 2
                let pillH = metrics.bannerHeight - metrics.cardPadding * 0.7
                let pillRect = CGRect(x: pillPadX, y: pillY, width: pillW, height: pillH)
                let pillPath = Path(roundedRect: pillRect, cornerRadius: pillH * 0.38, style: .continuous)
                context.fill(pillPath, with: fgShading)
            }
        }

        // Data & non-finder modules
        var modulesPath = Path()
        for y in 0..<matrix.size {
            for x in 0..<matrix.size {
                guard matrix.isDark(x: x, y: y) else { continue }
                let role = matrix.role(x: x, y: y)
                if role == .finder || role == .separator { continue }
                if let cutout, cutout.contains(x), cutout.contains(y) { continue }

                let px = metrics.qrOriginX + Double(x) * unit
                let py = metrics.qrOriginY + Double(y) * unit

                switch style.moduleStyle {
                case .square:
                    modulesPath.addRect(CGRect(x: px - 0.04, y: py - 0.04, width: unit + 0.08, height: unit + 0.08))

                case .rounded:
                    modulesPath.addRoundedRect(
                        in: CGRect(x: px + 0.5, y: py + 0.5, width: unit - 1.0, height: unit - 1.0),
                        cornerSize: CGSize(width: 2.8, height: 2.8)
                    )

                case .dots:
                    let r = unit * 0.43
                    let cx = px + unit * 0.5
                    let cy = py + unit * 0.5
                    modulesPath.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))

                case .connected:
                    let top = isConnectedNeighbor(x: x, y: y - 1, cutout: cutout)
                    let right = isConnectedNeighbor(x: x + 1, y: y, cutout: cutout)
                    let bottom = isConnectedNeighbor(x: x, y: y + 1, cutout: cutout)
                    let left = isConnectedNeighbor(x: x - 1, y: y, cutout: cutout)
                    let r = unit * 0.44
                    addCustomRoundedRect(
                        to: &modulesPath,
                        rect: CGRect(x: px - 0.04, y: py - 0.04, width: unit + 0.08, height: unit + 0.08),
                        tl: (!top && !left) ? r : 0,
                        tr: (!top && !right) ? r : 0,
                        br: (!bottom && !right) ? r : 0,
                        bl: (!bottom && !left) ? r : 0
                    )

                case .diamond:
                    let cx = px + unit * 0.5
                    let cy = py + unit * 0.5
                    let half = unit * 0.48
                    modulesPath.move(to: CGPoint(x: cx, y: cy - half))
                    modulesPath.addLine(to: CGPoint(x: cx + half, y: cy))
                    modulesPath.addLine(to: CGPoint(x: cx, y: cy + half))
                    modulesPath.addLine(to: CGPoint(x: cx - half, y: cy))
                    modulesPath.closeSubpath()

                case .classy:
                    addCustomRoundedRect(
                        to: &modulesPath,
                        rect: CGRect(x: px + 0.3, y: py + 0.3, width: unit - 0.6, height: unit - 0.6),
                        tl: 4.2,
                        tr: 0.8,
                        br: 4.2,
                        bl: 0.8
                    )
                }
            }
        }
        context.fill(modulesPath, with: fgShading)

        // Three 7x7 finder eyes rendered with even-odd fill rule so hollow rings stay clean on transparent backgrounds
        var eyePath = Path()
        for origin in matrix.finderOrigins {
            let ox = metrics.qrOriginX + Double(origin.x) * unit
            let oy = metrics.qrOriginY + Double(origin.y) * unit
            addFinderEye(to: &eyePath, x: ox, y: oy, unit: unit, style: style.eyeStyle)
        }
        context.fill(eyePath, with: eyeShading, style: FillStyle(eoFill: true))

        // Center badge
        if style.hasActiveBadge, let cutout {
            let spanModules = Double(cutout.upperBound - cutout.lowerBound + 1)
            let badgeSize = spanModules * unit
            let badgeRect = CGRect(
                x: metrics.qrOriginX + Double(cutout.lowerBound) * unit,
                y: metrics.qrOriginY + Double(cutout.lowerBound) * unit,
                width: badgeSize,
                height: badgeSize
            )

            let platePath: Path
            if style.badgeShape == .circle {
                platePath = Path(ellipseIn: badgeRect)
            } else {
                platePath = Path(roundedRect: badgeRect, cornerRadius: badgeSize * 0.22, style: .continuous)
            }
            context.fill(platePath, with: .color(style.backgroundColor.swiftUIColor))

            switch style.badgeKind {
            case .none:
                break
            case .text:
                let label = style.badgeText.trimmingCharacters(in: .whitespacesAndNewlines)
                let fontSize = badgeSize * (label.count <= 2 ? 0.56 : 0.36)
                let text = Text(label)
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .foregroundColor(style.foregroundColor.swiftUIColor)
                context.draw(text, at: CGPoint(x: badgeRect.midX, y: badgeRect.midY), anchor: .center)

            case .image:
                if let badgeImage {
                    let inset = badgeSize * 0.12
                    let imgRect = badgeRect.insetBy(dx: inset, dy: inset)
                    let clipPath: Path
                    if style.badgeShape == .circle {
                        clipPath = Path(ellipseIn: imgRect)
                    } else {
                        clipPath = Path(roundedRect: imgRect, cornerRadius: imgRect.width * 0.18, style: .continuous)
                    }

                    context.drawLayer { layerCtx in
                        layerCtx.clip(to: clipPath)
                        let resolved = layerCtx.resolve(Image(decorative: badgeImage, scale: 1))
                        let imgSize = CGSize(width: badgeImage.width, height: badgeImage.height)
                        let aspectFill = aspectFillRect(for: imgSize, in: imgRect)
                        layerCtx.draw(resolved, in: aspectFill)
                    }
                }
            }
        }

        // Frame caption
        let caption = style.frameCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        if style.frameStyle != .none && !caption.isEmpty {
            let textColor = style.frameStyle == .banner
                ? style.backgroundColor.swiftUIColor
                : style.foregroundColor.swiftUIColor
            let textY: Double
            let fontSize: Double
            if style.frameStyle == .banner {
                let pillY = metrics.canvasHeight - metrics.bannerHeight
                let pillH = metrics.bannerHeight - metrics.cardPadding * 0.7
                textY = pillY + pillH * 0.50
                fontSize = pillH * 0.44
            } else {
                textY = metrics.canvasHeight - metrics.cardPadding - metrics.bannerHeight * 0.42
                fontSize = metrics.bannerHeight * 0.42
            }

            let text = Text(caption)
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .tracking(fontSize * 0.08)
                .foregroundColor(textColor)
            context.draw(text, at: CGPoint(x: metrics.canvasWidth / 2, y: textY), anchor: .center)
        }
    }

    private func foregroundShading(in rect: CGRect) -> GraphicsContext.Shading {
        guard style.useGradient else {
            return .color(style.foregroundColor.swiftUIColor)
        }
        let gradient = Gradient(colors: [
            style.foregroundColor.swiftUIColor,
            style.gradientEndColor.swiftUIColor
        ])
        switch style.gradientDirection {
        case .diagonal:
            return .linearGradient(
                gradient,
                startPoint: CGPoint(x: rect.minX, y: rect.minY),
                endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
            )
        case .vertical:
            return .linearGradient(
                gradient,
                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY)
            )
        case .horizontal:
            return .linearGradient(
                gradient,
                startPoint: CGPoint(x: rect.minX, y: rect.midY),
                endPoint: CGPoint(x: rect.maxX, y: rect.midY)
            )
        }
    }

    private func isConnectedNeighbor(x: Int, y: Int, cutout: ClosedRange<Int>?) -> Bool {
        guard matrix.isDark(x: x, y: y) else { return false }
        let role = matrix.role(x: x, y: y)
        if role == .finder || role == .separator { return false }
        if let cutout, cutout.contains(x), cutout.contains(y) { return false }
        return true
    }

    private func addFinderEye(to path: inout Path, x: Double, y: Double, unit: Double, style: QREyeStyle) {
        let outerRect = CGRect(x: x, y: y, width: 7 * unit, height: 7 * unit)
        let innerRect = CGRect(x: x + unit, y: y + unit, width: 5 * unit, height: 5 * unit)
        let pupilRect = CGRect(x: x + 2 * unit, y: y + 2 * unit, width: 3 * unit, height: 3 * unit)

        switch style {
        case .square:
            path.addRect(outerRect)
            path.addRect(innerRect)
            path.addRect(pupilRect)

        case .rounded:
            addCustomRoundedRect(to: &path, rect: outerRect, tl: 2.0 * unit, tr: 2.0 * unit, br: 2.0 * unit, bl: 2.0 * unit)
            addCustomRoundedRect(to: &path, rect: innerRect, tl: 1.2 * unit, tr: 1.2 * unit, br: 1.2 * unit, bl: 1.2 * unit)
            addCustomRoundedRect(to: &path, rect: pupilRect, tl: 0.85 * unit, tr: 0.85 * unit, br: 0.85 * unit, bl: 0.85 * unit)

        case .circle:
            path.addEllipse(in: outerRect)
            path.addEllipse(in: innerRect)
            path.addEllipse(in: pupilRect)

        case .leaf:
            addCustomRoundedRect(to: &path, rect: outerRect, tl: 2.6 * unit, tr: 2.6 * unit, br: 0.5 * unit, bl: 2.6 * unit)
            addCustomRoundedRect(to: &path, rect: innerRect, tl: 1.7 * unit, tr: 1.7 * unit, br: 0.3 * unit, bl: 1.7 * unit)
            addCustomRoundedRect(to: &path, rect: pupilRect, tl: 1.1 * unit, tr: 1.1 * unit, br: 0.25 * unit, bl: 1.1 * unit)
        }
    }

    private func addCustomRoundedRect(
        to path: inout Path,
        rect: CGRect,
        tl: Double,
        tr: Double,
        br: Double,
        bl: Double
    ) {
        let maxR = min(rect.width, rect.height) * 0.5
        let rTL = min(tl, maxR)
        let rTR = min(tr, maxR)
        let rBR = min(br, maxR)
        let rBL = min(bl, maxR)

        path.move(to: CGPoint(x: rect.minX + rTL, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - rTR, y: rect.minY))
        if rTR > 0 {
            path.addArc(
                center: CGPoint(x: rect.maxX - rTR, y: rect.minY + rTR),
                radius: rTR,
                startAngle: .degrees(-90),
                endAngle: .degrees(0),
                clockwise: false
            )
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - rBR))
        if rBR > 0 {
            path.addArc(
                center: CGPoint(x: rect.maxX - rBR, y: rect.maxY - rBR),
                radius: rBR,
                startAngle: .degrees(0),
                endAngle: .degrees(90),
                clockwise: false
            )
        }
        path.addLine(to: CGPoint(x: rect.minX + rBL, y: rect.maxY))
        if rBL > 0 {
            path.addArc(
                center: CGPoint(x: rect.minX + rBL, y: rect.maxY - rBL),
                radius: rBL,
                startAngle: .degrees(90),
                endAngle: .degrees(180),
                clockwise: false
            )
        }
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + rTL))
        if rTL > 0 {
            path.addArc(
                center: CGPoint(x: rect.minX + rTL, y: rect.minY + rTL),
                radius: rTL,
                startAngle: .degrees(180),
                endAngle: .degrees(270),
                clockwise: false
            )
        }
        path.closeSubpath()
    }

    private func aspectFillRect(for imageSize: CGSize, in target: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return target }
        let scale = max(target.width / imageSize.width, target.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(
            x: target.midX - width / 2,
            y: target.midY - height / 2,
            width: width,
            height: height
        )
    }
}
