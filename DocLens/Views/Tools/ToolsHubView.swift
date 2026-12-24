import SwiftUI
import SwiftData
import PhotosUI

/// CamScanner-inspired Tools Hub providing one-tap shortcuts for OCR, PDF Merge,
/// Import PDF, Sign, Watermark, and Quick Image-to-Text extraction.
struct ToolsHubView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Query(sort: \ScanDocument.updatedAt, order: .reverse) private var documents: [ScanDocument]

    @State private var showMergeSheet = false
    @State private var selectedForMerge: Set<UUID> = []
    @State private var mergedShareURLs: [URL] = []
    @State private var showShareSheet = false

    @State private var ocrPhotoItem: PhotosPickerItem?
    @State private var quickOCRResult: String?
    @State private var showQuickOCRSheet = false
    @State private var isProcessingOCR = false

    @State private var showSignatureManager = false
    @State private var docToWatermark: ScanDocument?
    @State private var docToSign: ScanDocument?

    private var unlockedDocs: [ScanDocument] {
        documents.filter { !$0.isVaulted }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Capture & Import section
                sectionHeader("Scan & Import")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    toolCard(title: "Smart Scan", subtitle: "Auto-edge camera", icon: "doc.viewfinder", color: DocLensTheme.primary) {
                        appState.showSmartScanner = true
                    }
                    toolCard(title: "Import PDF", subtitle: "From Files app", icon: "doc.badge.plus", color: DocLensTheme.secondary) {
                        appState.showPDFImporter = true
                    }
                    PhotosPicker(selection: $ocrPhotoItem, matching: .images) {
                        toolCardLabel(
                            title: isProcessingOCR ? "Extracting…" : "Image to Text",
                            subtitle: "VN / EN OCR",
                            icon: "text.viewfinder",
                            color: Color(hex: "#7C3AED")
                        )
                    }
                    .buttonStyle(.plain)

                    toolCard(title: "Merge PDFs", subtitle: "Combine docs", icon: "doc.on.doc.fill", color: Color(hex: "#EA580C")) {
                        selectedForMerge = []
                        showMergeSheet = true
                    }
                }
                .padding(.horizontal)

                // Edit & Security section
                sectionHeader("Sign, Protect & Enhance")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    toolCard(title: "E-Signature", subtitle: "Create & manage", icon: "signature", color: Color(hex: "#0F766E")) {
                        showSignatureManager = true
                    }
                    toolCard(title: "Add Watermark", subtitle: "Tiled or corner", icon: "checkerboard.rectangle", color: Color(hex: "#DB2777")) {
                        docToWatermark = unlockedDocs.first
                    }
                    toolCard(title: "Sign Document", subtitle: "Latest scan", icon: "pencil.and.outline", color: Color(hex: "#2563EB")) {
                        docToSign = unlockedDocs.first
                    }
                    toolCard(title: "Encrypted Vault", subtitle: "Face ID / AES-GCM", icon: "lock.shield.fill", color: DocLensTheme.vaultAccent) {
                        appState.selectedTab = .profile
                        appState.showVaultScreen = true
                    }
                }
                .padding(.horizontal)

                // Recent OCR searchable items summary
                sectionHeader("Quick OCR Stats")
                HStack(spacing: 14) {
                    statTile(value: "\(unlockedDocs.count)", label: "Documents", icon: "doc.text.fill")
                    statTile(value: "\(unlockedDocs.filter { !$0.aggregatedOCRText.isEmpty }.count)", label: "OCR Indexed", icon: "text.magnifyingglass")
                    statTile(value: "\(unlockedDocs.reduce(0) { $0 + $1.pages.count })", label: "Total Pages", icon: "square.stack.fill")
                }
                .padding(.horizontal)
            }
            .padding(.top, 8)
            .padding(.bottom, 108)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Tools")
        .onChange(of: ocrPhotoItem) { _, item in
            guard let item else { return }
            Task {
                isProcessingOCR = true
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data),
                   let text = try? await OCRService.shared.recognizeText(in: image, languages: appState.preferredOCRLanguages) {
                    quickOCRResult = text.isEmpty ? "No readable text detected." : text
                    showQuickOCRSheet = true
                }
                isProcessingOCR = false
                ocrPhotoItem = nil
            }
        }
        .sheet(isPresented: $showMergeSheet) {
            mergePDFSheet
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(items: mergedShareURLs)
        }
        .sheet(isPresented: $showQuickOCRSheet) {
            NavigationStack {
                ScrollView {
                    Text(quickOCRResult ?? "")
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .textSelection(.enabled)
                }
                .navigationTitle("Extracted Text")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { showQuickOCRSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Copy") {
                            UIPasteboard.general.string = quickOCRResult ?? ""
                            HapticService.notify(.success)
                            appState.showToast("Text copied to clipboard")
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showSignatureManager) {
            SignaturePadSheet { _ in
                appState.showToast("Signature saved to library")
            }
        }
        .sheet(item: $docToWatermark) { doc in
            if let page = doc.sortedPages.first,
               let img = ImageProcessingService.shared.renderPage(page, isVaulted: doc.isVaulted, includeWatermark: false, maxLongEdge: 900) {
                WatermarkEditorView(previewBaseImage: img, initialConfig: doc.watermark) { updated in
                    doc.watermark = updated
                    try? modelContext.save()
                    appState.showToast("Watermark applied to \(doc.title)")
                }
            }
        }
        .sheet(item: $docToSign) { doc in
            if let page = doc.sortedPages.first,
               let img = ImageProcessingService.shared.renderPage(page, isVaulted: doc.isVaulted, includeAnnotations: false, includeWatermark: false, maxLongEdge: 1400) {
                AnnotationCanvasView(baseImage: img, initialAnnotations: page.annotations) { updated in
                    page.annotations = updated
                    doc.updatedAt = .now
                    try? modelContext.save()
                    appState.showToast("Saved markup on \(doc.title)")
                }
            }
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal)
    }

    private func toolCard(title: String, subtitle: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            toolCardLabel(title: title, subtitle: subtitle, icon: icon, color: color)
        }
        .buttonStyle(.plain)
    }

    private func toolCardLabel(title: String, subtitle: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .docLensCard(cornerRadius: 16)
    }

    private func statTile(value: String, label: String, icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(DocLensTheme.primary)
            Text(value)
                .font(.title3.bold())
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .docLensCard(cornerRadius: 14)
    }

    private var mergePDFSheet: some View {
        NavigationStack {
            List {
                Section("Select 2 or more documents") {
                    ForEach(unlockedDocs) { doc in
                        let selected = selectedForMerge.contains(doc.id)
                        Button {
                            if selected { selectedForMerge.remove(doc.id) }
                            else { selectedForMerge.insert(doc.id) }
                        } label: {
                            HStack {
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected ? DocLensTheme.primary : .secondary)
                                VStack(alignment: .leading) {
                                    Text(doc.title).foregroundStyle(.primary)
                                    Text("\(doc.pages.count) pages").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Merge to PDF")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showMergeSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Merge") {
                        let docs = unlockedDocs.filter { selectedForMerge.contains($0.id) }
                        if let url = try? ExportService.shared.exportMergedPDF(documents: docs, title: "Merged_\(Date.now.formatted(.dateTime.year().month().day()))") {
                            mergedShareURLs = [url]
                            showMergeSheet = false
                            showShareSheet = true
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(selectedForMerge.count < 2)
                }
            }
        }
    }
}
