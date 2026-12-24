import SwiftUI

/// Sheet for configuring and exporting a document as PDF, JPEG/PNG batch, TXT, or DOCX.
/// Includes Share Sheet (AirDrop, Mail, Messages) and optional iCloud Drive backup.
struct ExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    let document: ScanDocument
    @State private var options = ExportOptions()
    @State private var isExporting = false
    @State private var shareURLs: [URL] = []
    @State private var showShareSheet = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                // Format Picker
                Section("Export Format") {
                    ForEach(ExportFormat.allCases) { fmt in
                        Button {
                            options.format = fmt
                            HapticService.selection()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: fmt.iconName)
                                    .foregroundStyle(DocLensTheme.primary)
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(fmt.displayName)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text(fmt.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if options.format == fmt {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(DocLensTheme.primary)
                                }
                            }
                        }
                    }
                }

                // PDF / Image Quality Settings
                if !options.format.isTextBased {
                    if options.format == .pdf {
                        Section("PDF Page Layout") {
                            Picker("Page Size", selection: $options.pageSize) {
                                ForEach(PDFPageSize.allCases) { size in
                                    Text(size.displayName).tag(size)
                                }
                            }
                            Toggle("Page Margins", isOn: $options.includeMargins)
                                .tint(DocLensTheme.primary)
                            Toggle("Page Numbers", isOn: $options.includePageNumbers)
                                .tint(DocLensTheme.primary)
                        }
                    }

                    Section("Quality & Layers") {
                        Picker("Compression", selection: $options.compression) {
                            ForEach(PDFCompression.allCases) { level in
                                Text(level.displayName).tag(level)
                            }
                        }
                        .pickerStyle(.segmented)

                        Toggle("Include Annotations & Signatures", isOn: $options.includeAnnotations)
                            .tint(DocLensTheme.primary)
                        Toggle("Include Watermark", isOn: $options.includeWatermark)
                            .tint(DocLensTheme.primary)
                    }
                } else if document.aggregatedOCRText.isEmpty {
                    Section {
                        Label("No OCR text found yet. Run OCR on your pages first for meaningful text/DOCX export.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                // Output Summary
                Section {
                    HStack {
                        Text("Pages")
                        Spacer()
                        Text("\(document.pages.count)")
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Estimated Size")
                        Spacer()
                        Text(ExportService.shared.estimatedSizeString(for: document, options: options))
                            .fontWeight(.medium)
                            .foregroundStyle(DocLensTheme.primary)
                    }
                }

                // Action Buttons
                Section {
                    Button {
                        performExport(uploadToICloud: false)
                    } label: {
                        HStack {
                            Spacer()
                            if isExporting {
                                ProgressView().padding(.trailing, 6)
                            }
                            Image(systemName: "square.and.arrow.up")
                            Text(isExporting ? "Preparing…" : "Export & Share / AirDrop")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                    }
                    .disabled(isExporting)

                    if CloudSyncService.isBuildFlagEnabled && CloudSyncService.shared.isICloudAvailable {
                        Button {
                            performExport(uploadToICloud: true)
                        } label: {
                            HStack {
                                Spacer()
                                Image(systemName: "icloud.and.arrow.up")
                                Text("Save Copy to iCloud Drive")
                                Spacer()
                            }
                        }
                        .disabled(isExporting)
                    }
                }
            }
            .navigationTitle("Export Document")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .sheet(isPresented: $showShareSheet) {
                ShareSheet(items: shareURLs) { completed in
                    if completed {
                        appState.showToast("Exported \(options.format.displayName)")
                    }
                }
            }
            .alert("Export Failed", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func performExport(uploadToICloud: Bool) {
        isExporting = true
        let opts = options
        let doc = document
        Task {
            do {
                let urls = try ExportService.shared.export(document: doc, options: opts)
                if uploadToICloud {
                    for url in urls {
                        _ = try CloudSyncService.shared.backupFileToICloud(at: url)
                    }
                    HapticService.notify(.success)
                    appState.showToast("Saved to iCloud Drive")
                    dismiss()
                } else {
                    shareURLs = urls
                    showShareSheet = true
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            isExporting = false
        }
    }
}
