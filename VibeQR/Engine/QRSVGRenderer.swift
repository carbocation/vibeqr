import Foundation

/// Pure vector SVG generator for styled QR codes.
/// Mirrors `docs/qr-renderer.js` 1:1 so exported SVGs are identical on macOS, iOS, and Web.
enum QRSVGRenderer {
    struct LayoutMetrics: Sendable {
        let totalModules: Double
        let qrOriginX: Double
        let qrOriginY: Double
        let canvasWidth: Double
        let canvasHeight: Double
        let cardPadding: Double
        let bannerHeight: Double
        let cornerRadius: Double
    }

    static func layout(for matrix: QRMatrix, style: QRStyleConfiguration) -> LayoutMetrics {
        let quiet = Double(max(0, style.quietZone))
        let totalModules = Double(matrix.size) + quiet * 2
        let unit = 10.0 // 10 SVG units per module for crisp integer-friendly math
        let qrSpan = totalModules * unit
        let caption = style.frameCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCaption = !caption.isEmpty

        switch style.frameStyle {
        case .none:
            return LayoutMetrics(
                totalModules: totalModules,
                qrOriginX: quiet * unit,
                qrOriginY: quiet * unit,
                canvasWidth: qrSpan,
                canvasHeight: qrSpan,
                cardPadding: 0,
                bannerHeight: 0,
                cornerRadius: 0
            )
        case .card:
            let pad = max(20.0, qrSpan * 0.05)
            let banner = hasCaption ? max(44.0, qrSpan * 0.14) : 0
            return LayoutMetrics(
                totalModules: totalModules,
                qrOriginX: pad + quiet * unit,
                qrOriginY: pad + quiet * unit,
                canvasWidth: qrSpan + pad * 2,
                canvasHeight: qrSpan + pad * 2 + banner,
                cardPadding: pad,
                bannerHeight: banner,
                cornerRadius: max(18.0, qrSpan * 0.06)
            )
        case .banner:
            let pad = max(18.0, qrSpan * 0.045)
            let banner = max(54.0, qrSpan * 0.16)
            return LayoutMetrics(
                totalModules: totalModules,
                qrOriginX: pad + quiet * unit,
                qrOriginY: pad + quiet * unit,
                canvasWidth: qrSpan + pad * 2,
                canvasHeight: qrSpan + pad * 2 + banner,
                cardPadding: pad,
                bannerHeight: banner,
                cornerRadius: max(20.0, qrSpan * 0.065)
            )
        }
    }

    static func renderSVG(
        matrix: QRMatrix,
        style: QRStyleConfiguration,
        pixelSize: Int = 1024
    ) -> String {
        let metrics = layout(for: matrix, style: style)
        let unit = 10.0
        let cutout = matrix.centerCutoutRange(badgeFraction: style.effectiveBadgeFraction)

        let scaleFactor = Double(pixelSize) / metrics.canvasWidth
        let outW = pixelSize
        let outH = Int(round(metrics.canvasHeight * scaleFactor))

        var svg = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(fmt(metrics.canvasWidth)) \(fmt(metrics.canvasHeight))" width="\(outW)" height="\(outH)" role="img" aria-label="QR Code">
        """

        // Defs (gradient + badge clip)
        var defs = ""
        if style.useGradient {
            let (x1, y1, x2, y2): (String, String, String, String)
            switch style.gradientDirection {
            case .diagonal: (x1, y1, x2, y2) = ("0%", "0%", "100%", "100%")
            case .vertical: (x1, y1, x2, y2) = ("0%", "0%", "0%", "100%")
            case .horizontal: (x1, y1, x2, y2) = ("0%", "0%", "100%", "0%")
            }
            defs += """
            <linearGradient id="qr-fg" x1="\(x1)" y1="\(y1)" x2="\(x2)" y2="\(y2)">
              <stop offset="0%" stop-color="\(style.foregroundColor.hexString)"/>
              <stop offset="100%" stop-color="\(style.gradientEndColor.hexString)"/>
            </linearGradient>
            """
        }

        let badgeRect = computeBadgeRect(matrix: matrix, style: style, metrics: metrics, unit: unit)
        if let rect = badgeRect, style.badgeKind == .image {
            let inset = rect.size * 0.12
            let imgSize = rect.size - inset * 2
            let imgX = rect.x + inset
            let imgY = rect.y + inset
            if style.badgeShape == .circle {
                defs += """
                <clipPath id="badge-clip"><circle cx="\(fmt(rect.x + rect.size / 2))" cy="\(fmt(rect.y + rect.size / 2))" r="\(fmt(imgSize / 2))"/></clipPath>
                """
            } else {
                let cr = imgSize * 0.18
                defs += """
                <clipPath id="badge-clip"><rect x="\(fmt(imgX))" y="\(fmt(imgY))" width="\(fmt(imgSize))" height="\(fmt(imgSize))" rx="\(fmt(cr))"/></clipPath>
                """
            }
        }

        if !defs.isEmpty {
            svg += "\n  <defs>\n    \(defs)\n  </defs>"
        }

        let fgFill = style.useGradient ? "url(#qr-fg)" : style.foregroundColor.hexString
        let eyeFill = style.useCustomEyeColor ? style.eyeColor.hexString : fgFill

        // Background & Frame
        if style.frameStyle == .none {
            if !style.transparentBackground {
                svg += "\n  <rect width=\"\(fmt(metrics.canvasWidth))\" height=\"\(fmt(metrics.canvasHeight))\" fill=\"\(style.backgroundColor.hexString)\"/>"
            }
        } else {
            let bgHex = style.backgroundColor.hexString
            let strokeColor = style.foregroundColor.hexString
            if style.frameStyle == .card {
                svg += "\n  <rect x=\"1.5\" y=\"1.5\" width=\"\(fmt(metrics.canvasWidth - 3))\" height=\"\(fmt(metrics.canvasHeight - 3))\" rx=\"\(fmt(metrics.cornerRadius))\" fill=\"\(bgHex)\" stroke=\"\(strokeColor)\" stroke-opacity=\"0.18\" stroke-width=\"3\"/>"
            } else {
                // Banner style: full rounded card + bottom colored pill banner
                svg += "\n  <rect x=\"1.5\" y=\"1.5\" width=\"\(fmt(metrics.canvasWidth - 3))\" height=\"\(fmt(metrics.canvasHeight - 3))\" rx=\"\(fmt(metrics.cornerRadius))\" fill=\"\(bgHex)\" stroke=\"\(strokeColor)\" stroke-opacity=\"0.18\" stroke-width=\"3\"/>"
                let pillPadX = metrics.cardPadding
                let pillY = metrics.canvasHeight - metrics.bannerHeight
                let pillW = metrics.canvasWidth - pillPadX * 2
                let pillH = metrics.bannerHeight - metrics.cardPadding * 0.7
                svg += "\n  <rect x=\"\(fmt(pillPadX))\" y=\"\(fmt(pillY))\" width=\"\(fmt(pillW))\" height=\"\(fmt(pillH))\" rx=\"\(fmt(pillH * 0.38))\" fill=\"\(fgFill)\"/>"
            }
        }

        // Data & functional (non-finder) modules
        var modulePaths = ""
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
                    // Slight 0.08 bleed prevents anti-aliased seams between adjacent squares
                    modulePaths += "M\(fmt(px - 0.04)) \(fmt(py - 0.04))h\(fmt(unit + 0.08))v\(fmt(unit + 0.08))h\(fmt(-(unit + 0.08)))z"

                case .rounded:
                    modulePaths += roundedRectPath(x: px + 0.5, y: py + 0.5, w: unit - 1.0, h: unit - 1.0, tl: 2.8, tr: 2.8, br: 2.8, bl: 2.8)

                case .dots:
                    let cx = px + unit * 0.5
                    let cy = py + unit * 0.5
                    let r = unit * 0.43
                    modulePaths += circlePath(cx: cx, cy: cy, r: r)

                case .connected:
                    let top = isConnectedNeighbor(matrix: matrix, x: x, y: y - 1, cutout: cutout)
                    let right = isConnectedNeighbor(matrix: matrix, x: x + 1, y: y, cutout: cutout)
                    let bottom = isConnectedNeighbor(matrix: matrix, x: x, y: y + 1, cutout: cutout)
                    let left = isConnectedNeighbor(matrix: matrix, x: x - 1, y: y, cutout: cutout)
                    let r = unit * 0.44
                    modulePaths += roundedRectPath(
                        x: px - 0.04,
                        y: py - 0.04,
                        w: unit + 0.08,
                        h: unit + 0.08,
                        tl: (!top && !left) ? r : 0,
                        tr: (!top && !right) ? r : 0,
                        br: (!bottom && !right) ? r : 0,
                        bl: (!bottom && !left) ? r : 0
                    )

                case .diamond:
                    let cx = px + unit * 0.5
                    let cy = py + unit * 0.5
                    let half = unit * 0.48
                    modulePaths += "M\(fmt(cx)) \(fmt(cy - half))L\(fmt(cx + half)) \(fmt(cy))L\(fmt(cx)) \(fmt(cy + half))L\(fmt(cx - half)) \(fmt(cy))z"

                case .classy:
                    modulePaths += roundedRectPath(
                        x: px + 0.3,
                        y: py + 0.3,
                        w: unit - 0.6,
                        h: unit - 0.6,
                        tl: 4.2,
                        tr: 0.8,
                        br: 4.2,
                        bl: 0.8
                    )
                }
            }
        }

        if !modulePaths.isEmpty {
            svg += "\n  <path d=\"\(modulePaths)\" fill=\"\(fgFill)\"/>"
        }

        // Finder patterns (3 eyes)
        var eyePaths = ""
        for origin in matrix.finderOrigins {
            let ox = metrics.qrOriginX + Double(origin.x) * unit
            let oy = metrics.qrOriginY + Double(origin.y) * unit
            eyePaths += finderEyeSVGPath(x: ox, y: oy, unit: unit, style: style.eyeStyle)
        }
        svg += "\n  <path d=\"\(eyePaths)\" fill=\"\(eyeFill)\" fill-rule=\"evenodd\"/>"

        // Center badge
        if let rect = badgeRect {
            let plateBg = style.backgroundColor.hexString
            if style.badgeShape == .circle {
                let cx = rect.x + rect.size / 2
                let cy = rect.y + rect.size / 2
                svg += "\n  <circle cx=\"\(fmt(cx))\" cy=\"\(fmt(cy))\" r=\"\(fmt(rect.size / 2))\" fill=\"\(plateBg)\"/>"
            } else {
                let cr = rect.size * 0.22
                svg += "\n  <rect x=\"\(fmt(rect.x))\" y=\"\(fmt(rect.y))\" width=\"\(fmt(rect.size))\" height=\"\(fmt(rect.size))\" rx=\"\(fmt(cr))\" fill=\"\(plateBg)\"/>"
            }

            switch style.badgeKind {
            case .none:
                break
            case .text:
                let label = style.badgeText.trimmingCharacters(in: .whitespacesAndNewlines)
                let fontSize = rect.size * (label.count <= 2 ? 0.56 : 0.36)
                svg += "\n  <text x=\"\(fmt(rect.x + rect.size / 2))\" y=\"\(fmt(rect.y + rect.size / 2))\" text-anchor=\"middle\" dominant-baseline=\"central\" font-family=\"-apple-system, BlinkMacSystemFont, 'SF Pro Rounded', system-ui, sans-serif\" font-weight=\"700\" font-size=\"\(fmt(fontSize))\" fill=\"\(style.foregroundColor.hexString)\">\(escapeXML(label))</text>"
            case .image:
                if let imageData = style.badgeImageData {
                    let mime = detectImageMimeType(imageData)
                    let base64 = imageData.base64EncodedString()
                    let inset = rect.size * 0.12
                    let imgSize = rect.size - inset * 2
                    svg += "\n  <image href=\"data:\(mime);base64,\(base64)\" x=\"\(fmt(rect.x + inset))\" y=\"\(fmt(rect.y + inset))\" width=\"\(fmt(imgSize))\" height=\"\(fmt(imgSize))\" preserveAspectRatio=\"xMidYMid slice\" clip-path=\"url(#badge-clip)\"/>"
                }
            }
        }

        // Frame caption text
        let caption = style.frameCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        if style.frameStyle != .none && !caption.isEmpty {
            let textColor = style.frameStyle == .banner
                ? style.backgroundColor.hexString
                : style.foregroundColor.hexString
            let textY: Double
            let fontSize: Double
            if style.frameStyle == .banner {
                let pillY = metrics.canvasHeight - metrics.bannerHeight
                let pillH = metrics.bannerHeight - metrics.cardPadding * 0.7
                textY = pillY + pillH * 0.52
                fontSize = pillH * 0.44
            } else {
                textY = metrics.canvasHeight - metrics.cardPadding - metrics.bannerHeight * 0.42
                fontSize = metrics.bannerHeight * 0.42
            }
            svg += "\n  <text x=\"\(fmt(metrics.canvasWidth / 2))\" y=\"\(fmt(textY))\" text-anchor=\"middle\" dominant-baseline=\"central\" font-family=\"-apple-system, BlinkMacSystemFont, 'SF Pro Rounded', system-ui, sans-serif\" font-weight=\"700\" letter-spacing=\"\(fmt(fontSize * 0.08))\" font-size=\"\(fmt(fontSize))\" fill=\"\(textColor)\">\(escapeXML(caption))</text>"
        }

        svg += "\n</svg>\n"
        return svg
    }

    // MARK: - Helpers

    private struct SquareRect {
        let x: Double
        let y: Double
        let size: Double
    }

    private static func computeBadgeRect(
        matrix: QRMatrix,
        style: QRStyleConfiguration,
        metrics: LayoutMetrics,
        unit: Double
    ) -> SquareRect? {
        guard style.hasActiveBadge,
              let cutout = matrix.centerCutoutRange(badgeFraction: style.effectiveBadgeFraction) else {
            return nil
        }
        let spanModules = Double(cutout.upperBound - cutout.lowerBound + 1)
        let size = spanModules * unit
        let x = metrics.qrOriginX + Double(cutout.lowerBound) * unit
        let y = metrics.qrOriginY + Double(cutout.lowerBound) * unit
        return SquareRect(x: x, y: y, size: size)
    }

    private static func isConnectedNeighbor(
        matrix: QRMatrix,
        x: Int,
        y: Int,
        cutout: ClosedRange<Int>?
    ) -> Bool {
        guard matrix.isDark(x: x, y: y) else { return false }
        let role = matrix.role(x: x, y: y)
        if role == .finder || role == .separator { return false }
        if let cutout, cutout.contains(x), cutout.contains(y) { return false }
        return true
    }

    private static func finderEyeSVGPath(x: Double, y: Double, unit: Double, style: QREyeStyle) -> String {
        let outer = 7.0 * unit
        let innerRing = 5.0 * unit
        let pupil = 3.0 * unit

        switch style {
        case .square:
            return rectPath(x: x, y: y, w: outer, h: outer)
                + rectPath(x: x + unit, y: y + unit, w: innerRing, h: innerRing)
                + rectPath(x: x + 2 * unit, y: y + 2 * unit, w: pupil, h: pupil)

        case .rounded:
            return roundedRectPath(x: x, y: y, w: outer, h: outer, tl: 2.0 * unit, tr: 2.0 * unit, br: 2.0 * unit, bl: 2.0 * unit)
                + roundedRectPath(x: x + unit, y: y + unit, w: innerRing, h: innerRing, tl: 1.2 * unit, tr: 1.2 * unit, br: 1.2 * unit, bl: 1.2 * unit)
                + roundedRectPath(x: x + 2 * unit, y: y + 2 * unit, w: pupil, h: pupil, tl: 0.85 * unit, tr: 0.85 * unit, br: 0.85 * unit, bl: 0.85 * unit)

        case .circle:
            let cx = x + 3.5 * unit
            let cy = y + 3.5 * unit
            return circlePath(cx: cx, cy: cy, r: 3.5 * unit)
                + circlePath(cx: cx, cy: cy, r: 2.5 * unit)
                + circlePath(cx: cx, cy: cy, r: 1.5 * unit)

        case .leaf:
            return roundedRectPath(x: x, y: y, w: outer, h: outer, tl: 2.6 * unit, tr: 2.6 * unit, br: 0.5 * unit, bl: 2.6 * unit)
                + roundedRectPath(x: x + unit, y: y + unit, w: innerRing, h: innerRing, tl: 1.7 * unit, tr: 1.7 * unit, br: 0.3 * unit, bl: 1.7 * unit)
                + roundedRectPath(x: x + 2 * unit, y: y + 2 * unit, w: pupil, h: pupil, tl: 1.1 * unit, tr: 1.1 * unit, br: 0.25 * unit, bl: 1.1 * unit)
        }
    }

    private static func rectPath(x: Double, y: Double, w: Double, h: Double) -> String {
        "M\(fmt(x)) \(fmt(y))h\(fmt(w))v\(fmt(h))h\(fmt(-w))z"
    }

    private static func circlePath(cx: Double, cy: Double, r: Double) -> String {
        "M\(fmt(cx - r)) \(fmt(cy))a\(fmt(r)) \(fmt(r)) 0 1 0 \(fmt(r * 2)) 0a\(fmt(r)) \(fmt(r)) 0 1 0 \(fmt(-r * 2)) 0z"
    }

    private static func roundedRectPath(
        x: Double,
        y: Double,
        w: Double,
        h: Double,
        tl: Double,
        tr: Double,
        br: Double,
        bl: Double
    ) -> String {
        let maxR = min(w, h) * 0.5
        let rTL = min(tl, maxR)
        let rTR = min(tr, maxR)
        let rBR = min(br, maxR)
        let rBL = min(bl, maxR)

        var p = "M\(fmt(x + rTL)) \(fmt(y))"
        p += "H\(fmt(x + w - rTR))"
        if rTR > 0 { p += "A\(fmt(rTR)) \(fmt(rTR)) 0 0 1 \(fmt(x + w)) \(fmt(y + rTR))" }
        p += "V\(fmt(y + h - rBR))"
        if rBR > 0 { p += "A\(fmt(rBR)) \(fmt(rBR)) 0 0 1 \(fmt(x + w - rBR)) \(fmt(y + h))" }
        p += "H\(fmt(x + rBL))"
        if rBL > 0 { p += "A\(fmt(rBL)) \(fmt(rBL)) 0 0 1 \(fmt(x)) \(fmt(y + h - rBL))" }
        p += "V\(fmt(y + rTL))"
        if rTL > 0 { p += "A\(fmt(rTL)) \(fmt(rTL)) 0 0 1 \(fmt(x + rTL)) \(fmt(y))" }
        p += "Z"
        return p
    }

    private static func fmt(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        if rounded == rounded.rounded() {
            return String(Int(rounded))
        }
        return String(format: "%.2f", rounded)
            .replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression)
    }

    private static func escapeXML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func detectImageMimeType(_ data: Data) -> String {
        guard data.count >= 4 else { return "image/png" }
        let bytes = [UInt8](data.prefix(12))
        if bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 {
            return "image/png"
        }
        if bytes[0] == 0xFF, bytes[1] == 0xD8 {
            return "image/jpeg"
        }
        if bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46 {
            return "image/gif"
        }
        if data.count >= 12,
           bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
           bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50 {
            return "image/webp"
        }
        return "image/png"
    }
}
