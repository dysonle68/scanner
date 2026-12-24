import SwiftUI

/// Interactive 4-corner quadrilateral cropper with:
/// - Smooth corner drag handles + darkened outside mask
/// - **Magnified loupe lens** floating above the user's finger with precision crosshair
/// - Auto-detect edges button + Full Frame reset
struct QuadCropView: View {
    @Environment(\.dismiss) private var dismiss

    let sourceImage: UIImage
    @State private var quad: QuadPoints
    let onApply: (QuadPoints) -> Void

    @State private var activeCornerIndex: Int?
    @State private var isDetecting = false

    init(sourceImage: UIImage, initialQuad: QuadPoints, onApply: @escaping (QuadPoints) -> Void) {
        self.sourceImage = sourceImage.normalizedOrientation()
        self._quad = State(initialValue: initialQuad)
        self.onApply = onApply
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                GeometryReader { geo in
                    let imageRect = aspectFitRect(imageSize: sourceImage.size, inside: geo.size)
                    let pts = quad.scaled(to: imageRect)

                    ZStack {
                        // Base image
                        Image(uiImage: sourceImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: imageRect.width, height: imageRect.height)
                            .position(x: imageRect.midX, y: imageRect.midY)

                        // Darkened outer mask with quadrilateral cutout (even-odd fill)
                        Path { path in
                            path.addRect(CGRect(origin: .zero, size: geo.size))
                            if let first = pts.first {
                                path.move(to: first)
                                pts.dropFirst().forEach { path.addLine(to: $0) }
                                path.closeSubpath()
                            }
                        }
                        .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                        .allowsHitTesting(false)

                        // Edge outline + rule-of-thirds grid inside selected quad
                        Path { path in
                            guard let first = pts.first else { return }
                            path.move(to: first)
                            pts.dropFirst().forEach { path.addLine(to: $0) }
                            path.closeSubpath()
                        }
                        .stroke(DocLensTheme.primary, lineWidth: 2.5)
                        .allowsHitTesting(false)

                        // Subtle guide lines connecting midpoints
                        if pts.count == 4 {
                            Path { path in
                                let topMid = midpoint(pts[0], pts[1])
                                let botMid = midpoint(pts[3], pts[2])
                                let leftMid = midpoint(pts[0], pts[3])
                                let rightMid = midpoint(pts[1], pts[2])
                                path.move(to: topMid); path.addLine(to: botMid)
                                path.move(to: leftMid); path.addLine(to: rightMid)
                            }
                            .stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 0.9, dash: [5, 5]))
                            .allowsHitTesting(false)
                        }

                        // 4 draggable corner handles
                        ForEach(0..<4, id: \.self) { index in
                            let pos = pts[index]
                            let isActive = activeCornerIndex == index
                            Circle()
                                .fill(isActive ? DocLensTheme.primary : Color.white)
                                .frame(width: isActive ? 34 : 26, height: isActive ? 34 : 26)
                                .overlay(
                                    Circle()
                                        .stroke(DocLensTheme.primary, lineWidth: 3)
                                )
                                .shadow(color: .black.opacity(0.45), radius: 6)
                                .position(pos)
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { value in
                                            if activeCornerIndex == nil {
                                                HapticService.impact(.light)
                                            }
                                            activeCornerIndex = index
                                            let normX = (value.location.x - imageRect.minX) / max(1, imageRect.width)
                                            let normY = (value.location.y - imageRect.minY) / max(1, imageRect.height)
                                            quad.setCorner(at: index, to: CGPoint(x: normX, y: normY))
                                        }
                                        .onEnded { _ in
                                            activeCornerIndex = nil
                                        }
                                )
                        }

                        // Magnified Loupe Lens positioned above the dragged corner
                        if let index = activeCornerIndex {
                            let normCorner = quad.corner(at: index)
                            let screenPos = pts[index]
                            loupeLens(normalizedPoint: normCorner)
                                .position(
                                    x: min(max(screenPos.x, 70), geo.size.width - 70),
                                    y: max(76, screenPos.y - 98)
                                )
                                .transition(.scale.combined(with: .opacity))
                                .allowsHitTesting(false)
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("Crop & Perspective")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Color.black, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.white)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(quad.sortedClockwise())
                        HapticService.notify(.success)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(DocLensTheme.primary)
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button {
                        Task {
                            isDetecting = true
                            if let detected = await OCRService.shared.detectDocumentQuad(in: sourceImage) {
                                withAnimation(.spring(response: 0.3)) {
                                    quad = detected
                                }
                                HapticService.notify(.success)
                            }
                            isDetecting = false
                        }
                    } label: {
                        Label(isDetecting ? "Detecting…" : "Auto Detect", systemImage: "viewfinder")
                            .foregroundStyle(.white)
                    }
                    .disabled(isDetecting)

                    Spacer()

                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            quad = .full
                        }
                        HapticService.selection()
                    } label: {
                        Label("Full Page", systemImage: "arrow.up.left.and.arrow.down.right")
                            .foregroundStyle(.white)
                    }
                }
            }
        }
    }

    /// Circular 2.8x magnified crop centered on `normalizedPoint` with crosshair reticle.
    private func loupeLens(normalizedPoint: CGPoint) -> some View {
        let span: CGFloat = 0.14
        let cropRect = CGRect(
            x: normalizedPoint.x - span / 2,
            y: normalizedPoint.y - span / 2,
            width: span,
            height: span
        )
        let zoomed = sourceImage.croppedNormalized(rect: cropRect)

        return ZStack {
            if let zoomed {
                Image(uiImage: zoomed)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 112, height: 112)
            } else {
                Color.black.frame(width: 112, height: 112)
            }

            // Crosshair reticle
            Rectangle()
                .fill(DocLensTheme.primary)
                .frame(width: 24, height: 1.5)
            Rectangle()
                .fill(DocLensTheme.primary)
                .frame(width: 1.5, height: 24)
            Circle()
                .stroke(DocLensTheme.primary, lineWidth: 1.5)
                .frame(width: 10, height: 10)
        }
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.white, lineWidth: 3))
        .shadow(color: .black.opacity(0.65), radius: 12, y: 6)
    }

    private func aspectFitRect(imageSize: CGSize, inside container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
    }

    private func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}
