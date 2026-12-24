import Foundation

/// Instant image filter presets tailored for document scanning.
enum ImageFilterPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case original
    case magicColor
    case blackAndWhite
    case grayscale
    case lighten

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .original: return "Original"
        case .magicColor: return "Magic Color"
        case .blackAndWhite: return "B&W"
        case .grayscale: return "Grayscale"
        case .lighten: return "Lighten"
        }
    }

    var iconName: String {
        switch self {
        case .original: return "photo"
        case .magicColor: return "sparkles"
        case .blackAndWhite: return "circle.lefthalf.filled"
        case .grayscale: return "circle.grid.2x1.left.filled"
        case .lighten: return "sun.max"
        }
    }

    /// Suggested default fine-tuning values for each preset.
    var defaultAdjustments: PageAdjustments {
        switch self {
        case .original:
            return PageAdjustments(preset: .original, brightness: 0, contrast: 1.0, sharpness: 0, shadowRemoval: 0)
        case .magicColor:
            return PageAdjustments(preset: .magicColor, brightness: 0.06, contrast: 1.28, sharpness: 0.65, shadowRemoval: 0.55)
        case .blackAndWhite:
            return PageAdjustments(preset: .blackAndWhite, brightness: 0.10, contrast: 1.55, sharpness: 0.50, shadowRemoval: 0.70)
        case .grayscale:
            return PageAdjustments(preset: .grayscale, brightness: 0.04, contrast: 1.18, sharpness: 0.35, shadowRemoval: 0.35)
        case .lighten:
            return PageAdjustments(preset: .lighten, brightness: 0.14, contrast: 1.10, sharpness: 0.30, shadowRemoval: 0.85)
        }
    }
}

/// Non-destructive per-page filter and fine-tuning parameters.
struct PageAdjustments: Codable, Equatable, Sendable {
    var preset: ImageFilterPreset
    /// Range: -0.5 ... +0.5 (default 0.0)
    var brightness: Double
    /// Range: 0.5 ... 2.0 (default 1.0)
    var contrast: Double
    /// Range: 0.0 ... 2.0 (default 0.0)
    var sharpness: Double
    /// Range: 0.0 ... 1.0 (default 0.0, lifts dark shadows across page)
    var shadowRemoval: Double

    static let `default` = PageAdjustments(
        preset: .original,
        brightness: 0,
        contrast: 1.0,
        sharpness: 0,
        shadowRemoval: 0
    )

    var isDefault: Bool {
        preset == .original &&
        abs(brightness) < 0.005 &&
        abs(contrast - 1.0) < 0.005 &&
        sharpness < 0.005 &&
        shadowRemoval < 0.005
    }
}
