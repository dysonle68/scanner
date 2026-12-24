import Foundation
import CoreGraphics

/// Export file formats supported by DocLens.
enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case pdf
    case jpeg
    case png
    case txt
    case docx

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .pdf: return "PDF"
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .txt: return "TXT"
        case .docx: return "DOCX"
        }
    }

    var subtitle: String {
        switch self {
        case .pdf: return "Multi-page document"
        case .jpeg: return "Compact image batch"
        case .png: return "Lossless image batch"
        case .txt: return "Plain OCR text"
        case .docx: return "Word document (OCR)"
        }
    }

    var fileExtension: String { rawValue }

    var iconName: String {
        switch self {
        case .pdf: return "doc.richtext"
        case .jpeg, .png: return "photo.on.rectangle.angled"
        case .txt: return "doc.plaintext"
        case .docx: return "doc.text"
        }
    }

    var isTextBased: Bool {
        self == .txt || self == .docx
    }
}

/// PDF page sizing presets (points at 72 DPI).
enum PDFPageSize: String, CaseIterable, Identifiable, Sendable {
    case a4
    case letter
    case legal
    case fitToImage

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .a4: return "A4"
        case .letter: return "US Letter"
        case .legal: return "Legal"
        case .fitToImage: return "Fit Image"
        }
    }

    var pointSize: CGSize? {
        switch self {
        case .a4: return CGSize(width: 595.28, height: 841.89)
        case .letter: return CGSize(width: 612, height: 792)
        case .legal: return CGSize(width: 612, height: 1008)
        case .fitToImage: return nil
        }
    }
}

/// Output compression presets controlling JPEG quality and max pixel dimension.
enum PDFCompression: String, CaseIterable, Identifiable, Sendable {
    case original
    case balanced
    case compact

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .original: return "High"
        case .balanced: return "Balanced"
        case .compact: return "Small"
        }
    }

    var jpegQuality: CGFloat {
        switch self {
        case .original: return 0.92
        case .balanced: return 0.72
        case .compact: return 0.45
        }
    }

    var maxLongEdgePixels: CGFloat {
        switch self {
        case .original: return 3200
        case .balanced: return 2200
        case .compact: return 1400
        }
    }
}

/// Bundled OCR language options for Apple Vision text recognition.
struct OCRLanguageOption: Identifiable, Hashable, Sendable {
    let code: String
    let displayName: String
    let flag: String

    var id: String { code }

    static let presets: [OCRLanguageOption] = [
        OCRLanguageOption(code: "vi-VN", displayName: "Vietnamese", flag: "🇻🇳"),
        OCRLanguageOption(code: "en-US", displayName: "English", flag: "🇺🇸"),
        OCRLanguageOption(code: "ja-JP", displayName: "Japanese", flag: "🇯🇵"),
        OCRLanguageOption(code: "zh-Hans", displayName: "Chinese (Simplified)", flag: "🇨🇳"),
        OCRLanguageOption(code: "ko-KR", displayName: "Korean", flag: "🇰🇷"),
        OCRLanguageOption(code: "fr-FR", displayName: "French", flag: "🇫🇷"),
        OCRLanguageOption(code: "de-DE", displayName: "German", flag: "🇩🇪"),
        OCRLanguageOption(code: "es-ES", displayName: "Spanish", flag: "🇪🇸")
    ]
}

/// Options selected in ExportSheet.
struct ExportOptions: Equatable, Sendable {
    var format: ExportFormat = .pdf
    var pageSize: PDFPageSize = .a4
    var compression: PDFCompression = .balanced
    var includeMargins: Bool = true
    var includePageNumbers: Bool = false
    var includeWatermark: Bool = true
    var includeAnnotations: Bool = true
}
