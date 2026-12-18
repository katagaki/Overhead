import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - LCD Fonts

/// Use the system Japanese gothic weights for the flat-panel displays.
/// The dot-matrix panels have their own raster fonts.
enum LCDFont {
    #if canImport(UIKit)
    private static let systemWeights = Set(UIFont.fontNames(forFamilyName: "Hiragino Sans"))
    #endif

    static func gothic(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        // Dense transfer lists and minute labels need open counters.
        return fixedGothic(size: size, weight: size <= 12 && weight == .bold ? .semibold : weight)
    }

    /// Keep a single stroke weight across different optical sizes on a route map.
    static func fixedGothic(size: CGFloat, weight: Font.Weight) -> Font {
        let face = gothicName(for: weight)
        #if canImport(UIKit)
        if !systemWeights.contains(face) {
            let fallback = weight == .regular || weight == .light ? "BIZUDPGothic-Regular" : "BIZUDPGothic-Bold"
            return .custom(fallback, fixedSize: size)
        }
        #endif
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

// MARK: - Rotated English Station Name

/// English station name for the LCD stop progressions: rotated 90° clockwise
/// so it reads sideways, anchored to the band edge like the vertical kanji.
struct RotatedEnglishStationName: View {
    let name: String
    let fontSize: CGFloat
    let width: CGFloat
    let height: CGFloat
    var color: Color = .black
    /// `.trailing` ends the text at the band below (Joban family);
    /// `.leading` starts it at the band above (Metro).
    var textAnchor: Alignment = .trailing

    var body: some View {
        Text(name)
            .font(LCDFont.latin(size: fontSize, weight: .bold))
            .foregroundColor(color)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: height, alignment: textAnchor)
            .rotationEffect(.degrees(90))
            .frame(width: width, height: height)
    }
}

// MARK: - Angled English Station Name

/// English station name climbing to the right at a shallow angle, the way the
/// E235 strip sets romaji: the name starts at its column's band edge and runs
/// up across its neighbours.
struct AngledEnglishStationName: View {
    let name: String
    let fontSize: CGFloat
    let width: CGFloat
    let height: CGFloat
    var color: Color = .black
    /// Travel direction; the climb mirrors with it.
    var mirrored = false

    private static let degrees: CGFloat = 58

    var body: some View {
        // Longest run that still fits the slot's height once rotated.
        let run = (height - 3) / sin(Self.degrees * .pi / 180)
        Text(name)
            .font(LCDFont.latin(size: fontSize, weight: .medium))
            .foregroundColor(color)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: run, alignment: mirrored ? .trailing : .leading)
            .rotationEffect(
                .degrees(mirrored ? Self.degrees : -Self.degrees),
                anchor: mirrored ? .bottomTrailing : .bottomLeading
            )
            .frame(width: width, height: height,
                   alignment: mirrored ? .bottomTrailing : .bottomLeading)
            // The column's own edge is half a slot off from the code centered
            // under it; start the climb just left of that code instead.
            .offset(x: mirrored ? -startInset : startInset)
    }

    private var startInset: CGFloat {
        max(0, width / 2 - 4)
    }
}
