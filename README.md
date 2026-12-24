# DocLens — Native iOS Document Scanner (iOS 17+)

DocLens is a CamScanner-inspired native iOS document scanner built with **SwiftUI**, **SwiftData**, **VisionKit**, **Vision**, **Core Image**, **PDFKit**, **CryptoKit**, and **LocalAuthentication**.

---

## Key Features

### 1. Smart Camera & Auto-Capture
- **Live Camera Viewfinder** (`AVCaptureSession` + `VNDetectRectanglesRequest`) with real-time smoothed quadrilateral edge detection and animated perspective overlay.
- **Auto-Capture Stability Ring**: Automatically snaps when document corners stabilize for ~1.15s, with a manual shutter fallback and cooldown.
- **Flash Control** (`.off` / `.auto` / `.on`) and **Batch Mode** vs **Single Mode** with live thumbnail stack counter.
- **Native VisionKit Scanner Shortcut** (`VNDocumentCameraViewController`) on supported hardware.
- **Imports**: Multi-select from Photos (`PhotosPicker`) with automatic edge detection, plus PDF import from Files (`PDFKit` rasterization + embedded text extraction).
- **Simulator Support**: Clean simulated viewfinder & procedural scanned pages when running in Xcode Simulator without a physical camera.

### 2. Edge Cropping & Perspective Correction
- **Interactive 4-Corner Drag Handles** (`QuadCropView`) with a **magnified circular loupe lens** floating above the dragged corner and crosshair reticle for pixel-accurate alignment.
- **Perspective Warp / Deskew** via Core Image `CIPerspectiveCorrection`.
- **Rotate (90°)**, reorder, duplicate, and delete pages in multi-page documents (`PageReorderSheet`).

### 3. Image Filters & Enhancement
- **Instant Presets**: `Original`, `Magic Color`, `Black & White`, `Grayscale`, `Lighten / Shadow Cleanup`.
- **Fine-Tuning Sliders**: Brightness, Contrast, Sharpness, and Shadow Cleanup (non-destructive per page).

### 4. On-Device OCR & Full-Text Search
- Powered by **Apple Vision** (`VNRecognizeTextRequest`, `.accurate`, language correction enabled).
- **Multi-language support** defaulting to **Vietnamese (`vi-VN` / `vi-VT`)** and **English (`en-US`)**, plus Japanese, Chinese (Simplified), Korean, French, German, and Spanish.
- Edit extracted text inline, copy all, share, and **search across titles, folders, tags, and OCR content** (case- and diacritic-insensitive) with highlighted snippets.

### 5. Annotations, Watermark & E-Signature
- **Markup Tools**: Pen, Highlighter, Rectangle, Ellipse, Arrow, Line, Text Box, **Redaction (solid blackout)**, and **Pixelate Blur** over sensitive information — with Undo/Redo.
- **Watermarks**: Custom text or image/logo watermark with tiled grid or corner placement, opacity, angle, size, and color.
- **Saved Handwritten Signatures**: Draw smoothly on a transparent canvas, store in the local signature library, and place, drag, resize, or rotate on any page.

### 6. Document Management, Export & Encrypted Vault
- **Organization**: Folders, color-coded Tags, Starred/Favorites, Recents, Grid & List layouts, and full swipe actions (Rename, Move, Duplicate, Delete, Star, Export).
- **Export Formats**:
  - **PDF**: `A4`, `US Letter`, `Legal`, `Fit to Image`, compression levels (`High`, `Balanced`, `Small`), optional margins & page numbers, plus multi-document **Merge PDFs**.
  - **JPEG / PNG Batch**: Per-page export with quality presets.
  - **TXT**: Plain extracted OCR text with page dividers.
  - **DOCX**: Valid Office Open XML (`.docx`) archive generated in pure Swift with zero external dependencies (CRC-32 + PKZIP writer).
- **Share Sheet & AirDrop** (`UIActivityViewController`), plus optional **iCloud Drive** copy backup.
- **Encrypted Vault**: AES-GCM-256 file encryption via `CryptoKit` with a Keychain-stored master key, protected by **Face ID / Touch ID / device passcode** (`LocalAuthentication`) and an optional 4-digit salted SHA-256 fallback PIN. Automatically re-locks when the app backgrounds.

---

## Architecture

```
DocLens/
├── App/          # DocLensApp (@main, SwiftData), AppState (@Observable)
├── Models/       # SwiftData @Model entities + Codable Quad/Filter/Annotation/Export types
├── Services/     # Storage & NSCache thumbnails, Core Image, Vision OCR, Export/DOCX, Vault Crypto, iCloud, PDF Import, SampleDataSeeder
├── Utilities/    # Color hex & theme tokens, UIImage downsampling/orientation, ShareSheet & toast modifiers
├── ViewModels/   # CameraScannerViewModel (AVFoundation + Vision stability loop)
├── Views/
│   ├── Main/     # ContentView + custom frosted floating TabBarView with raised Scan CTA
│   ├── Scanner/  # SmartCameraView, CameraPreviewRepresentable, DocumentCameraRepresentable, BatchReviewSheet
│   ├── Editor/   # DocumentDetailView, QuadCropView (with loupe), FilterEditorView, OCREditorView, AnnotationCanvasView, WatermarkEditorView, SignaturePadSheet, PageReorderSheet
│   ├── Library/  # DocumentsHomeView, DocumentCardView (Grid & List), FolderDetailView
│   ├── Tools/    # ToolsHubView (Image-to-Text, Merge PDFs, Sign, Watermark, Import PDF)
│   ├── Vault/    # ProfileVaultView, VaultHomeView, PasscodeSetupSheet
│   └── Components/ # ExportSheet, MoveToFolderSheet, TagManagerSheet, DocumentThumbnailView
└── Assets.xcassets/
DocLensTests/     # XCTest unit tests (Quad math, Vietnamese OCR snippet search, CRC-32, DOCX ZIP, AES-GCM)
```

---

## TestFlight & AltStore (`.ipa`) Distribution

DocLens is pre-configured with **zero paid-only entitlements enabled by default**, **centralized signing variables**, and **100% on-device processing** (no external API keys or servers required).

### Central Configuration (`Config/Signing.xcconfig`)
Edit `Config/Signing.xcconfig` — or copy `Config/Signing.local.xcconfig.example` to `Config/Signing.local.xcconfig` — to customize:
- `APP_BUNDLE_IDENTIFIER` (e.g., `com.yourname.doclens`)
- `APP_DISPLAY_NAME` (`DocLens`)
- `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`
- `DEVELOPMENT_TEAM` (optional)
- **Optional iCloud Sync (`ENABLE_ICLOUD` build flag)**: disabled by default for Free Apple ID / AltStore compatibility. To enable on a paid Apple Developer account, uncomment these two lines in `Config/Signing.local.xcconfig`:
  ```
  SWIFT_ACTIVE_COMPILATION_CONDITIONS = $(inherited) ENABLE_ICLOUD
  CODE_SIGN_ENTITLEMENTS = DocLens/DocLens-iCloud.entitlements
  ```

### Option A: AltStore / Sideloadly (`.ipa`, Free Apple ID Compatible)
On macOS with Xcode 15+:
```bash
chmod +x scripts/build_ipa.sh
./scripts/build_ipa.sh altstore
```
This outputs `build/DocLens-AltStore.ipa` (unsigned, zero paid-only entitlements). AirDrop or transfer it to your iPhone and open it in **AltStore** (or Sideloadly), which automatically re-signs it with your free Apple ID.

### Option B: TestFlight (App Store Connect)
On macOS with a paid Apple Developer account:
```bash
# Local-only (no iCloud entitlement):
BUNDLE_ID=com.yourname.doclens TEAM_ID=YOURTEAMID ./scripts/build_ipa.sh testflight

# With optional iCloud Drive backup enabled:
BUNDLE_ID=com.yourname.doclens TEAM_ID=YOURTEAMID ./scripts/build_ipa.sh testflight --icloud
```
Upload the generated `build/export/DocLens.ipa` via **Transporter** or **Xcode Organizer**.

> **Export Compliance Note**: `DocLens/Info.plist` sets `ITSAppUsesNonExemptEncryption` to `false` because `CryptoKit` (`AES.GCM`) is used solely for local on-device vault protection. Verify this setting applies to your distribution before submitting to TestFlight/App Store.

### Required Privacy Descriptions (`DocLens/Info.plist`)
All required keys are configured out of the box:
- `NSCameraUsageDescription`
- `NSPhotoLibraryUsageDescription`
- `NSPhotoLibraryAddUsageDescription`
- `NSFaceIDUsageDescription`

### 100% On-Device Processing
All core pipelines run locally with zero external API keys:
- **Camera & Scanning**: `AVFoundation` + `VisionKit` (`VNDocumentCameraViewController`)
- **Edge Detection & OCR (VN / EN + more)**: `Vision` (`VNDetectRectanglesRequest`, `VNRecognizeTextRequest`)
- **Perspective Correction & Filters**: `Core Image` (`CIPerspectiveCorrection`, `CIFilterBuiltins`)
- **Export**: `PDFKit` / `UIGraphicsPDFRenderer`, pure-Swift OOXML `.docx` ZIP writer, `UIImage` JPEG/PNG
- **Vault Security**: `CryptoKit` (`AES.GCM`), Keychain (`Security`), `LocalAuthentication`

---

## Opening & Running in Xcode

> **Note**: This project was authored on Windows. To compile and run on iOS Simulator or a physical iPhone/iPad, transfer this folder to a Mac with **Xcode 15+**.

1. Open `DocLens.xcodeproj` directly (or regenerate via `xcodegen generate` using `project.yml`).
2. Copy `Config/Signing.local.xcconfig.example` → `Config/Signing.local.xcconfig` and set a unique `APP_BUNDLE_IDENTIFIER` (or pick your team in **Signing & Capabilities**).
3. Select an **iOS 17+** Simulator or connected device and press **⌘R** (first launch seeds sample documents, folders, tags, and a signature).

---

## Running Unit Tests

Select the `DocLensTests` scheme/target in Xcode and press **⌘U**.
