import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import VibeQR

final class VibeQRTests: XCTestCase {
    // MARK: - QR Encoder & Vision Round-Trip Verification

    func testEncoderSelectsOptimalModes() throws {
        let numeric = try QREncoder.encode(text: "01234567890123456789", errorCorrection: .medium)
        XCTAssertEqual(numeric.mode, .numeric)
        XCTAssertEqual(numeric.version, 1)

        let alpha = try QREncoder.encode(text: "HTTPS://VIBEQR.DEV/HELLO", errorCorrection: .medium)
        XCTAssertEqual(alpha.mode, .alphanumeric)

        let byte = try QREncoder.encode(text: "https://github.com/carbocation/vibeqr ✨", errorCorrection: .medium)
        XCTAssertEqual(byte.mode, .byte)
    }

    func testEncoderRejectsEmptyAndOversizedPayloads() {
        XCTAssertThrowsError(try QREncoder.encode(text: "", errorCorrection: .medium)) { error in
            XCTAssertEqual(error as? QREncoderError, .emptyPayload)
        }

        let tooLong = String(repeating: "A", count: 5_000)
        XCTAssertThrowsError(try QREncoder.encode(text: tooLong, errorCorrection: .high)) { error in
            XCTAssertEqual(error as? QREncoderError, .dataTooLong)
        }
    }

    @MainActor
    func testVisionRoundTripAcrossVersionsAndErrorCorrectionLevels() async throws {
        let payloads: [(String, QRErrorCorrectionLevel)] = [
            ("1234567890", .low),
            ("HELLO WORLD 2026", .medium),
            ("https://github.com/carbocation/vibeqr", .quartile),
            ("UTF-8 Café 東京 🚀✨", .high),
            // Version 7+ exercises 18-bit version info pattern + multi-block RS interleaving
            (String(repeating: "VibeQR-OpenSource-MIT-", count: 10), .medium),
            // Version 10+ exercises multi-alignment pattern placement + long/short RS blocks
            (String(repeating: "0123456789abcdef", count: 22), .high)
        ]

        var style = QRStyleConfiguration()
        style.moduleStyle = .square
        style.eyeStyle = .square

        for (payload, ecl) in payloads {
            style.errorCorrection = ecl
            let matrix = try QREncoder.encode(text: payload, errorCorrection: ecl)
            let state = await QRScanVerifier.verify(
                matrix: matrix,
                style: style,
                expectedPayload: payload
            )
            XCTAssertEqual(
                state,
                .verified,
                "Failed Vision decode for payload length \(payload.count), v\(matrix.version), EC \(ecl.rawValue)"
            )
        }
    }

    @MainActor
    func testVisionRoundTripAcrossAllModuleAndEyeStyles() async throws {
        let payload = "https://github.com/carbocation/vibeqr"

        for moduleStyle in QRModuleStyle.allCases {
            for eyeStyle in QREyeStyle.allCases {
                var style = QRStyleConfiguration()
                style.moduleStyle = moduleStyle
                style.eyeStyle = eyeStyle
                style.errorCorrection = .medium

                let matrix = try QREncoder.encode(text: payload, errorCorrection: style.effectiveErrorCorrection)
                let state = await QRScanVerifier.verify(
                    matrix: matrix,
                    style: style,
                    expectedPayload: payload
                )
                XCTAssertEqual(
                    state,
                    .verified,
                    "Failed Vision decode for moduleStyle=\(moduleStyle.rawValue), eyeStyle=\(eyeStyle.rawValue)"
                )
            }
        }
    }

    @MainActor
    func testVisionRoundTripWithPresetsFramesAndCenterBadges() async throws {
        let payload = "WIFI:T:WPA;S:VibeGuest;P:secret\\;pass;;"

        // All curated presets
        for preset in QRStylePreset.all {
            var style = QRStyleConfiguration()
            preset.apply(&style)
            let matrix = try QREncoder.encode(text: payload, errorCorrection: style.effectiveErrorCorrection)
            let state = await QRScanVerifier.verify(
                matrix: matrix,
                style: style,
                expectedPayload: payload
            )
            XCTAssertEqual(state, .verified, "Preset \(preset.name) failed Vision decode")
        }

        // Frame banner + emoji center badge (auto-bumps EC to High)
        var framedBadgeStyle = QRStyleConfiguration()
        framedBadgeStyle.frameStyle = .banner
        framedBadgeStyle.frameCaption = "JOIN WI-FI"
        framedBadgeStyle.badgeKind = .text
        framedBadgeStyle.badgeText = "📶"
        framedBadgeStyle.badgeScale = 0.20
        XCTAssertEqual(framedBadgeStyle.effectiveErrorCorrection, .high)

        let badgeMatrix = try QREncoder.encode(
            text: payload,
            errorCorrection: framedBadgeStyle.effectiveErrorCorrection
        )
        let badgeState = await QRScanVerifier.verify(
            matrix: badgeMatrix,
            style: framedBadgeStyle,
            expectedPayload: payload
        )
        XCTAssertEqual(badgeState, .verified, "Framed QR with center emoji badge failed Vision decode")

        // Center image logo badge (wide 3:1 wordmark preserving aspect ratio)
        let wideLogo = try makeSampleLogoPNG(width: 240, height: 80)
        for renderStyle in QRBadgeRenderStyle.allCases {
            var logoStyle = QRStyleConfiguration()
            logoStyle.badgeKind = .image
            logoStyle.badgeImageData = wideLogo
            logoStyle.badgeImageAspectRatio = QRBadgeProcessor.aspectRatio(of: wideLogo)
            logoStyle.badgeRenderStyle = renderStyle
            logoStyle.badgeShape = .roundedSquare
            logoStyle.badgeScale = 0.22

            XCTAssertEqual(logoStyle.badgeImageAspectRatio, 3.0, accuracy: 0.01)

            let logoMatrix = try QREncoder.encode(
                text: payload,
                errorCorrection: logoStyle.effectiveErrorCorrection,
                minVersion: logoStyle.effectiveMinVersion
            )
            let cutout = try XCTUnwrap(
                logoMatrix.centerCutout(
                    badgeFraction: logoStyle.effectiveBadgeFraction,
                    aspectRatio: logoStyle.effectiveBadgeAspectRatio
                )
            )
            XCTAssertGreaterThan(cutout.width, cutout.height, "Wide 3:1 logo must produce a wider-than-tall cutout")

            let logoState = await QRScanVerifier.verify(
                matrix: logoMatrix,
                style: logoStyle,
                expectedPayload: payload
            )
            XCTAssertEqual(logoState, .verified, "Wide logo failed Vision decode in \(renderStyle.rawValue) mode")
        }

        // Built-in Heart & Heart ECG shapes in Two-Tone and Baked Into Dots modes
        for shape in [QRBuiltInShape.heart, .pulse] {
            for renderStyle in [QRBadgeRenderStyle.twoTone, .bakedIn] {
                var shapeStyle = QRStyleConfiguration()
                shapeStyle.badgeKind = .shape
                shapeStyle.badgeBuiltInShape = shape
                shapeStyle.badgeRenderStyle = renderStyle
                shapeStyle.badgeScale = 0.23
                let shapeMatrix = try QREncoder.encode(
                    text: payload,
                    errorCorrection: shapeStyle.effectiveErrorCorrection,
                    minVersion: shapeStyle.effectiveMinVersion
                )
                let state = await QRScanVerifier.verify(
                    matrix: shapeMatrix,
                    style: shapeStyle,
                    expectedPayload: payload
                )
                XCTAssertEqual(state, .verified, "Built-in shape \(shape.rawValue) failed Vision decode in \(renderStyle.rawValue) mode")

                let svg = QRSVGRenderer.renderSVG(matrix: shapeMatrix, style: shapeStyle, pixelSize: 1024)
                XCTAssertFalse(svg.contains("<image "), "Built-in shape SVG should stay 100% vector")
            }
        }
    }

    // MARK: - Payload Builders

    func testWiFiPayloadEscaping() {
        var draft = QRPayloadDraft()
        draft.kind = .wifi
        draft.wifiSSID = "Café;Home:5G"
        draft.wifiPassword = #"p@ss\word,"1""#
        draft.wifiEncryption = .wpa
        draft.wifiHidden = true

        XCTAssertEqual(
            draft.encodedString,
            #"WIFI:T:WPA;S:Café\;Home\:5G;P:p@ss\\word\,\"1\";H:true;;"#
        )
    }

    func testVCardPayloadFormatting() {
        var draft = QRPayloadDraft()
        draft.kind = .contact
        draft.contactFirstName = "Ada"
        draft.contactLastName = "Lovelace"
        draft.contactOrganization = "Babbage, Ltd."
        draft.contactPhone = "+1-555-0100"
        draft.contactEmail = "ada@example.org"

        let vcard = draft.encodedString
        XCTAssertTrue(vcard.hasPrefix("BEGIN:VCARD\nVERSION:3.0\n"))
        XCTAssertTrue(vcard.contains("N:Lovelace;Ada;;;"))
        XCTAssertTrue(vcard.contains("FN:Ada Lovelace"))
        XCTAssertTrue(vcard.contains(#"ORG:Babbage\, Ltd."#))
        XCTAssertTrue(vcard.hasSuffix("\nEND:VCARD"))
    }

    func testEmailAndSMSPayloadFormatting() {
        var emailDraft = QRPayloadDraft()
        emailDraft.kind = .email
        emailDraft.emailAddress = "hi@example.org"
        emailDraft.emailSubject = "Hello & Welcome"
        emailDraft.emailBody = "Line 1"
        XCTAssertEqual(
            emailDraft.encodedString,
            "mailto:hi@example.org?subject=Hello%20%26%20Welcome&body=Line%201"
        )

        var smsDraft = QRPayloadDraft()
        smsDraft.kind = .phoneOrSMS
        smsDraft.phoneMode = .sms
        smsDraft.phoneNumber = "+15550199"
        smsDraft.smsBody = "On my way!"
        XCTAssertEqual(smsDraft.encodedString, "SMSTO:+15550199:On my way!")
    }

    // MARK: - Contrast & Export

    func testContrastRatioAndWarnings() {
        XCTAssertEqual(QRRGBColor.pureBlack.contrastRatio(against: .white), 21.0, accuracy: 0.05)

        var style = QRStyleConfiguration()
        style.foregroundColor = QRRGBColor(hex: "CCCCCC")!
        style.backgroundColor = .white
        style.quietZone = 1
        XCTAssertFalse(style.scannabilityWarnings.isEmpty)
        XCTAssertTrue(style.scannabilityWarnings.contains { $0.contains("Low contrast") })
        XCTAssertTrue(style.scannabilityWarnings.contains { $0.contains("Quiet zone") })
    }

    @MainActor
    func testPNGAndSVGExports() throws {
        let matrix = try QREncoder.encode(text: "https://github.com/carbocation/vibeqr", errorCorrection: .medium)
        var style = QRStyleConfiguration()
        style.frameStyle = .none

        let png = try QRExporter.pngData(matrix: matrix, style: style, pixelSize: 512)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual((props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, 512)
        XCTAssertEqual((props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue, 512)

        style.frameStyle = .banner
        style.frameCaption = "SCAN <NOW> & GO"
        let svg = QRSVGRenderer.renderSVG(matrix: matrix, style: style, pixelSize: 1024)
        XCTAssertTrue(svg.hasPrefix("<svg "))
        XCTAssertTrue(svg.contains("SCAN &lt;NOW&gt; &amp; GO"))
        XCTAssertTrue(svg.contains("fill-rule=\"evenodd\""))
    }

    private func makeSampleLogoPNG(width: Int = 64, height: Int = 64) throws -> Data {
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(CGColor(red: 0.05, green: 0.16, blue: 0.34, alpha: 1))
        context.fill(CGRect(x: 4, y: 4, width: width - 8, height: height - 8))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }
}
