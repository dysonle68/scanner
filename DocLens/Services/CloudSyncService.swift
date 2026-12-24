import Foundation

/// Optional iCloud Drive ubiquitous container integration.
///
/// Controlled at compile time by the `ENABLE_ICLOUD` Swift active compilation condition:
/// - **Default / AltStore / Free Apple ID (`ENABLE_ICLOUD` NOT set):**
///   All ubiquitous-container lookups are compiled out, zero paid-only entitlements are required,
///   and the app operates 100% locally on-device.
/// - **Paid Apple Developer / TestFlight (`ENABLE_ICLOUD` set):**
///   Enables one-tap iCloud Drive backup using `DocLens/DocLens-iCloud.entitlements`.
final class CloudSyncService: @unchecked Sendable {
    static let shared = CloudSyncService()

    #if ENABLE_ICLOUD
    static let isBuildFlagEnabled = true
    #else
    static let isBuildFlagEnabled = false
    #endif

    private init() {}

    var isICloudAvailable: Bool {
        #if ENABLE_ICLOUD
        return FileManager.default.ubiquityIdentityToken != nil
        #else
        return false
        #endif
    }

    var containerURL: URL? {
        #if ENABLE_ICLOUD
        return FileManager.default.url(forUbiquityContainerIdentifier: nil)?
            .appendingPathComponent("Documents", isDirectory: true)
        #else
        return nil
        #endif
    }

    /// Copies exported PDFs or document backups into the user's iCloud Drive container
    /// when built with `ENABLE_ICLOUD`.
    func backupFileToICloud(at localURL: URL, fileName: String? = nil) throws -> URL {
        #if ENABLE_ICLOUD
        guard let destinationRoot = containerURL else {
            throw NSError(
                domain: "DocLensCloud",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "iCloud Drive container is not configured. Enable iCloud Documents in Signing & Capabilities."]
            )
        }
        let fm = FileManager.default
        if !fm.fileExists(atPath: destinationRoot.path) {
            try fm.createDirectory(at: destinationRoot, withIntermediateDirectories: true)
        }
        let destination = destinationRoot.appendingPathComponent(fileName ?? localURL.lastPathComponent)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.copyItem(at: localURL, to: destination)
        return destination
        #else
        throw NSError(
            domain: "DocLensCloud",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "This build was compiled without iCloud sync (ENABLE_ICLOUD is off) for local-only / AltStore compatibility."]
        )
        #endif
    }
}
