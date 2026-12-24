import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers

/// Main Documents tab inspired by CamScanner:
/// - Full-text search across titles, tags, folders, and extracted OCR text
/// - Quick filter pills (All, Recents, Starred, Folders, Tags)
/// - Grid & List layout toggle
/// - Swipe actions (Rename, Move, Duplicate, Delete, Star)
/// - Import from Photos & PDFs
struct DocumentsHomeView: View {
    enum FilterScope: String, CaseIterable, Identifiable {
        case all = "All"
        case recents = "Recents"
        case starred = "Starred"
        var id: String { rawValue }
    }

    enum LayoutMode: String {
        case grid, list
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    @Query(sort: \ScanDocument.updatedAt, order: .reverse) private var allDocuments: [ScanDocument]
    @Query(sort: \Folder.name) private var folders: [Folder]
    @Query(sort: \Tag.name) private var tags: [Tag]

    @State private var searchText = ""
    @State private var scope: FilterScope = .all
    @State private var selectedTagID: UUID?
    @State private var layoutMode: LayoutMode = .list

    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var showTagManager = false

    @State private var renamingDoc: ScanDocument?
    @State private var renameDraft = ""
    @State private var movingDoc: ScanDocument?
    @State private var exportingDoc: ScanDocument?
    @State private var photoItems: [PhotosPickerItem] = []

    private var visibleDocuments: [ScanDocument] {
        var result = allDocuments.filter { !$0.isVaulted }

        switch scope {
        case .all:
            break
        case .recents:
            let cutoff = Date().addingTimeInterval(-86400 * 7)
            result = result.filter { ($0.lastOpenedAt ?? $0.updatedAt) >= cutoff }
        case .starred:
            result = result.filter { $0.isFavorite }
        }

        if let tagID = selectedTagID {
            result = result.filter { doc in doc.tags.contains { $0.id == tagID } }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
            result = result.filter { doc in
                doc.title.range(of: query, options: opts) != nil ||
                doc.aggregatedOCRText.range(of: query, options: opts) != nil ||
                doc.folder?.name.range(of: query, options: opts) != nil ||
                doc.tags.contains { $0.name.range(of: query, options: opts) != nil }
            }
        }
        return result
    }

    var body: some View {
        Group {
            if layoutMode == .list {
                listContent
            } else {
                gridContent
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("DocLens")
        .searchable(text: $searchText, prompt: "Search documents or OCR text…")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        layoutMode = layoutMode == .list ? .grid : .list
                    }
                    HapticService.selection()
                } label: {
                    Image(systemName: layoutMode == .list ? "square.grid.2x2" : "list.bullet")
                }

                Menu {
                    Button {
                        appState.showSmartScanner = true
                    } label: {
                        Label("Scan with Camera", systemImage: "doc.viewfinder")
                    }

                    PhotosPicker(selection: $photoItems, maxSelectionCount: 20, matching: .images) {
                        Label("Import from Photos", systemImage: "photo.on.rectangle")
                    }

                    Button {
                        appState.showPDFImporter = true
                    } label: {
                        Label("Import PDF from Files", systemImage: "doc.badge.plus")
                    }

                    Divider()

                    Button {
                        newFolderName = ""
                        showNewFolderAlert = true
                    } label: {
                        Label("New Folder", systemImage: "folder.badge.plus")
                    }

                    Button {
                        showTagManager = true
                    } label: {
                        Label("Manage Tags", systemImage: "tag")
                    }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(DocLensTheme.primary)
                }
            }
        }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                await importFromPhotos(items)
                photoItems = []
            }
        }
        .alert("New Folder", isPresented: $showNewFolderAlert) {
            TextField("Folder name", text: $newFolderName)
            Button("Create") {
                let clean = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    modelContext.insert(Folder(name: clean, colorHex: DocLensTheme.folderPalette.randomElement() ?? "#0D9488"))
                    try? modelContext.save()
                    appState.showToast("Folder created")
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename Document", isPresented: Binding(get: { renamingDoc != nil }, set: { if !$0 { renamingDoc = nil } })) {
            TextField("Document title", text: $renameDraft)
            Button("Save") {
                if let doc = renamingDoc {
                    let clean = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        doc.title = clean
                        doc.updatedAt = .now
                        try? modelContext.save()
                    }
                }
                renamingDoc = nil
            }
            Button("Cancel", role: .cancel) { renamingDoc = nil }
        }
        .sheet(item: $movingDoc) { doc in
            MoveToFolderSheet(document: doc)
        }
        .sheet(item: $exportingDoc) { doc in
            ExportSheet(document: doc)
        }
        .sheet(isPresented: $showTagManager) {
            TagManagerSheet(document: nil)
        }
    }

    // MARK: - List View

    private var listContent: some View {
        List {
            // Filter pills + Folder carousel
            Section {
                filterBar
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if searchText.isEmpty && scope == .all && selectedTagID == nil && !folders.isEmpty {
                Section("Folders") {
                    foldersStrip
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }

            Section(header: Text(sectionHeaderTitle)) {
                if visibleDocuments.isEmpty {
                    emptyStateView
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else {
                    ForEach(visibleDocuments) { doc in
                        NavigationLink(value: doc) {
                            DocumentListRow(
                                document: doc,
                                searchSnippet: OCRService.searchSnippet(in: doc.aggregatedOCRText, query: searchText)
                            )
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) { deleteDocument(doc) } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            Button { duplicateDocument(doc) } label: {
                                Label("Duplicate", systemImage: "plus.square.on.square")
                            }
                            .tint(.indigo)
                            Button { movingDoc = doc } label: {
                                Label("Move", systemImage: "folder")
                            }
                            .tint(DocLensTheme.secondary)
                            Button {
                                renamingDoc = doc
                                renameDraft = doc.title
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            .tint(.orange)
                        }
                        .swipeActions(edge: .leading) {
                            Button {
                                doc.isFavorite.toggle()
                                doc.updatedAt = .now
                                try? modelContext.save()
                                HapticService.selection()
                            } label: {
                                Label(doc.isFavorite ? "Unstar" : "Star", systemImage: doc.isFavorite ? "star.slash" : "star.fill")
                            }
                            .tint(.yellow)

                            Button { exportingDoc = doc } label: {
                                Label("Export", systemImage: "square.and.arrow.up")
                            }
                            .tint(DocLensTheme.primary)
                        }
                        .contextMenu { documentContextMenu(doc) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .bottom) {
            Spacer().frame(height: 76) // Clear floating tab bar
        }
    }

    // MARK: - Grid View

    private var gridContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                filterBar

                if searchText.isEmpty && scope == .all && selectedTagID == nil && !folders.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Folders")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                        foldersStrip
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(sectionHeaderTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)

                    if visibleDocuments.isEmpty {
                        emptyStateView
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            ForEach(visibleDocuments) { doc in
                                NavigationLink(value: doc) {
                                    DocumentGridCard(
                                        document: doc,
                                        searchSnippet: OCRService.searchSnippet(in: doc.aggregatedOCRText, query: searchText)
                                    )
                                }
                                .buttonStyle(.plain)
                                .contextMenu { documentContextMenu(doc) }
                            }
                        }
                        .padding(.horizontal)
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 100)
        }
    }

    // MARK: - Filter Bar & Folders Strip

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FilterScope.allCases) { item in
                    let isSelected = scope == item && selectedTagID == nil
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            scope = item
                            selectedTagID = nil
                        }
                        HapticService.selection()
                    } label: {
                        Text(item.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isSelected ? .white : .primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(isSelected ? DocLensTheme.primary : Color(.secondarySystemGroupedBackground), in: Capsule())
                    }
                }

                Divider().frame(height: 20).padding(.horizontal, 2)

                ForEach(tags) { tag in
                    let isSelected = selectedTagID == tag.id
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            selectedTagID = isSelected ? nil : tag.id
                        }
                        HapticService.selection()
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(isSelected ? Color.white : Color(hex: tag.colorHex))
                                .frame(width: 8, height: 8)
                            Text(tag.name)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isSelected ? .white : .primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(isSelected ? Color(hex: tag.colorHex) : Color(.secondarySystemGroupedBackground), in: Capsule())
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    private var foldersStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(folders) { folder in
                    NavigationLink(value: folder) {
                        HStack(spacing: 10) {
                            Image(systemName: folder.iconName)
                                .font(.title3)
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(Color(hex: folder.colorHex), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(folder.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text("\(folder.documents.filter { !$0.isVaulted }.count) files")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(10)
                        .frame(minWidth: 156, alignment: .leading)
                        .docLensCard(cornerRadius: 14)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            modelContext.delete(folder)
                            try? modelContext.save()
                        } label: {
                            Label("Delete Folder", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    @ViewBuilder
    private func documentContextMenu(_ doc: ScanDocument) -> some View {
        Button {
            doc.isFavorite.toggle()
            doc.updatedAt = .now
            try? modelContext.save()
        } label: {
            Label(doc.isFavorite ? "Unstar" : "Star", systemImage: doc.isFavorite ? "star.slash" : "star")
        }
        Button {
            renamingDoc = doc
            renameDraft = doc.title
        } label: {
            Label("Rename", systemImage: "pencil")
        }
        Button { movingDoc = doc } label: {
            Label("Move to Folder", systemImage: "folder")
        }
        Button { duplicateDocument(doc) } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }
        Button { exportingDoc = doc } label: {
            Label("Export / Share", systemImage: "square.and.arrow.up")
        }
        Divider()
        Button(role: .destructive) { deleteDocument(doc) } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    private var emptyStateView: some View {
        ContentUnavailableView(
            searchText.isEmpty ? "No Documents Yet" : "No Results",
            systemImage: searchText.isEmpty ? "doc.viewfinder" : "magnifyingglass",
            description: Text(searchText.isEmpty ? "Tap the teal scan button below to capture your first document." : "Try another keyword or clear active filters.")
        )
        .padding(.vertical, 24)
    }

    private var sectionHeaderTitle: String {
        if !searchText.isEmpty { return "Matches (\(visibleDocuments.count))" }
        if let tagID = selectedTagID, let tag = tags.first(where: { $0.id == tagID }) {
            return "\(tag.name) (\(visibleDocuments.count))"
        }
        return "\(scope.rawValue) Documents (\(visibleDocuments.count))"
    }

    // MARK: - Actions

    private func duplicateDocument(_ doc: ScanDocument) {
        let copy = ScanDocument(
            title: "\(doc.title) Copy",
            isFavorite: false,
            isVaulted: doc.isVaulted,
            aggregatedOCRText: doc.aggregatedOCRText,
            watermarkData: doc.watermarkData,
            folder: doc.folder
        )
        copy.tags = doc.tags
        for page in doc.sortedPages {
            if let saved = try? DocumentStorageService.shared.duplicatePageFile(for: page, isVaulted: doc.isVaulted) {
                let pCopy = ScanPage(
                    pageIndex: page.pageIndex,
                    originalFileName: saved.originalFileName,
                    thumbnailFileName: saved.thumbnailFileName,
                    rotationDegrees: page.rotationDegrees,
                    cropQuad: page.cropQuad,
                    adjustments: page.adjustments,
                    annotations: page.annotations,
                    ocrText: page.ocrText,
                    ocrLanguageCode: page.ocrLanguageCode
                )
                pCopy.document = copy
                copy.pages.append(pCopy)
            }
        }
        modelContext.insert(copy)
        try? modelContext.save()
        HapticService.notify(.success)
        appState.showToast("Document duplicated")
    }

    private func deleteDocument(_ doc: ScanDocument) {
        for page in doc.pages {
            DocumentStorageService.shared.deletePageFiles(page, isVaulted: doc.isVaulted)
        }
        modelContext.delete(doc)
        try? modelContext.save()
        HapticService.notify(.warning)
    }

    private func importFromPhotos(_ items: [PhotosPickerItem]) async {
        let doc = ScanDocument(title: "Imported Photos \(Date.now.formatted(date: .abbreviated, time: .shortened))")
        for (index, item) in items.enumerated() {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data),
               let saved = try? DocumentStorageService.shared.saveOriginalImage(image) {
                let detectedQuad = await OCRService.shared.detectDocumentQuad(in: image) ?? .full
                let page = ScanPage(
                    pageIndex: index,
                    originalFileName: saved.originalFileName,
                    thumbnailFileName: saved.thumbnailFileName,
                    cropQuad: detectedQuad,
                    adjustments: appState.defaultFilterPreset.defaultAdjustments
                )
                page.document = doc
                doc.pages.append(page)
            }
        }
        guard !doc.pages.isEmpty else { return }
        modelContext.insert(doc)
        try? modelContext.save()
        HapticService.notify(.success)
        appState.showToast("Imported \(doc.pages.count) page(s)")
    }
}
