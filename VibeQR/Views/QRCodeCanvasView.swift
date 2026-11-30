import CoreGraphics
import SwiftUI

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
            let resolvedBadgeImage = resolveBadgeCGImage()
            let bakedOverlay = QRBadgeProcessor.bakedOverlay(matrix: matrix, style: style)

            ZStack {
                Canvas { context, size in
                    drawQRCode(
                        in: &context,
                        size: size,
                        metrics: metrics,
                        badgeImage: resolvedBadgeImage,
                        bakedOverlay: bakedOverlay
                    )
                }
                .frame(width: renderWidth, height: renderHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(aspect, contentMode: .fit)
    }

    private func resolveBadgeCGImage() -> CGImage? {
        guard style.badgeKind == .image, !style.isBakedIntoModules, let data = style.badgeImageData else {
            return nil
        }
        if style.badgeRenderStyle == .twoTone {
            return QRBadgeProcessor.twoToneImage(
                from: data,
                foreground: style.foregroundColor,
                threshold: style.badgeThreshold,
                invert: style.badgeInvert
            ) ?? QRBadgeProcessor.decodeCGImage(from: data)
        }
        return QRBadgeProcessor.decodeCGImage(from: data)
    }

    private func drawQRCode(
        in context: inout GraphicsContext,
        size: CGSize,
        metrics: QRSVGRenderer.LayoutMetrics,
        badgeImage: CGImage?,
        bakedOverlay: QRBakedModuleOverlay?
    ) {
        let scaleX = size.width / metrics.canvasWidth
        let scaleY = size.height / metrics.canvasHeight
        let unit = 10.0
        let plateCutout: QRCutoutRect? = bakedOverlay == nil
            ? matrix.centerCutout(
                badgeFraction: style.effectiveBadgeFraction,
                aspectRatio: style.effectiveBadgeAspectRatio
            )
            : nil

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

        // Data, functional (non-finder), and baked-in logo modules
        var modulesPath = Path()
        for y in 0..<matrix.size {
            for x in 0..<matrix.size {
                guard isRenderedDark(x: x, y: y, plateCutout: plateCutout, bakedOverlay: bakedOverlay) else {
                    continue
                }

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
                    let top = isRenderedDark(x: x, y: y - 1, plateCutout: plateCutout, bakedOverlay: bakedOverlay)
                    let right = isRenderedDark(x: x + 1, y: y, plateCutout: plateCutout, bakedOverlay: bakedOverlay)
                    let bottom = isRenderedDark(x: x, y: y + 1, plateCutout: plateCutout, bakedOverlay: bakedOverlay)
                    let left = isRenderedDark(x: x - 1, y: y, plateCutout: plateCutout, bakedOverlay: bakedOverlay)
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

        // Three 7x7 finder eyes
        var eyePath = Path()
        for origin in matrix.finderOrigins {
            let ox = metrics.qrOriginX + Double(origin.x) * unit
            let oy = metrics.qrOriginY + Double(origin.y) * unit
            addFinderEye(to: &eyePath, x: ox, y: oy, unit: unit, style: style.eyeStyle)
        }
        context.fill(eyePath, with: eyeShading, style: FillStyle(eoFill: true))

        // Center plate badge (skipped in Baked Into Dots mode)
        if style.hasActiveBadge, !style.isBakedIntoModules, let cutout = plateCutout {
            let badgeW = Double(cutout.width) * unit
            let badgeH = Double(cutout.height) * unit
            let badgeRect = CGRect(
                x: metrics.qrOriginX + Double(cutout.minX) * unit,
                y: metrics.qrOriginY + Double(cutout.minY) * unit,
                width: badgeW,
                height: badgeH
            )
            let minSide = min(badgeW, badgeH)
            let isInvertedPlate = style.badgeInvert && (style.badgeKind == .shape)
            let plateShading: GraphicsContext.Shading = isInvertedPlate
                ? fgShading
                : .color(style.backgroundColor.swiftUIColor)

            let platePath: Path
            if style.badgeShape == .circle {
                let circleRect = CGRect(
                    x: badgeRect.midX - minSide / 2,
                    y: badgeRect.midY - minSide / 2,
                    width: minSide,
                    height: minSide
                )
                platePath = Path(ellipseIn: circleRect)
            } else {
                platePath = Path(roundedRect: badgeRect, cornerRadius: minSide * 0.22, style: .continuous)
            }
            context.fill(platePath, with: plateShading)

            switch style.badgeKind {
            case .none:
                break
            case .shape:
                let inset = minSide * 0.14
                let innerSide = min(badgeW - inset * 2, badgeH - inset * 2)
                let shapeRect = CGRect(
                    x: badgeRect.midX - innerSide / 2,
                    y: badgeRect.midY - innerSide / 2,
                    width: innerSide,
                    height: innerSide
                )
                let shapePath = QRBadgeProcessor.builtInSwiftUIPath(for: style.badgeBuiltInShape, in: shapeRect)
                let shapeShading: GraphicsContext.Shading = isInvertedPlate
                    ? .color(style.backgroundColor.swiftUIColor)
                    : fgShading
                let eo = style.badgeBuiltInShape == .pulse || style.badgeBuiltInShape == .leaf
                context.fill(shapePath, with: shapeShading, style: FillStyle(eoFill: eo))

            case .text:
                let label = style.badgeText.trimmingCharacters(in: .whitespacesAndNewlines)
                let fontSize = minSide * (label.count <= 2 ? 0.56 : 0.36)
                let text = Text(label)
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .foregroundColor(style.foregroundColor.swiftUIColor)
                context.draw(text, at: CGPoint(x: badgeRect.midX, y: badgeRect.midY), anchor: .center)

            case .image:
                if let badgeImage {
                    let inset = minSide * 0.11
                    let imgBox = badgeRect.insetBy(dx: inset, dy: inset)
                    let clipPath: Path
                    if style.badgeShape == .circle {
                        let d = min(imgBox.width, imgBox.height)
                        clipPath = Path(ellipseIn: CGRect(
                            x: imgBox.midX - d / 2,
                            y: imgBox.midY - d / 2,
                            width: d,
                            height: d
                        ))
                    } else {
                        clipPath = Path(roundedRect: imgBox, cornerRadius: min(imgBox.width, imgBox.height) * 0.14, style: .continuous)
                    }

                    context.drawLayer { layerCtx in
                        layerCtx.clip(to: clipPath)
                        let resolved = layerCtx.resolve(Image(decorative: badgeImage, scale: 1))
                        let imgSize = CGSize(width: badgeImage.width, height: badgeImage.height)
                        // Aspect-fit preserves the logo's exact proportions without cropping!
                        let fitted = aspectFitRect(for: imgSize, in: imgBox)
                        layerCtx.draw(resolved, in: fitted)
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

    private func isRenderedDark(
        x: Int,
        y: Int,
        plateCutout: QRCutoutRect?,
        bakedOverlay: QRBakedModuleOverlay?
    ) -> Bool {
        guard x >= 0, x < matrix.size, y >= 0, y < matrix.size else { return false }
        let role = matrix.role(x: x, y: y)
        if role == .finder || role == .separator { return false }
        if let bakedOverlay {
            return bakedOverlay.effectiveDark(matrix: matrix, x: x, y: y)
        }
        if let plateCutout, plateCutout.contains(x: x, y: y) { return false }
        return matrix.isDark(x: x, y: y)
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

    private func aspectFitRect(for imageSize: CGSize, in target: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return target }
        let scale = min(target.width / imageSize.width, target.height / imageSize.height)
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
