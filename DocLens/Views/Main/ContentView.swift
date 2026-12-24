import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Root application shell hosting NavigationStacks for each tab, the floating tab bar,
/// global Smart Camera modal, global PDF file importer, and toast notifications.
struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase

    @State private var docsPath = NavigationPath()

    var body: some View {
        @Bindable var state = appState

        ZStack(alignment: .bottom) {
            Group {
                switch appState.selectedTab {
                case .documents:
                    NavigationStack(path: $docsPath) {
                        DocumentsHomeView()
                            .navigationDestination(for: ScanDocument.self) { doc in
                                DocumentDetailView(document: doc)
                            }
                            .navigationDestination(for: Folder.self) { folder in
                                FolderDetailView(folder: folder)
                            }
                    }
                case .tools:
                    NavigationStack {
                        ToolsHubView()
                            .navigationDestination(for: ScanDocument.self) { doc in
                                DocumentDetailView(document: doc)
                            }
                    }
                case .profile:
                    NavigationStack {
                        ProfileVaultView()
                            .navigationDestination(for: ScanDocument.self) { doc in
                                DocumentDetailView(document: doc)
                            }
                            .navigationDestination(isPresented: $state.showVaultScreen) {
                                VaultHomeView()
                            }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            TabBarView(selectedTab: $state.selectedTab) {
                appState.showSmartScanner = true
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .toastOverlay(message: $state.toastMessage)
        .fullScreenCover(isPresented: $state.showSmartScanner) {
            SmartCameraView { title, drafts in
                saveScannedDocument(title: title, drafts: drafts)
            }
            .environment(appState)
        }
        .fileImporter(
            isPresented: $state.showPDFImporter,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                importPDFDocument(from: url)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                appState.lockVault()
            }
        }
    }

    private func saveScannedDocument(title: String, drafts: [CapturedPageDraft]) {
        guard !drafts.isEmpty else { return }
        let doc = ScanDocument(title: title)

        for (idx, draft) in drafts.enumerated() {
            if let saved = try? DocumentStorageService.shared.saveOriginalImage(draft.originalImage) {
                let page = ScanPage(
                    pageIndex: idx,
                    originalFileName: saved.originalFileName,
                    thumbnailFileName: saved.thumbnailFileName,
                    rotationDegrees: draft.rotationDegrees,
                    cropQuad: draft.cropQuad,
                    adjustments: draft.adjustments,
                    ocrText: draft.prefilledOCRText
                )
                page.document = doc
                doc.pages.append(page)
            }
        }
        doc.refreshAggregatedOCRText()
        modelContext.insert(doc)
        try? modelContext.save()

        appState.selectedTab = .documents
        docsPath.append(doc)
        HapticService.notify(.success)
        appState.showToast("Saved \(doc.pages.count) page(s)")
    }

    private func importPDFDocument(from url: URL) {
        do {
            let result = try PDFImportService.importPDF(from: url)
            guard !result.pages.isEmpty else { return }
            let doc = ScanDocument(title: result.suggestedTitle)
            for (idx, importedPage) in result.pages.enumerated() {
                if let saved = try? DocumentStorageService.shared.saveOriginalImage(importedPage.image) {
                    let page = ScanPage(
                        pageIndex: idx,
                        originalFileName: saved.originalFileName,
                        thumbnailFileName: saved.thumbnailFileName,
                        ocrText: importedPage.extractedText
                    )
                    page.document = doc
                    doc.pages.append(page)
                }
            }
            doc.refreshAggregatedOCRText()
            modelContext.insert(doc)
            try? modelContext.save()

            appState.selectedTab = .documents
            docsPath.append(doc)
            HapticService.notify(.success)
            appState.showToast("Imported \(doc.pages.count) PDF page(s)")
        } catch {
            appState.showToast("Failed to import PDF")
        }
    }
}
