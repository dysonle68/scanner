import SwiftUI

/// Review sheet shown after capturing or importing pages in a batch session.
/// Lets the user rename the document, reorder pages, crop corners, rotate, pick a filter, or delete pages before saving.
struct BatchReviewSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Binding var drafts: [CapturedPageDraft]
    @State var documentTitle: String
    let onConfirmSave: (String, [CapturedPageDraft]) -> Void

    @State private var selectedIndex: Int = 0
    @State private var editingCropDraftID: UUID?
    @State private var editingFilterDraftID: UUID?

    init(
        drafts: Binding<[CapturedPageDraft]>,
        defaultTitle: String,
        onConfirmSave: @escaping (String, [CapturedPageDraft]) -> Void
    ) {
        self._drafts = drafts
        self._documentTitle = State(initialValue: defaultTitle)
        self.onConfirmSave = onConfirmSave
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Document Title Header
                HStack(spacing: 10) {
                    Image(systemName: "doc.text.fill")
                        .foregroundStyle(DocLensTheme.primary)
                    TextField("Document title", text: $documentTitle)
                        .font(.headline)
                }
                .padding()
                .background(Color(.secondarySystemGroupedBackground))

                if drafts.isEmpty {
                    ContentUnavailableView("No Pages", systemImage: "doc.badge.plus", description: Text("Go back to capture or import pages."))
                } else {
                    // Main preview pager
                    TabView(selection: $selectedIndex) {
                        ForEach(Array(drafts.enumerated()), id: \.element.id) { idx, draft in
                            let preview = ImageProcessingService.shared.processImage(
                                draft.originalImage.resized(maxLongEdge: 1200),
                                cropQuad: draft.cropQuad,
                                rotationDegrees: draft.rotationDegrees,
                                adjustments: draft.adjustments
                            )
                            Image(uiImage: preview)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                                .padding()
                                .tag(idx)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .background(Color(.systemGroupedBackground))

                    // Reorderable thumbnail strip
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(drafts.enumerated()), id: \.element.id) { idx, draft in
                                VStack(spacing: 4) {
                                    Image(uiImage: draft.originalImage.resized(maxLongEdge: 180))
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 52, height: 68)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(idx == selectedIndex ? DocLensTheme.primary : .clear, lineWidth: 2.5)
                                        )
                                    Text("\(idx + 1)")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(idx == selectedIndex ? DocLensTheme.primary : .secondary)
                                }
                                .onTapGesture {
                                    withAnimation { selectedIndex = idx }
                                }
                            }
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 10)
                    }
                    .background(Color(.secondarySystemGroupedBackground))

                    // Quick Edit Toolbar
                    HStack {
                        toolButton(title: "Crop", icon: "crop") {
                            if drafts.indices.contains(selectedIndex) {
                                editingCropDraftID = drafts[selectedIndex].id
                            }
                        }
                        toolButton(title: "Rotate", icon: "rotate.right") {
                            if drafts.indices.contains(selectedIndex) {
                                drafts[selectedIndex].rotationDegrees = (drafts[selectedIndex].rotationDegrees + 90) % 360
                                HapticService.selection()
                            }
                        }
                        toolButton(title: "Filter", icon: "camera.filters") {
                            if drafts.indices.contains(selectedIndex) {
                                editingFilterDraftID = drafts[selectedIndex].id
                            }
                        }
                        toolButton(title: "Move Left", icon: "arrow.left") {
                            if selectedIndex > 0 {
                                drafts.swapAt(selectedIndex, selectedIndex - 1)
                                selectedIndex -= 1
                            }
                        }
                        toolButton(title: "Delete", icon: "trash", tint: .red) {
                            if drafts.indices.contains(selectedIndex) {
                                drafts.remove(at: selectedIndex)
                                selectedIndex = max(0, min(selectedIndex, drafts.count - 1))
                            }
                        }
                    }
                    .padding(.vertical, 10)
                    .background(Color(.systemBackground))
                }
            }
            .navigationTitle("\(drafts.count) Page\(drafts.count == 1 ? "" : "s")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Add More") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let cleanTitle = documentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        onConfirmSave(cleanTitle.isEmpty ? "Untitled Scan" : cleanTitle, drafts)
                    }
                    .fontWeight(.semibold)
                    .disabled(drafts.isEmpty)
                }
            }
            .sheet(item: Binding(
                get: { editingCropDraftID.flatMap { id in drafts.first(where: { $0.id == id }) } },
                set: { if $0 == nil { editingCropDraftID = nil } }
            )) { draft in
                if let idx = drafts.firstIndex(where: { $0.id == draft.id }) {
                    QuadCropView(
                        sourceImage: drafts[idx].originalImage,
                        initialQuad: drafts[idx].cropQuad
                    ) { newQuad in
                        drafts[idx].cropQuad = newQuad
                    }
                }
            }
            .sheet(item: Binding(
                get: { editingFilterDraftID.flatMap { id in drafts.first(where: { $0.id == id }) } },
                set: { if $0 == nil { editingFilterDraftID = nil } }
            )) { draft in
                if let idx = drafts.firstIndex(where: { $0.id == draft.id }) {
                    let cropped = ImageProcessingService.shared.processImage(
                        drafts[idx].originalImage.resized(maxLongEdge: 1400),
                        cropQuad: drafts[idx].cropQuad,
                        rotationDegrees: drafts[idx].rotationDegrees
                    )
                    FilterEditorView(
                        baseImage: cropped,
                        initialAdjustments: drafts[idx].adjustments
                    ) { updated in
                        drafts[idx].adjustments = updated
                    }
                }
            }
        }
    }

    private func toolButton(title: String, icon: String, tint: Color = .primary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.body)
                Text(title)
                    .font(.caption2)
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
        }
    }
}
