import SwiftUI
import SwiftData

/// Create, delete, and assign color-coded tags to a document.
struct TagManagerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Tag.name) private var allTags: [Tag]

    var document: ScanDocument?
    @State private var newTagName = ""
    @State private var selectedColor = DocLensTheme.folderPalette[1]

    var body: some View {
        NavigationStack {
            List {
                if let document {
                    Section("Assign Tags") {
                        ForEach(allTags) { tag in
                            let assigned = document.tags.contains { $0.id == tag.id }
                            Button {
                                if assigned {
                                    document.tags.removeAll { $0.id == tag.id }
                                } else {
                                    document.tags.append(tag)
                                }
                                document.updatedAt = .now
                                try? modelContext.save()
                                HapticService.selection()
                            } label: {
                                HStack {
                                    Circle()
                                        .fill(Color(hex: tag.colorHex))
                                        .frame(width: 12, height: 12)
                                    Text(tag.name)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if assigned {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(DocLensTheme.primary)
                                    }
                                }
                            }
                        }
                        .onDelete(perform: deleteTags)
                    }
                } else {
                    Section("All Tags") {
                        ForEach(allTags) { tag in
                            HStack {
                                Circle()
                                    .fill(Color(hex: tag.colorHex))
                                    .frame(width: 12, height: 12)
                                Text(tag.name)
                                Spacer()
                                Text("\(tag.documents.count) docs")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .onDelete(perform: deleteTags)
                    }
                }

                Section("Create New Tag") {
                    TextField("Tag name (e.g. Invoices, School)", text: $newTagName)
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
                        let clean = newTagName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        let tag = Tag(name: clean, colorHex: selectedColor)
                        modelContext.insert(tag)
                        document?.tags.append(tag)
                        try? modelContext.save()
                        newTagName = ""
                        HapticService.notify(.success)
                    } label: {
                        Label("Add Tag", systemImage: "tag.fill")
                    }
                    .disabled(newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func deleteTags(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(allTags[index])
        }
        try? modelContext.save()
    }
}
