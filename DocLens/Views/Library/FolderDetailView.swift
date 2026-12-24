import SwiftUI
import SwiftData

/// Displays all documents inside a specific `Folder` with full swipe actions.
struct FolderDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    @Bindable var folder: Folder
    @State private var searchText = ""
    @State private var renamingDoc: ScanDocument?
    @State private var renameText = ""
    @State private var movingDoc: ScanDocument?
    @State private var exportingDoc: ScanDocument?

    private var filteredDocs: [ScanDocument] {
        let base = folder.documents.filter { !$0.isVaulted }.sorted { $0.updatedAt > $1.updatedAt }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.title.localizedCaseInsensitiveContains(q) ||
            $0.aggregatedOCRText.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        List {
            if filteredDocs.isEmpty {
                ContentUnavailableView(
                    "Folder is Empty",
                    systemImage: folder.iconName,
                    description: Text("Move documents here or scan directly into this folder.")
                )
            } else {
                ForEach(filteredDocs) { doc in
                    NavigationLink(value: doc) {
                        DocumentListRow(document: doc, searchSnippet: OCRService.searchSnippet(in: doc.aggregatedOCRText, query: searchText))
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            for p in doc.pages {
                                DocumentStorageService.shared.deletePageFiles(p, isVaulted: doc.isVaulted)
                            }
                            modelContext.delete(doc)
                            try? modelContext.save()
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }

                        Button {
                            movingDoc = doc
                        } label: {
                            Label("Move", systemImage: "folder")
                        }
                        .tint(DocLensTheme.secondary)

                        Button {
                            renamingDoc = doc
                            renameText = doc.title
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        .tint(.orange)
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            doc.isFavorite.toggle()
                            try? modelContext.save()
                        } label: {
                            Label("Star", systemImage: doc.isFavorite ? "star.slash" : "star.fill")
                        }
                        .tint(.yellow)

                        Button {
                            exportingDoc = doc
                        } label: {
                            Label("Export", systemImage: "square.and.arrow.up")
                        }
                        .tint(DocLensTheme.primary)
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "Search in \(folder.name)…")
        .navigationTitle(folder.name)
        .sheet(item: $movingDoc) { doc in
            MoveToFolderSheet(document: doc)
        }
        .sheet(item: $exportingDoc) { doc in
            ExportSheet(document: doc)
        }
        .alert("Rename Document", isPresented: Binding(get: { renamingDoc != nil }, set: { if !$0 { renamingDoc = nil } })) {
            TextField("Title", text: $renameText)
            Button("Save") {
                if let doc = renamingDoc {
                    let clean = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty { doc.title = clean; doc.updatedAt = .now; try? modelContext.save() }
                }
                renamingDoc = nil
            }
            Button("Cancel", role: .cancel) { renamingDoc = nil }
        }
    }
}
