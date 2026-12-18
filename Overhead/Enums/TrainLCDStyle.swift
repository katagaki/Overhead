import SwiftUI

/// Which in-car LCD simulation tops the journey sheet.
enum TrainLCDStyle: String, CaseIterable, Identifiable {
    case joban
    case jobanRenewed
    case keihinTohoku
    case keihinTohokuNumbered
    case yamanote
    case yamanoteClassic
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
    case rinkaiClassic
    case tsukubaExpress
    case tsukubaExpressFullWidth
    case tsukubaExpressClassic
    case keisei
    case keiseiWide
    case mrt

    static let storageKey = "journey.lcdStyle"

    /// Keep retired display preferences on the closest available layout.
    init(stored: String) {
        switch stored {
        case "keiseiAE": self = .keiseiWide
        case "chuoSobu": self = .keihinTohoku
        default: self = TrainLCDStyle(rawValue: stored) ?? .joban
        }
    }

    var id: String { rawValue }

    /// PiP frame cadence: marquee styles run at power-friendly
    /// video rates; blinking-marker styles use the 2 Hz blink.
    var pipFrameInterval: TimeInterval {
        switch self {
        case .ledMatrix, .shinkansen, .tube: return 1.0 / 15.0
        case .joban, .jobanRenewed, .keihinTohoku, .keihinTohokuNumbered, .yamanote, .yamanoteClassic, .tokyoMetro, .rinkai, .rinkaiClassic, .tsukubaExpress, .tsukubaExpressFullWidth, .tsukubaExpressClassic, .keisei, .keiseiWide, .hankyu, .mrt: return 0.5
        default: return 1.0
        }
    }

    /// The rest show their own fixed languages whatever the selection.
    var followsLanguageSelection: Bool {
        switch self {
        case .joban, .jobanRenewed, .keihinTohoku, .keihinTohokuNumbered, .yamanote, .yamanoteClassic, .tokyoMetro, .rinkai, .rinkaiClassic, .tsukubaExpress, .tsukubaExpressFullWidth, .tsukubaExpressClassic, .keisei, .keiseiWide, .hankyu, .mrt: return true
        case .ledMatrix, .shinkansen: return true
        case .kivotos, .tube, .find, .neon, .galaxy: return false
        }
    }

    /// Japanese aesthetic label, shown verbatim.
    var label: String {
        switch self {
        case .joban: return "常磐線"
        case .jobanRenewed: return "常磐線（更新型）"
        case .keihinTohoku: return "京浜東北線（旧型）"
        case .keihinTohokuNumbered: return "京浜東北線（駅番号付き）"
        case .yamanote: return "山手線"
        case .yamanoteClassic: return "山手線（旧型曲線図）"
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
        case .rinkaiClassic: return "りんかい線（駅番号なし）"
        case .tsukubaExpress: return "つくばエクスプレス"
        case .tsukubaExpressFullWidth: return "つくばエクスプレス（全幅）"
        case .tsukubaExpressClassic: return "つくばエクスプレス（旧型）"
        case .keisei: return "京成（15インチ）"
        case .keiseiWide: return "京成（17インチ）"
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
            return [.joban, .jobanRenewed, .yamanote, .yamanoteClassic, .keihinTohoku, .keihinTohokuNumbered, .tokyoMetro,
                    .rinkai, .rinkaiClassic, .tsukubaExpress, .tsukubaExpressFullWidth, .tsukubaExpressClassic, .keisei, .keiseiWide, .hankyu, .find, .mrt]
        case .strips: return [.ledMatrix, .shinkansen, .tube]
        case .fictional: return [.kivotos, .neon, .galaxy]
        }
    }
}
