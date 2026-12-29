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
    case rinkai71000
    case tsukubaExpress
    case tsukubaExpressFullWidth
    case tsukubaExpressClassic
    case keisei
    case keiseiWide
    case mrt
    case sydneyMetro
    case waratah
    case waratahClassic
    case mariyung
    case hcmt
    case hcmtMap
    case xtrapolis
    case xtrapolisMap
    case siemens
    case comeng

    static let storageKey = "journey.lcdStyle"

    /// Keep retired display preferences on the closest available layout.
    init(stored: String) {
        switch stored {
        case "tsukubaExpressWideMap": self = .tsukubaExpressFullWidth
        case "keiseiAE": self = .keiseiWide
        case "chuoSobu": self = .keihinTohoku
        default: self = TrainLCDStyle(rawValue: stored) ?? .joban
        }
    }

    var id: String { rawValue }

    var isAustralian: Bool { TrainLCDStyleCategory.australia.styles.contains(self) }

    /// PiP frame cadence: marquee styles run at power-friendly
    /// video rates; blinking-marker styles use the 2 Hz blink.
    var pipFrameInterval: TimeInterval {
        switch self {
        case .ledMatrix, .shinkansen, .tube, .waratahClassic: return 1.0 / 15.0
        case .joban, .jobanRenewed, .keihinTohoku, .keihinTohokuNumbered, .yamanote, .yamanoteClassic, .tokyoMetro, .rinkai, .rinkaiClassic, .rinkai71000, .tsukubaExpress, .tsukubaExpressFullWidth, .tsukubaExpressClassic, .keisei, .keiseiWide, .hankyu, .mrt: return 0.5
        default: return 1.0
        }
    }

    /// Only the marquee styles move on their walking screens.
    var walkPipFrameInterval: TimeInterval {
        switch self {
        case .ledMatrix, .shinkansen, .tube, .waratahClassic: return pipFrameInterval
        default: return 1.0
        }
    }

    /// The rest show their own fixed languages whatever the selection.
    var followsLanguageSelection: Bool {
        switch self {
        case .joban, .jobanRenewed, .keihinTohoku, .keihinTohokuNumbered, .yamanote, .yamanoteClassic, .tokyoMetro, .rinkai, .rinkaiClassic, .rinkai71000, .tsukubaExpress, .tsukubaExpressFullWidth, .tsukubaExpressClassic, .keisei, .keiseiWide, .hankyu, .mrt: return true
        case .ledMatrix, .shinkansen: return true
        case .kivotos, .tube, .find, .neon, .galaxy: return false
        case .sydneyMetro, .waratah, .waratahClassic, .mariyung, .hcmt, .hcmtMap, .xtrapolis, .xtrapolisMap, .siemens, .comeng: return false
        }
    }

    /// Keep the equipment name and route separate so cards can wrap between them.
    var displayName: (model: String, line: String?) {
        switch self {
        case .joban: return ("E233系2000番台", "常磐線")
        case .jobanRenewed: return ("E233系2000番台", "常磐線・更新型")
        case .keihinTohoku: return ("E233系1000番台", "京浜東北線・旧型")
        case .keihinTohokuNumbered: return ("E233系1000番台", "京浜東北線・駅番号付き")
        case .yamanote: return ("E235系", "山手線")
        case .yamanoteClassic: return ("E235系", "山手線・旧型曲線図")
        case .tokyoMetro: return ("16000系・1000系", "千代田線・銀座線")
        case .ledMatrix: return ("E233系3000番台", "東海道線・3色LED")
        case .shinkansen: return ("E5系", "東北新幹線")
        case .hankyu: return ("1000系", "阪急神戸線・宝塚線")
        case .tube: return ("S Stock", "ロンドン地下鉄")
        case .find: return ("R160", "NY地下鉄・FIND")
        case .rinkai: return ("70-000形", "りんかい線")
        case .rinkaiClassic: return ("70-000形", "りんかい線・駅番号なし")
        case .rinkai71000: return ("71-000形", "りんかい線")
        case .tsukubaExpress: return ("TX-3000系", "つくばエクスプレス")
        case .tsukubaExpressFullWidth: return ("TX-3000系", "つくばエクスプレス・全幅")
        case .tsukubaExpressClassic: return ("TX-2000系", "つくばエクスプレス")
        case .keisei: return ("3000形", "京成本線・15インチ")
        case .keiseiWide: return ("3000形", "京成本線・17インチ")
        case .mrt: return ("C151B・C151C", "シンガポールMRT")
        case .sydneyMetro: return ("Metropolis", "シドニーメトロ")
        case .waratah: return ("Waratah B", "シドニートレインズ")
        case .waratahClassic: return ("Waratah B", "シドニートレインズ・旧型")
        case .mariyung: return ("Mariyung D", "NSW・都市間列車")
        case .hcmt: return ("HCMT", "メルボルン・天井")
        case .hcmtMap: return ("HCMT", "メルボルン・路線図")
        case .xtrapolis: return ("X’Trapolis 2.0", "メルボルン・天井")
        case .xtrapolisMap: return ("X’Trapolis 2.0", "メルボルン・路線図")
        case .siemens: return ("Siemens Nexas", "メルボルン")
        case .comeng: return ("Alstom Comeng", "メルボルン")
        case .kivotos: return ("キヴォトス広域都市鉄道", nil)
        case .neon: return ("近未来メトロ", nil)
        case .galaxy: return ("銀河急行", nil)
        }
    }

    var label: String {
        let (model, line) = displayName
        return line.map { "\(model)（\($0)）" } ?? model
    }
}

/// Section grouping for the LCD style picker.
enum TrainLCDStyleCategory: String, CaseIterable, Identifiable {
    case standard
    case australia
    case strips
    case fictional

    var id: String { rawValue }

    /// Japanese section header, shown verbatim.
    var label: String {
        switch self {
        case .standard: return "標準"
        case .australia: return "オーストラリア"
        case .strips: return "ストリップ"
        case .fictional: return "架空"
        }
    }

    var styles: [TrainLCDStyle] {
        switch self {
        case .standard:
            return [.joban, .jobanRenewed, .yamanote, .yamanoteClassic, .keihinTohoku, .keihinTohokuNumbered, .tokyoMetro,
                    .rinkai, .rinkaiClassic, .rinkai71000, .tsukubaExpress, .tsukubaExpressFullWidth, .tsukubaExpressClassic, .keisei, .keiseiWide, .hankyu, .find, .mrt]
        case .australia:
            return [.sydneyMetro, .waratah, .waratahClassic, .mariyung, .hcmt, .hcmtMap,
                    .xtrapolis, .xtrapolisMap, .siemens, .comeng]
        case .strips: return [.ledMatrix, .shinkansen, .tube]
        case .fictional: return [.kivotos, .neon, .galaxy]
        }
    }
}
