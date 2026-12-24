import SwiftUI
import PhotosUI
import VisionKit
import UniformTypeIdentifiers

/// Full-screen CamScanner-style camera interface with:
/// - Real-time quadrilateral edge detection & animated perspective overlay
/// - Auto-capture stability progress ring
/// - Flash toggle, manual shutter, batch mode toggle
/// - Photos library import, PDF import, and Apple VisionKit scanner shortcut
struct SmartCameraView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    let onSaveDocument: (String, [CapturedPageDraft]) -> Void

    @State private var viewModel = CameraScannerViewModel()
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var showPDFImporter = false
    @State private var showBatchReview = false
    @State private var showSystemCamera = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Live camera or simulator backdrop
            if viewModel.isSimulatorMode {
                simulatorBackdrop
            } else if viewModel.cameraAuthorized {
                CameraPreviewRepresentable(session: viewModel.session)
                    .ignoresSafeArea()
            } else {
                cameraPermissionPrompt
            }

            // Real-time quadrilateral perspective overlay
            if let quad = viewModel.detectedQuad {
                GeometryReader { geo in
                    let rect = CGRect(origin: .zero, size: geo.size)
                    let pts = quad.scaled(to: rect)
                    ZStack {
                        Path { path in
                            guard let first = pts.first else { return }
                            path.move(to: first)
                            pts.dropFirst().forEach { path.addLine(to: $0) }
                            path.closeSubpath()
                        }
                        .fill(DocLensTheme.primary.opacity(0.18))

                        Path { path in
                            guard let first = pts.first else { return }
                            path.move(to: first)
                            pts.dropFirst().forEach { path.addLine(to: $0) }
                            path.closeSubpath()
                        }
                        .stroke(DocLensTheme.primary, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))

                        ForEach(0..<pts.count, id: \.self) { i in
                            Circle()
                                .fill(Color.white)
                                .frame(width: 12, height: 12)
                                .overlay(Circle().stroke(DocLensTheme.primary, lineWidth: 2.5))
                                .position(pts[i])
                        }
                    }
                    .animation(.easeOut(duration: 0.12), value: quad)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }

            // White shutter flash pulse
            if viewModel.flashShutterEffect {
                Color.white.opacity(0.85)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            // Top & Bottom HUD Controls
            VStack {
                topBar
                Spacer()
                statusBanner
                bottomControls
            }
        }
        .statusBarHidden(true)
        .onAppear {
            viewModel.autoCaptureEnabled = appState.autoCaptureEnabled
            viewModel.defaultFilterPreset = appState.defaultFilterPreset
            viewModel.start()
        }
        .onDisappear {
            viewModel.stop()
        }
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        viewModel.addImportedImage(image)
                    }
                }
                selectedPhotoItems = []
                if !viewModel.capturedPages.isEmpty {
                    showBatchReview = true
                }
            }
        }
        .fileImporter(
            isPresented: $showPDFImporter,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                if let imported = try? PDFImportService.importPDF(from: url), !imported.pages.isEmpty {
                    viewModel.addImportedPDFPages(imported.pages)
                    showBatchReview = true
                }
            }
        }
        .sheet(isPresented: $showBatchReview) {
            BatchReviewSheet(
                drafts: $viewModel.capturedPages,
                defaultTitle: defaultScanTitle()
            ) { title, finalizedDrafts in
                onSaveDocument(title, finalizedDrafts)
                viewModel.clearDrafts()
                showBatchReview = false
                dismiss()
            }
        }
        .fullScreenCover(isPresented: $showSystemCamera) {
            DocumentCameraRepresentable(
                onScanCompleted: { images in
                    showSystemCamera = false
                    for img in images {
                        viewModel.addImportedImage(img)
                    }
                    if !images.isEmpty {
                        showBatchReview = true
                    }
                },
                onCancel: {
                    showSystemCamera = false
                }
            )
            .ignoresSafeArea()
        }
        .alert("Camera Error", isPresented: Binding(get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } })) {
            Button("OK") { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: - Subviews

    private var topBar: some View {
        HStack(spacing: 16) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(.black.opacity(0.45), in: Circle())
            }

            Spacer()

            Button {
                viewModel.toggleFlash()
            } label: {
                Image(systemName: viewModel.flashMode.iconName)
                    .font(.headline)
                    .foregroundStyle(viewModel.flashMode == .on ? .yellow : .white)
                    .frame(width: 40, height: 40)
                    .background(.black.opacity(0.45), in: Circle())
            }

            Button {
                viewModel.toggleAutoCapture()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: viewModel.autoCaptureEnabled ? "a.circle.fill" : "a.circle")
                    Text("Auto")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(viewModel.autoCaptureEnabled ? DocLensTheme.primary : .white)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(.black.opacity(0.55), in: Capsule())
            }

            if VNDocumentCameraViewController.isSupported && !viewModel.isSimulatorMode {
                Button {
                    showSystemCamera = true
                } label: {
                    Image(systemName: "viewfinder")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.black.opacity(0.45), in: Circle())
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
    }

    private var statusBanner: some View {
        Text(viewModel.statusHint)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(.black.opacity(0.55), in: Capsule())
            .padding(.bottom, 16)
    }

    private var bottomControls: some View {
        VStack(spacing: 18) {
            // Mode Switcher: Single vs Batch
            HStack(spacing: 24) {
                Button {
                    viewModel.isBatchMode = false
                    HapticService.selection()
                } label: {
                    Text("SINGLE")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(!viewModel.isBatchMode ? DocLensTheme.primary : .white.opacity(0.65))
                }
                Button {
                    viewModel.isBatchMode = true
                    HapticService.selection()
                } label: {
                    Text("BATCH")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(viewModel.isBatchMode ? DocLensTheme.primary : .white.opacity(0.65))
                }
            }

            HStack {
                // Photos & PDF import cluster
                HStack(spacing: 14) {
                    PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: 20, matching: .images) {
                        VStack(spacing: 4) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.title3)
                            Text("Photos")
                                .font(.caption2)
                        }
                        .foregroundStyle(.white)
                        .frame(width: 52)
                    }

                    Button {
                        showPDFImporter = true
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "doc.badge.plus")
                                .font(.title3)
                            Text("PDF")
                                .font(.caption2)
                        }
                        .foregroundStyle(.white)
                        .frame(width: 44)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Center Shutter Button with Auto-Capture Ring
                Button {
                    viewModel.capturePhoto()
                    if !viewModel.isBatchMode {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            if !viewModel.capturedPages.isEmpty {
                                showBatchReview = true
                            }
                        }
                    }
                } label: {
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.4), lineWidth: 4)
                            .frame(width: 78, height: 78)

                        if viewModel.autoCaptureProgress > 0 {
                            Circle()
                                .trim(from: 0, to: viewModel.autoCaptureProgress)
                                .stroke(DocLensTheme.primary, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                                .frame(width: 78, height: 78)
                                .rotationEffect(.degrees(-90))
                        }

                        Circle()
                            .fill(Color.white)
                            .frame(width: 64, height: 64)
                            .scaleEffect(viewModel.isCapturing ? 0.88 : 1.0)
                    }
                }
                .animation(.easeOut(duration: 0.12), value: viewModel.isCapturing)

                // Right: Captured Batch Stack Pill / Done Button
                Group {
                    if let last = viewModel.capturedPages.last {
                        Button {
                            showBatchReview = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(uiImage: last.originalImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 42, height: 52)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay(
                                        Text("\(viewModel.capturedPages.count)")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 22, height: 22)
                                            .background(DocLensTheme.primary, in: Circle())
                                            .offset(x: 16, y: -22)
                                    )
                                Image(systemName: "arrow.right.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(DocLensTheme.primary)
                            }
                        }
                    } else {
                        Spacer().frame(width: 96)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 22)
        }
        .padding(.top, 18)
        .padding(.bottom, 30)
        .background(
            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private var simulatorBackdrop: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "#1E293B"), Color(hex: "#334155")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            // Faux document on desk inside the simulator
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.white.opacity(0.92))
                .frame(width: 290, height: 420)
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 14) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(DocLensTheme.primary.opacity(0.75))
                            .frame(width: 140, height: 18)
                        ForEach(0..<8, id: \.self) { idx in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.gray.opacity(idx % 3 == 0 ? 0.45 : 0.28))
                                .frame(width: idx % 2 == 0 ? 220 : 180, height: 10)
                        }
                    }
                    .padding(24)
                }
                .shadow(color: .black.opacity(0.35), radius: 22, y: 12)
        }
    }

    private var cameraPermissionPrompt: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill")
                .font(.system(size: 48))
                .foregroundStyle(.white.opacity(0.7))
            Text("Camera Access Required")
                .font(.title3.bold())
                .foregroundStyle(.white)
            Text("Allow camera access in Settings to scan documents with live edge detection.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(DocLensTheme.primary)
        }
    }

    private func defaultScanTitle() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        return "Scan \(formatter.string(from: .now))"
    }
}
