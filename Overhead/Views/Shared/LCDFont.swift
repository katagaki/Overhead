import SwiftUI
import UIKit

// MARK: - LCD Fonts

/// Use the system Japanese gothic weights for the flat-panel displays.
/// The dot-matrix panels have their own raster fonts.
enum LCDFont {
    private static let systemWeights = Set(UIFont.fontNames(forFamilyName: "Hiragino Sans"))

    static func gothic(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        // Dense transfer lists and minute labels need open counters.
        return fixedGothic(size: size, weight: size <= 12 && weight == .bold ? .semibold : weight)
    }

    /// Keep a single stroke weight across different optical sizes on a route map.
    static func fixedGothic(size: CGFloat, weight: Font.Weight) -> Font {
        let face = gothicName(for: weight)
        if !systemWeights.contains(face) {
            let fallback = weight == .regular || weight == .light ? "BIZUDPGothic-Regular" : "BIZUDPGothic-Bold"
            return .custom(fallback, fixedSize: size)
        }
        return .custom(face, fixedSize: size)
    }

    private static func gothicName(for weight: Font.Weight) -> String {
        switch weight {
        case .black: return "HiraginoSans-W8"
        case .heavy: return "HiraginoSans-W7"
        case .bold: return "HiraginoSans-W6"
        case .semibold: return "HiraginoSans-W5"
        case .medium: return "HiraginoSans-W4"
        default: return "HiraginoSans-W3"
        }
    }

    /// Preserve the original lettering and metrics inside station and route badges.
    static func badge(size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .custom(weight == .regular ? "Helvetica" : "Helvetica-Bold", fixedSize: size)
    }

    static func latin(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    static func label(_ language: TrainLCDLanguage, size: CGFloat, weight: Font.Weight = .regular) -> Font {
        language.isLatin ? latin(size: size, weight: weight) : gothic(size: size, weight: weight)
    }
}
