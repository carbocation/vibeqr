import CoreGraphics
import SwiftUI

#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum QRExportSize: Int, CaseIterable, Identifiable, Codable, Sendable {
    case small = 512
    case standard = 1024
    case large = 2048
    case print = 4096

    var id: Int { rawValue }

    var title: String {
        "\(rawValue) px"
    }
}

enum QRExportError: LocalizedError {
    case renderFailed
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .renderFailed:
            return "The QR code image could not be rendered."
        case .encodingFailed:
            return "The QR code could not be encoded."
        }
    }
}

@MainActor
enum QRExporter {
    static func cgImage(
        matrix: QRMatrix,
        style: QRStyleConfiguration,
        pixelSize: Int
    ) throws -> CGImage {
        let metrics = QRSVGRenderer.layout(for: matrix, style: style)
        let width = CGFloat(pixelSize)
        let height = round(width * CGFloat(metrics.canvasHeight / max(metrics.canvasWidth, 1)))

        let content = QRCodeCanvasView(matrix: matrix, style: style)
            .frame(width: width, height: height)

        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(width: width, height: height)
        renderer.scale = 1
        renderer.isOpaque = !style.transparentBackground && style.frameStyle == .none

        guard let image = renderer.cgImage else {
            throw QRExportError.renderFailed
        }
        return image
    }

    static func pngData(
        matrix: QRMatrix,
        style: QRStyleConfiguration,
        pixelSize: Int = 1024
    ) throws -> Data {
        let image = try cgImage(matrix: matrix, style: style, pixelSize: pixelSize)

        #if os(macOS)
        let representation = NSBitmapImageRep(cgImage: image)
        guard let data = representation.representation(using: .png, properties: [:]) else {
            throw QRExportError.encodingFailed
        }
        return data
        #else
        guard let data = UIImage(cgImage: image).pngData() else {
            throw QRExportError.encodingFailed
        }
        return data
        #endif
    }

    static func svgData(
        matrix: QRMatrix,
        style: QRStyleConfiguration,
        pixelSize: Int = 1024
    ) throws -> Data {
        let svg = QRSVGRenderer.renderSVG(matrix: matrix, style: style, pixelSize: pixelSize)
        guard let data = svg.data(using: .utf8) else {
            throw QRExportError.encodingFailed
        }
        return data
    }
}
