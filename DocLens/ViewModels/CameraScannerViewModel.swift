import AVFoundation
import UIKit
import Vision
import Observation

/// Temporary captured page waiting in the batch session before saving to SwiftData.
struct CapturedPageDraft: Identifiable {
    let id = UUID()
    var originalImage: UIImage
    var cropQuad: QuadPoints
    var rotationDegrees: Int = 0
    var adjustments: PageAdjustments
    var prefilledOCRText: String = ""
}

enum ScannerFlashMode: String, CaseIterable {
    case off, auto, on

    var iconName: String {
        switch self {
        case .off: return "bolt.slash.fill"
        case .auto: return "bolt.badge.a.fill"
        case .on: return "bolt.fill"
        }
    }

    var avFlashMode: AVCaptureDevice.FlashMode {
        switch self {
        case .off: return .off
        case .auto: return .auto
        case .on: return .on
        }
    }

    mutating func cycle() {
        switch self {
        case .off: self = .auto
        case .auto: self = .on
        case .on: self = .off
        }
    }
}

/// Non-isolated AVFoundation capture controller owning the session queues and delegate callbacks.
/// Keeps all AVFoundation / Vision frame state strictly off `@MainActor` for Swift 5.9 & Swift 6 safety.
final class CameraSessionController: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "com.doclens.camera.session")
    private let visionQueue = DispatchQueue(label: "com.doclens.camera.vision")
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()

    private var isConfigured = false
    private var lastAnalyzedTime: TimeInterval = 0
    private var isAnalyzingFrame = false

    var onQuadDetected: (@Sendable (QuadPoints?) -> Void)?
    var onPhotoCaptured: (@Sendable (Result<UIImage, Error>) -> Void)?
    var onError: (@Sendable (String) -> Void)?

    func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo

                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: device),
                      self.session.canAddInput(input) else {
                    self.session.commitConfiguration()
                    self.onError?("Back camera is unavailable.")
                    return
                }
                self.session.addInput(input)

                if device.isFocusModeSupported(.continuousAutoFocus) {
                    try? device.lockForConfiguration()
                    device.focusMode = .continuousAutoFocus
                    device.unlockForConfiguration()
                }

                if self.session.canAddOutput(self.photoOutput) {
                    self.session.addOutput(self.photoOutput)
                    if #available(iOS 16.0, *) {
                        self.photoOutput.maxPhotoDimensions = device.activeFormat.supportedMaxPhotoDimensions.first ?? CMVideoDimensions(width: 4032, height: 3024)
                    } else {
                        self.photoOutput.isHighResolutionCaptureEnabled = true
                    }
                }

                self.videoOutput.alwaysDiscardsLateVideoFrames = true
                self.videoOutput.setSampleBufferDelegate(self, queue: self.visionQueue)
                if self.session.canAddOutput(self.videoOutput) {
                    self.session.addOutput(self.videoOutput)
                    if let conn = self.videoOutput.connection(with: .video) {
                        if #available(iOS 17.0, *), conn.isVideoRotationAngleSupported(90) {
                            conn.videoRotationAngle = 90
                        } else if conn.isVideoOrientationSupported {
                            conn.videoOrientation = .portrait
                        }
                    }
                }

                self.session.commitConfiguration()
                self.isConfigured = true
            }

            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func capturePhoto(flashMode: AVCaptureDevice.FlashMode) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let settings = AVCapturePhotoSettings()
            if self.photoOutput.supportedFlashModes.contains(flashMode) {
                settings.flashMode = flashMode
            }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }
}

extension CameraSessionController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let now = CACurrentMediaTime()
        guard !isAnalyzingFrame, now - lastAnalyzedTime > 0.12 else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        isAnalyzingFrame = true
        lastAnalyzedTime = now
        defer { isAnalyzingFrame = false }

        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 1
        request.minimumConfidence = 0.65
        request.minimumAspectRatio = 0.35
        request.maximumAspectRatio = 1.0
        request.quadratureTolerance = 35
        request.minimumSize = 0.18

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        try? handler.perform([request])

        let quad = request.results?.first.map { QuadPoints.fromVision($0) }
        onQuadDetected?(quad)
    }
}

extension CameraSessionController: AVCapturePhotoCaptureDelegate {
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        if let error {
            onPhotoCaptured?(.failure(error))
            return
        }
        guard let data = photo.fileDataRepresentation(),
              let rawImage = UIImage(data: data) else {
            let err = NSError(
                domain: "DocLensCamera",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Failed to capture image."]
            )
            onPhotoCaptured?(.failure(err))
            return
        }
        onPhotoCaptured?(.success(rawImage.normalizedOrientation()))
    }
}

/// Drives the live camera viewfinder, Vision real-time quadrilateral edge detection,
/// stability-based auto-capture countdown, flash control, and multi-page batch queue.
@Observable
@MainActor
final class CameraScannerViewModel {
    private let controller = CameraSessionController()
    var session: AVCaptureSession { controller.session }

    var detectedQuad: QuadPoints?
    var autoCaptureProgress: Double = 0
    var autoCaptureEnabled: Bool = true
    var isBatchMode: Bool = true
    var flashMode: ScannerFlashMode = .auto
    var capturedPages: [CapturedPageDraft] = []
    var cameraAuthorized: Bool = false
    var isSimulatorMode: Bool = false
    var statusHint: String = "Position document inside frame"
    var isCapturing: Bool = false
    var flashShutterEffect: Bool = false
    var errorMessage: String?

    var defaultFilterPreset: ImageFilterPreset = .magicColor

    @ObservationIgnored private var stableSince: TimeInterval?
    @ObservationIgnored private var lastAutoCaptureTime: TimeInterval = 0
    @ObservationIgnored private var previousStableQuad: QuadPoints?
    @ObservationIgnored private var simulatorTimer: Timer?

    private let stabilityThreshold: CGFloat = 0.032
    private let stabilityDuration: TimeInterval = 1.15
    private let autoCaptureCooldown: TimeInterval = 2.0

    init() {
        #if targetEnvironment(simulator)
        isSimulatorMode = true
        cameraAuthorized = true
        #endif

        controller.onQuadDetected = { [weak self] quad in
            Task { @MainActor [weak self] in
                self?.handleDetectedQuad(quad)
            }
        }
        controller.onPhotoCaptured = { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch result {
                case .success(let normalized):
                    let quad: QuadPoints
                    if let existing = self.detectedQuad {
                        quad = existing
                    } else if let detected = await OCRService.shared.detectDocumentQuad(in: normalized) {
                        quad = detected
                    } else {
                        quad = .full
                    }
                    let draft = CapturedPageDraft(
                        originalImage: normalized,
                        cropQuad: quad,
                        adjustments: self.defaultFilterPreset.defaultAdjustments
                    )
                    self.capturedPages.append(draft)
                case .failure(let error):
                    self.errorMessage = error.localizedDescription
                }
                self.isCapturing = false
            }
        }
        controller.onError = { [weak self] message in
            Task { @MainActor [weak self] in
                self?.errorMessage = message
            }
        }
    }

    func start() {
        if isSimulatorMode {
            startSimulatorPreviewLoop()
            return
        }
        checkPermissionsAndStart()
    }

    func stop() {
        simulatorTimer?.invalidate()
        simulatorTimer = nil
        if !isSimulatorMode {
            controller.stop()
        }
    }

    func toggleFlash() {
        flashMode.cycle()
        HapticService.selection()
    }

    func toggleAutoCapture() {
        autoCaptureEnabled.toggle()
        autoCaptureProgress = 0
        stableSince = nil
        statusHint = autoCaptureEnabled ? "Auto-capture ready" : "Tap shutter to capture"
        HapticService.selection()
    }

    func toggleBatchMode() {
        isBatchMode.toggle()
        HapticService.selection()
    }

    func capturePhoto() {
        guard !isCapturing else { return }
        isCapturing = true
        autoCaptureProgress = 0
        stableSince = nil
        triggerShutterFlash()
        HapticService.impact(.medium)

        if isSimulatorMode {
            let mock = makeSimulatorSampleImage(pageNumber: capturedPages.count + 1)
            let quad = detectedQuad ?? .insetDefault
            let draft = CapturedPageDraft(
                originalImage: mock,
                cropQuad: quad,
                adjustments: defaultFilterPreset.defaultAdjustments
            )
            capturedPages.append(draft)
            isCapturing = false
            return
        }

        controller.capturePhoto(flashMode: flashMode.avFlashMode)
    }

    /// Adds an imported image (from Photos library) and asynchronously detects its document quad.
    func addImportedImage(_ image: UIImage) {
        let normalized = image.normalizedOrientation()
        let draft = CapturedPageDraft(
            originalImage: normalized,
            cropQuad: .full,
            adjustments: defaultFilterPreset.defaultAdjustments
        )
        capturedPages.append(draft)
        let draftID = draft.id

        Task {
            if let detected = await OCRService.shared.detectDocumentQuad(in: normalized),
               let index = capturedPages.firstIndex(where: { $0.id == draftID }) {
                capturedPages[index].cropQuad = detected
            }
        }
    }

    /// Adds rasterized pages imported from a PDF file.
    func addImportedPDFPages(_ pages: [PDFImportService.ImportedPDFPage]) {
        for p in pages {
            capturedPages.append(
                CapturedPageDraft(
                    originalImage: p.image.normalizedOrientation(),
                    cropQuad: .full,
                    adjustments: ImageFilterPreset.original.defaultAdjustments,
                    prefilledOCRText: p.extractedText
                )
            )
        }
    }

    func removeDraft(at index: Int) {
        guard capturedPages.indices.contains(index) else { return }
        capturedPages.remove(at: index)
    }

    func clearDrafts() {
        capturedPages.removeAll()
    }

    private func triggerShutterFlash() {
        flashShutterEffect = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(140))
            flashShutterEffect = false
        }
    }

    // MARK: - Camera Permissions

    private func checkPermissionsAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraAuthorized = true
            controller.configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    self?.cameraAuthorized = granted
                    if granted {
                        self?.controller.configureAndStart()
                    } else {
                        self?.statusHint = "Camera access denied"
                    }
                }
            }
        default:
            cameraAuthorized = false
            statusHint = "Enable Camera in Settings"
        }
    }

    // MARK: - Live Quad Stability Logic

    private func handleDetectedQuad(_ quad: QuadPoints?) {
        let now = CACurrentMediaTime()

        guard let quad, quad.normalizedArea > 0.14 else {
            detectedQuad = nil
            previousStableQuad = nil
            stableSince = nil
            autoCaptureProgress = 0
            statusHint = "Position document inside frame"
            return
        }

        if let current = detectedQuad {
            detectedQuad = current.smoothed(toward: quad, factor: 0.35)
        } else {
            detectedQuad = quad
        }

        guard autoCaptureEnabled else {
            statusHint = "Document detected — tap shutter"
            autoCaptureProgress = 0
            return
        }

        guard now - lastAutoCaptureTime > autoCaptureCooldown, !isCapturing else {
            statusHint = "Ready for next page"
            autoCaptureProgress = 0
            return
        }

        if let prev = previousStableQuad, quad.maxCornerDistance(to: prev) < stabilityThreshold {
            if stableSince == nil {
                stableSince = now
            }
            let elapsed = now - (stableSince ?? now)
            let progress = min(1.0, elapsed / stabilityDuration)
            autoCaptureProgress = progress
            statusHint = progress > 0.6 ? "Hold still… capturing" : "Locking edges…"

            if progress >= 1.0 {
                lastAutoCaptureTime = now
                stableSince = nil
                autoCaptureProgress = 0
                capturePhoto()
            }
        } else {
            previousStableQuad = quad
            stableSince = now
            autoCaptureProgress = 0.08
            statusHint = "Hold steady…"
        }
    }

    // MARK: - Simulator Preview Helpers

    private func startSimulatorPreviewLoop() {
        detectedQuad = .insetDefault
        statusHint = "Simulator Preview — tap shutter or auto-capture"
        simulatorTimer?.invalidate()
        simulatorTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let t = CACurrentMediaTime()
                let wobble = sin(t * 1.4) * 0.012
                let quad = QuadPoints(
                    topLeft: CGPoint(x: 0.10 + wobble, y: 0.14 - wobble * 0.5),
                    topRight: CGPoint(x: 0.90 - wobble, y: 0.15 + wobble * 0.5),
                    bottomRight: CGPoint(x: 0.92 + wobble * 0.4, y: 0.84 - wobble * 0.3),
                    bottomLeft: CGPoint(x: 0.08 - wobble * 0.4, y: 0.83 + wobble * 0.3)
                )
                self.detectedQuad = quad
                if self.autoCaptureEnabled {
                    self.statusHint = "Simulator active — tap shutter to scan"
                }
            }
        }
    }

    private func makeSimulatorSampleImage(pageNumber: Int) -> UIImage {
        let size = CGSize(width: 1100, height: 1500)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            UIColor(hex: "#CBD5E1").setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            let sheetRect = CGRect(x: 92, y: 180, width: 916, height: 1100)
            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: 12), blur: 24, color: UIColor.black.withAlphaComponent(0.22).cgColor)
            UIColor.white.setFill()
            cg.fill(sheetRect)
            cg.restoreGState()

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 46, weight: .bold),
                .foregroundColor: UIColor(hex: "#0F172A")
            ]
            "SCANNED PAGE \(pageNumber)".draw(at: CGPoint(x: 150, y: 260), withAttributes: titleAttrs)

            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .regular),
                .foregroundColor: UIColor(hex: "#334155")
            ]
            let lines = [
                "DocLens Smart Camera Capture",
                "Vietnamese / English OCR Ready",
                "------------------------------------",
                "Item 1: Perspective Deskew Test",
                "Item 2: Magic Color Enhancement",
                "Item 3: High-contrast text cleanup",
                "Ngày quét: 24/12/2026",
                "Mã tài liệu: DL-\(100 + pageNumber)"
            ]
            var y: CGFloat = 360
            for line in lines {
                line.draw(at: CGPoint(x: 150, y: y), withAttributes: bodyAttrs)
                y += 74
            }
        }
    }
}
