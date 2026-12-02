import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import PhotosUI
#endif

private struct TransientNotice: Identifiable {
    let id = UUID()
    let message: String
}

struct ContentView: View {
    @State private var draft = QRPayloadDraft()
    @State private var style = QRStyleConfiguration()
    @State private var exportSize: QRExportSize = .standard
    @State private var selectedTab: InspectorTab = .content

    @State private var matrix: QRMatrix?
    @State private var rsBudget: QRReedSolomonBudget?
    @State private var encodeError: String?
    @State private var verificationState: QRScanVerificationState = .idle
    @State private var verificationTask: Task<Void, Never>?

    @State private var isLogoImporterPresented = false
    @State private var isDropTargeted = false
    @State private var errorMessage: String?
    @State private var transientNotice: TransientNotice?

    #if os(iOS)
    @State private var photoSelection: PhotosPickerItem?
    @State private var sharePayload: SharePayload?
    #endif

    private struct RenderSignature: Equatable {
        let payload: String
        let style: QRStyleConfiguration
    }

    private var renderSignature: RenderSignature {
        RenderSignature(payload: draft.encodedString, style: style)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                if proxy.size.width >= 760 {
                    HStack(spacing: 0) {
                        inspectorPanel
                            .frame(width: 320)
                        Divider()
                        previewStage
                    }
                } else {
                    VStack(spacing: 0) {
                        previewStage
                        Divider()
                        inspectorPanel
                            .frame(height: min(370, proxy.size.height * 0.48))
                    }
                }
            }
            .navigationTitle("VibeQR")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    #if os(macOS)
                    Button(action: savePNG) {
                        Label("Save PNG…", systemImage: "square.and.arrow.down")
                    }
                    .disabled(matrix == nil)
                    .help("Save PNG…")

                    Button(action: saveSVG) {
                        Label("Save SVG…", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .disabled(matrix == nil)
                    .help("Save crisp vector SVG…")

                    Button(action: copyPNG) {
                        Label("Copy PNG", systemImage: "doc.on.doc")
                    }
                    .keyboardShortcut("c", modifiers: .command)
                    .disabled(matrix == nil)
                    .help("Copy PNG to Clipboard")

                    Button(action: saveToPhotos) {
                        Label("Save to Photos", systemImage: "photo.badge.plus")
                    }
                    .disabled(matrix == nil)
                    .help("Save PNG to Photos")
                    #else
                    exportMenu
                    #endif
                }
            }
        }
        .onAppear {
            regenerateAndVerify()
        }
        .onChange(of: renderSignature) { _, _ in
            regenerateAndVerify()
        }
        .fileImporter(
            isPresented: $isLogoImporterPresented,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false,
            onCompletion: importLogoFile
        )
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted, perform: handleDrop)
        .overlay(alignment: .top) {
            transientStatus
        }
        .alert("Couldn’t Complete That", isPresented: errorIsPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "An unknown error occurred.")
        }
        #if os(iOS)
        .onChange(of: photoSelection) { _, newItem in
            guard let newItem else { return }
            Task {
                do {
                    guard let data = try await newItem.loadTransferable(type: Data.self) else {
                        throw SystemIOError.unreadableImage
                    }
                    applyLogoImage(data: data, name: "Photo Logo")
                } catch {
                    present(error)
                }
                photoSelection = nil
            }
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(payload: payload)
        }
        #endif
    }

    private var previewStage: some View {
        PreviewStageView(
            matrix: matrix,
            rsBudget: rsBudget,
            encodeError: encodeError,
            style: style,
            verificationState: verificationState,
            isDropTargeted: isDropTargeted
        )
    }

    private var inspectorPanel: some View {
        #if os(iOS)
        InspectorPanelView(
            draft: $draft,
            style: $style,
            exportSize: $exportSize,
            selectedTab: $selectedTab,
            onChooseLogoFile: { isLogoImporterPresented = true },
            onPasteLogo: {},
            photoSelection: $photoSelection
        )
        #else
        InspectorPanelView(
            draft: $draft,
            style: $style,
            exportSize: $exportSize,
            selectedTab: $selectedTab,
            onChooseLogoFile: { isLogoImporterPresented = true },
            onPasteLogo: pasteLogo
        )
        #endif
    }

    #if os(iOS)
    private var exportMenu: some View {
        Menu {
            Button(action: sharePNG) {
                Label("Share PNG…", systemImage: "square.and.arrow.up")
            }

            Button(action: shareSVG) {
                Label("Share SVG…", systemImage: "chevron.left.forwardslash.chevron.right")
            }

            Divider()

            Button(action: copyPNG) {
                Label("Copy PNG", systemImage: "doc.on.doc")
            }

            Button(action: copySVG) {
                Label("Copy SVG Markup", systemImage: "doc.plaintext")
            }

            Button(action: saveToPhotos) {
                Label("Save to Photos", systemImage: "photo.badge.plus")
            }
        } label: {
            Label("Export", systemImage: "square.and.arrow.up")
        }
        .disabled(matrix == nil)
    }
    #endif

    @ViewBuilder
    private var transientStatus: some View {
        if let transientNotice {
            Label(transientNotice.message, systemImage: "checkmark.circle.fill")
                .font(.callout.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(.secondary.opacity(0.2))
                }
                .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
                .padding(.top, 12)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }

    private var errorIsPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { isPresented in
                if !isPresented { errorMessage = nil }
            }
        )
    }

    // MARK: - Encoding & Live Vision Verification

    private func regenerateAndVerify() {
        verificationTask?.cancel()
        let payload = draft.encodedString

        guard !payload.isEmpty else {
            matrix = nil
            rsBudget = nil
            encodeError = nil
            verificationState = .idle
            return
        }

        do {
            let currentStyle = style
            let encoded: QRMatrix
            let budget: QRReedSolomonBudget?
            if currentStyle.isBakedIntoModules {
                let result = try QREncoder.encodeForBakedLogo(
                    text: payload,
                    minVersion: currentStyle.effectiveMinVersion
                ) { previewMatrix in
                    QRBadgeProcessor.bakedOverlay(matrix: previewMatrix, style: currentStyle)
                }
                encoded = result.matrix
                budget = result.rsBudget
            } else {
                encoded = try QREncoder.encode(
                    text: payload,
                    errorCorrection: currentStyle.effectiveErrorCorrection,
                    minVersion: currentStyle.effectiveMinVersion
                )
                budget = nil
            }
            matrix = encoded
            rsBudget = budget
            encodeError = nil
            verificationState = .checking

            verificationTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled else { return }
                let result = await QRScanVerifier.verify(
                    matrix: encoded,
                    style: currentStyle,
                    expectedPayload: payload
                )
                guard !Task.isCancelled else { return }
                verificationState = result
            }
        } catch {
            matrix = nil
            rsBudget = nil
            encodeError = error.localizedDescription
            verificationState = .idle
        }
    }

    // MARK: - Logo Import & Drop

    private func importLogoFile(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess { url.stopAccessingSecurityScopedResource() }
            }
            let data = try Data(contentsOf: url)
            applyLogoImage(data: data, name: url.lastPathComponent)
        } catch {
            present(error)
        }
    }

    #if os(macOS)
    private func pasteLogo() {
        do {
            let clip = try SystemIO.clipboardImage()
            applyLogoImage(data: clip.data, name: clip.name)
        } catch {
            present(error)
        }
    }
    #endif

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
                || $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }) else {
            return false
        }

        let suggestedName = provider.suggestedName ?? "Dropped Logo"
        let typeId = provider.hasItemConformingToTypeIdentifier(UTType.image.identifier)
            ? UTType.image.identifier
            : UTType.fileURL.identifier

        provider.loadDataRepresentation(forTypeIdentifier: typeId) { data, error in
            Task { @MainActor in
                if let data, typeId == UTType.fileURL.identifier,
                   let url = URL(dataRepresentation: data, relativeTo: nil),
                   let fileData = try? Data(contentsOf: url) {
                    applyLogoImage(data: fileData, name: url.lastPathComponent)
                } else if let data {
                    applyLogoImage(data: data, name: suggestedName)
                } else if let error {
                    present(error)
                }
            }
        }
        return true
    }

    private func applyLogoImage(data: Data, name: String) {
        guard let decoded = QRBadgeProcessor.decodeCGImage(from: data) else {
            present(SystemIOError.unreadableImage)
            return
        }
        style.badgeKind = .image
        style.badgeImageData = data
        style.badgeImageName = name
        style.badgeImageAspectRatio = Double(decoded.width) / Double(max(decoded.height, 1))
        selectedTab = .badge
        presentConfirmation("Center logo updated")
    }

    // MARK: - Exports

    #if os(macOS)
    private func savePNG() {
        guard let matrix else { return }
        do {
            let data = try QRExporter.pngData(matrix: matrix, style: style, pixelSize: exportSize.rawValue)
            if try SystemIO.saveFile(data, suggestedName: "\(draft.suggestedFileStem).png", contentType: .png) {
                presentConfirmation("Saved PNG")
            }
        } catch {
            present(error)
        }
    }

    private func saveSVG() {
        guard let matrix else { return }
        do {
            let data = try QRExporter.svgData(matrix: matrix, style: style, pixelSize: exportSize.rawValue)
            if try SystemIO.saveFile(data, suggestedName: "\(draft.suggestedFileStem).svg", contentType: .svg) {
                presentConfirmation("Saved SVG")
            }
        } catch {
            present(error)
        }
    }
    #else
    private func sharePNG() {
        guard let matrix else { return }
        do {
            let data = try QRExporter.pngData(matrix: matrix, style: style, pixelSize: exportSize.rawValue)
            guard let image = UIImage(data: data) else {
                throw QRExportError.encodingFailed
            }
            sharePayload = SharePayload(items: [image])
        } catch {
            present(error)
        }
    }

    private func shareSVG() {
        guard let matrix else { return }
        do {
            let data = try QRExporter.svgData(matrix: matrix, style: style, pixelSize: exportSize.rawValue)
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(draft.suggestedFileStem).svg")
            try data.write(to: tempURL, options: .atomic)
            sharePayload = SharePayload(items: [tempURL])
        } catch {
            present(error)
        }
    }
    #endif

    private func copyPNG() {
        guard let matrix else { return }
        do {
            let data = try QRExporter.pngData(matrix: matrix, style: style, pixelSize: exportSize.rawValue)
            try SystemIO.copyPNGToClipboard(data)
            presentConfirmation("Copied PNG to Clipboard")
        } catch {
            present(error)
        }
    }

    private func copySVG() {
        guard let matrix else { return }
        do {
            let svg = QRSVGRenderer.renderSVG(matrix: matrix, style: style, pixelSize: exportSize.rawValue)
            try SystemIO.copySVGToClipboard(svg)
            presentConfirmation("Copied SVG Markup")
        } catch {
            present(error)
        }
    }

    private func saveToPhotos() {
        guard let matrix else { return }
        let stem = draft.suggestedFileStem
        let currentStyle = style
        let size = exportSize.rawValue
        Task { @MainActor in
            do {
                let data = try QRExporter.pngData(matrix: matrix, style: currentStyle, pixelSize: size)
                try await SystemIO.savePNGToPhotoLibrary(data, suggestedName: "\(stem).png")
                presentConfirmation("Saved PNG to Photos")
            } catch {
                present(error)
            }
        }
    }

    private func present(_ error: Error) {
        errorMessage = error.localizedDescription
    }

    private func presentConfirmation(_ message: String) {
        let notice = TransientNotice(message: message)
        withAnimation(.easeOut(duration: 0.18)) {
            transientNotice = notice
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard transientNotice?.id == notice.id else { return }
            withAnimation(.easeIn(duration: 0.18)) {
                transientNotice = nil
            }
        }
    }
}
