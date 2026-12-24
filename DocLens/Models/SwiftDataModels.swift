import Foundation
import SwiftData

/// Folder used to organize scanned documents.
@Model
final class Folder {
    @Attribute(.unique) var id: UUID
    var name: String
    var colorHex: String
    var iconName: String
    var createdAt: Date

    @Relationship(deleteRule: .nullify, inverse: \ScanDocument.folder)
    var documents: [ScanDocument] = []

    init(
        id: UUID = UUID(),
        name: String,
        colorHex: String = "#0D9488",
        iconName: String = "folder.fill",
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.iconName = iconName
        self.createdAt = createdAt
    }
}

/// Color-coded tag attachable to multiple documents.
@Model
final class Tag {
    @Attribute(.unique) var id: UUID
    var name: String
    var colorHex: String

    @Relationship(inverse: \ScanDocument.tags)
    var documents: [ScanDocument] = []

    init(id: UUID = UUID(), name: String, colorHex: String = "#2563EB") {
        self.id = id
        self.name = name
        self.colorHex = colorHex
    }
}

/// Saved handwritten signature image stored in the Signatures directory.
@Model
final class SavedSignature {
    @Attribute(.unique) var id: UUID
    var title: String
    var imageFileName: String
    var aspectRatio: Double
    var createdAt: Date

    init(
        id: UUID = UUID(),
        title: String = "Signature",
        imageFileName: String,
        aspectRatio: Double = 0.35,
        createdAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.imageFileName = imageFileName
        self.aspectRatio = aspectRatio
        self.createdAt = createdAt
    }
}

/// Top-level scanned document containing one or more ordered pages.
@Model
final class ScanDocument {
    @Attribute(.unique) var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var lastOpenedAt: Date?
    var isFavorite: Bool
    var isVaulted: Bool
    var aggregatedOCRText: String
    var watermarkData: Data?

    var folder: Folder?

    @Relationship(deleteRule: .nullify)
    var tags: [Tag] = []

    @Relationship(deleteRule: .cascade, inverse: \ScanPage.document)
    var pages: [ScanPage] = []

    init(
        id: UUID = UUID(),
        title: String,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        lastOpenedAt: Date? = nil,
        isFavorite: Bool = false,
        isVaulted: Bool = false,
        aggregatedOCRText: String = "",
        watermarkData: Data? = nil,
        folder: Folder? = nil
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastOpenedAt = lastOpenedAt
        self.isFavorite = isFavorite
        self.isVaulted = isVaulted
        self.aggregatedOCRText = aggregatedOCRText
        self.watermarkData = watermarkData
        self.folder = folder
    }

    var sortedPages: [ScanPage] {
        pages.sorted { $0.pageIndex < $1.pageIndex }
    }

    var watermark: WatermarkConfig {
        get {
            guard let data = watermarkData,
                  let decoded = try? JSONDecoder().decode(WatermarkConfig.self, from: data) else {
                return .disabled
            }
            return decoded
        }
        set {
            watermarkData = try? JSONEncoder().encode(newValue)
            updatedAt = .now
        }
    }

    /// Recomputes searchable aggregated OCR text from all ordered pages.
    func refreshAggregatedOCRText() {
        aggregatedOCRText = sortedPages
            .map { $0.ocrText.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        updatedAt = .now
    }

    /// Re-indexes pageIndex sequentially (0, 1, 2...).
    func reindexPages() {
        for (idx, page) in sortedPages.enumerated() {
            page.pageIndex = idx
        }
        updatedAt = .now
    }
}

/// Individual scanned page belonging to a ScanDocument.
/// Non-destructive: keeps the original image file alongside crop quad, rotation, filter adjustments, and annotations.
@Model
final class ScanPage {
    @Attribute(.unique) var id: UUID
    var pageIndex: Int
    /// File name inside `Originals/` (or `Vault/` when parent document is vaulted).
    var originalFileName: String
    /// Optional cached thumbnail file name inside `Thumbnails/` (nil when vaulted).
    var thumbnailFileName: String?
    /// Rotation applied in degrees (0, 90, 180, 270).
    var rotationDegrees: Int
    var cropQuadData: Data
    var adjustmentsData: Data
    var annotationsData: Data
    var ocrText: String
    var ocrLanguageCode: String
    var createdAt: Date

    var document: ScanDocument?

    init(
        id: UUID = UUID(),
        pageIndex: Int,
        originalFileName: String,
        thumbnailFileName: String? = nil,
        rotationDegrees: Int = 0,
        cropQuad: QuadPoints = .full,
        adjustments: PageAdjustments = .default,
        annotations: PageAnnotations = .empty,
        ocrText: String = "",
        ocrLanguageCode: String = "vi-VN,en-US",
        createdAt: Date = .now
    ) {
        self.id = id
        self.pageIndex = pageIndex
        self.originalFileName = originalFileName
        self.thumbnailFileName = thumbnailFileName
        self.rotationDegrees = rotationDegrees
        self.cropQuadData = (try? JSONEncoder().encode(cropQuad)) ?? Data()
        self.adjustmentsData = (try? JSONEncoder().encode(adjustments)) ?? Data()
        self.annotationsData = (try? JSONEncoder().encode(annotations)) ?? Data()
        self.ocrText = ocrText
        self.ocrLanguageCode = ocrLanguageCode
        self.createdAt = createdAt
    }

    var cropQuad: QuadPoints {
        get {
            (try? JSONDecoder().decode(QuadPoints.self, from: cropQuadData)) ?? .full
        }
        set {
            cropQuadData = (try? JSONEncoder().encode(newValue)) ?? Data()
        }
    }

    var adjustments: PageAdjustments {
        get {
            (try? JSONDecoder().decode(PageAdjustments.self, from: adjustmentsData)) ?? .default
        }
        set {
            adjustmentsData = (try? JSONEncoder().encode(newValue)) ?? Data()
        }
    }

    var annotations: PageAnnotations {
        get {
            (try? JSONDecoder().decode(PageAnnotations.self, from: annotationsData)) ?? .empty
        }
        set {
            annotationsData = (try? JSONEncoder().encode(newValue)) ?? Data()
        }
    }
}
