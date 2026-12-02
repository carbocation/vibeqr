import SwiftUI

struct PreviewStageView: View {
    let matrix: QRMatrix?
    var rsBudget: QRReedSolomonBudget? = nil
    let encodeError: String?
    let style: QRStyleConfiguration
    let verificationState: QRScanVerificationState
    let isDropTargeted: Bool

    var body: some View {
        ZStack {
            studioBackdrop

            VStack(spacing: 18) {
                Spacer(minLength: 8)

                if let matrix {
                    qrPreviewCard(matrix: matrix)
                } else {
                    emptyState
                }

                statusFooter

                Spacer(minLength: 8)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.tint, style: StrokeStyle(lineWidth: 4, dash: [10, 8]))
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 36, weight: .medium))
                            Text("Drop to use as center logo")
                                .font(.headline)
                        }
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .padding(18)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.16), value: isDropTargeted)
        .frame(minWidth: 320, minHeight: 280)
    }

    private var studioBackdrop: some View {
        ZStack {
            Color.secondary.opacity(0.07)
            Canvas { context, size in
                let spacing: CGFloat = 18
                let dot = Path(ellipseIn: CGRect(x: 0, y: 0, width: 2, height: 2))
                for x in stride(from: spacing, through: size.width, by: spacing) {
                    for y in stride(from: spacing, through: size.height, by: spacing) {
                        context.fill(
                            dot.offsetBy(dx: x, dy: y),
                            with: .color(.secondary.opacity(0.14))
                        )
                    }
                }
            }
        }
    }

    private func qrPreviewCard(matrix: QRMatrix) -> some View {
        ZStack {
            if style.transparentBackground && style.frameStyle == .none {
                checkerboardBackdrop
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            QRCodeCanvasView(matrix: matrix, style: style)
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: style.frameStyle == .none ? 14 : 0,
                        style: .continuous
                    )
                )
        }
        .frame(maxWidth: 400, maxHeight: 440)
        .shadow(color: .black.opacity(0.16), radius: 22, y: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Generated QR code preview")
    }

    private var checkerboardBackdrop: some View {
        Canvas { context, size in
            let tile: CGFloat = 12
            let cols = Int(ceil(size.width / tile))
            let rows = Int(ceil(size.height / tile))
            for r in 0..<rows {
                for c in 0..<cols {
                    let isAlt = (r + c).isMultiple(of: 2)
                    context.fill(
                        Path(CGRect(x: CGFloat(c) * tile, y: CGFloat(r) * tile, width: tile, height: tile)),
                        with: .color(isAlt ? Color.secondary.opacity(0.12) : Color.secondary.opacity(0.04))
                    )
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "qrcode")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.tint)
                .symbolRenderingMode(.hierarchical)

            VStack(spacing: 5) {
                Text(encodeError == nil ? "Ready to generate" : "Cannot encode payload")
                    .font(.title3.weight(.semibold))
                Text(encodeError ?? "Enter a link, Wi-Fi credentials, or contact details in the inspector.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
        }
        .padding(32)
    }

    @ViewBuilder
    private var statusFooter: some View {
        if let matrix {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    verificationBadge

                    let rsMeta = rsBudget.map { " · RS \($0.maxBlockErrors)/\($0.maxCorrectablePerBlock)" } ?? ""
                    Text("v\(matrix.version) · \(matrix.size)×\(matrix.size) · EC \(matrix.errorCorrection.shortTitle)\(rsMeta)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    if !style.transparentBackground {
                        Text(String(format: "%.1f:1", style.minimumContrastRatio))
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(style.minimumContrastRatio >= 4.5 ? Color.secondary : Color.orange)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(.regularMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(.secondary.opacity(0.18))
                }

                if let warning = style.scannabilityWarnings(rsBudget: rsBudget).first {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                }
            }
        }
    }

    @ViewBuilder
    private var verificationBadge: some View {
        switch verificationState {
        case .idle, .checking:
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text("Checking scan…")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)

        case .verified:
            Label("Verified scannable", systemImage: "checkmark.seal.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.green)

        case .mismatch:
            Label("Scan mismatch", systemImage: "exclamationmark.octagon.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.red)

        case .unreadable:
            Label("Not scannable", systemImage: "xmark.octagon.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.red)
        }
    }
}
