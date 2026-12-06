import SwiftUI

/// Which in-car LCD simulation tops the journey sheet.
enum TrainLCDStyle: String, CaseIterable, Identifiable {
    case joban
    case keihinTohoku
    case yamanote
    case tokyoMetro
    case ledMatrix
    case kivotos
    case shinkansen
    case hankyu
    case tube
    case find
    case neon
    case galaxy
    case rinkai
    case tsukubaExpress
    case keisei
    case mrt

    static let storageKey = "journey.lcdStyle"

    /// Stored preference, mapping the pre-rename "chuoSobu" value.
    init(stored: String) {
        self = TrainLCDStyle(rawValue: stored)
            ?? (stored == "chuoSobu" ? .keihinTohoku : .joban)
    }

    var id: String { rawValue }

    /// PiP frame cadence: marquee/starfield styles run at power-friendly
    /// video rates; blinking-marker styles use the 2 Hz blink.
    var pipFrameInterval: TimeInterval {
        switch self {
        case .ledMatrix, .shinkansen, .tube, .neon: return 1.0 / 15.0
        case .galaxy: return 1.0 / 6.0
        case .joban, .keihinTohoku, .yamanote, .tokyoMetro, .rinkai, .tsukubaExpress, .keisei, .hankyu, .mrt: return 0.5
        default: return 1.0
        }
    }

    /// The rest show their own fixed languages whatever the selection.
    var followsLanguageSelection: Bool {
        switch self {
        case .joban, .keihinTohoku, .yamanote, .tokyoMetro, .rinkai, .tsukubaExpress, .keisei, .mrt: return true
        case .ledMatrix, .kivotos, .shinkansen, .hankyu, .tube, .find, .neon, .galaxy: return false
        }
    }

    /// Japanese aesthetic label, shown verbatim.
    var label: String {
        switch self {
        case .joban: return "常磐線"
        case .keihinTohoku: return "京浜東北線"
        case .yamanote: return "山手線"
        case .tokyoMetro: return "メトロ"
        case .ledMatrix: return "3色LED"
        case .kivotos: return "キヴォトス広域都市鉄道"
        case .shinkansen: return "新幹線テロップ"
        case .hankyu: return "阪急"
        case .tube: return "ロンドン地下鉄"
        case .find: return "NY地下鉄FIND"
        case .neon: return "近未来メトロ"
        case .galaxy: return "銀河急行"
        case .rinkai: return "りんかい線"
        case .tsukubaExpress: return "つくばエクスプレス"
        case .keisei: return "京成"
        case .mrt: return "シンガポールMRT"
        }
    }
}

/// Section grouping for the LCD style picker.
enum TrainLCDStyleCategory: String, CaseIterable, Identifiable {
    case standard
    case strips
    case fictional

    var id: String { rawValue }

    /// Japanese section header, shown verbatim.
    var label: String {
        switch self {
        case .standard: return "標準"
        case .strips: return "ストリップ"
        case .fictional: return "架空"
        }
    }

    var styles: [TrainLCDStyle] {
        switch self {
        case .standard:
            return [.joban, .yamanote, .keihinTohoku, .tokyoMetro,
                    .rinkai, .tsukubaExpress, .keisei, .hankyu, .find, .mrt]
        case .strips: return [.ledMatrix, .shinkansen, .tube]
        case .fictional: return [.kivotos, .neon, .galaxy]
        }
    }
}
