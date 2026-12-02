import Foundation

/// Error correction level defined by ISO/IEC 18004.
enum QRErrorCorrectionLevel: String, CaseIterable, Identifiable, Codable, Sendable {
    case low = "L"
    case medium = "M"
    case quartile = "Q"
    case high = "H"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .low: "Low (7%)"
        case .medium: "Medium (15%)"
        case .quartile: "Quartile (25%)"
        case .high: "High (30%)"
        }
    }

    var shortTitle: String { rawValue }

    /// 2-bit format indicator defined by ISO/IEC 18004 Table 12.
    var formatBits: Int {
        switch self {
        case .low: 1
        case .medium: 0
        case .quartile: 3
        case .high: 2
        }
    }

    var tableIndex: Int {
        switch self {
        case .low: 0
        case .medium: 1
        case .quartile: 2
        case .high: 3
        }
    }
}

/// Functional role of each module in a QR matrix so vector renderers can style
/// finder eyes independently and safely clear data modules behind a center badge.
enum QRModuleRole: UInt8, Sendable {
    case data = 0
    case finder = 1
    case separator = 2
    case alignment = 3
    case timing = 4
    case format = 5
    case version = 6
}

enum QREncodingMode: String, Sendable {
    case numeric
    case alphanumeric
    case byte

    var indicator: Int {
        switch self {
        case .numeric: 0x1
        case .alphanumeric: 0x2
        case .byte: 0x4
        }
    }

    func charCountBitWidth(forVersion version: Int) -> Int {
        let rangeIndex: Int
        if version <= 9 {
            rangeIndex = 0
        } else if version <= 26 {
            rangeIndex = 1
        } else {
            rangeIndex = 2
        }
        switch self {
        case .numeric: return [10, 12, 14][rangeIndex]
        case .alphanumeric: return [9, 11, 13][rangeIndex]
        case .byte: return [8, 16, 16][rangeIndex]
        }
    }
}

enum QREncoderError: LocalizedError, Equatable {
    case emptyPayload
    case dataTooLong

    var errorDescription: String? {
        switch self {
        case .emptyPayload:
            return "Enter some content to generate a QR code."
        case .dataTooLong:
            return "This content exceeds the maximum QR code capacity for the selected error correction level."
        }
    }
}

/// Integer module rectangle cleared or replaced for a centered badge/logo.
struct QRCutoutRect: Equatable, Sendable {
    let minX: Int
    let maxX: Int
    let minY: Int
    let maxY: Int

    var width: Int { maxX - minX + 1 }
    var height: Int { maxY - minY + 1 }

    func contains(x: Int, y: Int) -> Bool {
        x >= minX && x <= maxX && y >= minY && y <= maxY
    }
}

/// Exact per-block Reed-Solomon error-correction budget used by a baked module overlay.
struct QRReedSolomonBudget: Equatable, Sendable {
    let numBlocks: Int
    let maxCorrectablePerBlock: Int
    let blockErrors: [Int]
    let maxBlockErrors: Int
    let totalCorruptedCodewords: Int
    let totalCodewords: Int

    var utilization: Double {
        Double(maxBlockErrors) / Double(max(maxCorrectablePerBlock, 1))
    }

    var isDecodable: Bool {
        maxBlockErrors <= maxCorrectablePerBlock
    }
}

/// Immutable QR code matrix produced by `QREncoder`.
struct QRMatrix: Equatable, Sendable {
    let version: Int
    let size: Int
    let errorCorrection: QRErrorCorrectionLevel
    let mask: Int
    let mode: QREncodingMode
    let modules: [Bool]
    let roles: [QRModuleRole]

    func isDark(x: Int, y: Int) -> Bool {
        guard x >= 0, x < size, y >= 0, y < size else { return false }
        return modules[y * size + x]
    }

    func role(x: Int, y: Int) -> QRModuleRole {
        guard x >= 0, x < size, y >= 0, y < size else { return .separator }
        return roles[y * size + x]
    }

    /// Top-left module coordinates of the three 7x7 finder patterns.
    var finderOrigins: [(x: Int, y: Int)] {
        [(0, 0), (size - 7, 0), (0, size - 7)]
    }

    /// Computes an area-budgeted, centered integer module rectangle that respects `aspectRatio`
    /// (`width / height`) while preserving the same error-correction budget as a square cutout
    /// of side `badgeFraction * size`. Strictly clears all finder, separator, format, and timing strips.
    /// When `allowFinderCorners` is true (for module-baked overlays whose protected-role check shields
    /// finder, separator, format, timing, version, and alignment modules per-cell), both axes may expand
    /// up to `size - 14` so non-rectangular shapes can grow larger without touching corner eyes.
    func centerCutout(
        badgeFraction: Double,
        aspectRatio: Double = 1.0,
        allowFinderCorners: Bool = false
    ) -> QRCutoutRect? {
        guard badgeFraction > 0 else { return nil }
        let clampedAspect = min(max(aspectRatio.isFinite ? aspectRatio : 1.0, 0.35), 3.2)
        let areaBudget = pow(Double(size) * badgeFraction, 2.0)

        var targetW = sqrt(areaBudget * clampedAspect)
        var targetH = sqrt(areaBudget / clampedAspect)

        // Allow wider horizontal reach when vertically clear of the top/bottom finder bands (0...8 and size-8...size-1).
        let center = size / 2
        let strictMaxSpan = max(0, size - 18) // indices 9...(size-9)
        let relaxedMaxSpan = max(0, size - 14) // indices 7...(size-8), still clear of timing strip at index 6

        let maxW: Int
        let maxH: Int
        if allowFinderCorners {
            maxW = relaxedMaxSpan
            maxH = relaxedMaxSpan
        } else if clampedAspect > 1.05 {
            maxH = strictMaxSpan
            maxW = relaxedMaxSpan
        } else if clampedAspect < 0.95 {
            maxW = strictMaxSpan
            maxH = relaxedMaxSpan
        } else {
            maxW = strictMaxSpan
            maxH = strictMaxSpan
        }

        // If one axis hits its safe limit, shrink proportionally so we preserve the logo's aspect ratio.
        if maxW > 0, targetW > Double(maxW) {
            let s = Double(maxW) / targetW
            targetW *= s
            targetH *= s
        }
        if maxH > 0, targetH > Double(maxH) {
            let s = Double(maxH) / targetH
            targetW *= s
            targetH *= s
        }

        func toOddSpan(_ value: Double, limit: Int) -> Int {
            let rounded = max(3, Int(round(value)))
            let odd = rounded.isMultiple(of: 2) ? rounded + 1 : rounded
            let oddLimit = limit.isMultiple(of: 2) ? limit - 1 : limit
            return min(odd, oddLimit)
        }

        let spanW = toOddSpan(targetW, limit: maxW)
        let spanH = toOddSpan(targetH, limit: maxH)
        guard spanW >= 3, spanH >= 3 else { return nil }

        let halfW = spanW / 2
        let halfH = spanH / 2
        let minX = center - halfW
        let maxX = center + halfW
        let minY = center - halfH
        let maxY = center + halfH

        // Double-check finder/format/timing safety bounds.
        guard minX >= 7, maxX <= size - 8, minY >= 7, maxY <= size - 8 else { return nil }
        if !allowFinderCorners {
            let clearsVerticalFinders = minY >= 9 && maxY <= size - 9
            let clearsHorizontalFinders = minX >= 9 && maxX <= size - 9
            guard clearsVerticalFinders || clearsHorizontalFinders else { return nil }
        }

        return QRCutoutRect(minX: minX, maxX: maxX, minY: minY, maxY: maxY)
    }

    /// Backwards-compatible square cutout range helper.
    func centerCutoutRange(badgeFraction: Double) -> ClosedRange<Int>? {
        guard let rect = centerCutout(badgeFraction: badgeFraction, aspectRatio: 1.0) else {
            return nil
        }
        return rect.minX...rect.maxX
    }
}

/// Pure, zero-dependency ISO/IEC 18004 QR Code encoder (Versions 1–40, L/M/Q/H).
/// Designed to mirror `docs/qr-engine.js` 1:1 so native and web builds produce identical matrices.
enum QREncoder {
    private static let alphanumericCharset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:")

    private static let eccCodewordsPerBlock: [[Int]] = [
        // L
        [
            7, 10, 15, 20, 26, 18, 20, 24, 30, 18,
            20, 24, 26, 30, 22, 24, 28, 30, 28, 28,
            28, 28, 30, 30, 26, 28, 30, 30, 30, 30,
            30, 30, 30, 30, 30, 30, 30, 30, 30, 30
        ],
        // M
        [
            10, 16, 26, 18, 24, 16, 18, 22, 22, 26,
            30, 22, 22, 24, 24, 28, 28, 26, 26, 26,
            26, 28, 28, 28, 28, 28, 28, 28, 28, 28,
            28, 28, 28, 28, 28, 28, 28, 28, 28, 28
        ],
        // Q
        [
            13, 22, 18, 26, 18, 24, 18, 22, 20, 24,
            28, 26, 24, 20, 30, 24, 28, 28, 26, 30,
            28, 30, 30, 30, 30, 28, 30, 30, 30, 30,
            30, 30, 30, 30, 30, 30, 30, 30, 30, 30
        ],
        // H
        [
            17, 28, 22, 16, 22, 28, 26, 26, 24, 28,
            24, 28, 22, 24, 24, 30, 28, 28, 26, 28,
            30, 24, 30, 30, 30, 30, 30, 30, 30, 30,
            30, 30, 30, 30, 30, 30, 30, 30, 30, 30
        ]
    ]

    private static let numErrorCorrectionBlocks: [[Int]] = [
        // L
        [
            1, 1, 1, 1, 1, 2, 2, 2, 2, 4,
            4, 4, 4, 4, 6, 6, 6, 6, 7, 8,
            8, 9, 9, 10, 12, 12, 12, 13, 14, 15,
            16, 17, 18, 19, 19, 20, 21, 22, 24, 25
        ],
        // M
        [
            1, 1, 1, 2, 2, 4, 4, 4, 5, 5,
            5, 8, 9, 9, 10, 10, 11, 13, 14, 16,
            17, 17, 18, 20, 21, 23, 25, 26, 28, 29,
            31, 33, 35, 37, 38, 40, 43, 45, 47, 49
        ],
        // Q
        [
            1, 1, 2, 2, 4, 4, 6, 6, 8, 8,
            8, 10, 12, 16, 12, 17, 16, 18, 21, 20,
            23, 23, 25, 27, 29, 34, 34, 35, 38, 40,
            43, 45, 48, 51, 53, 56, 59, 62, 65, 68
        ],
        // H
        [
            1, 1, 2, 4, 4, 4, 5, 6, 8, 8,
            11, 11, 16, 16, 18, 16, 19, 21, 25, 25,
            25, 34, 30, 32, 35, 37, 40, 42, 45, 48,
            51, 54, 57, 60, 63, 66, 70, 74, 77, 81
        ]
    ]

    static func encode(
        text: String,
        errorCorrection: QRErrorCorrectionLevel = .medium,
        boostEcl: Bool = false,
        minVersion: Int = 1,
        bakedOverlayForMatrix: ((QRMatrix) -> QRBakedModuleOverlay?)? = nil
    ) throws -> QRMatrix {
        guard !text.isEmpty else {
            throw QREncoderError.emptyPayload
        }

        let mode = selectMode(for: text)
        let segment = encodeSegment(text: text, mode: mode)

        // Find smallest version in minVersion...40 that fits the segment.
        let clampedMinVersion = min(max(minVersion, 1), 40)
        var chosenVersion: Int?
        for version in clampedMinVersion...40 {
            let capacityBits = dataCodewordsCount(version: version, ecl: errorCorrection) * 8
            let requiredBits = 4 + mode.charCountBitWidth(forVersion: version) + segment.bitLength
            if requiredBits <= capacityBits {
                chosenVersion = version
                break
            }
        }

        guard let version = chosenVersion else {
            throw QREncoderError.dataTooLong
        }

        // Optionally boost error correction level if a higher level fits in the same version.
        var effectiveEcl = errorCorrection
        if boostEcl {
            for candidate in [QRErrorCorrectionLevel.medium, .quartile, .high] {
                if candidate.tableIndex > effectiveEcl.tableIndex {
                    let capacityBits = dataCodewordsCount(version: version, ecl: candidate) * 8
                    let requiredBits = 4 + mode.charCountBitWidth(forVersion: version) + segment.bitLength
                    if requiredBits <= capacityBits {
                        effectiveEcl = candidate
                    }
                }
            }
        }

        // Build complete data bit stream: mode + count + data + terminator + padding.
        let dataCapacityBytes = dataCodewordsCount(version: version, ecl: effectiveEcl)
        let dataCapacityBits = dataCapacityBytes * 8
        var bits = BitBuffer()
        bits.append(mode.indicator, bitLength: 4)
        bits.append(segment.charCount, bitLength: mode.charCountBitWidth(forVersion: version))
        bits.append(contentsOf: segment.bits)

        // Terminator (up to 4 zero bits)
        let terminatorBits = min(4, dataCapacityBits - bits.count)
        bits.append(0, bitLength: terminatorBits)

        // Pad to byte boundary
        let padZeroBits = (8 - (bits.count % 8)) % 8
        bits.append(0, bitLength: padZeroBits)
        let usedDataBytes = bits.count / 8

        // Pad with alternating 0xEC and 0x11 codewords
        var padByte: UInt8 = 0xEC
        while bits.count < dataCapacityBits {
            bits.append(Int(padByte), bitLength: 8)
            padByte = (padByte == 0xEC) ? 0x11 : 0xEC
        }

        let dataBytes = bits.toBytes()

        // Construct matrix and evaluate all 8 mask patterns.
        let size = version * 4 + 17
        var functionModules = [Bool](repeating: false, count: size * size)
        var isFunction = [Bool](repeating: false, count: size * size)
        var roles = [QRModuleRole](repeating: .data, count: size * size)

        drawFunctionPatterns(
            version: version,
            size: size,
            ecl: effectiveEcl,
            modules: &functionModules,
            isFunction: &isFunction,
            roles: &roles
        )

        let allCodewords = addEccAndInterleave(data: dataBytes, version: version, ecl: effectiveEcl)
        var baseModules = functionModules
        drawCodewords(
            allCodewords,
            size: size,
            isFunction: isFunction,
            modules: &baseModules
        )

        var bakedOverlay: QRBakedModuleOverlay?
        var blockInfo: InterleavedCodewordBlockMap?
        var dataBitModules: [Int]?
        var paddingPlans: [BlockPaddingPlan?]?
        if let provider = bakedOverlayForMatrix {
            let previewMatrix = QRMatrix(
                version: version,
                size: size,
                errorCorrection: effectiveEcl,
                mask: 0,
                mode: mode,
                modules: baseModules,
                roles: roles
            )
            if let overlay = provider(previewMatrix),
               (!overlay.bakedDark.isEmpty || !overlay.cleared.isEmpty) {
                bakedOverlay = overlay
                let info = buildInterleavedCodewordBlockMap(version: version, ecl: effectiveEcl)
                let layout = buildDataBitLayout(size: size, roles: roles, rawCodewords: info.rawCodewords)
                blockInfo = info
                dataBitModules = layout
                if usedDataBytes < dataCapacityBytes {
                    paddingPlans = precomputePaddingPlans(
                        dataBytes: dataBytes,
                        usedDataBytes: usedDataBytes,
                        size: size,
                        overlay: overlay,
                        blockInfo: info,
                        dataBitModules: layout
                    )
                }
            }
        }

        var bestMask = 0
        var bestMaxBlockErrors = Int.max
        var bestTotalErrors = Int.max
        var bestPenalty = Int.max
        var bestModules = baseModules

        for mask in 0..<8 {
            var candidate: [Bool]
            if let paddingPlans, let blockInfo {
                let solvedData = solvePaddingForMask(
                    baseDataBytes: dataBytes,
                    mask: mask,
                    blockInfo: blockInfo,
                    paddingPlans: paddingPlans
                )
                let solvedCodewords = addEccAndInterleave(data: solvedData, version: version, ecl: effectiveEcl)
                candidate = functionModules
                drawCodewords(solvedCodewords, size: size, isFunction: isFunction, modules: &candidate)
            } else {
                candidate = baseModules
            }
            applyMask(mask, size: size, isFunction: isFunction, modules: &candidate)
            drawFormatBits(ecl: effectiveEcl, mask: mask, size: size, modules: &candidate, isFunction: &isFunction, roles: &roles)
            let penalty = penaltyScore(modules: candidate, size: size)

            if let blockInfo, let dataBitModules, let bakedOverlay {
                let budget = evaluateCandidateReedSolomonBudget(
                    modules: candidate,
                    overlay: bakedOverlay,
                    blockInfo: blockInfo,
                    dataBitModules: dataBitModules
                )
                if budget.maxBlockErrors < bestMaxBlockErrors
                    || (budget.maxBlockErrors == bestMaxBlockErrors && budget.totalCorruptedCodewords < bestTotalErrors)
                    || (budget.maxBlockErrors == bestMaxBlockErrors
                        && budget.totalCorruptedCodewords == bestTotalErrors
                        && penalty < bestPenalty)
                {
                    bestMaxBlockErrors = budget.maxBlockErrors
                    bestTotalErrors = budget.totalCorruptedCodewords
                    bestPenalty = penalty
                    bestMask = mask
                    bestModules = candidate
                }
            } else if penalty < bestPenalty {
                bestPenalty = penalty
                bestMask = mask
                bestModules = candidate
            }
        }

        return QRMatrix(
            version: version,
            size: size,
            errorCorrection: effectiveEcl,
            mask: bestMask,
            mode: mode,
            modules: bestModules,
            roles: roles
        )
    }

    struct BakedEncodeResult: Sendable {
        let matrix: QRMatrix
        let overlay: QRBakedModuleOverlay?
        let rsBudget: QRReedSolomonBudget
    }

    /// Automatically selects the best `(version, errorCorrection, mask, GF(2) padding)` for a baked-in logo.
    /// Evaluates H/Q/M/L at `minVersion` (default 6, which has no center alignment pattern); when headroom
    /// is tight (`> 78%` utilization) or undecodable, steps up to open-center higher versions (v14, then v20)
    /// so large 50–75% baked logos gain abundant Block-0 padding bits and spare RS margin.
    /// Mirrors `encodeForBakedLogo` in `docs/qr-engine.js` 1:1.
    static func encodeForBakedLogo(
        text: String,
        minVersion: Int = 6,
        tightUtilizationThreshold: Double = 0.78,
        bakedOverlayForMatrix: @escaping (QRMatrix) -> QRBakedModuleOverlay?
    ) throws -> BakedEncodeResult {
        struct Candidate {
            let matrix: QRMatrix
            let overlay: QRBakedModuleOverlay?
            let budget: QRReedSolomonBudget
            let spare: Int
            let spareRatio: Double
            let eclOrder: Int
        }

        func rankBetter(_ cand: Candidate, than best: Candidate?) -> Bool {
            guard let best else { return true }
            if cand.budget.isDecodable != best.budget.isDecodable {
                return cand.budget.isDecodable
            }
            if cand.spareRatio > best.spareRatio + 1e-9 { return true }
            if abs(cand.spareRatio - best.spareRatio) <= 1e-9 {
                if cand.spare != best.spare { return cand.spare > best.spare }
                if cand.budget.totalCorruptedCodewords != best.budget.totalCorruptedCodewords {
                    return cand.budget.totalCorruptedCodewords < best.budget.totalCorruptedCodewords
                }
                return cand.eclOrder > best.eclOrder
            }
            return false
        }

        var overlayCache = [Int: QRBakedModuleOverlay?]()
        func cachedOverlay(_ preview: QRMatrix) -> QRBakedModuleOverlay? {
            if let cached = overlayCache[preview.size] {
                return cached
            }
            let ov = bakedOverlayForMatrix(preview)
            overlayCache[preview.size] = ov
            return ov
        }

        func evaluateAtMinVersion(_ targetMinVersion: Int) -> Candidate? {
            let ecls: [QRErrorCorrectionLevel] = [.high, .quartile, .medium, .low]
            var best: Candidate?
            for (idx, ecl) in ecls.enumerated() {
                var usedOverlay: QRBakedModuleOverlay?
                guard let matrix = try? encode(
                    text: text,
                    errorCorrection: ecl,
                    minVersion: targetMinVersion,
                    bakedOverlayForMatrix: { preview in
                        let ov = cachedOverlay(preview)
                        usedOverlay = ov
                        return ov
                    }
                ) else {
                    continue
                }
                let budget = evaluateReedSolomonBudget(matrix: matrix, overlay: usedOverlay)
                let spare = budget.maxCorrectablePerBlock - budget.maxBlockErrors
                let avgBlockLen = Double(budget.totalCodewords) / Double(max(budget.numBlocks, 1))
                let spareRatio = Double(spare) / max(avgBlockLen, 1.0)
                let cand = Candidate(
                    matrix: matrix,
                    overlay: usedOverlay,
                    budget: budget,
                    spare: spare,
                    spareRatio: spareRatio,
                    eclOrder: ecls.count - idx
                )
                if rankBetter(cand, than: best) {
                    best = cand
                }
            }
            return best
        }

        guard var best = evaluateAtMinVersion(minVersion) else {
            // Re-throw underlying emptyPayload / dataTooLong error cleanly
            _ = try encode(text: text, errorCorrection: .low, minVersion: minVersion)
            throw QREncoderError.dataTooLong
        }

        for stepVersion in [14, 20] {
            if best.budget.isDecodable && best.budget.utilization <= tightUtilizationThreshold {
                break
            }
            let nextMin = max(stepVersion, best.matrix.version + 1)
            if nextMin > 40 { break }
            if let stepped = evaluateAtMinVersion(nextMin), rankBetter(stepped, than: best) {
                best = stepped
            }
        }

        return BakedEncodeResult(matrix: best.matrix, overlay: best.overlay, rsBudget: best.budget)
    }

    static func evaluateReedSolomonBudget(
        matrix: QRMatrix,
        overlay: QRBakedModuleOverlay?
    ) -> QRReedSolomonBudget {
        let blockInfo = buildInterleavedCodewordBlockMap(version: matrix.version, ecl: matrix.errorCorrection)
        let dataBitModules = buildDataBitLayout(size: matrix.size, roles: matrix.roles, rawCodewords: blockInfo.rawCodewords)
        return evaluateCandidateReedSolomonBudget(
            modules: matrix.modules,
            overlay: overlay,
            blockInfo: blockInfo,
            dataBitModules: dataBitModules
        )
    }

    // MARK: - Mode & Segment Encoding

    private static func selectMode(for text: String) -> QREncodingMode {
        var allNumeric = true
        var allAlphanumeric = true
        for scalar in text.unicodeScalars {
            guard scalar.isASCII else {
                return .byte
            }
            let ch = Character(scalar)
            if ch < "0" || ch > "9" {
                allNumeric = false
            }
            if !alphanumericCharset.contains(ch) {
                allAlphanumeric = false
            }
        }
        if allNumeric { return .numeric }
        if allAlphanumeric { return .alphanumeric }
        return .byte
    }

    private struct EncodedSegment {
        let charCount: Int
        let bits: [Bool]
        var bitLength: Int { bits.count }
    }

    private static func encodeSegment(text: String, mode: QREncodingMode) -> EncodedSegment {
        var buffer = BitBuffer()
        switch mode {
        case .numeric:
            let digits = text.utf8.map { Int($0) - 48 }
            var index = 0
            while index < digits.count {
                let remaining = digits.count - index
                if remaining >= 3 {
                    let val = digits[index] * 100 + digits[index + 1] * 10 + digits[index + 2]
                    buffer.append(val, bitLength: 10)
                    index += 3
                } else if remaining == 2 {
                    let val = digits[index] * 10 + digits[index + 1]
                    buffer.append(val, bitLength: 7)
                    index += 2
                } else {
                    buffer.append(digits[index], bitLength: 4)
                    index += 1
                }
            }
            return EncodedSegment(charCount: digits.count, bits: buffer.bits)

        case .alphanumeric:
            let chars = Array(text)
            let lookup: [Character: Int] = Dictionary(
                uniqueKeysWithValues: alphanumericCharset.enumerated().map { ($1, $0) }
            )
            var index = 0
            while index < chars.count {
                if index + 1 < chars.count {
                    let v1 = lookup[chars[index]] ?? 0
                    let v2 = lookup[chars[index + 1]] ?? 0
                    buffer.append(v1 * 45 + v2, bitLength: 11)
                    index += 2
                } else {
                    let v1 = lookup[chars[index]] ?? 0
                    buffer.append(v1, bitLength: 6)
                    index += 1
                }
            }
            return EncodedSegment(charCount: chars.count, bits: buffer.bits)

        case .byte:
            let utf8Bytes = Array(text.utf8)
            for byte in utf8Bytes {
                buffer.append(Int(byte), bitLength: 8)
            }
            return EncodedSegment(charCount: utf8Bytes.count, bits: buffer.bits)
        }
    }

    // MARK: - Capacity & Reed-Solomon

    static func numRawDataModules(version: Int) -> Int {
        var result = (16 * version + 128) * version + 64
        if version >= 2 {
            let numAlign = version / 7 + 2
            result -= (25 * numAlign - 10) * numAlign - 55
            if version >= 7 {
                result -= 36
            }
        }
        return result
    }

    static func dataCodewordsCount(version: Int, ecl: QRErrorCorrectionLevel) -> Int {
        let total = numRawDataModules(version: version) / 8
        let eccPerBlock = eccCodewordsPerBlock[ecl.tableIndex][version - 1]
        let blocks = numErrorCorrectionBlocks[ecl.tableIndex][version - 1]
        return total - eccPerBlock * blocks
    }

    private static func addEccAndInterleave(
        data: [UInt8],
        version: Int,
        ecl: QRErrorCorrectionLevel
    ) -> [UInt8] {
        let numBlocks = numErrorCorrectionBlocks[ecl.tableIndex][version - 1]
        let blockEccLen = eccCodewordsPerBlock[ecl.tableIndex][version - 1]
        let rawCodewords = numRawDataModules(version: version) / 8
        let numShortBlocks = numBlocks - (rawCodewords % numBlocks)
        let shortBlockLen = rawCodewords / numBlocks

        let rsDivisor = reedSolomonComputeDivisor(degree: blockEccLen)
        var blocks: [[UInt8]] = []
        blocks.reserveCapacity(numBlocks)

        var k = 0
        for i in 0..<numBlocks {
            let datLen = shortBlockLen - blockEccLen + (i < numShortBlocks ? 0 : 1)
            let dat = Array(data[k..<(k + datLen)])
            k += datLen
            let ecc = reedSolomonComputeRemainder(data: dat, divisor: rsDivisor)
            var block = dat
            if i < numShortBlocks {
                block.append(0) // placeholder for interleaving alignment
            }
            block.append(contentsOf: ecc)
            blocks.append(block)
        }

        var result: [UInt8] = []
        result.reserveCapacity(rawCodewords)
        for i in 0..<blocks[0].count {
            for j in 0..<blocks.count {
                // Skip placeholder byte in short blocks
                if i != shortBlockLen - blockEccLen || j >= numShortBlocks {
                    result.append(blocks[j][i])
                }
            }
        }
        return result
    }

    private static func reedSolomonMultiply(_ x: UInt8, _ y: UInt8) -> UInt8 {
        var z = 0
        let xInt = Int(x)
        let yInt = Int(y)
        for i in stride(from: 7, through: 0, by: -1) {
            z = (z << 1) ^ ((z >> 7) * 0x11D)
            z ^= ((yInt >> i) & 1) * xInt
        }
        return UInt8(z & 0xFF)
    }

    private static func reedSolomonComputeDivisor(degree: Int) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: degree)
        result[degree - 1] = 1
        var root: UInt8 = 1
        for _ in 0..<degree {
            for j in 0..<degree {
                result[j] = reedSolomonMultiply(result[j], root)
                if j + 1 < degree {
                    result[j] ^= result[j + 1]
                }
            }
            root = reedSolomonMultiply(root, 0x02)
        }
        return result
    }

    private static func reedSolomonComputeRemainder(data: [UInt8], divisor: [UInt8]) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: divisor.count)
        for byte in data {
            let factor = byte ^ result[0]
            result.removeFirst()
            result.append(0)
            for i in 0..<divisor.count {
                result[i] ^= reedSolomonMultiply(divisor[i], factor)
            }
        }
        return result
    }

    // MARK: - Matrix Construction

    private static func alignmentPatternPositions(version: Int, size: Int) -> [Int] {
        if version == 1 { return [] }
        let numAlign = version / 7 + 2
        let step: Int
        if version == 32 {
            step = 26
        } else {
            step = ((version * 4 + numAlign * 2 + 1) / (numAlign * 2 - 2)) * 2
        }
        var result = [6]
        var pos = size - 7
        while result.count < numAlign {
            result.insert(pos, at: 1)
            pos -= step
        }
        return result
    }

    private static func setFunctionModule(
        x: Int,
        y: Int,
        isDark: Bool,
        role: QRModuleRole,
        size: Int,
        modules: inout [Bool],
        isFunction: inout [Bool],
        roles: inout [QRModuleRole]
    ) {
        let idx = y * size + x
        modules[idx] = isDark
        isFunction[idx] = true
        roles[idx] = role
    }

    private static func drawFunctionPatterns(
        version: Int,
        size: Int,
        ecl: QRErrorCorrectionLevel,
        modules: inout [Bool],
        isFunction: inout [Bool],
        roles: inout [QRModuleRole]
    ) {
        // Timing patterns
        for i in 0..<size {
            setFunctionModule(x: 6, y: i, isDark: i % 2 == 0, role: .timing, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
            setFunctionModule(x: i, y: 6, isDark: i % 2 == 0, role: .timing, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
        }

        // Finder patterns + separators
        drawFinderPattern(centerX: 3, centerY: 3, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
        drawFinderPattern(centerX: size - 4, centerY: 3, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
        drawFinderPattern(centerX: 3, centerY: size - 4, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)

        // Alignment patterns
        let alignPos = alignmentPatternPositions(version: version, size: size)
        let numAlign = alignPos.count
        for i in 0..<numAlign {
            for j in 0..<numAlign {
                // Skip the three corners occupied by finder patterns
                if (i == 0 && j == 0) || (i == 0 && j == numAlign - 1) || (i == numAlign - 1 && j == 0) {
                    continue
                }
                drawAlignmentPattern(centerX: alignPos[i], centerY: alignPos[j], size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
            }
        }

        // Format info placeholder (will be overwritten per mask)
        drawFormatBits(ecl: ecl, mask: 0, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)

        // Version info (versions 7..40)
        if version >= 7 {
            drawVersionBits(version: version, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
        }
    }

    private static func drawFinderPattern(
        centerX: Int,
        centerY: Int,
        size: Int,
        modules: inout [Bool],
        isFunction: inout [Bool],
        roles: inout [QRModuleRole]
    ) {
        for dy in -4...4 {
            for dx in -4...4 {
                let x = centerX + dx
                let y = centerY + dy
                guard x >= 0, x < size, y >= 0, y < size else { continue }
                let dist = max(abs(dx), abs(dy))
                let isDark = dist != 2 && dist != 4
                let role: QRModuleRole = dist == 4 ? .separator : .finder
                setFunctionModule(x: x, y: y, isDark: isDark, role: role, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
            }
        }
    }

    private static func drawAlignmentPattern(
        centerX: Int,
        centerY: Int,
        size: Int,
        modules: inout [Bool],
        isFunction: inout [Bool],
        roles: inout [QRModuleRole]
    ) {
        for dy in -2...2 {
            for dx in -2...2 {
                let dist = max(abs(dx), abs(dy))
                setFunctionModule(
                    x: centerX + dx,
                    y: centerY + dy,
                    isDark: dist != 1,
                    role: .alignment,
                    size: size,
                    modules: &modules,
                    isFunction: &isFunction,
                    roles: &roles
                )
            }
        }
    }

    private static func drawFormatBits(
        ecl: QRErrorCorrectionLevel,
        mask: Int,
        size: Int,
        modules: inout [Bool],
        isFunction: inout [Bool],
        roles: inout [QRModuleRole]
    ) {
        let data = (ecl.formatBits << 3) | mask
        var rem = data
        for _ in 0..<10 {
            rem = (rem << 1) ^ ((rem >> 9) * 0x537)
        }
        let bits = ((data << 10) | rem) ^ 0x5412

        // First copy (around top-left finder)
        for i in 0...5 {
            setFunctionModule(x: 8, y: i, isDark: ((bits >> i) & 1) != 0, role: .format, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
        }
        setFunctionModule(x: 8, y: 7, isDark: ((bits >> 6) & 1) != 0, role: .format, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
        setFunctionModule(x: 8, y: 8, isDark: ((bits >> 7) & 1) != 0, role: .format, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
        setFunctionModule(x: 7, y: 8, isDark: ((bits >> 8) & 1) != 0, role: .format, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
        for i in 9..<15 {
            setFunctionModule(x: 14 - i, y: 8, isDark: ((bits >> i) & 1) != 0, role: .format, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
        }

        // Second copy (top-right and bottom-left)
        for i in 0..<8 {
            setFunctionModule(x: size - 1 - i, y: 8, isDark: ((bits >> i) & 1) != 0, role: .format, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
        }
        for i in 8..<15 {
            setFunctionModule(x: 8, y: size - 15 + i, isDark: ((bits >> i) & 1) != 0, role: .format, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
        }
        // Always-dark module
        setFunctionModule(x: 8, y: size - 8, isDark: true, role: .format, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
    }

    private static func drawVersionBits(
        version: Int,
        size: Int,
        modules: inout [Bool],
        isFunction: inout [Bool],
        roles: inout [QRModuleRole]
    ) {
        var rem = version
        for _ in 0..<12 {
            rem = (rem << 1) ^ ((rem >> 11) * 0x1F25)
        }
        let bits = (version << 12) | rem

        for i in 0..<18 {
            let isDark = ((bits >> i) & 1) != 0
            let a = size - 11 + (i % 3)
            let b = i / 3
            setFunctionModule(x: a, y: b, isDark: isDark, role: .version, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
            setFunctionModule(x: b, y: a, isDark: isDark, role: .version, size: size, modules: &modules, isFunction: &isFunction, roles: &roles)
        }
    }

    private static func drawCodewords(
        _ data: [UInt8],
        size: Int,
        isFunction: [Bool],
        modules: inout [Bool]
    ) {
        var bitIndex = 0
        var right = size - 1
        while right >= 1 {
            if right == 6 {
                right = 5
            }
            for vert in 0..<size {
                for j in 0..<2 {
                    let x = right - j
                    let upward = ((right + 1) & 2) == 0
                    let y = upward ? (size - 1 - vert) : vert
                    let idx = y * size + x
                    if !isFunction[idx], bitIndex < data.count * 8 {
                        let byteVal = data[bitIndex >> 3]
                        let shift = 7 - (bitIndex & 7)
                        modules[idx] = ((byteVal >> shift) & 1) != 0
                        bitIndex += 1
                    }
                }
            }
            right -= 2
        }
    }

    private static func maskInvert(_ mask: Int, x: Int, y: Int) -> Bool {
        switch mask {
        case 0: return (x + y) % 2 == 0
        case 1: return y % 2 == 0
        case 2: return x % 3 == 0
        case 3: return (x + y) % 3 == 0
        case 4: return (x / 3 + y / 2) % 2 == 0
        case 5: return (x * y) % 2 + (x * y) % 3 == 0
        case 6: return ((x * y) % 2 + (x * y) % 3) % 2 == 0
        case 7: return ((x + y) % 2 + (x * y) % 3) % 2 == 0
        default: return false
        }
    }

    private static func applyMask(
        _ mask: Int,
        size: Int,
        isFunction: [Bool],
        modules: inout [Bool]
    ) {
        for y in 0..<size {
            for x in 0..<size {
                let idx = y * size + x
                if isFunction[idx] { continue }
                if maskInvert(mask, x: x, y: y) {
                    modules[idx].toggle()
                }
            }
        }
    }

    // MARK: - Reed-Solomon Budget Analysis

    private struct InterleavedCodewordBlockMap {
        let numBlocks: Int
        let blockEccLen: Int
        let rawCodewords: Int
        let maxCorrectablePerBlock: Int
        let blockDataLens: [Int]
        let blockDataOffsets: [Int]
        let cwToBlock: [Int]
        let cwToLocalByte: [Int]
    }

    private struct FreePaddingVar {
        let localByte: Int
        let bit: Int
        let vec: [UInt8]
    }

    private struct PrecomputedEq {
        let x: Int
        let y: Int
        let baseRhs: Int
        let coeffRow: [UInt32]
    }

    private struct BlockPaddingPlan {
        let freeVars: [FreePaddingVar]
        let numFree: Int
        let numWords: Int
        let cwTargets: [(cw: Int, eqs: [PrecomputedEq])]
    }

    private static func buildInterleavedCodewordBlockMap(
        version: Int,
        ecl: QRErrorCorrectionLevel
    ) -> InterleavedCodewordBlockMap {
        let numBlocks = numErrorCorrectionBlocks[ecl.tableIndex][version - 1]
        let blockEccLen = eccCodewordsPerBlock[ecl.tableIndex][version - 1]
        let rawCodewords = numRawDataModules(version: version) / 8
        let numShortBlocks = numBlocks - (rawCodewords % numBlocks)
        let shortBlockLen = rawCodewords / numBlocks
        let maxBlockLen = shortBlockLen + 1

        var blockDataLens = [Int](repeating: 0, count: numBlocks)
        var blockDataOffsets = [Int](repeating: 0, count: numBlocks)
        var dataOffset = 0
        for b in 0..<numBlocks {
            let datLen = shortBlockLen - blockEccLen + (b < numShortBlocks ? 0 : 1)
            blockDataLens[b] = datLen
            blockDataOffsets[b] = dataOffset
            dataOffset += datLen
        }

        var cwToBlock = [Int]()
        var cwToLocalByte = [Int]()
        cwToBlock.reserveCapacity(rawCodewords)
        cwToLocalByte.reserveCapacity(rawCodewords)
        for i in 0..<maxBlockLen {
            for j in 0..<numBlocks {
                if i != shortBlockLen - blockEccLen || j >= numShortBlocks {
                    cwToBlock.append(j)
                    cwToLocalByte.append(i < blockDataLens[j] ? i : i - (j < numShortBlocks ? 1 : 0))
                }
            }
        }

        return InterleavedCodewordBlockMap(
            numBlocks: numBlocks,
            blockEccLen: blockEccLen,
            rawCodewords: rawCodewords,
            maxCorrectablePerBlock: blockEccLen / 2,
            blockDataLens: blockDataLens,
            blockDataOffsets: blockDataOffsets,
            cwToBlock: cwToBlock,
            cwToLocalByte: cwToLocalByte
        )
    }

    // MARK: - GF(2) Padding-Bit Solver (QArt)

    @inline(__always)
    private static func bitsetGet(_ row: [UInt32], _ bit: Int) -> Bool {
        ((row[bit >> 5] >> UInt32(bit & 31)) & 1) != 0
    }

    @inline(__always)
    private static func bitsetSet(_ row: inout [UInt32], _ bit: Int) {
        row[bit >> 5] |= (1 << UInt32(bit & 31))
    }

    private static func reedSolomonUnitRemainder(
        datLen: Int,
        lb: Int,
        bitMask: UInt8,
        divisor: [UInt8]
    ) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: divisor.count)
        let divCount = divisor.count
        for idx in lb..<datLen {
            let byte: UInt8 = idx == lb ? bitMask : 0
            let factor = byte ^ result[0]
            for i in 0..<(divCount - 1) {
                result[i] = result[i + 1]
            }
            result[divCount - 1] = 0
            if factor != 0 {
                for i in 0..<divCount {
                    result[i] ^= reedSolomonMultiply(divisor[i], factor)
                }
            }
        }
        return result
    }

    private static func precomputePaddingPlans(
        dataBytes: [UInt8],
        usedDataBytes: Int,
        size: Int,
        overlay: QRBakedModuleOverlay,
        blockInfo: InterleavedCodewordBlockMap,
        dataBitModules: [Int]
    ) -> [BlockPaddingPlan?]? {
        let rsDivisor = reedSolomonComputeDivisor(degree: blockInfo.blockEccLen)
        var plans = [BlockPaddingPlan?](repeating: nil, count: blockInfo.numBlocks)
        var unitEccCache = [Int: [UInt8]]()
        var hasAnyFree = false

        for b in 0..<blockInfo.numBlocks {
            let dl = blockInfo.blockDataLens[b]
            let offset = blockInfo.blockDataOffsets[b]
            let totalBytes = dl + blockInfo.blockEccLen
            let baseDat = Array(dataBytes[offset..<(offset + dl)])
            let baseEcc = reedSolomonComputeRemainder(data: baseDat, divisor: rsDivisor)
            var baseCW = [UInt8]()
            baseCW.reserveCapacity(totalBytes)
            baseCW.append(contentsOf: baseDat)
            baseCW.append(contentsOf: baseEcc)

            var freeVars = [FreePaddingVar]()
            for lb in 0..<dl {
                if offset + lb >= usedDataBytes {
                    for bit in 0..<8 {
                        let cacheKey = (dl << 12) | (lb << 3) | bit
                        let unitEcc: [UInt8]
                        if let cached = unitEccCache[cacheKey] {
                            unitEcc = cached
                        } else {
                            let computed = reedSolomonUnitRemainder(
                                datLen: dl,
                                lb: lb,
                                bitMask: UInt8(1 << (7 - bit)),
                                divisor: rsDivisor
                            )
                            unitEccCache[cacheKey] = computed
                            unitEcc = computed
                        }
                        var vec = [UInt8](repeating: 0, count: totalBytes)
                        vec[lb] = UInt8(1 << (7 - bit))
                        for i in 0..<blockInfo.blockEccLen {
                            vec[dl + i] = unitEcc[i]
                        }
                        freeVars.append(FreePaddingVar(localByte: lb, bit: bit, vec: vec))
                    }
                }
            }

            let numFree = freeVars.count
            if numFree == 0 { continue }
            hasAnyFree = true

            let numWords = (numFree + 32) >> 5
            var cwTargets = [(cw: Int, eqs: [PrecomputedEq])]()

            for cw in 0..<blockInfo.rawCodewords {
                if blockInfo.cwToBlock[cw] != b { continue }
                let localByte = blockInfo.cwToLocalByte[cw]
                var eqs = [PrecomputedEq]()
                let baseBit = cw * 8
                for k in 0..<8 {
                    let modIdx = dataBitModules[baseBit + k]
                    let want: Int
                    if overlay.bakedDark.contains(modIdx) {
                        want = 1
                    } else if overlay.cleared.contains(modIdx) {
                        want = 0
                    } else {
                        continue
                    }

                    let x = modIdx % size
                    let y = modIdx / size
                    let shift = 7 - k
                    let curVal = Int((baseCW[localByte] >> shift) & 1)
                    let baseRhs = want ^ curVal
                    var coeffRow = [UInt32](repeating: 0, count: numWords)
                    for f in 0..<numFree {
                        if ((freeVars[f].vec[localByte] >> shift) & 1) != 0 {
                            bitsetSet(&coeffRow, f)
                        }
                    }
                    eqs.append(PrecomputedEq(x: x, y: y, baseRhs: baseRhs, coeffRow: coeffRow))
                }
                if !eqs.isEmpty {
                    cwTargets.append((cw: cw, eqs: eqs))
                }
            }

            if cwTargets.isEmpty { continue }
            cwTargets.sort {
                if $0.eqs.count != $1.eqs.count { return $0.eqs.count < $1.eqs.count }
                return $0.cw < $1.cw
            }
            plans[b] = BlockPaddingPlan(
                freeVars: freeVars,
                numFree: numFree,
                numWords: numWords,
                cwTargets: cwTargets
            )
        }

        return hasAnyFree ? plans : nil
    }

    private static func solvePaddingForMask(
        baseDataBytes: [UInt8],
        mask: Int,
        blockInfo: InterleavedCodewordBlockMap,
        paddingPlans: [BlockPaddingPlan?]
    ) -> [UInt8] {
        var solvedData = baseDataBytes

        for b in 0..<blockInfo.numBlocks {
            guard let plan = paddingPlans[b] else { continue }
            let freeVars = plan.freeVars
            let numFree = plan.numFree
            let numWords = plan.numWords
            var basis = [[UInt32]?](repeating: nil, count: numFree)

            for target in plan.cwTargets {
                var tempPivots = [Int]()
                var tempRows = [Int: [UInt32]]()
                var consistent = true

                for eq in target.eqs {
                    var r = eq.coeffRow
                    let rhs = eq.baseRhs ^ (maskInvert(mask, x: eq.x, y: eq.y) ? 1 : 0)
                    if rhs != 0 {
                        bitsetSet(&r, numFree)
                    }

                    var pivot = -1
                    for w in 0..<numWords {
                        while true {
                            let word = r[w]
                            if word == 0 { break }
                            let p = (w << 5) + word.trailingZeroBitCount
                            if p >= numFree { break }
                            if let bRow = basis[p] ?? tempRows[p] {
                                for k in w..<numWords {
                                    r[k] ^= bRow[k]
                                }
                            } else {
                                pivot = p
                                break
                            }
                        }
                        if pivot != -1 { break }
                    }
                    if pivot == -1 {
                        if bitsetGet(r, numFree) {
                            consistent = false
                            break
                        }
                        continue
                    }
                    tempPivots.append(pivot)
                    tempRows[pivot] = r
                }

                if consistent {
                    for p in tempPivots {
                        basis[p] = tempRows[p]
                    }
                }
            }

            var sol = [Bool](repeating: false, count: numFree)
            for p in stride(from: numFree - 1, through: 0, by: -1) {
                guard let row = basis[p] else { continue }
                var val = bitsetGet(row, numFree)
                let startBit = p + 1
                if startBit < numFree {
                    let startWord = startBit >> 5
                    for w in startWord..<numWords {
                        var word = row[w]
                        if w == startWord {
                            let skip = startBit & 31
                            if skip > 0 {
                                word &= (~UInt32(0)) << UInt32(skip)
                            }
                        }
                        while word != 0 {
                            let j = (w << 5) + word.trailingZeroBitCount
                            if j >= numFree { break }
                            if sol[j] { val.toggle() }
                            word &= word &- 1
                        }
                    }
                }
                sol[p] = val
            }

            let offset = blockInfo.blockDataOffsets[b]
            for f in 0..<numFree {
                if sol[f] {
                    solvedData[offset + freeVars[f].localByte] ^= UInt8(1 << (7 - freeVars[f].bit))
                }
            }
        }

        return solvedData
    }

    private static func buildDataBitLayout(
        size: Int,
        roles: [QRModuleRole],
        rawCodewords: Int
    ) -> [Int] {
        let bitCount = rawCodewords * 8
        var moduleIndices = [Int]()
        moduleIndices.reserveCapacity(bitCount)
        var right = size - 1
        while right >= 1 {
            if right == 6 {
                right = 5
            }
            for vert in 0..<size {
                for j in 0..<2 {
                    let x = right - j
                    let upward = ((right + 1) & 2) == 0
                    let y = upward ? (size - 1 - vert) : vert
                    let idx = y * size + x
                    if roles[idx] == .data, moduleIndices.count < bitCount {
                        moduleIndices.append(idx)
                    }
                }
            }
            right -= 2
        }
        return moduleIndices
    }

    private static func evaluateCandidateReedSolomonBudget(
        modules: [Bool],
        overlay: QRBakedModuleOverlay?,
        blockInfo: InterleavedCodewordBlockMap,
        dataBitModules: [Int]
    ) -> QRReedSolomonBudget {
        var blockErrors = [Int](repeating: 0, count: blockInfo.numBlocks)
        var totalCorruptedCodewords = 0

        if let overlay, (!overlay.bakedDark.isEmpty || !overlay.cleared.isEmpty) {
            for cw in 0..<blockInfo.rawCodewords {
                var corrupted = false
                let baseBit = cw * 8
                for b in 0..<8 {
                    let idx = dataBitModules[baseBit + b]
                    let orig = modules[idx]
                    let eff: Bool
                    if overlay.bakedDark.contains(idx) {
                        eff = true
                    } else if overlay.cleared.contains(idx) {
                        eff = false
                    } else {
                        eff = orig
                    }
                    if eff != orig {
                        corrupted = true
                        break
                    }
                }
                if corrupted {
                    blockErrors[blockInfo.cwToBlock[cw]] += 1
                    totalCorruptedCodewords += 1
                }
            }
        }

        let maxBlockErrors = blockErrors.max() ?? 0
        return QRReedSolomonBudget(
            numBlocks: blockInfo.numBlocks,
            maxCorrectablePerBlock: blockInfo.maxCorrectablePerBlock,
            blockErrors: blockErrors,
            maxBlockErrors: maxBlockErrors,
            totalCorruptedCodewords: totalCorruptedCodewords,
            totalCodewords: blockInfo.rawCodewords
        )
    }

    // MARK: - ISO/IEC 18004 Penalty Scoring

    private static func penaltyScore(modules: [Bool], size: Int) -> Int {
        var result = 0

        // Rule 1 & Rule 3 along rows
        for y in 0..<size {
            var runColor = false
            var runX = 0
            var runHistory = [Int](repeating: 0, count: 7)
            for x in 0..<size {
                let color = modules[y * size + x]
                if color == runColor {
                    runX += 1
                    if runX == 5 {
                        result += 3
                    } else if runX > 5 {
                        result += 1
                    }
                } else {
                    finderPenaltyAddHistory(runX, size: size, history: &runHistory)
                    if !runColor {
                        result += finderPenaltyCountPatterns(runHistory) * 40
                    }
                    runColor = color
                    runX = 1
                }
            }
            result += finderPenaltyTerminateAndCount(currentRunColor: runColor, currentRunLength: runX, size: size, history: &runHistory) * 40
        }

        // Rule 1 & Rule 3 along columns
        for x in 0..<size {
            var runColor = false
            var runY = 0
            var runHistory = [Int](repeating: 0, count: 7)
            for y in 0..<size {
                let color = modules[y * size + x]
                if color == runColor {
                    runY += 1
                    if runY == 5 {
                        result += 3
                    } else if runY > 5 {
                        result += 1
                    }
                } else {
                    finderPenaltyAddHistory(runY, size: size, history: &runHistory)
                    if !runColor {
                        result += finderPenaltyCountPatterns(runHistory) * 40
                    }
                    runColor = color
                    runY = 1
                }
            }
            result += finderPenaltyTerminateAndCount(currentRunColor: runColor, currentRunLength: runY, size: size, history: &runHistory) * 40
        }

        // Rule 2: 2x2 same-color blocks
        for y in 0..<(size - 1) {
            for x in 0..<(size - 1) {
                let color = modules[y * size + x]
                if color == modules[y * size + x + 1],
                   color == modules[(y + 1) * size + x],
                   color == modules[(y + 1) * size + x + 1] {
                    result += 3
                }
            }
        }

        // Rule 4: dark module balance
        let darkCount = modules.reduce(0) { $0 + ($1 ? 1 : 0) }
        let total = size * size
        let k = (abs(darkCount * 20 - total * 10) + total - 1) / total - 1
        result += max(k, 0) * 10

        return result
    }

    private static func finderPenaltyCountPatterns(_ h: [Int]) -> Int {
        let n = h[1]
        guard n > 0 else { return 0 }
        let core = h[2] == n && h[3] == n * 3 && h[4] == n && h[5] == n
        return (core && h[0] >= n * 4 && h[6] >= n ? 1 : 0)
            + (core && h[6] >= n * 4 && h[0] >= n ? 1 : 0)
    }

    private static func finderPenaltyTerminateAndCount(
        currentRunColor: Bool,
        currentRunLength: Int,
        size: Int,
        history: inout [Int]
    ) -> Int {
        var len = currentRunLength
        if currentRunColor {
            finderPenaltyAddHistory(len, size: size, history: &history)
            len = 0
        }
        len += size
        finderPenaltyAddHistory(len, size: size, history: &history)
        return finderPenaltyCountPatterns(history)
    }

    private static func finderPenaltyAddHistory(_ currentRunLength: Int, size: Int, history: inout [Int]) {
        var len = currentRunLength
        if history[0] == 0 {
            len += size
        }
        history.removeLast()
        history.insert(len, at: 0)
    }

    // MARK: - BitBuffer

    private struct BitBuffer {
        var bits: [Bool] = []
        var count: Int { bits.count }

        mutating func append(_ value: Int, bitLength: Int) {
            for i in stride(from: bitLength - 1, through: 0, by: -1) {
                bits.append(((value >> i) & 1) != 0)
            }
        }

        mutating func append(contentsOf other: [Bool]) {
            bits.append(contentsOf: other)
        }

        func toBytes() -> [UInt8] {
            var result: [UInt8] = []
            result.reserveCapacity((bits.count + 7) / 8)
            var current: UInt8 = 0
            for (index, bit) in bits.enumerated() {
                current = (current << 1) | (bit ? 1 : 0)
                if (index & 7) == 7 {
                    result.append(current)
                    current = 0
                }
            }
            if (bits.count & 7) != 0 {
                current <<= UInt8(8 - (bits.count & 7))
                result.append(current)
            }
            return result
        }
    }
}
