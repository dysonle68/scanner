import SwiftUI

/// On-device OCR extraction, editing, language selection (including Vietnamese + English), and copy/share sheet.
struct OCREditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    let pageImage: UIImage?
    @Bindable var page: ScanPage
    @Bindable var document: ScanDocument

    @State private var editedText: String = ""
    @State private var selectedLanguages: Set<String> = ["vi-VN", "en-US"]
    @State private var isRunningOCR = false
    @State private var showLanguagePicker = false
    @State private var showShareText = false
    @State private var copiedBanner = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Language & Run OCR Toolbar
                HStack(spacing: 12) {
                    Button {
                        showLanguagePicker = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "globe")
                            Text(selectedLanguageSummary)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(.tertiarySystemGroupedBackground), in: Capsule())
                    }
                    .foregroundStyle(.primary)

                    Spacer()

                    Button {
                        runOCR()
                    } label: {
                        HStack(spacing: 6) {
                            if isRunningOCR {
                                ProgressView().controlSize(.small).tint(.white)
                            } else {
                                Image(systemName: "text.viewfinder")
                            }
                            Text(isRunningOCR ? "Scanning…" : "Extract Text")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(DocLensTheme.primary, in: Capsule())
                    }
                    .disabled(isRunningOCR || pageImage == nil)
                }
                .padding()
                .background(Color(.secondarySystemGroupedBackground))

                Divider()

                // Editable Text Editor
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $editedText)
                        .font(.body)
                        .padding(12)
                        .scrollContentBackground(.hidden)
                        .background(Color(.systemBackground))

                    if editedText.isEmpty && !isRunningOCR {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("No extracted text yet")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                            Text("Tap “Extract Text” to run on-device Apple Vision OCR (Vietnamese, English & more).")
                                .font(.subheadline)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(24)
                        .allowsHitTesting(false)
                    }
                }

                Divider()

                // Bottom Action Bar
                HStack {
                    Button {
                        UIPasteboard.general.string = editedText
                        copiedBanner = true
                        HapticService.notify(.success)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                            copiedBanner = false
                        }
                    } label: {
                        Label(copiedBanner ? "Copied!" : "Copy All", systemImage: copiedBanner ? "checkmark" : "doc.on.doc")
                    }
                    .disabled(editedText.isEmpty)

                    Spacer()

                    Text("\(wordCount) words")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button {
                        showShareText = true
                    } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .disabled(editedText.isEmpty)
                }
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Color(.secondarySystemGroupedBackground))
            }
            .navigationTitle("OCR Text — Page \(page.pageIndex + 1)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        page.ocrText = editedText
                        page.ocrLanguageCode = Array(selectedLanguages).sorted().joined(separator: ",")
                        document.refreshAggregatedOCRText()
                        try? modelContext.save()
                        HapticService.notify(.success)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                editedText = page.ocrText
                let stored = appState.preferredOCRLanguages
                if !stored.isEmpty {
                    selectedLanguages = Set(stored)
                }
            }
            .sheet(isPresented: $showLanguagePicker) {
                OCRLanguagePickerSheet(selectedLanguages: $selectedLanguages) {
                    appState.preferredOCRLanguages = Array(selectedLanguages).sorted()
                }
            }
            .sheet(isPresented: $showShareText) {
                ShareSheet(items: [editedText])
            }
            .alert("OCR Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var selectedLanguageSummary: String {
        let names = OCRLanguageOption.presets
            .filter { selectedLanguages.contains($0.code) }
            .map { "\($0.flag) \($0.displayName)" }
        if names.isEmpty { return "English" }
        if names.count <= 2 { return names.joined(separator: ", ") }
        return "\(names[0]) +\(names.count - 1)"
    }

    private var wordCount: Int {
        editedText.split { $0.isWhitespace || $0.isNewline }.count
    }

    private func runOCR() {
        guard let image = pageImage else { return }
        isRunningOCR = true
        let langs = Array(selectedLanguages)
        Task {
            do {
                let text = try await OCRService.shared.recognizeText(in: image, languages: langs)
                editedText = text
                HapticService.notify(.success)
            } catch {
                errorMessage = error.localizedDescription
            }
            isRunningOCR = false
        }
    }
}

/// Multi-select language sheet for Vision OCR.
struct OCRLanguagePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedLanguages: Set<String>
    var onSave: (() -> Void)?

    var body: some View {
        NavigationStack {
            List {
                Section(footer: Text("Apple Vision runs completely on-device. Vietnamese and English are both enabled by default.")) {
                    ForEach(OCRLanguageOption.presets) { lang in
                        Button {
                            if selectedLanguages.contains(lang.code) {
                                if selectedLanguages.count > 1 {
                                    selectedLanguages.remove(lang.code)
                                }
                            } else {
                                selectedLanguages.insert(lang.code)
                            }
                            HapticService.selection()
                        } label: {
                            HStack {
                                Text(lang.flag)
                                Text(lang.displayName)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selectedLanguages.contains(lang.code) {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(DocLensTheme.primary)
                                        .fontWeight(.semibold)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("OCR Languages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onSave?()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
