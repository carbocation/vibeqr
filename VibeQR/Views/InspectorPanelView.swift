import SwiftUI

#if os(macOS)
import AppKit
#else
import PhotosUI
import UIKit
#endif

enum InspectorTab: String, CaseIterable, Identifiable {
    case content = "Content"
    case style = "Style"
    case badge = "Badge"

    var id: String { rawValue }
}

struct InspectorPanelView: View {
    @Binding var draft: QRPayloadDraft
    @Binding var style: QRStyleConfiguration
    @Binding var exportSize: QRExportSize
    @Binding var selectedTab: InspectorTab
    let onChooseLogoFile: () -> Void
    let onPasteLogo: () -> Void
    #if os(iOS)
    @Binding var photoSelection: PhotosPickerItem?
    #endif

    private static let quickEmojis = ["✨", "🚀", "📶", "☕️", "🎵", "❤️", "🌐", "📍"]

    var body: some View {
        VStack(spacing: 0) {
            Picker("Inspector", selection: $selectedTab) {
                ForEach(InspectorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch selectedTab {
                    case .content:
                        contentTab
                    case .style:
                        styleTab
                    case .badge:
                        badgeTab
                    }
                }
                .padding(16)
            }
        }
        .background(.regularMaterial)
    }

    // MARK: - Content Tab

    private var contentTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("Payload Type")

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                    ForEach(QRPayloadKind.allCases) { kind in
                        let isSelected = draft.kind == kind
                        Button {
                            draft.kind = kind
                        } label: {
                            Label(kind.title, systemImage: kind.systemImage)
                                .font(.callout.weight(isSelected ? .semibold : .regular))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    isSelected ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            payloadFields

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("Error Correction")

                Picker("Error Correction", selection: $style.errorCorrection) {
                    ForEach(QRErrorCorrectionLevel.allCases) { level in
                        Text(level.shortTitle).tag(level)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(style.hasActiveBadge)

                if style.isBakedIntoModules {
                    Text("Automatically optimized (version, EC level, mask & GF(2) padding) for your baked logo size.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if style.hasActiveBadge {
                    Text("Automatically set to High (30%) while a center badge is active.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(style.errorCorrection.title) — higher levels survive damage or logos better at the cost of denser dots.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Export Resolution")

                Picker("PNG Size", selection: $exportSize) {
                    ForEach(QRExportSize.allCases) { size in
                        Text(size.title).tag(size)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    @ViewBuilder
    private var payloadFields: some View {
        switch draft.kind {
        case .textOrURL:
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Link or Text")
                TextEditor(text: $draft.text)
                    .font(.body)
                    .frame(minHeight: 88, maxHeight: 140)
                    .padding(6)
                    .background(.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(.secondary.opacity(0.22))
                    }
                Text("\(draft.encodedString.utf8.count) UTF-8 bytes")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .wifi:
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("Wi-Fi Network")
                labeledField("Network Name (SSID)", text: $draft.wifiSSID, placeholder: "CoffeeShopGuest")
                Picker("Security", selection: $draft.wifiEncryption) {
                    ForEach(WiFiEncryption.allCases) { enc in
                        Text(enc.title).tag(enc)
                    }
                }
                if draft.wifiEncryption != .none {
                    labeledField("Password", text: $draft.wifiPassword, placeholder: "••••••••")
                }
                Toggle("Hidden network", isOn: $draft.wifiHidden)
            }

        case .contact:
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("Contact Card (vCard)")
                HStack(spacing: 8) {
                    labeledField("First Name", text: $draft.contactFirstName, placeholder: "Ada")
                    labeledField("Last Name", text: $draft.contactLastName, placeholder: "Lovelace")
                }
                labeledField("Organization", text: $draft.contactOrganization, placeholder: "Analytical Engine Lab")
                labeledField("Role / Title", text: $draft.contactTitle, placeholder: "Lead Mathematician")
                labeledField("Phone", text: $draft.contactPhone, placeholder: "+1 555 0100")
                labeledField("Email", text: $draft.contactEmail, placeholder: "ada@example.org")
                labeledField("Website", text: $draft.contactWebsite, placeholder: "https://example.org")
                labeledField("Note", text: $draft.contactNote, placeholder: "Optional note")
            }

        case .email:
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("Email Message")
                labeledField("Recipient", text: $draft.emailAddress, placeholder: "hello@example.org")
                labeledField("Subject", text: $draft.emailSubject, placeholder: "Hello!")
                labeledField("Body", text: $draft.emailBody, placeholder: "Optional prefilled message")
            }

        case .phoneOrSMS:
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("Phone or SMS")
                Picker("Action", selection: $draft.phoneMode) {
                    ForEach(PhoneActionMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                labeledField("Phone Number", text: $draft.phoneNumber, placeholder: "+1 555 0199")
                if draft.phoneMode == .sms {
                    labeledField("Message", text: $draft.smsBody, placeholder: "Optional prefilled SMS")
                }
            }
        }
    }

    // MARK: - Style Tab

    private var styleTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("Presets")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                    ForEach(QRStylePreset.all) { preset in
                        Button {
                            preset.apply(&style)
                        } label: {
                            VStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(preset.swatchBackground.swiftUIColor)
                                    .frame(height: 30)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(
                                                LinearGradient(
                                                    colors: [preset.swatchStart.swiftUIColor, preset.swatchEnd.swiftUIColor],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                            .frame(width: 16, height: 16)
                                    }
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(.secondary.opacity(0.25), lineWidth: 1)
                                    }
                                Text(preset.name)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                            }
                            .padding(6)
                            .frame(maxWidth: .infinity)
                            .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("Geometry")

                Picker("Modules", selection: $style.moduleStyle) {
                    ForEach(QRModuleStyle.allCases) { moduleStyle in
                        Text(moduleStyle.title).tag(moduleStyle)
                    }
                }

                Picker("Corner Eyes", selection: $style.eyeStyle) {
                    ForEach(QREyeStyle.allCases) { eyeStyle in
                        Text(eyeStyle.title).tag(eyeStyle)
                    }
                }
                .pickerStyle(.segmented)

                Stepper("Quiet Zone: \(style.quietZone) modules", value: $style.quietZone, in: 1...8)
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("Colors")

                ColorPicker("Foreground", selection: colorBinding(\.foregroundColor), supportsOpacity: false)

                Toggle("Gradient fill", isOn: $style.useGradient)
                if style.useGradient {
                    ColorPicker("Gradient end", selection: colorBinding(\.gradientEndColor), supportsOpacity: false)
                    Picker("Direction", selection: $style.gradientDirection) {
                        ForEach(QRGradientDirection.allCases) { dir in
                            Text(dir.title).tag(dir)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Toggle("Custom eye color", isOn: $style.useCustomEyeColor)
                if style.useCustomEyeColor {
                    ColorPicker("Eye color", selection: colorBinding(\.eyeColor), supportsOpacity: false)
                }

                Toggle("Transparent background", isOn: $style.transparentBackground)
                if !style.transparentBackground || style.frameStyle != .none {
                    ColorPicker("Background", selection: colorBinding(\.backgroundColor), supportsOpacity: false)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("Frame & Caption")

                Picker("Frame", selection: $style.frameStyle) {
                    ForEach(QRFrameStyle.allCases) { frame in
                        Text(frame.title).tag(frame)
                    }
                }
                .pickerStyle(.segmented)

                if style.frameStyle != .none {
                    labeledField("Caption", text: $style.frameCaption, placeholder: "SCAN ME")
                }
            }
        }
    }

    // MARK: - Badge Tab

    private var badgeTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("Center Badge")

                Picker("Badge Type", selection: $style.badgeKind) {
                    ForEach(QRBadgeKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
            }

            if style.badgeKind == .shape {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("Built-In Shape")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 8) {
                        ForEach(QRBuiltInShape.allCases) { shape in
                            let isSelected = style.badgeBuiltInShape == shape
                            Button {
                                style.badgeBuiltInShape = shape
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: shape.systemImage)
                                        .font(.title3)
                                    Text(shape.title)
                                        .font(.caption2.weight(.medium))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    isSelected ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Picker("Rendering", selection: shapeRenderStyleBinding) {
                        Text(QRBadgeRenderStyle.twoTone.title).tag(QRBadgeRenderStyle.twoTone)
                        Text(QRBadgeRenderStyle.bakedIn.title).tag(QRBadgeRenderStyle.bakedIn)
                    }
                    .pickerStyle(.segmented)

                    Toggle("Invert light / dark", isOn: $style.badgeInvert)
                }
            }

            if style.badgeKind == .text {
                VStack(alignment: .leading, spacing: 12) {
                    labeledField("Emoji or Short Monogram", text: $style.badgeText, placeholder: "✨ or QR")

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 38), spacing: 6)], spacing: 6) {
                        ForEach(Self.quickEmojis, id: \.self) { emoji in
                            Button {
                                style.badgeText = emoji
                            } label: {
                                Text(emoji)
                                    .font(.title3)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if style.badgeKind == .image {
                VStack(alignment: .leading, spacing: 10) {
                    #if os(iOS)
                    PhotosPicker(selection: $photoSelection, matching: .images) {
                        Label("Choose from Photos", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button(action: onChooseLogoFile) {
                        Label("Browse Files", systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    #else
                    Button(action: onChooseLogoFile) {
                        Label("Choose Logo Image…", systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button(action: onPasteLogo) {
                        Label("Paste Image from Clipboard", systemImage: "doc.on.clipboard")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Text("Tip: drag any image onto the QR preview to set it as the center logo. Aspect ratio is preserved automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    #endif

                    if let name = style.badgeImageName {
                        HStack {
                            Label(name, systemImage: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Button("Clear", role: .destructive) {
                                style.badgeImageData = nil
                                style.badgeImageName = nil
                                style.badgeImageAspectRatio = 1.0
                            }
                            .controlSize(.small)
                        }
                    }

                    if style.badgeImageData != nil {
                        Picker("Logo Style", selection: $style.badgeRenderStyle) {
                            ForEach(QRBadgeRenderStyle.allCases) { render in
                                Text(render.title).tag(render)
                            }
                        }
                        .pickerStyle(.segmented)

                        if style.badgeRenderStyle != .original {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Ink Threshold")
                                        .font(.callout)
                                    Spacer()
                                    Text("\(Int(round(style.badgeThreshold * 100)))%")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Slider(value: $style.badgeThreshold, in: 0.15...0.85)
                            }

                            Toggle("Invert light / dark", isOn: $style.badgeInvert)
                        }
                    }
                }
            }

            if style.badgeKind != .none {
                Divider()

                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("Badge Geometry")

                    if !style.isBakedIntoModules {
                        Picker("Plate Shape", selection: $style.badgeShape) {
                            ForEach(QRBadgeShape.allCases) { shape in
                                Text(shape.title).tag(shape)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Size")
                                .font(.callout)
                            Spacer()
                            Text("\(Int(round(style.effectiveBadgeFraction * 100)))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $style.badgeScale, in: 0.14...(style.isBakedIntoModules ? 0.75 : 0.26))
                    }
                    .onChange(of: style.isBakedIntoModules) { _, isBaked in
                        if !isBaked && style.badgeScale > 0.26 {
                            style.badgeScale = 0.26
                        }
                    }

                    Text(
                        style.isBakedIntoModules
                            ? "Bakes your two-tone logo into the QR module grid using auto-selected EC/version density, GF(2) padding solving, and live Reed-Solomon headroom checks."
                            : "Preserves your logo's aspect ratio within the same error-correction area budget and upgrades error correction to High (30%)."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var shapeRenderStyleBinding: Binding<QRBadgeRenderStyle> {
        Binding(
            get: { style.badgeRenderStyle == .bakedIn ? .bakedIn : .twoTone },
            set: { style.badgeRenderStyle = $0 }
        )
    }

    // MARK: - Helpers

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
    }

    private func labeledField(_ title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func colorBinding(_ keyPath: WritableKeyPath<QRStyleConfiguration, QRRGBColor>) -> Binding<Color> {
        Binding(
            get: { style[keyPath: keyPath].swiftUIColor },
            set: { newColor in
                if let rgb = Self.rgbColor(from: newColor) {
                    style[keyPath: keyPath] = rgb
                }
            }
        )
    }

    private static func rgbColor(from color: Color) -> QRRGBColor? {
        #if os(macOS)
        guard let nsColor = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        return QRRGBColor(
            red: Double(nsColor.redComponent),
            green: Double(nsColor.greenComponent),
            blue: Double(nsColor.blueComponent)
        )
        #else
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        return QRRGBColor(red: Double(r), green: Double(g), blue: Double(b))
        #endif
    }
}
