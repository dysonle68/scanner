import SwiftUI

/// Drag-to-reorder, rotate, duplicate, and delete pages inside a multi-page `ScanDocument`.
struct PageReorderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Bindable var document: ScanDocument
    @State private var orderedPages: [ScanPage] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(orderedPages.enumerated()), id: \.element.id) { index, page in
                    HStack(spacing: 14) {
                        DocumentThumbnailView(page: page, isVaulted: document.isVaulted)
                            .frame(width: 54, height: 70)
                            .clipShape(RoundedRectangle(cornerRadius: 6))

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Page \(index + 1)")
                                .font(.headline)
                            Text("Filter: \(page.adjustments.preset.displayName)  •  \(page.rotationDegrees)°")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if !page.ocrText.isEmpty {
                                Text("\(page.ocrText.count) OCR chars")
                                    .font(.caption2)
                                    .foregroundStyle(DocLensTheme.primary)
                            }
                        }

                        Spacer()

                        Button {
                            page.rotationDegrees = (page.rotationDegrees + 90) % 360
                            HapticService.selection()
                        } label: {
                            Image(systemName: "rotate.right")
                                .foregroundStyle(DocLensTheme.primary)
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 4)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            deletePage(page)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .disabled(orderedPages.count <= 1)

                        Button {
                            duplicatePage(page)
                        } label: {
                            Label("Duplicate", systemImage: "plus.square.on.square")
                        }
                        .tint(DocLensTheme.secondary)
                    }
                }
                .onMove { source, destination in
                    orderedPages.move(fromOffsets: source, toOffset: destination)
                    commitOrder()
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Organize Pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        commitOrder()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                orderedPages = document.sortedPages
            }
        }
    }

    private func commitOrder() {
        for (idx, page) in orderedPages.enumerated() {
            page.pageIndex = idx
        }
        document.updatedAt = .now
        try? modelContext.save()
    }

    private func duplicatePage(_ page: ScanPage) {
        guard let copy = try? DocumentStorageService.shared.duplicatePageFile(for: page, isVaulted: document.isVaulted) else { return }
        let newPage = ScanPage(
            pageIndex: orderedPages.count,
            originalFileName: copy.originalFileName,
            thumbnailFileName: copy.thumbnailFileName,
            rotationDegrees: page.rotationDegrees,
            cropQuad: page.cropQuad,
            adjustments: page.adjustments,
            annotations: page.annotations,
            ocrText: page.ocrText,
            ocrLanguageCode: page.ocrLanguageCode
        )
        newPage.document = document
        document.pages.append(newPage)
        orderedPages.append(newPage)
        commitOrder()
    }

    private func deletePage(_ page: ScanPage) {
        guard orderedPages.count > 1 else { return }
        DocumentStorageService.shared.deletePageFiles(page, isVaulted: document.isVaulted)
        document.pages.removeAll { $0.id == page.id }
        orderedPages.removeAll { $0.id == page.id }
        modelContext.delete(page)
        commitOrder()
    }
}
