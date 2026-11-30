import Foundation
import Photos
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum SystemIO {
    @MainActor
    static func copyPNGToClipboard(_ data: Data) throws {
        #if os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setData(data, forType: .png) else {
            throw SystemIOError.clipboardWriteFailed
        }
        #else
        UIPasteboard.general.setData(data, forPasteboardType: UTType.png.identifier)
        #endif
    }

    @MainActor
    static func copySVGToClipboard(_ svg: String) throws {
        #if os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let ok = pasteboard.setString(svg, forType: .string)
        if let svgData = svg.data(using: .utf8) {
            pasteboard.setData(svgData, forType: NSPasteboard.PasteboardType(UTType.svg.identifier))
        }
        guard ok else {
            throw SystemIOError.clipboardWriteFailed
        }
        #else
        UIPasteboard.general.string = svg
        #endif
    }

    static func savePNGToPhotoLibrary(_ data: Data, suggestedName: String) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw SystemIOError.photoLibraryAccessDenied
        }

        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = suggestedName
            options.uniformTypeIdentifier = UTType.png.identifier
            request.addResource(with: .photo, data: data, options: options)
        }
    }

    #if os(macOS)
    @MainActor
    static func saveFile(_ data: Data, suggestedName: String, contentType: UTType) throws -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [contentType]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = suggestedName

        guard panel.runModal() == .OK, let url = panel.url else { return false }
        try data.write(to: url, options: .atomic)
        return true
    }

    static func clipboardImage() throws -> (data: Data, name: String) {
        let pasteboard = NSPasteboard.general

        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pasteboard.data(forType: type) {
                return (data, "Pasted Logo")
            }
        }

        let classes: [AnyClass] = [NSURL.self]
        if let urls = pasteboard.readObjects(forClasses: classes) as? [URL],
           let imageURL = urls.first,
           let data = try? Data(contentsOf: imageURL) {
            return (data, imageURL.lastPathComponent)
        }

        if let image = NSImage(pasteboard: pasteboard),
           let data = image.tiffRepresentation {
            return (data, "Pasted Logo")
        }

        throw SystemIOError.noClipboardImage
    }
    #endif
}

enum SystemIOError: LocalizedError {
    case clipboardWriteFailed
    case photoLibraryAccessDenied
    case noClipboardImage
    case unreadableImage

    var errorDescription: String? {
        switch self {
        case .clipboardWriteFailed:
            return "Could not write to the clipboard."
        case .photoLibraryAccessDenied:
            return "VibeQR does not have permission to save images to Photos."
        case .noClipboardImage:
            return "The clipboard does not contain an image."
        case .unreadableImage:
            return "That image could not be read."
        }
    }
}

#if os(iOS)
struct SharePayload: Identifiable {
    let id = UUID()
    let items: [Any]
}

struct ShareSheet: UIViewControllerRepresentable {
    let payload: SharePayload

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: payload.items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif
