import CoreGraphics
import Foundation
import Vision

enum QRScanVerificationState: Equatable, Sendable {
    case idle
    case checking
    case verified
    case mismatch(decoded: String)
    case unreadable
}

/// Real-time on-device scannability check using Apple's Vision framework.
/// Renders the styled QR code and verifies that `VNDetectBarcodesRequest` decodes back
/// the exact expected payload string.
enum QRScanVerifier {
    @MainActor
    static func verify(
        matrix: QRMatrix,
        style: QRStyleConfiguration,
        expectedPayload: String
    ) async -> QRScanVerificationState {
        // Composite transparent QR codes over white for verification (simulating print/light surfaces).
        var verifyStyle = style
        if verifyStyle.transparentBackground {
            verifyStyle.transparentBackground = false
        }

        guard let cgImage = try? QRExporter.cgImage(
            matrix: matrix,
            style: verifyStyle,
            pixelSize: 512
        ) else {
            return .unreadable
        }

        return await detectPayload(in: cgImage, expectedPayload: expectedPayload)
    }

    nonisolated static func detectPayload(
        in cgImage: CGImage,
        expectedPayload: String
    ) async -> QRScanVerificationState {
        await Task.detached(priority: .userInitiated) {
            let decoded = decodeQRPayloads(from: cgImage)
            if decoded.contains(expectedPayload) {
                return QRScanVerificationState.verified
            }
            if let first = decoded.first {
                return QRScanVerificationState.mismatch(decoded: first)
            }
            return QRScanVerificationState.unreadable
        }.value
    }

    nonisolated static func decodeQRPayloads(from cgImage: CGImage) -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
            let observations = request.results ?? []
            return observations.compactMap(\.payloadStringValue)
        } catch {
            return []
        }
    }
}
