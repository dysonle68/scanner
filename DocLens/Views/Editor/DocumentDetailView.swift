import SwiftUI
import PhotosUI

/// Main document viewer & editor studio with full-page swipeable preview,
/// bottom editing bar (Crop, Rotate, Filter, OCR, Markup/Sign, Watermark), and top management menu.
struct DocumentDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    @Bindable var document: ScanDocument

    @State private var currentPageIndex: Int = 0
    @State private var renderedPreviews: [UUID: UIImage] = [:]

    @State private var showCropSheet = false
    @State private var showFilterSheet = false
    @State private var showOCRSheet = false
    @State private var showAnnotationSheet = false
    @State private var showWatermarkSheet = false
    @State private var showSignatureSheet = false
    @State private var showReorderSheet = false
    @State private var showExportSheet = false
    @State private var showMoveSheet = false
    @State private var showTagSheet = false
    @State private var showRenameAlert = false
    @State private var renameDraft = ""
    @State private var addPhotoItems: [PhotosPickerItem] = []

    private var pages: [ScanPage] { document.sortedPages }
    private var currentPage: ScanPage? {
        guard pages.indices.contains(currentPageIndex) else { return pages.first }
        return pages[currentPageIndex]
    }

    var body: some View {
        VStack(spacing: 0) {
            // Page viewer area
            if pages.isEmpty {
                ContentUnavailableView("Empty Document", systemImage: "doc", description: Text("Add a page from Photos to get started."))
            } else {
                TabView(selection: $currentPageIndex) {
                    ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                        ZStack {
                            Color(.systemGroupedBackground)
                            if let preview = renderedPreviews[page.id] {
                                Image(uiImage: preview)
                                    .resizable()
                                    .scaledToFit()
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                                    .padding(14)
                            } else {
                                ProgressView()
                            }
                        }
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                // Page indicator + tag chips bar
                HStack(spacing: 10) {
                    Text("Page \(min(currentPageIndex + 1, pages.count)) of \(pages.count)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if let page = currentPage, !page.ocrText.isEmpty {
                        Label("OCR", systemImage: "text.viewfinder")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DocLensTheme.primary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(DocLensTheme.primary.opacity(0.12), in: Capsule())
                    }

                    if document.isVaulted {
                        Label("Encrypted", systemImage: "lock.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DocLensTheme.vaultAccent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(DocLensTheme.vaultAccent.opacity(0.12), in: Capsule())
                    }

                    Spacer()

                    if !document.tags.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(document.tags.prefix(2)) { tag in
                                Text(tag.name)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color(hex: tag.colorHex), in: Capsule())
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemGroupedBackground))

                Divider()

                // Primary Editing Toolbar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        toolbarButton(title: "Crop", icon: "crop") { showCropSheet = true }
                        toolbarButton(title: "Rotate", icon: "rotate.right") { rotateCurrentPage() }
                        toolbarButton(title: "Filter", icon: "camera.filters") { showFilterSheet = true }
                        toolbarButton(title: "OCR", icon: "text.viewfinder") { showOCRSheet = true }
                        toolbarButton(title: "Markup", icon: "pencil.and.outline") { showAnnotationSheet = true }
                        toolbarButton(title: "Sign", icon: "signature") { showSignatureSheet = true }
                        toolbarButton(title: "Watermark", icon: "checkerboard.rectangle") { showWatermarkSheet = true }
                        toolbarButton(title: "Pages", icon: "square.grid.2x2") { showReorderSheet = true }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)
                }
                .background(Color(.systemBackground))
            }
        }
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showExportSheet = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }

                Menu {
                    Button {
                        document.isFavorite.toggle()
                        document.updatedAt = .now
                        try? modelContext.save()
                        HapticService.selection()
                    } label: {
                        Label(document.isFavorite ? "Remove Star" : "Star Document", systemImage: document.isFavorite ? "star.slash" : "star")
                    }

                    Button {
                        renameDraft = document.title
                        showRenameAlert = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }

                    Button { showMoveSheet = true } label: {
                        Label("Move to Folder", systemImage: "folder")
                    }

                    Button { showTagSheet = true } label: {
                        Label("Manage Tags", systemImage: "tag")
                    }

                    PhotosPicker(selection: $addPhotoItems, maxSelectionCount: 10, matching: .images) {
                        Label("Add Pages from Photos", systemImage: "photo.badge.plus")
                    }

                    Divider()

                    Button {
                        toggleVaultStatus()
                    } label: {
                        Label(
                            document.isVaulted ? "Remove from Vault" : "Move to Encrypted Vault",
                            systemImage: document.isVaulted ? "lock.open" : "lock.shield"
                        )
                    }

                    Button(role: .destructive) {
                        deleteDocument()
                    } label: {
                        Label("Delete Document", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onAppear {
            document.lastOpenedAt = .now
            try? modelContext.save()
            renderAllPreviews()
        }
        .onChange(of: addPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data),
                       let saved = try? DocumentStorageService.shared.saveOriginalImage(image, vaulted: document.isVaulted) {
                        let newPage = ScanPage(
                            pageIndex: document.pages.count,
                            originalFileName: saved.originalFileName,
                            thumbnailFileName: saved.thumbnailFileName
                        )
                        newPage.document = document
                        document.pages.append(newPage)
                    }
                }
                document.reindexPages()
                try? modelContext.save()
                addPhotoItems = []
                renderAllPreviews()
                currentPageIndex = max(0, pages.count - 1)
            }
        }
        .sheet(isPresented: $showCropSheet) {
            if let page = currentPage,
               let orig = DocumentStorageService.shared.loadOriginalImage(fileName: page.originalFileName, vaulted: document.isVaulted) {
                QuadCropView(sourceImage: orig, initialQuad: page.cropQuad) { newQuad in
                    page.cropQuad = newQuad
                    saveAndRefresh(page: page)
                }
            }
        }
        .sheet(isPresented: $showFilterSheet) {
            if let page = currentPage,
               let base = ImageProcessingService.shared.renderPage(
                   page,
                   isVaulted: document.isVaulted,
                   includeAnnotations: false,
                   includeWatermark: false,
                   maxLongEdge: 1400
               ) {
                // Pass un-filtered base crop so changing presets starts clean
                let rawCrop = ImageProcessingService.shared.processImage(
                    DocumentStorageService.shared.loadOriginalImage(fileName: page.originalFileName, vaulted: document.isVaulted) ?? base,
                    cropQuad: page.cropQuad,
                    rotationDegrees: page.rotationDegrees
                )
                FilterEditorView(baseImage: rawCrop, initialAdjustments: page.adjustments) { updated in
                    page.adjustments = updated
                    saveAndRefresh(page: page)
                }
            }
        }
        .sheet(isPresented: $showOCRSheet) {
            if let page = currentPage {
                let img = ImageProcessingService.shared.renderPage(page, isVaulted: document.isVaulted, includeAnnotations: false, includeWatermark: false, maxLongEdge: 2200)
                OCREditorView(pageImage: img, page: page, document: document)
            }
        }
        .sheet(isPresented: $showAnnotationSheet) {
            if let page = currentPage,
               let base = ImageProcessingService.shared.renderPage(page, isVaulted: document.isVaulted, includeAnnotations: false, includeWatermark: false, maxLongEdge: 1500) {
                AnnotationCanvasView(baseImage: base, initialAnnotations: page.annotations) { updated in
                    page.annotations = updated
                    saveAndRefresh(page: page)
                }
            }
        }
        .sheet(isPresented: $showSignatureSheet) {
            if let page = currentPage {
                SignaturePadSheet { saved in
                    var ann = page.annotations
                    ann.signatures.append(
                        SignaturePlacement(
                            signatureID: saved.id,
                            imageFileName: saved.imageFileName,
                            center: CodablePoint(x: 0.62, y: 0.78),
                            relativeWidth: 0.36,
                            aspectRatio: CGFloat(saved.aspectRatio)
                        )
                    )
                    page.annotations = ann
                    saveAndRefresh(page: page)
                    appState.showToast("Signature placed — tap Markup to reposition")
                }
            }
        }
        .sheet(isPresented: $showWatermarkSheet) {
            if let page = currentPage,
               let base = ImageProcessingService.shared.renderPage(page, isVaulted: document.isVaulted, includeAnnotations: true, includeWatermark: false, maxLongEdge: 1000) {
                WatermarkEditorView(previewBaseImage: base, initialConfig: document.watermark) { updated in
                    document.watermark = updated
                    try? modelContext.save()
                    renderAllPreviews()
                }
            }
        }
        .sheet(isPresented: $showReorderSheet) {
            PageReorderSheet(document: document)
                .onDisappear {
                    currentPageIndex = min(currentPageIndex, max(0, pages.count - 1))
                    renderAllPreviews()
                }
        }
        .sheet(isPresented: $showExportSheet) {
            ExportSheet(document: document)
        }
        .sheet(isPresented: $showMoveSheet) {
            MoveToFolderSheet(document: document)
        }
        .sheet(isPresented: $showTagSheet) {
            TagManagerSheet(document: document)
        }
        .alert("Rename Document", isPresented: $showRenameAlert) {
            TextField("Title", text: $renameDraft)
            Button("Save") {
                let clean = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    document.title = clean
                    document.updatedAt = .now
                    try? modelContext.save()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func toolbarButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                Text(title)
                    .font(.caption2.weight(.medium))
            }
            .foregroundStyle(.primary)
            .frame(width: 64, height: 48)
        }
    }

    private func rotateCurrentPage() {
        guard let page = currentPage else { return }
        page.rotationDegrees = (page.rotationDegrees + 90) % 360
        saveAndRefresh(page: page)
        HapticService.selection()
    }

    private func saveAndRefresh(page: ScanPage) {
        document.updatedAt = .now
        try? modelContext.save()
        let vaulted = document.isVaulted
        let wm = document.watermark
        Task.detached(priority: .userInitiated) {
            let rendered = ImageProcessingService.shared.renderPage(
                page,
                isVaulted: vaulted,
                watermark: wm,
                maxLongEdge: 1400
            )
            if let rendered {
                DocumentStorageService.shared.updateThumbnail(for: page, image: rendered, isVaulted: vaulted)
                await MainActor.run {
                    renderedPreviews[page.id] = rendered
                }
            }
        }
    }

    private func renderAllPreviews() {
        let currentPages = pages
        let vaulted = document.isVaulted
        let wm = document.watermark
        for page in currentPages {
            Task.detached(priority: .userInitiated) {
                if let img = ImageProcessingService.shared.renderPage(page, isVaulted: vaulted, watermark: wm, maxLongEdge: 1400) {
                    await MainActor.run {
                        renderedPreviews[page.id] = img
                    }
                }
            }
        }
    }

    private func toggleVaultStatus() {
        let movingToVault = !document.isVaulted
        do {
            for page in document.pages {
                try DocumentStorageService.shared.migratePage(page, toVault: movingToVault)
            }
            document.isVaulted = movingToVault
            document.updatedAt = .now
            try? modelContext.save()
            HapticService.notify(.success)
            appState.showToast(movingToVault ? "Encrypted & moved to Vault" : "Moved back to Library")
            if movingToVault && !appState.isVaultUnlocked {
                dismiss()
            }
        } catch {
            appState.showToast("Vault migration failed")
        }
    }

    private func deleteDocument() {
        for page in document.pages {
            DocumentStorageService.shared.deletePageFiles(page, isVaulted: document.isVaulted)
        }
        modelContext.delete(document)
        try? modelContext.save()
        HapticService.notify(.warning)
        dismiss()
    }
}
