import SwiftUI

extension Color {
    /// Initializes a SwiftUI Color from a CSS-style hex string (`#RRGGBB` or `#RRGGBBAA`).
    init(hex: String) {
        let sanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var value: UInt64 = 0
        Scanner(string: sanitized).scanHexInt64(&value)

        let r, g, b, a: Double
        switch sanitized.count {
        case 8:
            r = Double((value >> 24) & 0xFF) / 255.0
            g = Double((value >> 16) & 0xFF) / 255.0
            b = Double((value >> 8) & 0xFF) / 255.0
            a = Double(value & 0xFF) / 255.0
        case 6:
            r = Double((value >> 16) & 0xFF) / 255.0
            g = Double((value >> 8) & 0xFF) / 255.0
            b = Double(value & 0xFF) / 255.0
            a = 1.0
        default:
            r = 0.05; g = 0.58; b = 0.53; a = 1.0
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    func toHex(includeAlpha: Bool = false) -> String {
        let uiColor = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        if includeAlpha {
            return String(format: "#%02X%02X%02X%02X",
                          Int(round(r * 255)),
                          Int(round(g * 255)),
                          Int(round(b * 255)),
                          Int(round(a * 255)))
        }
        return String(format: "#%02X%02X%02X",
                      Int(round(r * 255)),
                      Int(round(g * 255)),
                      Int(round(b * 255)))
    }
}

extension UIColor {
    convenience init(hex: String) {
        let sanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var value: UInt64 = 0
        Scanner(string: sanitized).scanHexInt64(&value)
        if sanitized.count == 8 {
            self.init(
                red: CGFloat((value >> 24) & 0xFF) / 255.0,
                green: CGFloat((value >> 16) & 0xFF) / 255.0,
                blue: CGFloat((value >> 8) & 0xFF) / 255.0,
                alpha: CGFloat(value & 0xFF) / 255.0
            )
        } else {
            self.init(
                red: CGFloat((value >> 16) & 0xFF) / 255.0,
                green: CGFloat((value >> 8) & 0xFF) / 255.0,
                blue: CGFloat(value & 0xFF) / 255.0,
                alpha: 1.0
            )
        }
    }
}

/// Centralized visual design tokens for DocLens.
enum DocLensTheme {
    static let primary = Color(hex: "#0D9488")      // Emerald teal accent
    static let primaryDark = Color(hex: "#0F766E")
    static let secondary = Color(hex: "#2563EB")    // Crisp cobalt
    static let warning = Color(hex: "#F59E0B")
    static let danger = Color(hex: "#EF4444")
    static let vaultAccent = Color(hex: "#4F46E5")  // Indigo for encrypted vault

    static let inkPalette: [String] = [
        "#111827", "#2563EB", "#DC2626", "#0D9488", "#7C3AED", "#D97706"
    ]

    static let highlighterPalette: [String] = [
        "#FACC15", "#4ADE80", "#38BDF8", "#F472B6", "#FB923C"
    ]

    static let folderPalette: [String] = [
        "#0D9488", "#2563EB", "#7C3AED", "#DB2777", "#EA580C", "#16A34A", "#4F46E5", "#64748B"
    ]
}
