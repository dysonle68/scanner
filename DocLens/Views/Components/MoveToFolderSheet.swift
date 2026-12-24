import SwiftUI
import SwiftData

/// Lets users move a document into an existing folder, remove it from folders, or create a new folder inline.
struct MoveToFolderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Folder.name) private var folders: [Folder]

    @Bindable var document: ScanDocument
    @State private var newFolderName = ""
    @State private var selectedColor = DocLensTheme.folderPalette[0]

    var body: some View {
        NavigationStack {
            List {
                Section("Location") {
                    Button {
                        document.folder = nil
                        document.updatedAt = .now
                        try? modelContext.save()
                        HapticService.selection()
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: "tray")
                                .foregroundStyle(.secondary)
                            Text("No Folder (Root Library)")
                                .foregroundStyle(.primary)
                            Spacer()
                            if document.folder == nil {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(DocLensTheme.primary)
                            }
                        }
                    }

                    ForEach(folders) { folder in
                        Button {
                            document.folder = folder
                            document.updatedAt = .now
                            try? modelContext.save()
                            HapticService.selection()
                            dismiss()
                        } label: {
                            HStack {
                                Image(systemName: folder.iconName)
                                    .foregroundStyle(Color(hex: folder.colorHex))
                                Text(folder.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("\(folder.documents.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if document.folder?.id == folder.id {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(DocLensTheme.primary)
                                }
                            }
                        }
                    }
                }

                Section("Create New Folder") {
                    TextField("Folder name", text: $newFolderName)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(DocLensTheme.folderPalette, id: \.self) { hex in
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 24, height: 24)
                                    .overlay(
                                        Circle()
                                            .stroke(.primary, lineWidth: selectedColor == hex ? 2 : 0)
                                            .padding(-2)
                                    )
                                    .onTapGesture { selectedColor = hex }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Button {
                        let clean = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        let folder = Folder(name: clean, colorHex: selectedColor)
                        modelContext.insert(folder)
                        document.folder = folder
                        document.updatedAt = .now
                        try? modelContext.save()
                        HapticService.notify(.success)
                        dismiss()
                    } label: {
                        Label("Create & Move Here", systemImage: "folder.badge.plus")
                    }
                    .disabled(newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("Move to Folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
