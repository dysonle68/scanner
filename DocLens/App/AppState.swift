import Foundation
import Observation

enum AppTab: String, CaseIterable, Identifiable {
    case documents
    case tools
    case profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .documents: return "Documents"
        case .tools: return "Tools"
        case .profile: return "Vault"
        }
    }

    var iconName: String {
        switch self {
        case .documents: return "doc.text.image"
        case .tools: return "wrench.and.screwdriver"
        case .profile: return "lock.shield"
        }
    }
}

/// Global observable application state shared across tabs and sheets.
@Observable
@MainActor
final class AppState {
    var selectedTab: AppTab = .documents
    var showSmartScanner: Bool = false
    var showSystemScanner: Bool = false
    var showPDFImporter: Bool = false
    var toastMessage: String?

    /// Vault lock state (resets on backgrounding).
    var isVaultUnlocked: Bool = false
    var showVaultScreen: Bool = false

    /// Active document opened from scanner or tools shortcut.
    var pendingDocumentToOpen: ScanDocument?

    /// User preferences persisted in UserDefaults.
    var preferredOCRLanguages: [String] {
        didSet { UserDefaults.standard.set(preferredOCRLanguages, forKey: "preferredOCRLanguages") }
    }
    var iCloudSyncEnabled: Bool {
        didSet { UserDefaults.standard.set(iCloudSyncEnabled, forKey: "iCloudSyncEnabled") }
    }
    var autoCaptureEnabled: Bool {
        didSet { UserDefaults.standard.set(autoCaptureEnabled, forKey: "autoCaptureEnabled") }
    }
    var defaultFilterPreset: ImageFilterPreset {
        didSet { UserDefaults.standard.set(defaultFilterPreset.rawValue, forKey: "defaultFilterPreset") }
    }

    init() {
        let savedLangs = UserDefaults.standard.stringArray(forKey: "preferredOCRLanguages")
        self.preferredOCRLanguages = savedLangs ?? ["vi-VN", "en-US"]
        self.iCloudSyncEnabled = UserDefaults.standard.bool(forKey: "iCloudSyncEnabled")
        if UserDefaults.standard.object(forKey: "autoCaptureEnabled") == nil {
            self.autoCaptureEnabled = true
        } else {
            self.autoCaptureEnabled = UserDefaults.standard.bool(forKey: "autoCaptureEnabled")
        }
        let presetRaw = UserDefaults.standard.string(forKey: "defaultFilterPreset") ?? ImageFilterPreset.magicColor.rawValue
        self.defaultFilterPreset = ImageFilterPreset(rawValue: presetRaw) ?? .magicColor
    }

    func showToast(_ message: String) {
        toastMessage = message
    }

    func lockVault() {
        isVaultUnlocked = false
    }
}
