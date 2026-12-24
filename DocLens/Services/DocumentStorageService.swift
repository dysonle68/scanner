import UIKit
import Foundation

/// Manages local file persistence, encrypted vault storage, signature assets,
/// export temp files, and memory/disk thumbnail caching.
final class DocumentStorageService: @unchecked Sendable {
    static let shared = DocumentStorageService()

    private let fileManager = FileManager.default
    private let crypto = VaultCryptoService.shared
    private let thumbnailCache = NSCache<NSString, UIImage>()

    let rootDirectory: URL
    let originalsDirectory: URL
    let thumbnailsDirectory: URL
    let vaultDirectory: URL
    let signaturesDirectory: URL
    let exportsDirectory: URL

    private init() {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        rootDirectory = docs.appendingPathComponent("DocLensStorage", isDirectory: true)
        originalsDirectory = rootDirectory.appendingPathComponent("Originals", isDirectory: true)
        thumbnailsDirectory = rootDirectory.appendingPathComponent("Thumbnails", isDirectory: true)
        vaultDirectory = rootDirectory.appendingPathComponent("Vault", isDirectory: true)
        signaturesDirectory = rootDirectory.appendingPathComponent("Signatures", isDirectory: true)
        exportsDirectory = fileManager.temporaryDirectory.appendingPathComponent("DocLensExports", isDirectory: true)

        createDirectoriesIfNeeded()
        thumbnailCache.countLimit = 180
        thumbnailCache.totalCostLimit = 64 * 1024 * 1024 // ~64 MB
    }

    private func createDirectoriesIfNeeded() {
        let dirs = [rootDirectory, originalsDirectory, thumbnailsDirectory, vaultDirectory, signaturesDirectory, exportsDirectory]
        for dir in dirs where !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    // MARK: - Originals & Vaulted Images

    /// Saves a normalized JPEG original image and generates a fast cached thumbnail (unless vaulted).
    func saveOriginalImage(_ image: UIImage, vaulted: Bool = false, quality: CGFloat = 0.88) throws -> (originalFileName: String, thumbnailFileName: String?) {
        let normalized = image.normalizedOrientation()
        let baseName = UUID().uuidString
        guard let data = normalized.jpegData(compressionQuality: quality) else {
            throw NSError(domain: "DocLensStorage", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to encode image."])
        }

        if vaulted {
            let fileName = "\(baseName).enc"
            let url = vaultDirectory.appendingPathComponent(fileName)
            let encrypted = try crypto.encrypt(data)
            try encrypted.write(to: url, options: [.atomic, .completeFileProtection])
            return (fileName, nil)
        } else {
            let fileName = "\(baseName).jpg"
            let url = originalsDirectory.appendingPathComponent(fileName)
            try data.write(to: url, options: .atomic)

            let thumbName = "\(baseName)_thumb.jpg"
            let thumb = normalized.resized(maxLongEdge: 420)
            if let thumbData = thumb.jpegData(compressionQuality: 0.72) {
                try? thumbData.write(to: thumbnailsDirectory.appendingPathComponent(thumbName), options: .atomic)
                thumbnailCache.setObject(thumb, forKey: thumbName as NSString)
            }
            return (fileName, thumbName)
        }
    }

    func loadOriginalImage(fileName: String, vaulted: Bool) -> UIImage? {
        let url = (vaulted ? vaultDirectory : originalsDirectory).appendingPathComponent(fileName)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        if vaulted {
            guard let encrypted = try? Data(contentsOf: url),
                  let decrypted = try? crypto.decrypt(encrypted) else {
                return nil
            }
            return UIImage(data: decrypted)?.normalizedOrientation()
        } else {
            return UIImage(contentsOfFile: url.path)?.normalizedOrientation()
        }
    }

    func loadThumbnail(for page: ScanPage, isVaulted: Bool) -> UIImage? {
        let cacheKey = "\(page.id.uuidString)_\(isVaulted)" as NSString
        if let cached = thumbnailCache.object(forKey: cacheKey) {
            return cached
        }

        if isVaulted {
            let url = vaultDirectory.appendingPathComponent(page.originalFileName)
            guard let encrypted = try? Data(contentsOf: url),
                  let decrypted = try? crypto.decrypt(encrypted),
                  let downsampled = UIImage.downsampled(data: decrypted, maxPixelSize: 420) else {
                return nil
            }
            thumbnailCache.setObject(downsampled, forKey: cacheKey)
            return downsampled
        }

        if let thumbName = page.thumbnailFileName {
            let thumbURL = thumbnailsDirectory.appendingPathComponent(thumbName)
            if let thumb = UIImage.downsampled(at: thumbURL, maxPixelSize: 420) {
                thumbnailCache.setObject(thumb, forKey: cacheKey)
                return thumb
            }
        }

        let originalURL = originalsDirectory.appendingPathComponent(page.originalFileName)
        if let thumb = UIImage.downsampled(at: originalURL, maxPixelSize: 420) {
            thumbnailCache.setObject(thumb, forKey: cacheKey)
            return thumb
        }
        return nil
    }

    /// Updates the cached thumbnail after a crop, filter, rotation, or annotation edit.
    func updateThumbnail(for page: ScanPage, image: UIImage, isVaulted: Bool) {
        let cacheKey = "\(page.id.uuidString)_\(isVaulted)" as NSString
        let thumb = image.resized(maxLongEdge: 420)
        thumbnailCache.setObject(thumb, forKey: cacheKey)

        guard !isVaulted else { return }
        let thumbName = page.thumbnailFileName ?? "\(UUID().uuidString)_thumb.jpg"
        page.thumbnailFileName = thumbName
        if let data = thumb.jpegData(compressionQuality: 0.72) {
            try? data.write(to: thumbnailsDirectory.appendingPathComponent(thumbName), options: .atomic)
        }
    }

    func invalidateThumbnailCache(for page: ScanPage) {
        thumbnailCache.removeObject(forKey: "\(page.id.uuidString)_true" as NSString)
        thumbnailCache.removeObject(forKey: "\(page.id.uuidString)_false" as NSString)
    }

    /// Moves a page's backing file into or out of the AES-GCM encrypted vault.
    func migratePage(_ page: ScanPage, toVault: Bool) throws {
        if toVault {
            guard let image = loadOriginalImage(fileName: page.originalFileName, vaulted: false) else { return }
            let oldOriginal = page.originalFileName
            let oldThumb = page.thumbnailFileName
            let saved = try saveOriginalImage(image, vaulted: true)
            page.originalFileName = saved.originalFileName
            page.thumbnailFileName = nil
            deleteFile(named: oldOriginal, in: originalsDirectory)
            if let oldThumb { deleteFile(named: oldThumb, in: thumbnailsDirectory) }
            invalidateThumbnailCache(for: page)
        } else {
            guard let image = loadOriginalImage(fileName: page.originalFileName, vaulted: true) else { return }
            let oldEncrypted = page.originalFileName
            let saved = try saveOriginalImage(image, vaulted: false)
            page.originalFileName = saved.originalFileName
            page.thumbnailFileName = saved.thumbnailFileName
            deleteFile(named: oldEncrypted, in: vaultDirectory)
            invalidateThumbnailCache(for: page)
        }
    }

    /// Duplicates a page's image file so edits on the copy don't affect the original.
    func duplicatePageFile(for page: ScanPage, isVaulted: Bool) throws -> (originalFileName: String, thumbnailFileName: String?) {
        guard let image = loadOriginalImage(fileName: page.originalFileName, vaulted: isVaulted) else {
            throw NSError(domain: "DocLensStorage", code: 2, userInfo: [NSLocalizedDescriptionKey: "Source page image missing."])
        }
        return try saveOriginalImage(image, vaulted: isVaulted)
    }

    func deletePageFiles(_ page: ScanPage, isVaulted: Bool) {
        invalidateThumbnailCache(for: page)
        deleteFile(named: page.originalFileName, in: isVaulted ? vaultDirectory : originalsDirectory)
        if let thumb = page.thumbnailFileName {
            deleteFile(named: thumb, in: thumbnailsDirectory)
        }
    }

    // MARK: - Signatures & Watermark Images

    func saveSignatureImage(_ image: UIImage) throws -> (fileName: String, aspectRatio: Double) {
        let fileName = "sig_\(UUID().uuidString).png"
        let url = signaturesDirectory.appendingPathComponent(fileName)
        guard let data = image.pngData() else {
            throw NSError(domain: "DocLensStorage", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode signature PNG."])
        }
        try data.write(to: url, options: .atomic)
        let ratio = image.size.width > 0 ? Double(image.size.height / image.size.width) : 0.35
        return (fileName, ratio)
    }

    func loadSignatureImage(fileName: String) -> UIImage? {
        let url = signaturesDirectory.appendingPathComponent(fileName)
        return UIImage(contentsOfFile: url.path)
    }

    func deleteSignatureImage(fileName: String) {
        deleteFile(named: fileName, in: signaturesDirectory)
    }

    func saveWatermarkImage(_ image: UIImage) throws -> String {
        let resized = image.resized(maxLongEdge: 800)
        let fileName = "wm_\(UUID().uuidString).png"
        let url = signaturesDirectory.appendingPathComponent(fileName)
        guard let data = resized.pngData() else {
            throw NSError(domain: "DocLensStorage", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to encode watermark image."])
        }
        try data.write(to: url, options: .atomic)
        return fileName
    }

    // MARK: - Exports & Cache Management

    func makeExportURL(fileName: String) -> URL {
        createDirectoriesIfNeeded()
        return exportsDirectory.appendingPathComponent(fileName)
    }

    func clearThumbnailCache() {
        thumbnailCache.removeAllObjects()
        if let items = try? fileManager.contentsOfDirectory(at: thumbnailsDirectory, includingPropertiesForKeys: nil) {
            for item in items {
                try? fileManager.removeItem(at: item)
            }
        }
    }

    func clearExportTempFiles() {
        if let items = try? fileManager.contentsOfDirectory(at: exportsDirectory, includingPropertiesForKeys: nil) {
            for item in items {
                try? fileManager.removeItem(at: item)
            }
        }
    }

    func storageBreakdown() -> (originalsBytes: Int64, vaultBytes: Int64, cacheBytes: Int64) {
        (
            directorySize(originalsDirectory),
            directorySize(vaultDirectory),
            directorySize(thumbnailsDirectory) + directorySize(exportsDirectory)
        )
    }

    private func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    private func deleteFile(named name: String, in directory: URL) {
        let url = directory.appendingPathComponent(name)
        try? fileManager.removeItem(at: url)
    }
}
