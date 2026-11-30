# VibeQR

VibeQR is a free, open-source (MIT) QR code studio for **macOS**, **iPhone/iPad**, and the **web** — with zero external dependencies, zero tracking, and 100% local generation.

**Try it live in your browser:** [carbocation.github.io/vibeqr](https://carbocation.github.io/vibeqr/)

## Features

- **Pure ISO/IEC 18004 QR engine (Versions 1–40, L/M/Q/H)** implemented cleanly from scratch in both Swift (`VibeQR/Engine/`) and vanilla ES-module JavaScript (`docs/`) so native and web builds produce bit-for-bit identical matrices and vector SVGs.
- **Smart payload builders**: Link / Text, Wi-Fi (with proper special-character escaping), Contact (vCard 3.0), Email (`mailto:`), and Phone / SMS.
- **Visual customization**: 6 module styles (Classic, Rounded, Dots, Liquid/Connected, Diamond, Leaf), 4 finder eye styles (Square, Rounded, Circle, Leaf), solid & linear gradient fills, custom eye colors, transparent backgrounds, adjustable quiet zones, Card/Banner caption frames, and one-click curated presets.
- **Center badge & baked-in two-tone logos**: Built-in vector shapes (Heart, Heart ECG, Medical Cross, Star, Shield, Sparkle, Leaf, Wi-Fi), emoji/monograms, or custom uploaded/pasted/dropped logos. Preserves your logo's natural aspect ratio inside an error-correction-budgeted rectangular cutout, supports **Original**, **Two-Tone** (crisp monochrome stencil with ink threshold & invert), and **Baked Dots** (quantizes the shape or logo directly into the QR module grid with a clean 1-module halo), and automatically upgrades error correction to High (30%).
- **Live scannability guardrails**: Real-time WCAG contrast ratio checks, quiet-zone & polarity warnings, plus on-device Vision (`VNDetectBarcodesRequest`) scan verification on macOS and iOS (and `BarcodeDetector` on supporting browsers).
- **Crisp exports**: True vector SVG and configurable-resolution PNG (512–4096 px), plus Copy to Clipboard, Save to Photos, and iOS Share Sheet.

## Native macOS & iOS App

1. Open `VibeQR.xcodeproj` in Xcode and run the `VibeQR` scheme on macOS or the iOS Simulator (no developer team required).
2. To run on a physical iPhone/iPad with your own signing team without modifying `project.pbxproj`, copy `Config/LocalSigning.xcconfig.example` to `Config/LocalSigning.xcconfig` (gitignored) and set your `DEVELOPMENT_TEAM` and `PRODUCT_BUNDLE_IDENTIFIER`.
3. Choose a payload type in the **Content** tab, customize appearance in **Style**, and optionally add an emoji, monogram, or dropped/pasted logo in **Badge**.
4. Export as PNG or SVG, copy to the clipboard (`⌘C` on macOS), save to Photos, or share via the iOS share sheet.

## GitHub Pages Web App (`docs/`)

The `docs/` directory is a standalone, zero-build-step static site:

- To publish on GitHub Pages, open **Settings → Pages** in your repository and set **Source** to **Deploy from a branch** (`main` / `/docs`).
- To preview locally, serve `docs/` with any static HTTP server (e.g. `python3 -m http.server --directory docs`).

## Tests

- **Native (macOS / Vision round-trip tests)**:
  ```sh
  xcodebuild test -project VibeQR.xcodeproj -scheme VibeQR -destination 'platform=macOS'
  ```
- **Web engine tests (Node 20+)**:
  ```sh
  node --test tests/web-engine.test.mjs
  ```

## License

MIT — see [LICENSE](LICENSE).
