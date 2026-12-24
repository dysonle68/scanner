import SwiftUI
import SwiftData

/// Profile, Encrypted Vault entry, OCR language defaults, iCloud status, Signatures & Storage settings.
struct ProfileVaultView: View {
    @Environment(AppState.self) private var appState
    @Query(filter: #Predicate<ScanDocument> { $0.isVaulted }) private var vaultedDocs: [ScanDocument]
    @Query private var signatures: [SavedSignature]

    @State private var showLanguagePicker = false
    @State private var showSignatureManager = false
    @State private var showPINSetup = false
    @State private var storage = DocumentStorageService.shared.storageBreakdown()

    var body: some View {
        @Bindable var bindableState = appState
        List {
            // Encrypted Vault Hero Card
            Section {
                NavigationLink {
                    VaultHomeView()
                } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(DocLensTheme.vaultAccent.gradient)
                                .frame(width: 52, height: 52)
                            Image(systemName: appState.isVaultUnlocked ? "lock.open.fill" : "lock.shield.fill")
                                .font(.title2)
                                .foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Private Encrypted Vault")
                                .font(.headline)
                            Text("\(vaultedDocs.count) encrypted file\(vaultedDocs.count == 1 ? "" : "s") • AES-GCM-256")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }

                Button {
                    showPINSetup = true
                } label: {
                    Label(VaultCryptoService.shared.hasPasscode ? "Update Vault PIN" : "Set Vault Fallback PIN", systemImage: "number.circle")
                }
            }

            // Scanner & OCR Preferences
            Section("Scanning & OCR") {
                Toggle("Auto-Capture When Steady", isOn: $bindableState.autoCaptureEnabled)
                    .tint(DocLensTheme.primary)

                Picker("Default Filter", selection: $bindableState.defaultFilterPreset) {
                    ForEach(ImageFilterPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }

                Button {
                    showLanguagePicker = true
                } label: {
                    HStack {
                        Label("OCR Languages", systemImage: "globe")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(appState.preferredOCRLanguages.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                Button {
                    showSignatureManager = true
                } label: {
                    HStack {
                        Label("Saved Signatures", systemImage: "signature")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("\(signatures.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            // Cloud & Storage
            Section(header: Text("Storage & Sync"), footer: Text(iCloudFooterText)) {
                if CloudSyncService.isBuildFlagEnabled {
                    Toggle("iCloud Drive Backup", isOn: $bindableState.iCloudSyncEnabled)
                        .tint(DocLensTheme.primary)
                } else {
                    HStack {
                        Label("iCloud Drive Backup", systemImage: "icloud.slash")
                        Spacer()
                        Text("Local Only")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                HStack {
                    Text("Documents")
                    Spacer()
                    Text(formatBytes(storage.originalsBytes)).foregroundStyle(.secondary)
                }
                HStack {
                    Text("Encrypted Vault")
                    Spacer()
                    Text(formatBytes(storage.vaultBytes)).foregroundStyle(.secondary)
                }
                HStack {
                    Text("Thumbnail Cache")
                    Spacer()
                    Text(formatBytes(storage.cacheBytes)).foregroundStyle(.secondary)
                }

                Button("Clear Thumbnail & Export Cache") {
                    DocumentStorageService.shared.clearThumbnailCache()
                    DocumentStorageService.shared.clearExportTempFiles()
                    storage = DocumentStorageService.shared.storageBreakdown()
                    HapticService.notify(.success)
                    appState.showToast("Cache cleared")
                }
                .foregroundStyle(DocLensTheme.primary)
            }

            Section("About") {
                HStack {
                    Text("App")
                    Spacer()
                    Text("DocLens 1.0").foregroundStyle(.secondary)
                }
                HStack {
                    Text("Frameworks")
                    Spacer()
                    Text("SwiftUI • VisionKit • Vision • PDFKit").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Vault & Settings")
        .safeAreaInset(edge: .bottom) {
            Spacer().frame(height: 76)
        }
        .onAppear {
            storage = DocumentStorageService.shared.storageBreakdown()
        }
        .sheet(isPresented: $showLanguagePicker) {
            OCRLanguagePickerSheet(
                selectedLanguages: Binding(
                    get: { Set(appState.preferredOCRLanguages) },
                    set: { appState.preferredOCRLanguages = Array($0).sorted() }
                )
            )
        }
        .sheet(isPresented: $showSignatureManager) {
            SignaturePadSheet { _ in
                appState.showToast("Signature saved")
            }
        }
        .sheet(isPresented: $showPINSetup) {
            PasscodeSetupSheet(mode: .create) {
                appState.showToast("Vault PIN saved")
            }
        }
    }

    private var iCloudFooterText: String {
        if !CloudSyncService.isBuildFlagEnabled {
            return "Built without paid-only entitlements (ENABLE_ICLOUD is off) for Free Apple ID / AltStore compatibility. All scanning, OCR, filters, and exports run 100% on-device."
        }
        return CloudSyncService.shared.isICloudAvailable
            ? "iCloud Drive is signed in. Enable to allow one-tap backup of exported PDFs."
            : "Sign in to iCloud Drive on this device to back up exported PDFs."
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
