import Foundation
import CoreGraphics

/// Interactive markup tools supported in the page annotation canvas.
enum AnnotationTool: String, CaseIterable, Identifiable, Sendable {
    case select
    case pen
    case highlighter
    case rectangle
    case ellipse
    case arrow
    case line
    case text
    case redactBlack
    case redactBlur

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .select: return "Move"
        case .pen: return "Pen"
        case .highlighter: return "Highlight"
        case .rectangle: return "Box"
        case .ellipse: return "Circle"
        case .arrow: return "Arrow"
        case .line: return "Line"
        case .text: return "Text"
        case .redactBlack: return "Redact"
        case .redactBlur: return "Blur"
        }
    }

    var iconName: String {
        switch self {
        case .select: return "hand.draw"
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .arrow: return "arrow.up.right"
        case .line: return "line.diagonal"
        case .text: return "textformat"
        case .redactBlack: return "rectangle.fill"
        case .redactBlur: return "drop.halffull"
        }
    }
}

/// Freehand stroke (pen or highlighter) stored in normalized page coords (0...1).
struct InkStroke: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var points: [CodablePoint]
    var colorHex: String
    /// Stroke width relative to page width (e.g. 0.006 for pen, 0.032 for highlighter).
    var relativeLineWidth: CGFloat
    var opacity: CGFloat
    var isHighlighter: Bool
}

/// Geometric shape annotation stored in normalized page coords (0...1).
struct ShapeAnnotation: Codable, Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case rectangle, ellipse, arrow, line
    }

    var id: UUID = UUID()
    var kind: Kind
    var start: CodablePoint
    var end: CodablePoint
    var colorHex: String
    var relativeLineWidth: CGFloat
    var filled: Bool = false
}

/// Floating text box annotation.
struct TextBoxAnnotation: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var text: String
    var center: CodablePoint
    var colorHex: String
    /// Font size relative to page width (e.g. 0.04).
    var relativeFontSize: CGFloat
    var backgroundHex: String?
}

/// Sensitive-data redaction box (either solid blackout or Gaussian/pixelate blur).
struct RedactionAnnotation: Codable, Identifiable, Equatable, Sendable {
    enum Style: String, Codable, Sendable {
        case solidBlack
        case blur
    }

    var id: UUID = UUID()
    var origin: CodablePoint
    var size: CodablePoint // width & height normalized
    var style: Style
}

/// Placed handwritten signature referencing a PNG saved in the Signatures directory.
struct SignaturePlacement: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var signatureID: UUID
    var imageFileName: String
    var center: CodablePoint
    /// Width relative to page width (0.05 ... 0.85).
    var relativeWidth: CGFloat
    /// Aspect ratio = height / width.
    var aspectRatio: CGFloat
    /// Rotation angle in degrees.
    var rotationDegrees: Double = 0
}

/// Custom text or image watermark configuration applied per page or document.
struct WatermarkConfig: Codable, Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case text
        case image
        var id: String { rawValue }
    }

    enum Placement: String, Codable, CaseIterable, Identifiable, Sendable {
        case tiled
        case center
        case bottomRight
        case topRight
        case bottomLeft

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .tiled: return "Tiled Grid"
            case .center: return "Center"
            case .bottomRight: return "Bottom Right"
            case .topRight: return "Top Right"
            case .bottomLeft: return "Bottom Left"
            }
        }
    }

    var isEnabled: Bool = false
    var kind: Kind = .text
    var text: String = "CONFIDENTIAL"
    var imageFileName: String?
    var placement: Placement = .tiled
    var opacity: Double = 0.22
    var rotationDegrees: Double = -30
    var relativeSize: Double = 0.065
    var colorHex: String = "#1F2937"

    static let disabled = WatermarkConfig()
}

/// Container holding all non-destructive annotations and signatures on a page.
struct PageAnnotations: Codable, Equatable, Sendable {
    var strokes: [InkStroke] = []
    var shapes: [ShapeAnnotation] = []
    var textBoxes: [TextBoxAnnotation] = []
    var redactions: [RedactionAnnotation] = []
    var signatures: [SignaturePlacement] = []

    static let empty = PageAnnotations()

    var isEmpty: Bool {
        strokes.isEmpty && shapes.isEmpty && textBoxes.isEmpty && redactions.isEmpty && signatures.isEmpty
    }

    var itemCount: Int {
        strokes.count + shapes.count + textBoxes.count + redactions.count + signatures.count
    }
}
