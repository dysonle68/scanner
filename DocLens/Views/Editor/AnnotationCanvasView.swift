import SwiftUI

/// Full-featured markup & annotation editor supporting:
/// - Highlighter, Pen
/// - Shapes (Rectangle, Ellipse, Arrow, Line)
/// - Text Boxes
/// - Redaction (Blackout) & Blur over sensitive info
/// - Resizable & draggable saved E-Signatures
/// - Undo / Redo / Clear
struct AnnotationCanvasView: View {
    @Environment(\.dismiss) private var dismiss

    let baseImage: UIImage
    @State private var annotations: PageAnnotations
    let onApply: (PageAnnotations) -> Void

    @State private var activeTool: AnnotationTool = .pen
    @State private var selectedColorHex: String = "#DC2626"
    @State private var activeStrokePoints: [CodablePoint] = []
    @State private var dragStart: CodablePoint?
    @State private var dragCurrent: CodablePoint?

    @State private var undoStack: [PageAnnotations] = []
    @State private var redoStack: [PageAnnotations] = []

    @State private var showTextBoxPrompt = false
    @State private var newTextBoxValue = ""
    @State private var showSignaturePicker = false
    @State private var selectedSignatureID: UUID?

    init(baseImage: UIImage, initialAnnotations: PageAnnotations, onApply: @escaping (PageAnnotations) -> Void) {
        self.baseImage = baseImage.resized(maxLongEdge: 1500)
        self._annotations = State(initialValue: initialAnnotations)
        self.onApply = onApply
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Interactive Page Canvas
                GeometryReader { geo in
                    let fit = aspectFitRect(imageSize: baseImage.size, inside: geo.size)
                    ZStack {
                        Color(.systemGroupedBackground)

                        // Rendered base + flattened live preview of strokes/shapes/redactions
                        Image(uiImage: baseImage)
                            .resizable()
                            .scaledToFit()
                            .frame(width: fit.width, height: fit.height)
                            .overlay {
                                liveOverlay(size: fit.size)
                            }
                            .overlay {
                                // Interactive draggable/resizable signatures
                                ForEach(Array(annotations.signatures.enumerated()), id: \.element.id) { idx, sig in
                                    signatureOverlay(index: idx, sig: sig, canvasSize: fit.size)
                                }
                            }
                            .overlay {
                                // Interactive draggable text boxes
                                ForEach(Array(annotations.textBoxes.enumerated()), id: \.element.id) { idx, box in
                                    textBoxOverlay(index: idx, box: box, canvasSize: fit.size)
                                }
                            }
                            .contentShape(Rectangle())
                            .gesture(drawingGesture(canvasSize: fit.size))
                            .position(x: fit.midX, y: fit.midY)
                            .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
                    }
                }
                .padding(10)

                // Selected Signature Controls (Resize / Rotate / Delete)
                if let sigID = selectedSignatureID,
                   let idx = annotations.signatures.firstIndex(where: { $0.id == sigID }) {
                    HStack(spacing: 12) {
                        Text("Size")
                            .font(.caption.weight(.semibold))
                        Slider(value: $annotations.signatures[idx].relativeWidth, in: 0.12...0.75)
                            .tint(DocLensTheme.primary)
                        Button {
                            annotations.signatures[idx].rotationDegrees -= 10
                        } label: {
                            Image(systemName: "rotate.left")
                        }
                        Button {
                            annotations.signatures[idx].rotationDegrees += 10
                        } label: {
                            Image(systemName: "rotate.right")
                        }
                        Button(role: .destructive) {
                            pushUndo()
                            annotations.signatures.remove(at: idx)
                            selectedSignatureID = nil
                        } label: {
                            Image(systemName: "trash")
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(Color(.tertiarySystemGroupedBackground))
                }

                // Color Palette + Signature Shortcut
                HStack(spacing: 12) {
                    let palette = activeTool == .highlighter ? DocLensTheme.highlighterPalette : DocLensTheme.inkPalette
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(palette, id: \.self) { hex in
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 26, height: 26)
                                    .overlay(
                                        Circle()
                                            .stroke(DocLensTheme.primary, lineWidth: selectedColorHex == hex ? 2.5 : 0)
                                            .padding(-3)
                                    )
                                    .onTapGesture {
                                        selectedColorHex = hex
                                        HapticService.selection()
                                    }
                            }
                        }
                        .padding(.horizontal, 4)
                    }

                    Button {
                        showSignaturePicker = true
                    } label: {
                        Label("Sign", systemImage: "signature")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(DocLensTheme.primary.opacity(0.15), in: Capsule())
                            .foregroundStyle(DocLensTheme.primary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemGroupedBackground))

                // Tool Picker Strip
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(AnnotationTool.allCases) { tool in
                            let isActive = activeTool == tool
                            Button {
                                if tool == .text {
                                    newTextBoxValue = ""
                                    showTextBoxPrompt = true
                                } else {
                                    activeTool = tool
                                    if tool == .highlighter && !DocLensTheme.highlighterPalette.contains(selectedColorHex) {
                                        selectedColorHex = DocLensTheme.highlighterPalette[0]
                                    }
                                    if tool == .pen && !DocLensTheme.inkPalette.contains(selectedColorHex) {
                                        selectedColorHex = DocLensTheme.inkPalette[2]
                                    }
                                }
                                HapticService.selection()
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: tool.iconName)
                                        .font(.body)
                                    Text(tool.displayName)
                                        .font(.caption2)
                                }
                                .frame(width: 58, height: 48)
                                .background(isActive ? DocLensTheme.primary.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                                .foregroundStyle(isActive ? DocLensTheme.primary : .primary)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
                .background(Color(.systemBackground))
            }
            .navigationTitle("Markup & Sign")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 18) {
                        Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                            .disabled(undoStack.isEmpty)
                        Button { redo() } label: { Image(systemName: "arrow.uturn.forward") }
                            .disabled(redoStack.isEmpty)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onApply(annotations)
                        HapticService.notify(.success)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .alert("Add Text Box", isPresented: $showTextBoxPrompt) {
                TextField("Enter note or label…", text: $newTextBoxValue)
                Button("Add") {
                    let trimmed = newTextBoxValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    pushUndo()
                    annotations.textBoxes.append(
                        TextBoxAnnotation(
                            text: trimmed,
                            center: CodablePoint(x: 0.5, y: 0.45),
                            colorHex: selectedColorHex,
                            relativeFontSize: 0.042,
                            backgroundHex: "#FFFFFF"
                        )
                    )
                    activeTool = .select
                }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $showSignaturePicker) {
                SignaturePadSheet { saved in
                    pushUndo()
                    let placement = SignaturePlacement(
                        signatureID: saved.id,
                        imageFileName: saved.imageFileName,
                        center: CodablePoint(x: 0.55, y: 0.72),
                        relativeWidth: 0.36,
                        aspectRatio: CGFloat(saved.aspectRatio),
                        rotationDegrees: 0
                    )
                    annotations.signatures.append(placement)
                    selectedSignatureID = placement.id
                    activeTool = .select
                }
            }
        }
    }

    // MARK: - Live Vector Overlay

    private func liveOverlay(size: CGSize) -> some View {
        Canvas { ctx, canvasSize in
            // 1. Committed redactions
            for r in annotations.redactions {
                let rect = CGRect(
                    x: r.origin.x * canvasSize.width,
                    y: r.origin.y * canvasSize.height,
                    width: r.size.x * canvasSize.width,
                    height: r.size.y * canvasSize.height
                ).standardized
                if r.style == .solidBlack {
                    ctx.fill(Path(rect), with: .color(.black))
                } else {
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(.gray.opacity(0.65)))
                    ctx.stroke(Path(roundedRect: rect, cornerRadius: 4), with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }
            }

            // 2. Highlighters & pen strokes
            for stroke in annotations.strokes {
                drawCanvasStroke(stroke, ctx: &ctx, size: canvasSize)
            }

            // 3. Shapes
            for shape in annotations.shapes {
                drawCanvasShape(shape, ctx: &ctx, size: canvasSize)
            }

            // 4. Active in-progress stroke / shape / redaction
            if activeStrokePoints.count >= 2 {
                let previewStroke = InkStroke(
                    points: activeStrokePoints,
                    colorHex: selectedColorHex,
                    relativeLineWidth: activeTool == .highlighter ? 0.036 : 0.007,
                    opacity: activeTool == .highlighter ? 0.42 : 1.0,
                    isHighlighter: activeTool == .highlighter
                )
                drawCanvasStroke(previewStroke, ctx: &ctx, size: canvasSize)
            }

            if let s = dragStart, let e = dragCurrent {
                if let kind = shapeKind(for: activeTool) {
                    let previewShape = ShapeAnnotation(kind: kind, start: s, end: e, colorHex: selectedColorHex, relativeLineWidth: 0.006)
                    drawCanvasShape(previewShape, ctx: &ctx, size: canvasSize)
                } else if activeTool == .redactBlack || activeTool == .redactBlur {
                    let rect = CGRect(
                        x: min(s.x, e.x) * canvasSize.width,
                        y: min(s.y, e.y) * canvasSize.height,
                        width: abs(e.x - s.x) * canvasSize.width,
                        height: abs(e.y - s.y) * canvasSize.height
                    )
                    ctx.fill(Path(rect), with: .color(activeTool == .redactBlack ? .black.opacity(0.85) : .gray.opacity(0.55)))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func signatureOverlay(index: Int, sig: SignaturePlacement, canvasSize: CGSize) -> some View {
        let isSelected = selectedSignatureID == sig.id
        let width = sig.relativeWidth * canvasSize.width
        let height = width * sig.aspectRatio
        return Group {
            if let img = DocumentStorageService.shared.loadSignatureImage(fileName: sig.imageFileName) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(width: width, height: height)
                    .padding(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(isSelected ? DocLensTheme.primary : .clear, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    )
                    .rotationEffect(.degrees(sig.rotationDegrees))
                    .position(x: sig.center.x * canvasSize.width, y: sig.center.y * canvasSize.height)
                    .onTapGesture {
                        selectedSignatureID = sig.id
                    }
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                selectedSignatureID = sig.id
                                annotations.signatures[index].center = CodablePoint(
                                    x: max(0.05, min(0.95, value.location.x / max(1, canvasSize.width))),
                                    y: max(0.05, min(0.95, value.location.y / max(1, canvasSize.height)))
                                )
                            }
                    )
            }
        }
    }

    private func textBoxOverlay(index: Int, box: TextBoxAnnotation, canvasSize: CGSize) -> some View {
        Text(box.text)
            .font(.system(size: max(12, box.relativeFontSize * canvasSize.width), weight: .semibold))
            .foregroundStyle(Color(hex: box.colorHex))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: box.colorHex).opacity(0.35), lineWidth: 1))
            .position(x: box.center.x * canvasSize.width, y: box.center.y * canvasSize.height)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        annotations.textBoxes[index].center = CodablePoint(
                            x: max(0.08, min(0.92, value.location.x / max(1, canvasSize.width))),
                            y: max(0.05, min(0.95, value.location.y / max(1, canvasSize.height)))
                        )
                    }
            )
            .contextMenu {
                Button(role: .destructive) {
                    pushUndo()
                    annotations.textBoxes.remove(at: index)
                } label: {
                    Label("Delete Text", systemImage: "trash")
                }
            }
    }

    // MARK: - Drawing Gesture

    private func drawingGesture(canvasSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard activeTool != .select, activeTool != .text else { return }
                selectedSignatureID = nil
                let norm = CodablePoint(
                    x: max(0, min(1, value.location.x / max(1, canvasSize.width))),
                    y: max(0, min(1, value.location.y / max(1, canvasSize.height)))
                )
                switch activeTool {
                case .pen, .highlighter:
                    activeStrokePoints.append(norm)
                case .rectangle, .ellipse, .arrow, .line, .redactBlack, .redactBlur:
                    if dragStart == nil { dragStart = norm }
                    dragCurrent = norm
                default:
                    break
                }
            }
            .onEnded { _ in
                switch activeTool {
                case .pen, .highlighter:
                    if activeStrokePoints.count >= 2 {
                        pushUndo()
                        annotations.strokes.append(
                            InkStroke(
                                points: activeStrokePoints,
                                colorHex: selectedColorHex,
                                relativeLineWidth: activeTool == .highlighter ? 0.036 : 0.007,
                                opacity: activeTool == .highlighter ? 0.42 : 1.0,
                                isHighlighter: activeTool == .highlighter
                            )
                        )
                    }
                    activeStrokePoints = []
                case .rectangle, .ellipse, .arrow, .line:
                    if let s = dragStart, let e = dragCurrent, let kind = shapeKind(for: activeTool) {
                        pushUndo()
                        annotations.shapes.append(
                            ShapeAnnotation(kind: kind, start: s, end: e, colorHex: selectedColorHex, relativeLineWidth: 0.006)
                        )
                    }
                    dragStart = nil; dragCurrent = nil
                case .redactBlack, .redactBlur:
                    if let s = dragStart, let e = dragCurrent {
                        let w = abs(e.x - s.x)
                        let h = abs(e.y - s.y)
                        if w > 0.015 && h > 0.01 {
                            pushUndo()
                            annotations.redactions.append(
                                RedactionAnnotation(
                                    origin: CodablePoint(x: min(s.x, e.x), y: min(s.y, e.y)),
                                    size: CodablePoint(x: w, y: h),
                                    style: activeTool == .redactBlack ? .solidBlack : .blur
                                )
                            )
                        }
                    }
                    dragStart = nil; dragCurrent = nil
                default:
                    break
                }
            }
    }

    // MARK: - Helpers

    private func drawCanvasStroke(_ stroke: InkStroke, ctx: inout GraphicsContext, size: CGSize) {
        guard stroke.points.count >= 2 else { return }
        var path = Path()
        path.move(to: CGPoint(x: stroke.points[0].x * size.width, y: stroke.points[0].y * size.height))
        for pt in stroke.points.dropFirst() {
            path.addLine(to: CGPoint(x: pt.x * size.width, y: pt.y * size.height))
        }
        ctx.stroke(
            path,
            with: .color(Color(hex: stroke.colorHex).opacity(stroke.opacity)),
            style: StrokeStyle(
                lineWidth: max(2, stroke.relativeLineWidth * size.width),
                lineCap: stroke.isHighlighter ? .square : .round,
                lineJoin: .round
            )
        )
    }

    private func drawCanvasShape(_ shape: ShapeAnnotation, ctx: inout GraphicsContext, size: CGSize) {
        let start = CGPoint(x: shape.start.x * size.width, y: shape.start.y * size.height)
        let end = CGPoint(x: shape.end.x * size.width, y: shape.end.y * size.height)
        let rect = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
        let color = Color(hex: shape.colorHex)
        let lw = max(2, shape.relativeLineWidth * size.width)
        let style = StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round)

        switch shape.kind {
        case .rectangle:
            ctx.stroke(Path(rect), with: .color(color), style: style)
        case .ellipse:
            ctx.stroke(Path(ellipseIn: rect), with: .color(color), style: style)
        case .line:
            var p = Path(); p.move(to: start); p.addLine(to: end)
            ctx.stroke(p, with: .color(color), style: style)
        case .arrow:
            var p = Path(); p.move(to: start); p.addLine(to: end)
            let angle = atan2(end.y - start.y, end.x - start.x)
            let head = max(12, lw * 4)
            p.move(to: end)
            p.addLine(to: CGPoint(x: end.x - head * cos(angle - .pi / 6), y: end.y - head * sin(angle - .pi / 6)))
            p.move(to: end)
            p.addLine(to: CGPoint(x: end.x - head * cos(angle + .pi / 6), y: end.y - head * sin(angle + .pi / 6)))
            ctx.stroke(p, with: .color(color), style: style)
        }
    }

    private func shapeKind(for tool: AnnotationTool) -> ShapeAnnotation.Kind? {
        switch tool {
        case .rectangle: return .rectangle
        case .ellipse: return .ellipse
        case .arrow: return .arrow
        case .line: return .line
        default: return nil
        }
    }

    private func pushUndo() {
        undoStack.append(annotations)
        if undoStack.count > 25 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    private func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = previous
        selectedSignatureID = nil
    }

    private func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
        selectedSignatureID = nil
    }

    private func aspectFitRect(imageSize: CGSize, inside container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return CGRect(origin: .zero, size: container) }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
    }
}
