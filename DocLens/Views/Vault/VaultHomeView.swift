import SwiftUI
import SwiftData

/// Encrypted Vault protected by Face ID / Touch ID / device passcode or optional 4-digit PIN.
/// Documents stored here are AES-GCM-256 encrypted on disk using a Keychain master key.
struct VaultHomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Query(filter: #Predicate<ScanDocument> { $0.isVaulted }, sort: \ScanDocument.updatedAt, order: .reverse)
    private var vaultedDocuments: [ScanDocument]

    @State private var showPINVerify = false
    @State private var showPINSetup = false
    @State private var isAuthenticating = false

    var body: some View {
        Group {
            if appState.isVaultUnlocked {
                unlockedList
            } else {
                lockGateView
            }
        }
        .navigationTitle("Encrypted Vault")
        .toolbar {
            if appState.isVaultUnlocked {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        appState.lockVault()
                        HapticService.impact(.light)
                    } label: {
                        Label("Lock", systemImage: "lock.fill")
                    }
                }
            }
        }
        .sheet(isPresented: $showPINVerify) {
            PasscodeSetupSheet(mode: .verify) {
                appState.isVaultUnlocked = true
            }
        }
        .sheet(isPresented: $showPINSetup) {
            PasscodeSetupSheet(mode: .create) {
                appState.showToast("Vault PIN enabled")
            }
        }
    }

    private var lockGateView: some View {
        VStack(spacing: 22) {
            Spacer()

            ZStack {
                Circle()
                    .fill(DocLensTheme.vaultAccent.opacity(0.14))
                    .frame(width: 112, height: 112)
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 50))
                    .foregroundStyle(DocLensTheme.vaultAccent)
            }

            VStack(spacing: 8) {
                Text("Vault is Locked")
                    .font(.title2.bold())
                Text("\(vaultedDocuments.count) document\(vaultedDocuments.count == 1 ? "" : "s") protected with AES-GCM-256 encryption.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
            }

            VStack(spacing: 12) {
                Button {
                    unlockWithBiometrics()
                } label: {
                    Label("Unlock with \(VaultCryptoService.shared.biometryLabel)", systemImage: "faceid")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: 260)
                        .padding(.vertical, 14)
                        .background(DocLensTheme.vaultAccent, in: Capsule())
                }
                .disabled(isAuthenticating)

                if VaultCryptoService.shared.hasPasscode {
                    Button("Use Vault PIN") {
                        showPINVerify = true
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DocLensTheme.vaultAccent)
                }
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    private var unlockedList: some View {
        List {
            if vaultedDocuments.isEmpty {
                ContentUnavailableView(
                    "Vault is Empty",
                    systemImage: "lock.open",
                    description: Text("Open any document and tap ••• → Move to Encrypted Vault to store it securely here.")
                )
            } else {
                Section(footer: Text("Files are decrypted strictly in memory while unlocked and automatically re-locked when the app enters the background.")) {
                    ForEach(vaultedDocuments) { doc in
                        NavigationLink(value: doc) {
                            DocumentListRow(document: doc)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                for p in doc.pages {
                                    DocumentStorageService.shared.deletePageFiles(p, isVaulted: true)
                                }
                                modelContext.delete(doc)
                                try? modelContext.save()
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }

                            Button {
                                do {
                                    for p in doc.pages {
                                        try DocumentStorageService.shared.migratePage(p, toVault: false)
                                    }
                                    doc.isVaulted = false
                                    try? modelContext.save()
                                    appState.showToast("Moved back to Library")
                                } catch {
                                    appState.showToast("Failed to decrypt")
                                }
                            } label: {
                                Label("Unlock", systemImage: "lock.open")
                            }
                            .tint(DocLensTheme.primary)
                        }
                    }
                }
            }

            Section("Vault Security") {
                Button {
                    showPINSetup = true
                } label: {
                    Label(VaultCryptoService.shared.hasPasscode ? "Change Vault PIN" : "Set Fallback PIN", systemImage: "key.fill")
                }

                if VaultCryptoService.shared.hasPasscode {
                    Button(role: .destructive) {
                        VaultCryptoService.shared.removePasscode()
                        appState.showToast("Vault PIN removed")
                    } label: {
                        Label("Remove Vault PIN", systemImage: "key.slash")
                    }
                }
            }
        }
    }

    private func unlockWithBiometrics() {
        isAuthenticating = true
        Task {
            let success = await VaultCryptoService.shared.authenticateWithBiometricsOrDevicePasscode()
            if success {
                appState.isVaultUnlocked = true
                HapticService.notify(.success)
            } else if VaultCryptoService.shared.hasPasscode {
                showPINVerify = true
            }
            isAuthenticating = false
        }
    }
}
