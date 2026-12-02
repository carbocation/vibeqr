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

    @MainActor
    func testBakedOverlayProtectsAlignmentModulesAndPreservesLogoAppearance() async throws {
        let payload = "https://github.com/carbocation/vibeqr"

        // Exact regression case: v7, EC H, centered 11x11 cutout, all-ones logo mask
        let matrix = try QREncoder.encode(text: payload, errorCorrection: .high, minVersion: 7)
        XCTAssertEqual(matrix.version, 7)
        XCTAssertEqual(matrix.size, 45)

        let center = matrix.size / 2
        let cutout = QRCutoutRect(
            minX: center - 5,
            maxX: center + 5,
            minY: center - 5,
            maxY: center + 5
        )
        let allOnes = [Bool](repeating: true, count: cutout.width * cutout.height)
        let overlay = QRBadgeProcessor.buildBakedOverlay(
            matrix: matrix,
            cutout: cutout,
            logoMask: allOnes
        )

        var alignmentInCutout = 0
        var overwrittenAlignment = 0
        var bakedDataInCutout = 0

        for y in 0..<matrix.size {
            for x in 0..<matrix.size {
                let idx = y * matrix.size + x
                let role = matrix.role(x: x, y: y)
                let inCutout = cutout.contains(x: x, y: y)
                let effectiveDark = overlay.effectiveDark(matrix: matrix, x: x, y: y)

                if role == .alignment {
                    if inCutout { alignmentInCutout += 1 }
                    XCTAssertFalse(overlay.bakedDark.contains(idx), "alignment (\(x),\(y)) must not be in bakedDark")
                    XCTAssertFalse(overlay.cleared.contains(idx), "alignment (\(x),\(y)) must not be in cleared")
                    if effectiveDark != matrix.isDark(x: x, y: y) {
                        overwrittenAlignment += 1
                    }
                } else if role == .data, inCutout {
                    XCTAssertTrue(overlay.bakedDark.contains(idx), "data module (\(x),\(y)) should be baked dark")
                    bakedDataInCutout += 1
                }
            }
        }

        XCTAssertEqual(alignmentInCutout, 25)
        XCTAssertEqual(overwrittenAlignment, 0)
        XCTAssertEqual(bakedDataInCutout, 11 * 11 - 25)
        XCTAssertEqual(overlay.cleared.count, 48)

        // Dark logo pixels coinciding with dark alignment edges preserve their 1-module halo
        var sparseMask = [Bool](repeating: false, count: 11 * 11)
        sparseMask[7 * 11 + 3] = true // (20, 24): dark outer-ring alignment corner
        let sparseOverlay = QRBadgeProcessor.buildBakedOverlay(
            matrix: matrix,
            cutout: cutout,
            logoMask: sparseMask
        )
        XCTAssertTrue(sparseOverlay.bakedDark.isEmpty)
        XCTAssertTrue(sparseOverlay.cleared.contains(25 * matrix.size + 19))
        XCTAssertFalse(sparseOverlay.cleared.contains(24 * matrix.size + 20))

        // Version 2 at max baked scale (0.30): halo reaches (16, 16), corner of v2's sole alignment pattern
        let v2 = try QREncoder.encode(text: "A", errorCorrection: .high, minVersion: 2)
        XCTAssertEqual(v2.version, 2)
        let v2Cutout = try XCTUnwrap(v2.centerCutout(badgeFraction: 0.30, aspectRatio: 1.0))
        let v2Ones = [Bool](repeating: true, count: v2Cutout.width * v2Cutout.height)
        let v2Overlay = QRBadgeProcessor.buildBakedOverlay(matrix: v2, cutout: v2Cutout, logoMask: v2Ones)
        XCTAssertEqual(v2.role(x: 16, y: 16), .alignment)
        XCTAssertFalse(v2Overlay.cleared.contains(16 * v2.size + 16))

        // Version 6 (default effectiveMinVersion for baked logos) keeps full logo uninterrupted
        let v6 = try QREncoder.encode(text: payload, errorCorrection: .high, minVersion: 6)
        XCTAssertEqual(v6.version, 6)
        let v6Cutout = try XCTUnwrap(v6.centerCutout(badgeFraction: 0.23, aspectRatio: 1.0))
        let v6Ones = [Bool](repeating: true, count: v6Cutout.width * v6Cutout.height)
        let v6Overlay = QRBadgeProcessor.buildBakedOverlay(matrix: v6, cutout: v6Cutout, logoMask: v6Ones)
        XCTAssertEqual(v6Overlay.bakedDark.count, v6Cutout.width * v6Cutout.height)

        // End-to-end Vision round-trip on v7 with baked-in shape and protected alignment
        var v7Style = QRStyleConfiguration()
        v7Style.badgeKind = .shape
        v7Style.badgeBuiltInShape = .heart
        v7Style.badgeRenderStyle = .bakedIn
        v7Style.badgeScale = 0.23
        let v7State = await QRScanVerifier.verify(
            matrix: matrix,
            style: v7Style,
            expectedPayload: payload
        )
        XCTAssertEqual(v7State, .verified, "v7 baked-in logo with protected alignment should decode via Vision")
    }

    @MainActor
    func testLogoAwareMaskOptimizationAndReedSolomonBudgetForLargerBakedLogos() async throws {
        let payload = "https://github.com/carbocation/vibeqr"

        var style = QRStyleConfiguration()
        style.badgeKind = .shape
        style.badgeBuiltInShape = .heart
        style.badgeRenderStyle = .bakedIn
        style.badgeScale = 0.45

        let defaultMatrix = try QREncoder.encode(text: payload, errorCorrection: .high, minVersion: 6)
        let defaultOverlay = try XCTUnwrap(QRBadgeProcessor.bakedOverlay(matrix: defaultMatrix, style: style))
        let defaultBudget = QREncoder.evaluateReedSolomonBudget(matrix: defaultMatrix, overlay: defaultOverlay)
        XCTAssertEqual(defaultBudget.numBlocks, 4)
        XCTAssertEqual(defaultBudget.maxCorrectablePerBlock, 14)

        var optimizedOverlay: QRBakedModuleOverlay?
        let optimizedMatrix = try QREncoder.encode(
            text: payload,
            errorCorrection: .high,
            minVersion: 6,
            bakedOverlayForMatrix: { preview in
                let overlay = QRBadgeProcessor.bakedOverlay(matrix: preview, style: style)
                optimizedOverlay = overlay
                return overlay
            }
        )
        let optimizedBudget = QREncoder.evaluateReedSolomonBudget(matrix: optimizedMatrix, overlay: optimizedOverlay)
        XCTAssertLessThanOrEqual(optimizedBudget.maxBlockErrors, defaultBudget.maxBlockErrors)
        XCTAssertTrue(optimizedBudget.isDecodable)

        let visionState = await QRScanVerifier.verify(
            matrix: optimizedMatrix,
            style: style,
            expectedPayload: payload
        )
        XCTAssertEqual(visionState, .verified, "45% baked-in Heart with logo-aware mask should decode via Vision")
    }

    @MainActor
    func testGF2PaddingSolverReducesRSErrorsAndDecodesViaVision() async throws {
        // Short payload leaves free padding bits in every RS block on v6 (datLen = 15/block)
        let shortPayload = "vibe.qr"
        var style = QRStyleConfiguration()
        style.badgeKind = .shape
        style.badgeBuiltInShape = .heart
        style.badgeRenderStyle = .bakedIn
        style.badgeScale = 0.50

        var solvedOverlay: QRBakedModuleOverlay?
        let solvedMatrix = try QREncoder.encode(
            text: shortPayload,
            errorCorrection: .high,
            minVersion: 6,
            bakedOverlayForMatrix: { preview in
                let overlay = QRBadgeProcessor.bakedOverlay(matrix: preview, style: style)
                solvedOverlay = overlay
                return overlay
            }
        )
        let budget = QREncoder.evaluateReedSolomonBudget(matrix: solvedMatrix, overlay: solvedOverlay)
        XCTAssertTrue(budget.isDecodable)
        XCTAssertEqual(budget.blockErrors[1], 0)
        XCTAssertEqual(budget.blockErrors[2], 0)
        XCTAssertEqual(budget.blockErrors[3], 0)
        XCTAssertLessThanOrEqual(budget.maxBlockErrors, 6)

        // Verify both the solved QR with baked overlay AND raw solved QR decode to the exact original payload
        let stateWithLogo = await QRScanVerifier.verify(
            matrix: solvedMatrix,
            style: style,
            expectedPayload: shortPayload
        )
        XCTAssertEqual(stateWithLogo, .verified, "50% GF(2)-solved Heart must decode cleanly via Vision")

        var plainStyle = QRStyleConfiguration()
        plainStyle.moduleStyle = .square
        plainStyle.eyeStyle = .square
        let stateRaw = await QRScanVerifier.verify(
            matrix: solvedMatrix,
            style: plainStyle,
            expectedPayload: shortPayload
        )
        XCTAssertEqual(stateRaw, .verified, "Raw GF(2)-solved QR matrix must decode to exact original payload")
    }

    @MainActor
    func testAutoBakedEncodingSupportsUpTo75PercentWithVisionDecode() async throws {
        let payload = "https://github.com/carbocation/vibeqr"

        // Relaxed bounds expand v6 from 23x23 to 27x27 while keeping all protected roles untouched
        let v6 = try QREncoder.encode(text: payload, errorCorrection: .high, minVersion: 6)
        let strict = try XCTUnwrap(v6.centerCutout(badgeFraction: 0.70, aspectRatio: 1.0))
        let relaxed = try XCTUnwrap(v6.centerCutout(badgeFraction: 0.70, aspectRatio: 1.0, allowFinderCorners: true))
        XCTAssertEqual(strict.width, 23)
        XCTAssertEqual(relaxed.width, 27)

        let allOnes = [Bool](repeating: true, count: relaxed.width * relaxed.height)
        let overlay = QRBadgeProcessor.buildBakedOverlay(matrix: v6, cutout: relaxed, logoMask: allOnes)
        for y in 0..<v6.size {
            for x in 0..<v6.size where v6.role(x: x, y: y) != .data {
                let idx = y * v6.size + x
                XCTAssertFalse(overlay.bakedDark.contains(idx))
                XCTAssertFalse(overlay.cleared.contains(idx))
            }
        }

        // Moderate 30% logo stays on v6 EC H
        var style30 = QRStyleConfiguration()
        style30.badgeKind = .shape
        style30.badgeBuiltInShape = .heart
        style30.badgeRenderStyle = .bakedIn
        style30.badgeScale = 0.30
        let res30 = try QREncoder.encodeForBakedLogo(text: payload, minVersion: 6) { preview in
            QRBadgeProcessor.bakedOverlay(matrix: preview, style: style30)
        }
        XCTAssertEqual(res30.matrix.version, 6)
        XCTAssertEqual(res30.matrix.errorCorrection, .high)
        XCTAssertTrue(res30.rsBudget.isDecodable)

        // Large 65% and 75% baked Heart auto-upgrade to v14+ and decode via Vision
        for scale in [0.65, 0.75] {
            var bigStyle = style30
            bigStyle.badgeScale = scale
            let res = try QREncoder.encodeForBakedLogo(text: payload, minVersion: 6) { preview in
                QRBadgeProcessor.bakedOverlay(matrix: preview, style: bigStyle)
            }
            XCTAssertGreaterThanOrEqual(res.matrix.version, 14)
            XCTAssertTrue(res.rsBudget.isDecodable)
            let state = await QRScanVerifier.verify(
                matrix: res.matrix,
                style: bigStyle,
                expectedPayload: payload
            )
            XCTAssertEqual(state, .verified, "\(Int(scale * 100))% baked Heart must decode via Vision")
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
