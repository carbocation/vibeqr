import Foundation
import SwiftUI

/// Platform-neutral sRGB color representation so style models stay Codable, Sendable, and easy to mirror in JS.
struct QRRGBColor: Equatable, Hashable, Codable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }

    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else {
            return nil
        }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0
        )
    }

    var hexString: String {
        let r = Int(round(red * 255))
        let g = Int(round(green * 255))
        let b = Int(round(blue * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue)
    }

    /// WCAG 2.1 relative luminance in `[0, 1]`.
    var relativeLuminance: Double {
        func linearize(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(red) + 0.7152 * linearize(green) + 0.0722 * linearize(blue)
    }

    /// WCAG 2.1 contrast ratio against another color (`1.0` to `21.0`).
    func contrastRatio(against other: QRRGBColor) -> Double {
        let l1 = relativeLuminance
        let l2 = other.relativeLuminance
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    static let black = QRRGBColor(red: 0.06, green: 0.07, blue: 0.09)
    static let pureBlack = QRRGBColor(red: 0, green: 0, blue: 0)
    static let white = QRRGBColor(red: 1, green: 1, blue: 1)
}

enum QRModuleStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case square
    case rounded
    case dots
    case connected
    case diamond
    case classy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .square: "Classic"
        case .rounded: "Rounded"
        case .dots: "Dots"
        case .connected: "Liquid"
        case .diamond: "Diamond"
        case .classy: "Leaf"
        }
    }
}

enum QREyeStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case square
    case rounded
    case circle
    case leaf

    var id: String { rawValue }

    var title: String {
        switch self {
        case .square: "Square"
        case .rounded: "Rounded"
        case .circle: "Circle"
        case .leaf: "Leaf"
        }
    }
}

enum QRGradientDirection: String, CaseIterable, Identifiable, Codable, Sendable {
    case diagonal
    case vertical
    case horizontal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .diagonal: "Diagonal"
        case .vertical: "Vertical"
        case .horizontal: "Horizontal"
        }
    }
}

enum QRFrameStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case card
    case banner

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: "None"
        case .card: "Card"
        case .banner: "Banner"
        }
    }
}

enum QRBadgeKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case text
    case image

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: "None"
        case .text: "Emoji / Text"
        case .image: "Logo Image"
        }
    }
}

enum QRBadgeShape: String, CaseIterable, Identifiable, Codable, Sendable {
    case roundedSquare
    case circle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .roundedSquare: "Rounded"
        case .circle: "Circle"
        }
    }
}

struct QRStyleConfiguration: Equatable, Sendable {
    var errorCorrection: QRErrorCorrectionLevel = .medium
    var moduleStyle: QRModuleStyle = .connected
    var eyeStyle: QREyeStyle = .rounded

    var foregroundColor: QRRGBColor = QRRGBColor(red: 0.08, green: 0.09, blue: 0.14)
    var useGradient: Bool = false
    var gradientEndColor: QRRGBColor = QRRGBColor(red: 0.16, green: 0.45, blue: 0.85)
    var gradientDirection: QRGradientDirection = .diagonal

    var useCustomEyeColor: Bool = false
    var eyeColor: QRRGBColor = QRRGBColor(red: 0.16, green: 0.45, blue: 0.85)

    var backgroundColor: QRRGBColor = .white
    var transparentBackground: Bool = false

    var quietZone: Int = 4

    var frameStyle: QRFrameStyle = .none
    var frameCaption: String = "SCAN ME"

    var badgeKind: QRBadgeKind = .none
    var badgeText: String = "✨"
    var badgeShape: QRBadgeShape = .roundedSquare
    var badgeScale: Double = 0.20
    var badgeImageData: Data? = nil
    var badgeImageName: String? = nil

    var hasActiveBadge: Bool {
        switch badgeKind {
        case .none:
            return false
        case .text:
            return !badgeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .image:
            return badgeImageData != nil
        }
    }

    /// Automatically uses High error correction when a center badge is active
    /// so clearing center modules never breaks scannability.
    var effectiveErrorCorrection: QRErrorCorrectionLevel {
        hasActiveBadge ? .high : errorCorrection
    }

    var effectiveBadgeFraction: Double {
        hasActiveBadge ? min(max(badgeScale, 0.12), 0.26) : 0
    }

    /// Lowest WCAG contrast ratio across active foreground colors vs background.
    var minimumContrastRatio: Double {
        let primary = foregroundColor.contrastRatio(against: backgroundColor)
        var lowest = primary
        if useGradient {
            lowest = min(lowest, gradientEndColor.contrastRatio(against: backgroundColor))
        }
        if useCustomEyeColor {
            lowest = min(lowest, eyeColor.contrastRatio(against: backgroundColor))
        }
        return lowest
    }

    /// True if foreground is lighter than background (inverted polarity).
    var isInvertedPolarity: Bool {
        let fgLum = useGradient
            ? max(foregroundColor.relativeLuminance, gradientEndColor.relativeLuminance)
            : foregroundColor.relativeLuminance
        return fgLum > backgroundColor.relativeLuminance
    }

    var scannabilityWarnings: [String] {
        var warnings: [String] = []
        if !transparentBackground {
            if minimumContrastRatio < 3.0 {
                warnings.append("Low contrast (\(String(format: "%.1f", minimumContrastRatio)):1). Aim for at least 4.5:1.")
            } else if minimumContrastRatio < 4.5 {
                warnings.append("Moderate contrast (\(String(format: "%.1f", minimumContrastRatio)):1). May struggle in dim light.")
            }
            if isInvertedPolarity {
                warnings.append("Light-on-dark codes scan on modern phones, but some older readers expect dark-on-light.")
            }
        }
        if quietZone < 2 {
            warnings.append("Quiet zone under 2 modules can make cameras miss the code boundary.")
        }
        if hasActiveBadge && badgeScale > 0.24 {
            warnings.append("Large center badges reduce error-correction headroom.")
        }
        return warnings
    }
}

struct QRStylePreset: Identifiable, Sendable {
    let id: String
    let name: String
    let swatchStart: QRRGBColor
    let swatchEnd: QRRGBColor
    let swatchBackground: QRRGBColor
    let apply: @Sendable (inout QRStyleConfiguration) -> Void

    static let all: [QRStylePreset] = [
        QRStylePreset(
            id: "classic",
            name: "Classic",
            swatchStart: .pureBlack,
            swatchEnd: .pureBlack,
            swatchBackground: .white
        ) { style in
            style.moduleStyle = .square
            style.eyeStyle = .square
            style.foregroundColor = .pureBlack
            style.useGradient = false
            style.useCustomEyeColor = false
            style.backgroundColor = .white
            style.transparentBackground = false
        },
        QRStylePreset(
            id: "ink",
            name: "Modern Ink",
            swatchStart: QRRGBColor(hex: "141724")!,
            swatchEnd: QRRGBColor(hex: "141724")!,
            swatchBackground: .white
        ) { style in
            style.moduleStyle = .connected
            style.eyeStyle = .rounded
            style.foregroundColor = QRRGBColor(hex: "141724")!
            style.useGradient = false
            style.useCustomEyeColor = false
            style.backgroundColor = .white
            style.transparentBackground = false
        },
        QRStylePreset(
            id: "ocean",
            name: "Ocean",
            swatchStart: QRRGBColor(hex: "0F2C59")!,
            swatchEnd: QRRGBColor(hex: "0D9488")!,
            swatchBackground: QRRGBColor(hex: "F8FAFC")!
        ) { style in
            style.moduleStyle = .dots
            style.eyeStyle = .circle
            style.foregroundColor = QRRGBColor(hex: "0F2C59")!
            style.useGradient = true
            style.gradientEndColor = QRRGBColor(hex: "0D9488")!
            style.gradientDirection = .diagonal
            style.useCustomEyeColor = true
            style.eyeColor = QRRGBColor(hex: "0F2C59")!
            style.backgroundColor = QRRGBColor(hex: "F8FAFC")!
            style.transparentBackground = false
        },
        QRStylePreset(
            id: "sunset",
            name: "Sunset",
            swatchStart: QRRGBColor(hex: "9D174D")!,
            swatchEnd: QRRGBColor(hex: "EA580C")!,
            swatchBackground: QRRGBColor(hex: "FFFBF7")!
        ) { style in
            style.moduleStyle = .classy
            style.eyeStyle = .leaf
            style.foregroundColor = QRRGBColor(hex: "9D174D")!
            style.useGradient = true
            style.gradientEndColor = QRRGBColor(hex: "EA580C")!
            style.gradientDirection = .diagonal
            style.useCustomEyeColor = true
            style.eyeColor = QRRGBColor(hex: "831843")!
            style.backgroundColor = QRRGBColor(hex: "FFFBF7")!
            style.transparentBackground = false
        },
        QRStylePreset(
            id: "forest",
            name: "Forest",
            swatchStart: QRRGBColor(hex: "14532D")!,
            swatchEnd: QRRGBColor(hex: "15803D")!,
            swatchBackground: QRRGBColor(hex: "F7FDF9")!
        ) { style in
            style.moduleStyle = .rounded
            style.eyeStyle = .rounded
            style.foregroundColor = QRRGBColor(hex: "14532D")!
            style.useGradient = true
            style.gradientEndColor = QRRGBColor(hex: "15803D")!
            style.gradientDirection = .vertical
            style.useCustomEyeColor = false
            style.backgroundColor = QRRGBColor(hex: "F7FDF9")!
            style.transparentBackground = false
        },
        QRStylePreset(
            id: "midnight",
            name: "Midnight",
            swatchStart: QRRGBColor(hex: "F8FAFC")!,
            swatchEnd: QRRGBColor(hex: "93C5FD")!,
            swatchBackground: QRRGBColor(hex: "0F172A")!
        ) { style in
            style.moduleStyle = .connected
            style.eyeStyle = .rounded
            style.foregroundColor = QRRGBColor(hex: "F8FAFC")!
            style.useGradient = true
            style.gradientEndColor = QRRGBColor(hex: "93C5FD")!
            style.gradientDirection = .diagonal
            style.useCustomEyeColor = false
            style.backgroundColor = QRRGBColor(hex: "0F172A")!
            style.transparentBackground = false
        }
    ]
}
