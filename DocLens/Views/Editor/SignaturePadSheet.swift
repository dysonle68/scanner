import SwiftUI
import SwiftData

/// Smooth handwritten signature canvas + saved signature library picker.
struct SignaturePadSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SavedSignature.createdAt, order: .reverse) private var savedSignatures: [SavedSignature]

    let onSelectSignature: (SavedSignature) -> Void

    @State private var strokes: [[CGPoint]] = []
    @State private var currentStroke: [CGPoint] = []
    @State private var inkColorHex: String = "#0F172A"
    @State private var signatureTitle: String = "My Signature"
    @State private var mode: Int = 0 // 0 = Saved, 1 = Draw New

    private let colorChoices = ["#0F172A", "#1D4ED8", "#0D9488", "#991B1B"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Picker("Mode", selection: $mode) {
                    Text("Saved (\(savedSignatures.count))").tag(0)
                    Text("Draw New").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if mode == 0 {
                    savedList
                } else {
                    drawingPad
                }
            }
            .padding(.top, 8)
            .navigationTitle("E-Signature")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if mode == 1 {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save & Use") {
                            saveCurrentSignature()
                        }
                        .fontWeight(.semibold)
                        .disabled(strokes.isEmpty)
                    }
                }
            }
            .onAppear {
                if savedSignatures.isEmpty { mode = 1 }
            }
        }
        .presentationDetents([.large])
    }

    private var savedList: some View {
        Group {
            if savedSignatures.isEmpty {
                ContentUnavailableView(
                    "No Saved Signatures",
                    systemImage: "signature",
                    description: Text("Switch to Draw New to create a reusable handwritten signature.")
                )
            } else {
                List {
                    ForEach(savedSignatures) { sig in
                        Button {
                            onSelectSignature(sig)
                            HapticService.impact(.light)
                            dismiss()
                        } label: {
                            HStack(spacing: 14) {
                                if let image = DocumentStorageService.shared.loadSignatureImage(fileName: sig.imageFileName) {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 120, height: 52)
                                        .padding(6)
                                        .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.25), lineWidth: 1))
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(sig.title)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text(sig.createdAt.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(DocLensTheme.primary)
                                    .font(.title3)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            let sig = savedSignatures[index]
                            DocumentStorageService.shared.deleteSignatureImage(fileName: sig.imageFileName)
                            modelContext.delete(sig)
                        }
                        try? modelContext.save()
                    }
                }
            }
        }
    }

    private var drawingPad: some View {
        VStack(spacing: 14) {
            TextField("Signature label", text: $signatureTitle)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal)

            // Ink color dots
            HStack(spacing: 14) {
                Text("Ink Color")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ForEach(colorChoices, id: \.self) { hex in
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: 28, height: 28)
                        .overlay(
                            Circle()
                                .stroke(DocLensTheme.primary, lineWidth: inkColorHex == hex ? 3 : 0)
                                .padding(-3)
                        )
                        .onTapGesture {
                            inkColorHex = hex
                            HapticService.selection()
                        }
                }
                Spacer()
                Button("Clear") {
                    strokes.removeAll()
                    currentStroke.removeAll()
                }
                .font(.subheadline)
                .foregroundStyle(.red)
            }
            .padding(.horizontal)

            // White signature drawing area
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                    )

                // Baseline guide
                Rectangle()
                    .fill(Color.gray.opacity(0.25))
                    .frame(height: 1)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 58)

                Canvas { context, _ in
                    let color = Color(hex: inkColorHex)
                    for stroke in strokes + (currentStroke.isEmpty ? [] : [currentStroke]) {
                        guard stroke.count >= 2 else { continue }
                        var path = Path()
                        path.move(to: stroke[0])
                        for i in 1..<stroke.count {
                            let mid = CGPoint(
                                x: (stroke[i - 1].x + stroke[i].x) / 2,
                                y: (stroke[i - 1].y + stroke[i].y) / 2
                            )
                            path.addQuadCurve(to: mid, control: stroke[i - 1])
                        }
                        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            currentStroke.append(value.location)
                        }
                        .onEnded { _ in
                            if currentStroke.count >= 2 {
                                strokes.append(currentStroke)
                            }
                            currentStroke = []
                        }
                )
            }
            .frame(height: 260)
            .padding(.horizontal)

            Text("Sign inside the box above. Your signature will be saved securely on-device with a transparent background.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Spacer()
        }
    }

    private func saveCurrentSignature() {
        guard let image = renderTrimmedSignatureImage() else { return }
        guard let saved = try? DocumentStorageService.shared.saveSignatureImage(image) else { return }
        let cleanTitle = signatureTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let record = SavedSignature(
            title: cleanTitle.isEmpty ? "Signature" : cleanTitle,
            imageFileName: saved.fileName,
            aspectRatio: saved.aspectRatio
        )
        modelContext.insert(record)
        try? modelContext.save()
        HapticService.notify(.success)
        onSelectSignature(record)
        dismiss()
    }

    private func renderTrimmedSignatureImage() -> UIImage? {
        let allPoints = strokes.flatMap { $0 }
        guard let minX = allPoints.map(\.x).min(),
              let maxX = allPoints.map(\.x).max(),
              let minY = allPoints.map(\.y).min(),
              let maxY = allPoints.map(\.y).max() else {
            return nil
        }
        let pad: CGFloat = 18
        let width = max(60, (maxX - minX) + pad * 2)
        let height = max(36, (maxY - minY) + pad * 2)
        let size = CGSize(width: width * 2, height: height * 2) // 2x crisp export

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.scaleBy(x: 2, y: 2)
            cg.setStrokeColor(UIColor(hex: inkColorHex).cgColor)
            cg.setLineWidth(4)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            for stroke in strokes where stroke.count >= 2 {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: stroke[0].x - minX + pad, y: stroke[0].y - minY + pad))
                for pt in stroke.dropFirst() {
                    path.addLine(to: CGPoint(x: pt.x - minX + pad, y: pt.y - minY + pad))
                }
                cg.addPath(path.cgPath)
                cg.strokePath()
            }
        }
    }
}
