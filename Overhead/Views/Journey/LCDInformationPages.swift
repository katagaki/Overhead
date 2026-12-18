import SwiftUI
import Backbone

extension TrainPositionState {
    var lcdServiceStatus: LocalizedText? {
        if status == .suspended { return LocalizedText(ja: "運転見合わせ", en: "No operation") }
        guard status == .delayed, delayMinutes > 0 else { return nil }
        return LocalizedText(ja: "遅延 \(delayMinutes)分", en: "Delay \(delayMinutes) min")
    }
}

enum LCDInformationPage: Equatable {
    case local, overview, transfers, notice, disruption(Int)
}

extension LCDTimelineContext {
    /// Give every selected language a turn before switching the layout.
    func informationPage(overview: Bool, transfers: Bool = false, notice: Bool = false, disruptionPages: Int = 0) -> LCDInformationPage {
        var pages: [LCDInformationPage] = [.local]
        if overview { pages.append(.overview) }
        if transfers { pages.append(.transfers) }
        if disruptionPages > 0 {
            // A status update takes the notice slot. Leave both maps in rotation.
            let cycle = informationStep / (pages.count + 1)
            pages.append(.disruption((cycle % disruptionPages + disruptionPages) % disruptionPages))
        } else if notice { pages.append(.notice) }
        guard pages.count > 1 else { return .local }
        let index = informationStep
        return pages[(index % pages.count + pages.count) % pages.count]
    }

    var informationPageDuration: TimeInterval {
        let duration = reduceMotion ? LCDLanguageRotation.reducedMotionFlipSeconds : LCDLanguageRotation.flipSeconds
        let languages = LCDLanguageRotation.selected().count
        return duration * Double(languages)
    }

    private var informationStep: Int {
        Int(floor(date.timeIntervalSinceReferenceDate / informationPageDuration))
    }
}

extension Journey {
    /// A composite itinerary's final destination may be on a different train.
    /// At a change, show the ride up to the interchange without claiming that
    /// the train itself terminates there.
    func lcdNextChange(_ state: TrainPositionState) -> Station? {
        guard !transferStationIds.isEmpty else { return nil }
        let start = state.currentStationIndex.map { $0 + 1 } ?? state.segmentTo
        return journeyStations.dropFirst(max(0, start)).first { transferStationIds.contains($0.id) }
    }

    /// Both a transfer and a through train can have a composite line ID.
    /// Advertise only the next line served by the current train.
    func lcdOnwardLine(_ state: TrainPositionState) -> TrainLine? {
        guard !line.isCustom, line.id.contains("+") else { return nil }
        let path = journeyStations
        let index = state.currentStationIndex ?? state.segmentTo
        guard path.indices.contains(index) else { return nil }
        let date = serviceDay.midday
        let changes = Set(transferStationIds)
        let timetable = upcomingTimetable(from: state)
        guard let call = timetable.first else { return nil }
        // The combined timetable retains the arriving operator's station ID
        // at each junction. Look ahead only as far as the next train change.
        guard let active = StaticTrainData.line(containingStationId: call.stationId, on: date)?.id,
              !changes.contains(call.stationId) else { return nil }
        for entry in timetable.dropFirst() {
            if changes.contains(entry.stationId) { break }
            guard let candidate = StaticTrainData.line(containingStationId: entry.stationId, on: date),
                  candidate.id != active else { continue }
            return candidate.trainLine
        }
        return nil
    }

    /// Only advertised interchange pairs belong here. Nearby stations in
    /// the walking graph are not necessarily train transfers.
    // Only the Yurakucho Line is advertised at Hibiya. Other operators
    // serving Yurakucho are not part of this cross-station interchange.
    private static let hibiya = ["Station:TokyoMetro.Chiyoda.Hibiya", "Station:TokyoMetro.Hibiya.Hibiya"]
    private static let yurakucho = "Station:TokyoMetro.Yurakucho.Yurakucho"

    // One representative per differently named station group. Ueno-hirokoji
    // connects to two such groups. See tokyometro.jp/station/line_ginza/.
    private static let shinOchanomizu = "Station:TokyoMetro.Chiyoda.ShinOchanomizu"
    // TX03 is a separate station. The other three Asakusa stops form
    // one advertised interchange, even though routing groups all four.
    private static let txAsakusa = "Station:MIR.TsukubaExpress.Asakusa"
    private static let asakusaInterchange: Set<String> = [
        "Station:TokyoMetro.Ginza.Asakusa", "Station:Toei.Asakusa.Asakusa", "Station:Tobu.TobuSkytree.Asakusa"
    ]

    private static let higashiNihombashi = "Station:Toei.Asakusa.HigashiNihombashi"
    private static let bakuroYokoyama = "Station:Toei.Shinjuku.BakuroYokoyama"
    private static let bakurocho = "Station:JR-East.YokosukaSobu.Bakurocho"
    private static let tamachi = "Station:JR-East.Yamanote.Tamachi"
    private static let mita = "Station:Toei.Asakusa.Mita"
    private static let hamamatsucho = "Station:JR-East.Yamanote.Hamamatsucho"
    private static let monorailHamamatsucho = "Station:TokyoMonorail.HanedaAirport.MO01"
    private static let daimon = "Station:Toei.Asakusa.Daimon"
    private static let suitengumae = "Station:TokyoMetro.Hanzomon.Suitengumae"
    private static let ningyocho = "Station:TokyoMetro.Hibiya.Ningyocho"
    // The return direction can advertise just one line at a shared station.
    // JR names Oedo at Daimon and shows no Mita transfer at Tamachi
    // (Hitachi Review, 2021, Fig. 5). Metro names only H14 at Z10.
    private static let oedoDaimon = "Station:Toei.Oedo.Daimon"
    private static let singleLineInterchanges = [
        hamamatsucho: oedoDaimon,
        "Station:JR-East.KeihinTohoku.Hamamatsucho": oedoDaimon,
        suitengumae: ningyocho
    ]
    // The two JR lines share platforms but use separate station IDs.
    // These connections are signed under different names on the subway.
    private static let okachimachiLinks = [
        "Station:TokyoMetro.Ginza.UenoHirokoji",
        "Station:TokyoMetro.Hibiya.NakaOkachimachi",
        "Station:Toei.Oedo.UenoOkachimachi"
    ]
    private static let lcdInterchanges = [
        "Station:JR-East.Gono.Goshogawara": ["Station:Tsugaru.TsugaruRailway.TsugaruGoshogawara"],
        "Station:Tsugaru.TsugaruRailway.TsugaruGoshogawara": ["Station:JR-East.Gono.Goshogawara"],
        "Station:JR-East.Ou.Takanosu": ["Station:AkitaNairiku.AkitaNairiku.Takanosu"],
        "Station:AkitaNairiku.AkitaNairiku.Takanosu": ["Station:JR-East.Ou.Takanosu"],
        "Station:JR-East.Ou.OwaniOnsen": ["Station:Konan.KonanOwani.Owani"],
        "Station:Konan.KonanOwani.Owani": ["Station:JR-East.Ou.OwaniOnsen"],
        "Station:JR-East.Yamanote.Okachimachi": okachimachiLinks,
        "Station:JR-East.KeihinTohoku.Okachimachi": okachimachiLinks,
        "Station:JR-East.Yamanote.TakanawaGateway": ["Station:Toei.Asakusa.Sengakuji"],
        "Station:JR-East.KeihinTohoku.TakanawaGateway": ["Station:Toei.Asakusa.Sengakuji"],
        "Station:JR-East.Yamanote.Yurakucho": hibiya,
        "Station:JR-East.KeihinTohoku.Yurakucho": hibiya,
        mita: [tamachi],
        "Station:Toei.Mita.Mita": [tamachi],
        daimon: [hamamatsucho, monorailHamamatsucho],
        oedoDaimon: [hamamatsucho, monorailHamamatsucho],
        hamamatsucho: [monorailHamamatsucho],
        "Station:JR-East.KeihinTohoku.Hamamatsucho": [monorailHamamatsucho],
        monorailHamamatsucho: [hamamatsucho, daimon],
        "Station:Toei.Asakusa.Ningyocho": [suitengumae],
        ningyocho: [suitengumae],
        higashiNihombashi: [bakuroYokoyama, bakurocho],
        bakuroYokoyama: [higashiNihombashi, bakurocho],
        bakurocho: [higashiNihombashi, bakuroYokoyama],
        // Toei lists the JR interchange at Takanawa Gateway for Sengakuji.
        "Station:Toei.Asakusa.Sengakuji": ["Station:JR-East.Yamanote.TakanawaGateway"],
        "Station:Keikyu.Main.Sengakuji": ["Station:JR-East.Yamanote.TakanawaGateway"],
        shinOchanomizu: ["Station:TokyoMetro.Marunouchi.Awajicho", "Station:Toei.Shinjuku.Ogawamachi"],
        "Station:TokyoMetro.Chiyoda.Machiya": ["Station:Toei.Arakawa.MachiyaEkimae"],
        "Station:TokyoMetro.Ginza.AkasakaMitsuke": ["Station:TokyoMetro.Yurakucho.Nagatacho"],
        "Station:TokyoMetro.Ginza.Toranomon": ["Station:TokyoMetro.Hibiya.ToranomonHills"],
        "Station:TokyoMetro.Ginza.Mitsukoshimae": ["Station:JR-East.YokosukaSobu.ShinNihombashi"],
        "Station:TokyoMetro.Ginza.UenoHirokoji": ["Station:TokyoMetro.Hibiya.NakaOkachimachi", "Station:Toei.Oedo.UenoOkachimachi"],
        "Station:TokyoMetro.Ginza.Ueno": ["Station:Keisei.Main.KeiseiUeno"],
        "Station:TokyoMetro.Ginza.Ginza": ["Station:TokyoMetro.Yurakucho.GinzaItchome"],
        "Station:TokyoMetro.Hibiya.Ginza": ["Station:TokyoMetro.Yurakucho.GinzaItchome"],
        "Station:TokyoMetro.Marunouchi.Ginza": ["Station:TokyoMetro.Yurakucho.GinzaItchome"],
        "Station:TokyoMetro.Yurakucho.GinzaItchome": ["Station:TokyoMetro.Ginza.Ginza"],
        "Station:Keisei.Matsudo.KS66": ["Station:JR-East.ChuoSobuLocal.Tsudanuma"],
        "Station:Keisei.Matsudo.KS84": ["Station:JR-East.Musashino.ShinYahashira"],
        "Station:JR-East.JobanLocal.Kanamachi": ["Station:Keisei.Kanamachi.KeiseiKanamachi"],
        "Station:Keisei.Kanamachi.KeiseiKanamachi": ["Station:JR-East.JobanLocal.Kanamachi"],
        "Station:Keisei.Chiba.KeiseiMakuharihongo": ["Station:JR-East.ChuoSobuLocal.MakuhariHongo"],
        "Station:Keisei.Chiba.KeiseiChiba": ["Station:JR-East.ChuoSobuLocal.Chiba"],
        "Station:Keisei.Main.KeiseiFunabashi": ["Station:JR-East.ChuoSobuLocal.Funabashi"],
        "Station:Keisei.Main.KeiseiYawata": ["Station:Toei.Shinjuku.Motoyawata"],
        "Station:Keisei.Main.KeiseiNishifuna": ["Station:TokyoMetro.Tozai.NishiFunabashi"],
        "Station:JR-East.Yamanote.Ueno": ["Station:Keisei.Main.KeiseiUeno"],
        "Station:Keisei.Main.KeiseiUeno": ["Station:JR-East.Yamanote.Ueno"],
        "Station:Keisei.Main.Machiya": ["Station:Toei.Arakawa.MachiyaEkimae"],
        "Station:Keisei.Main.KeiseiSekiya": ["Station:Tobu.TobuSkytree.Ushida"],
        "Station:Keisei.Main.Katsutadai": ["Station:ToyoRapid.ToyoRapid.TR09"],
        "Station:Keisei.Main.KeiseiNarita": ["Station:JR-East.Narita.Narita"],
        "Station:Keisei.HigashiNarita.KeiseiNarita": ["Station:JR-East.Narita.Narita"],
        "Station:JR-East.Yamanote.Harajuku": ["Station:TokyoMetro.Chiyoda.MeijiJingumae"],
        "Station:TokyoMetro.Chiyoda.KokkaiGijidomae": ["Station:TokyoMetro.Ginza.TameikeSanno"],
        "Station:TokyoMetro.Marunouchi.KokkaiGijidomae": ["Station:TokyoMetro.Ginza.TameikeSanno"],
        "Station:TokyoMetro.Ginza.TameikeSanno": ["Station:TokyoMetro.Chiyoda.KokkaiGijidomae"],
        "Station:TokyoMetro.Namboku.TameikeSanno": ["Station:TokyoMetro.Chiyoda.KokkaiGijidomae"],
        "Station:TokyoMetro.Chiyoda.MeijiJingumae": ["Station:JR-East.Yamanote.Harajuku"],
        "Station:TokyoMetro.Fukutoshin.MeijiJingumae": ["Station:JR-East.Yamanote.Harajuku"]
    ]

    /// The monorail name already identifies Hamamatsucho. Only the
    /// Oedo connection there needs a separate station caption (Daimon).
    static func lcdWalkingStationIDs(from stationID: String) -> Set<String> {
        var ids = Set<String>()
        if let interchange = singleLineInterchanges[stationID] { ids.insert(interchange) }
        for destination in lcdInterchanges[stationID] ?? [] where destination != monorailHamamatsucho {
            ids.formUnion(StaticTrainData.stationLinks().sameStation(as: destination))
        }
        return ids
    }

    static func lcdTransferStationIDs(at station: Station) -> Set<String> {
        if station.id == txAsakusa { return [station.id] }
        let links = StaticTrainData.stationLinks()
        var ids = Set(links.sameStation(as: station.id))
        for interchange in lcdInterchanges[station.id] ?? [] {
            ids.formUnion(links.sameStation(as: interchange))
        }
        if asakusaInterchange.contains(station.id) {
            ids.remove(txAsakusa)
        }
        if station.id == shinOchanomizu {
            // Ochanomizu is advertised for JR only. The Marunouchi
            // connection here is Awajicho, one stop away.
            ids.insert("Station:JR-East.ChuoRapid.Ochanomizu")
            ids.insert("Station:JR-East.ChuoSobuLocal.Ochanomizu")
        }
        if let interchange = singleLineInterchanges[station.id] { ids.insert(interchange) }
        if hibiya.contains(station.id) { ids.insert(yurakucho) }
        if station.id == yurakucho { ids.formUnion(hibiya) }
        return ids
    }

    func lcdTransfers(at station: Station?, riding activeLine: String? = nil) -> [TrainLine] {
        guard let station, !line.isCustom else { return [] }
        // A transfer keeps the arriving station ID. The next train's line
        // is a connection, unlike a through service's own continuation.
        let legs = line.id.split(separator: "+").map(String.init)
        var seen: Set<String>
        if let activeLine {
            seen = [activeLine]
        } else if station.id == "Station:JR-East.KeihinTohoku.HigashiKanagawa",
                  service.isYokohamaThroughService, service.timetable.last?.stationId == station.id {
            // Continuing to Hachioji or Hashimoto. The northbound Keihin–
            // Tohoku service is the connection, even for simultaneous departures.
            seen = ["Railway:JR-East.Yokohama"]
        } else if let change = transferStationIds.firstIndex(of: station.id), legs.indices.contains(change) {
            seen = [legs[change]]
        } else {
            seen = Set(legs)
        }
        // The TX station shares the name, but is outside the advertised interchange.
        if station.id == Self.txAsakusa { return [] }
        if Self.asakusaInterchange.contains(station.id) {
            seen.insert("Railway:MIR.TsukubaExpress")
        }
        var lines = StaticTrainData.trainLines(atStationId: station.id)
        for interchange in Self.lcdInterchanges[station.id] ?? [] {
            lines += StaticTrainData.trainLines(atStationId: interchange)
        }
        if station.id == Self.shinOchanomizu {
            lines += StaticTrainData.trainLines(atStationId: "Station:JR-East.ChuoRapid.Ochanomizu")
                .filter { $0.id.hasPrefix("Railway:JR-East.") }
        }
        if let interchange = Self.singleLineInterchanges[station.id] {
            lines += StaticTrainData.trainLines(atStationId: interchange).filter { line in
                line.stations.contains { $0.id == interchange }
            }
        }
        if Self.hibiya.contains(station.id) {
            lines += StaticTrainData.trainLines(atStationId: Self.yurakucho).filter { $0.id == "Railway:TokyoMetro.Yurakucho" }
        } else if station.id == Self.yurakucho {
            lines += StaticTrainData.trainLines(atStationId: Self.hibiya[0]).filter { $0.id.hasPrefix("Railway:TokyoMetro.") }
        }
        let connections = lines.filter { seen.insert($0.id).inserted }
        let order: [String]
        switch station.id {
        case "Station:TokyoMetro.Ginza.Shibuya": order = ["Z", "F", "JR", "TY", "DT", "IN"]
        case "Station:TokyoMetro.Ginza.Omotesando": order = ["C", "Z"]
        case "Station:TokyoMetro.Ginza.AoyamaItchome": order = ["Z", "E"]
        case "Station:TokyoMetro.Ginza.AkasakaMitsuke": order = ["M", "Y", "Z", "N"]
        case "Station:TokyoMetro.Ginza.TameikeSanno": order = ["N", "M", "C"]
        case "Station:TokyoMetro.Ginza.Shimbashi": order = ["A"]
        case "Station:TokyoMetro.Ginza.Nihombashi": order = ["T", "A"]
        case "Station:TokyoMetro.Ginza.Mitsukoshimae": order = ["Z"]
        case "Station:TokyoMetro.Ginza.UenoHirokoji": order = ["H", "E"]
        case "Station:TokyoMetro.Ginza.Ueno": order = ["H"]
        case "Station:TokyoMetro.Ginza.Asakusa": order = ["A"]
        case "Station:TokyoMetro.Ginza.Ginza": order = ["M", "H", "Y"]
        case "Station:TokyoMetro.Chiyoda.Omotesando": order = ["Z", "G"]
        case "Station:TokyoMetro.Chiyoda.KokkaiGijidomae": order = ["N", "G", "M"]
        case "Station:TokyoMetro.Chiyoda.Hibiya": order = ["I", "Y", "H"]
        case Self.shinOchanomizu: order = ["M", "S", "JR"]
        case "Station:TokyoMetro.Chiyoda.Machiya": order = ["KS", "SA"]
        case "Station:TokyoMetro.Chiyoda.Otemachi": order = ["I", "Z", "T", "M"]
        default: return connections
        }
        func rank(_ line: TrainLine) -> Int {
            let symbol = line.id.hasPrefix("Railway:JR-East.") ? "JR" : line.lineSymbol
            return order.firstIndex(of: symbol) ?? order.count
        }
        return connections.sorted { rank($0) < rank($1) }
    }
}

extension TrainLine {
    // Unnumbered JR lines use a wordmark in the line picker. The onboard
    // maps use the line colour or a grouped caption instead.
    var hasLCDLineSymbol: Bool {
        let symbol = lineSymbol
        return !symbol.isEmpty && !(symbol == "JR" && id.hasPrefix("Railway:JR-East."))
    }
}

private extension TrainLine {
    // JO35 and JJ13 are junction codes. The Narita branch from Abiko
    // and the Mito section beyond Toride have no numbered stops of their own.
    func connectionSquare(joban: Bool) -> Color? {
        if joban {
            switch id {
            case "Railway:JR-East.NaritaAbikoBranch": return Color(hex: "#00A968")
            case "Railway:JR-East.JobanMito": return color
            default: break
            }
        }
        return hasLCDLineSymbol ? nil : color
    }

    func connectionName(_ language: TrainLCDLanguage, joban: Bool) -> String {
        if joban {
            switch (id, language) {
            case ("Railway:JR-East.Nambu", .en): return "JR Nambu Line"
            case ("Railway:JR-East.NaritaAbikoBranch", .ja): return "成田線"
            case ("Railway:JR-East.NaritaAbikoBranch", .en): return "Narita Line"
            case ("Railway:JR-East.JobanMito", .ja): return "常磐線"
            case ("Railway:JR-East.JobanMito", .en): return "Joban Line"
            default: break
            }
        }
        return language.lineName(self)
    }
}

/// Connections outside the regional timetable are signage only.
enum LCDTransferSign {
    case line(TrainLine)
    case shinkansen(Shinkansen)

    enum Shinkansen {
        case east, tokaido

        func name(_ language: TrainLCDLanguage) -> String {
            switch language {
            case .ja: return self == .east ? "東北・上越・北陸新幹線" : "東海道・山陽新幹線"
            case .ko: return self == .east ? "도호쿠·조에쓰·호쿠리쿠 신칸센" : "도카이도·산요 신칸센"
            case .zh: return self == .east ? "东北・上越・北陆新干线" : "东海道・山阳新干线"
            case .en: return self == .east ? "Tohoku, Joetsu & Hokuriku Shinkansen" : "Tokaido & Sanyo Shinkansen"
            }
        }

        func icon(size: CGFloat) -> some View {
            LCDShinkansenIcon(color: Color(hex: self == .east ? "#157859" : "#165FA2"))
                .scaleEffect(size / 8)
                .frame(width: size, height: size)
        }
    }

    static func connections(at stationID: String?, lines: [TrainLine]) -> [Self] {
        let groups: [Shinkansen]
        switch stationID {
        case "Station:JR-East.Yamanote.Tokyo", "Station:JR-East.KeihinTohoku.Tokyo":
            groups = [.east, .tokaido]
        case "Station:JR-East.Yamanote.Ueno", "Station:JR-East.KeihinTohoku.Ueno",
             "Station:JR-East.KeihinTohoku.Omiya":
            groups = [.east]
        case "Station:JR-East.Yamanote.Shinagawa", "Station:JR-East.KeihinTohoku.Shinagawa":
            groups = [.tokaido]
        default:
            groups = []
        }
        return groups.map(Self.shinkansen) + lines.map(Self.line)
    }
}

/// Only use operator artwork on transfer signs. These lines have no station prefix.
struct LCDOperatorMark: View {
    private let artwork: Image
    private let size: CGFloat
    private var wordmark: (width: CGFloat, aspect: CGFloat)?

    init?(line: TrainLine, size: CGFloat) {
        switch line.operatorId {
        case "Operator:Sanriku": artwork = Image(.transferSanriku)
        case "Operator:Abukuma": artwork = Image(.transferAbukuma)
        case "Operator:FukushimaKotsu": artwork = Image(.transferIizaka)
        case "Operator:Aizu": artwork = Image(.transferAizu)
        case "Operator:AkitaNairiku": artwork = Image(.transferAkitaNairiku)
        case "Operator:Yamagata": artwork = Image(.transferYamagata)
        case "Operator:Tsugaru": artwork = Image(.transferTsugaru)
        case "Operator:YuriKogen": artwork = Image(.transferYuriKogen)
        // These assets include the company name. Show just the leading emblem.
        case "Operator:SendaiAirport":
            artwork = Image(.transferSendaiAirport)
            wordmark = (341.0 / 136, 136.0 / 44)
        case "Operator:Aoimori":
            artwork = Image(.transferAoimori)
            wordmark = (211.0 / 41, 41.0 / 62)
        case "Operator:IGR":
            artwork = Image(.transferIGR)
            wordmark = (1149.0 / 486, 486.0 / 317)
        default: return nil
        }
        self.size = size
    }

    var body: some View {
        let image = artwork.renderingMode(.original).resizable()
        Group {
            if let wordmark {
                let width = size * min(1, wordmark.aspect)
                image.frame(width: width * wordmark.width, height: width / wordmark.aspect)
                    .frame(width: width, alignment: .leading).clipped()
            } else {
                image.scaledToFit().padding(min(1, size * 0.06))
            }
        }
        .frame(width: size, height: size)
        .background(.white)
        .accessibilityHidden(true)
    }
}

struct LCDTransferGuide: View {
    var station: Station? = nil
    let lines: [TrainLine]
    let language: TrainLCDLanguage

    var car = 0
    var formation: LCDFormation? = nil
    var joban = false

    private var heading: String {
        switch language {
        case .ja: return "のりかえのご案内"
        case .en: return "Transfer Guide"
        case .zh: return "换乘指南"
        case .ko: return "환승 안내"
        }
    }

    var body: some View {
        let mapped = formation?.platform != nil
        VStack(spacing: mapped ? 1 : 3) {
            if let formation {
                if let platform = formation.platform, !formation.keihin {
                    LCDPlatformGuide(platform: platform, formation: formation, language: language)
                }
                carStrip(formation)
                if let platform = formation.platform, formation.keihin {
                    LCDPlatformGuide(platform: platform, formation: formation, language: language)
                }
            }
            if let formation, formation.platform != nil, let board = LCDPlatformConnections(formation: formation) {
                board
            } else if !lines.isEmpty {
                connectionList(mapped: mapped)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, formation?.keihin == false && mapped ? 2 : 4)
        .padding(.bottom, 4)
        .overlay(alignment: .bottomTrailing) {
            if let formation, let guide = formation.platform,
               LCDPlatformConnections(formation: formation) != nil {
                // The reference panels date the station diagram. Use the
                // verification month shipped with this particular platform.
                let year = guide.checked.prefix(4)
                if let month = Int(guide.checked.dropFirst(5).prefix(2)), (1...12).contains(month) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(verbatim: "\(year)年\(month)月現在")
                            .font(LCDFont.gothic(size: 5.5, weight: .medium))
                        if !formation.keihin {
                            let months = Locale(identifier: "en_US").calendar.monthSymbols
                            Text(verbatim: "As of \(months[month - 1]), \(year)")
                                .font(LCDFont.latin(size: 4.5, weight: .medium))
                        }
                    }
                    .padding(.trailing, 6)
                    .padding(.bottom, 2)
                }
            }
        }
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if mapped, formation?.stoppedLoopGuide == true {
                Color.white
            } else {
                LinearGradient(colors: [.white, Color(hex: "#E4EBF5")], startPoint: .top, endPoint: .bottom)
            }
        }
    }

    @ViewBuilder
    private func connectionList(mapped: Bool) -> some View {
        if !mapped || formation?.keihin == true {
            Text(verbatim: heading)
                .font(LCDFont.gothic(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .background(LinearGradient(colors: [Color(hex: "#829ACB"), Color(hex: "#263C85")],
                                           startPoint: .top, endPoint: .bottom), in: Capsule())
        }
        let transferIDs = lines.contains { $0.operatorId == "Operator:Konan" }
            ? station.map { Journey.lcdTransferStationIDs(at: $0) } ?? [] : []
        let signs = LCDTransferSign.connections(at: formation?.stationID, lines: lines)
        let walkingIDs = mapped && !joban ? formation.map { Journey.lcdWalkingStationIDs(from: $0.stationID) } ?? [] : []
        let capacity = mapped ? min(5, max(2, (signs.count + 1) / 2)) : formation != nil ? 3 : signs.count > 3 ? 2 : 1
        let rows = max(1, (signs.count + capacity - 1) / capacity)
        // Column-major packing can leave the last column empty, e.g. 12
        // connections in three rows at Tokyo. Give that space to the labels.
        let columns = mapped ? max(2, (signs.count + rows - 1) / rows) : capacity
        let available: CGFloat = mapped ? 44 : formation != nil ? 72 : 103
        let rowHeight = min(formation != nil ? 25 : 35, available / CGFloat(rows))
        let maximum: CGFloat = columns == 1 ? 17 : columns == 2 ? 13 : columns > 3 ? 8 : 10
        let size = min(rowHeight * 0.5, maximum)
        // The English Shinkansen group lists three routes in the first
        // column. Share the remaining width between the shorter local names.
        let wideFirst = mapped && formation?.keihin == true && language.isLatin
            && columns == 4 && signs.first.map {
                if case .shinkansen(.east) = $0 { return true }
                return false
            } == true
        HStack(alignment: .top, spacing: 6) {
            ForEach(0..<columns, id: \.self) { column in
                VStack(spacing: 0) {
                    ForEach(signs.indices.dropFirst(column * rows).prefix(rows), id: \.self) { index in
                        HStack(spacing: 3) {
                            switch signs[index] {
                            case .shinkansen(let group):
                                group.icon(size: size * 1.25)
                                bilingualLabel(group.name(language), group.name(language.isLatin ? .ja : .en), size: size)
                            case .line(let line):
                                if let mark = LCDOperatorMark(line: line, size: size * 1.25) {
                                    mark
                                } else if line.operatorId == "Operator:Konan", station != nil,
                                          let spec = BadgeStyles.config(lineId: line.id).flatMap({ BadgeStyles.spec($0.style) }),
                                          let stop = line.stations.first(where: { transferIDs.contains($0.id) }) {
                                    StationBadge(code: stop.stationCode, color: line.color, side: size * 1.25, spec: spec)
                                        .accessibilityLabel(Text(verbatim: stop.name + " " + stop.stationCode))
                                } else if let square = line.connectionSquare(joban: joban) {
                                    Rectangle().fill(square).frame(width: size, height: size)
                                } else {
                                    LineSymbolBadge(symbol: line.lineSymbol, color: line.color, dimension: size * 1.25,
                                                    styleOverride: line.badgeStyleId, lineId: line.id)
                                }
                                let other: TrainLCDLanguage = language.isLatin ? .ja : .en
                                let walk = walkingIDs.isEmpty ? nil : line.stations.first { walkingIDs.contains($0.id) }
                                let secondary = joban ? line.connectionName(other, joban: true)
                                                      : (language.isLatin ? line.name : line.nameEn)
                                bilingualLabel(caption(line.connectionName(language, joban: joban), at: walk, in: language),
                                               caption(secondary, at: walk, in: other), size: size)
                            }
                        }
                        .frame(height: rowHeight)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(width: wideFirst && column == 0 ? size * 14 : nil)
            }
        }
        .padding(.horizontal, 10)
    }

    private func caption(_ line: String, at station: Station?, in language: TrainLCDLanguage) -> String {
        guard let station else { return line }
        let name = language.name(station)
        guard !name.isEmpty else { return line }
        return language.isLatin ? "\(line) (\(name))" : "\(line)（\(name)）"
    }

    private func bilingualLabel(_ primary: String, _ secondary: String, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            LCDMapLabel(text: primary, font: LCDFont.gothic(size: size, weight: .bold), anchor: .leading)
                .frame(height: size * 1.12)
            LCDMapLabel(text: secondary, font: LCDFont.gothic(size: size * 0.66), anchor: .leading)
                .frame(height: size * 0.8)
        }
    }

    /// The simulated car number is shared with the header. No assumed exit locations.
    private func carStrip(_ formation: LCDFormation) -> some View {
        let keihin = formation.keihin
        let left = formation.left
        let bodyColor = Color(hex: joban ? "#86D3CA" : keihin ? "#AED07E" : "#9EACD0")
        let keihinStrip = keihin && !joban
        let carHeight: CGFloat = keihinStrip ? 14 : keihin ? 16 : 13
        let arrow = Group {
            if keihinStrip {
                // The direction arrow sits on the sleepers beyond the last car.
                let marker = Path { path in
                    path.addLines([CGPoint(x: 0, y: 3), CGPoint(x: 4, y: 3),
                                   CGPoint(x: 4, y: 0), CGPoint(x: 10, y: 6),
                                   CGPoint(x: 4, y: 12), CGPoint(x: 4, y: 9),
                                   CGPoint(x: 0, y: 9)])
                    path.closeSubpath()
                }
                marker.fill(Color(hex: "#FF902B"))
                    .overlay(marker.stroke(.white, style: StrokeStyle(lineWidth: 0.9, lineJoin: .round)))
                    .frame(width: 10, height: 12)
                    .scaleEffect(x: left ? -1 : 1, y: 1)
                    .offset(x: left ? -6.5 : 6.5)
            } else if keihin {
                Image(systemName: left ? "arrowtriangle.left.fill" : "arrowtriangle.right.fill")
                    .font(.system(size: 11)).foregroundStyle(Color.orange)
            } else {
                Path { path in
                    path.move(to: .zero)
                    path.addLine(to: CGPoint(x: 7, y: 5.5))
                    path.addLine(to: CGPoint(x: 0, y: 11))
                    path.closeSubpath()
                }
                .fill(.black)
                .frame(width: 7, height: 11)
                .scaleEffect(x: left ? -1 : 1, y: 1)
            }
        }
        .frame(width: 10, height: carHeight)
        return HStack(alignment: .bottom, spacing: 1) {
            if left { arrow }
            ForEach(1...formation.count, id: \.self) { index in
                let number = formation.reversed ? formation.count + 1 - index : index
                let selected = number == car
                let edge: CGFloat = keihinStrip ? 1.8 : keihin ? 2.5 : formation.stoppedLoopGuide ? 0 : 1
                let start: CGFloat = !keihin && index == 1 ? 7 : edge
                let end: CGFloat = !keihin && index == formation.count ? 7 : edge
                let body = UnevenRoundedRectangle(topLeadingRadius: start, bottomLeadingRadius: start,
                                                  bottomTrailingRadius: end, topTrailingRadius: end)
                Text(verbatim: String(number))
                    .font(LCDFont.latin(size: keihinStrip ? 11 : 12, weight: .bold))
                    .italic(!keihin)
                    .padding(.bottom, keihinStrip ? 1.5 : 0)
                    .foregroundStyle(selected && !keihin ? .white : Color.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: carHeight)
                    .background(selected ? Color(hex: keihin ? "#E58589" : "#CA162E") : bodyColor,
                                in: body)
                    .overlay {
                        if keihinStrip {
                            // Each E233 car has its own shaded end and diagonal sill.
                            Canvas { context, size in
                                let endWidth: CGFloat = 2.6
                                let sill = size.height - 2.4
                                context.fill(Path(CGRect(x: 0, y: 0, width: endWidth, height: size.height)),
                                             with: .color(.black.opacity(0.24)))
                                // The Yokohama strip has seven pale slats per car,
                                // separated by dark cuts that stop at the shaded end.
                                context.fill(Path(CGRect(x: endWidth, y: sill, width: size.width - endWidth,
                                                         height: size.height - sill)), with: .color(.white.opacity(0.42)))
                                var stripes = Path()
                                let pitch = (size.width - endWidth) / 7
                                for index in 0..<7 {
                                    let x = endWidth + CGFloat(index) * pitch
                                    stripes.move(to: CGPoint(x: x, y: size.height))
                                    stripes.addLine(to: CGPoint(x: x + 2.4, y: sill))
                                }
                                context.stroke(stripes, with: .color(.black.opacity(0.65)),
                                               lineWidth: 1.1)
                            }
                            .clipShape(body)
                        }
                    }
                    .overlay(body.strokeBorder(.black.opacity(0.65), lineWidth: 0.6))
                    .overlay {
                        if selected && !keihin {
                            body.strokeBorder(.white.opacity(0.85), lineWidth: 0.8)
                            if formation.stoppedLoopGuide {
                                body.stroke(.black.opacity(0.6), lineWidth: 0.5)
                            }
                        } else if selected && !joban {
                            body.strokeBorder(Color(hex: "#9A3036"), lineWidth: 0.7)
                        }
                    }
                    .overlay(alignment: .top) {
                        if selected {
                            if keihin {
                                LCDMapLabel(text: language.isLatin ? "You are here" : "乗車位置",
                                            font: LCDFont.gothic(size: keihinStrip ? 6 : 7, weight: .bold))
                                    .frame(height: 9).offset(y: keihinStrip ? -8 : -9)
                            } else {
                                Path { path in
                                    path.addLines([CGPoint(x: 0, y: 7), CGPoint(x: 7, y: 0), CGPoint(x: 14, y: 7)])
                                    path.closeSubpath()
                                }
                                .fill(Color(hex: "#CA162E"))
                                .frame(width: 14, height: 7)
                                .offset(y: -7)
                            }
                        }
                    }
            }
            if !left { arrow }
        }
        .padding(.leading, formation.leadingInset - (left ? 11 : 0))
        .padding(.trailing, formation.trailingInset - (left ? 0 : 11))
        .background {
            if keihin && !joban {
                // The white rails cross the sleepers behind the cars.
                Canvas { context, size in
                    var ties = Path()
                    for x in stride(from: CGFloat(4), to: size.width - 4, by: 5.75) {
                        ties.addRect(CGRect(x: x, y: -0.5, width: 2.75, height: 15))
                    }
                    context.fill(ties, with: .color(Color(hex: "#989FA6")))
                    for y: CGFloat in [2.5, 10.5] {
                        context.fill(Path(CGRect(x: 2, y: y, width: size.width - 4, height: 1)), with: .color(.white))
                    }
                }
            }
        }
        // Keep the rail bed close to the platform. Yokohama's two-row
        // transfer key leaves additional space above the selected car.
        .padding(.top, keihinStrip ? (formation.stationID == "Station:JR-East.KeihinTohoku.Yokohama" ? 20 : 14.5) : keihin ? 9 : 3)
        .padding(.bottom, keihinStrip ? 0.5 : keihin ? 4 : 1)
        .background(alignment: .top) {
            if !keihin && formation.platform != nil {
                // The selected car's red pointer crosses the dark platform edge.
                Rectangle().fill(Color(hex: "#1B2848")).frame(height: 3.5).offset(y: -1)
            }
        }
        .overlay(alignment: .bottom) {
            if keihin { Rectangle().fill(Color.gray).frame(height: 1) }
        }
    }
}

/// G09 uses the same front view for JR and Yurikamome. The short
/// windshield leaves the lower half of the cab white at small sizes.
private struct GinzaRailTransfer: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 16, y: size.height / 16)
            let cab = CGRect(x: 3.5, y: 1.8, width: 9, height: 10.8)
            context.fill(Path(roundedRect: cab, cornerRadius: 1.6), with: .color(.white))
            let window = CGRect(x: 4.6, y: 4.1, width: 6.8, height: 3.6)
            context.fill(Path(roundedRect: window, cornerRadius: 0.5), with: .color(.black))
            context.fill(Path(CGRect(x: 6.5, y: 2.5, width: 3, height: 0.9)), with: .color(.black))
            for side: CGFloat in [-1, 1] {
                let lamp = CGPoint(x: 8 + side * 2.9, y: 10.5)
                context.fill(Path(ellipseIn: CGRect(x: lamp.x - 0.7, y: lamp.y - 0.7,
                                                    width: 1.4, height: 1.4)), with: .color(.black))
                var rail = Path()
                rail.move(to: CGPoint(x: 8 + side * 2.6, y: 12))
                rail.addLine(to: CGPoint(x: 8 + side * 4.3, y: 14.5))
                context.stroke(rail, with: .color(.white), lineWidth: 1.2)
            }
        }
        .background(.black)
        .accessibilityHidden(true)
    }
}

/// A column on the route strip. The badge sits beside the first line and
/// each continuation is indented to the start of the text.
struct LCDConnectionStack: View {
    let lines: [TrainLine]
    let language: TrainLCDLanguage
    let height: CGFloat
    let fontSize: CGFloat
    var bottom = false
    var viaNames: [String: String] = [:]
    var groupJR = false
    var ginza = false
    var chiyoda = false
    var joban = false
    var centerConnections = false
    var wrapLongEnglishNames = false
    var lineBreaks: [String: String] = [:]
    var captionOverrides: [String: String] = [:]

    var columnWidth: CGFloat?

    private func isJRGroup(_ line: TrainLine) -> Bool {
        groupJR && line.id.hasPrefix("Railway:JR-East.")
    }

    var body: some View {
        // Tokyo Metro lists JR as one connection. Keep its first position in
        // the transfer list, including any differently named connecting station.
        let firstJR = groupJR ? lines.first(where: isJRGroup)?.id : nil
        let displayed = lines.filter { !isJRGroup($0) || $0.id == firstJR }
        // Reserve rows for station aliases before deciding whether line names
        // can wrap. Otherwise the Nagatacho column shrinks to eight tiny rows.
        let rows = displayed.count + displayed.filter { viaNames[$0.id] != nil }.count
        let chiyodaJapanese = chiyoda && language == .ja
        let captions = displayed.map { line in
            isJRGroup(line) ? language.jrLinesLabel
                : captionOverrides[line.id] ?? line.connectionName(language, joban: joban)
        }
        // On Set 7 the two baselines of “JR Nambu / Line” are one badge apart.
        let compactLatin = centerConnections && language.isLatin
        let pitch: CGFloat = chiyodaJapanese ? 1.29 : ginza ? 1.26 : compactLatin ? 1 : 1.2
        // On the single monitor the station columns widen on short routes.
        // Reserve the connecting stations first, then give any spare rows
        // to the names that would need the most horizontal compression.
        let wraps: Set<Int> = {
            guard ginza, language.isLatin, let columnWidth else { return [] }
            let capacity = Int((height / (fontSize * pitch)).rounded())
            guard rows < capacity else { return [] }
            let available = columnWidth - 3 - fontSize * pitch * 0.93
            let font = UIFont(name: LCDFont.latinName(for: .bold), size: fontSize) ?? .boldSystemFont(ofSize: fontSize)
            let candidates = captions.indices.compactMap { i -> (Int, CGFloat)? in
                guard viaNames[displayed[i].id] == nil, captions[i].lcdRows(after: 0).count > 1 else { return nil }
                let width = (captions[i] as NSString).size(withAttributes: [.font: font]).width
                return width * 0.75 > available ? (i, width) : nil
            }
            return Set(candidates.sorted { $0.1 > $1.1 }.prefix(capacity - rows).map(\.0))
        }()
        let names = displayed.indices.map { index in
            let line = displayed[index]
            let name = captions[index]
            if let via = viaNames[line.id] { return [name, via] }
            if let prefix = lineBreaks[line.id], name.hasPrefix(prefix), name.count > prefix.count {
                return [prefix, String(name.dropFirst(prefix.count))]
            }
            if ginza && language.isLatin && columnWidth != nil {
                return wraps.contains(index) ? name.lcdRows(after: 0) : [name]
            }
            // TX-3000 has room for a second row on the longest names
            // even with four transfers at Akihabara and Kita-senju.
            if wrapLongEnglishNames && language.isLatin && CGFloat(rows) * fontSize > height * 0.8 {
                return name.lcdRows(after: 15)
            }
            // At major interchanges the panel uses one condensed row per line.
            if CGFloat(rows) * fontSize > height * 0.8 { return [name] }
            return language.isLatin ? name.lcdRows(after: 11) : name.scriptSegments
        }
        let count = names.reduce(0) { $0 + $1.count }
        // Ginza and Chiyoda pair each Japanese line and its connecting station in the
        // space of about one and a half ordinary rows. Keep the badge large
        // enough to read even when the two text baselines are close together.
        let ginzaJapanese = ginza && language == .ja
        let aliasScale: CGFloat = ginzaJapanese ? 0.87 : 0.84
        let compactPairs = ginzaJapanese || chiyodaJapanese
        let pairs = compactPairs ? displayed.filter { viaNames[$0.id] != nil }.count : 0
        let pairedRowScale: CGFloat = chiyodaJapanese ? 0.74 : 0.72
        let units = CGFloat(count - 2 * pairs) + CGFloat(2 * pairs) * pairedRowScale
        let step = min(fontSize * pitch, height / max(1, units))
        let size = min(fontSize, compactLatin ? step : step * 0.9)
        let symbolSize = ginza || chiyodaJapanese ? step * 0.93 : size
        VStack(alignment: .leading, spacing: 0) {
            ForEach(displayed.indices, id: \.self) { index in
                let line = displayed[index]
                let paired = compactPairs && viaNames[line.id] != nil
                let rowHeight = paired ? step * pairedRowScale : step
                // On G09 the interchange symbol spans the line and connecting
                // station together. English wraps keep the symbol on row one.
                HStack(alignment: ginzaJapanese && paired ? .center : .top, spacing: 1) {
                    Group {
                        if ginza && !line.id.hasPrefix("Railway:TokyoMetro.") && !line.id.hasPrefix("Railway:Toei.") {
                            GinzaRailTransfer().frame(width: symbolSize, height: symbolSize)
                        } else if isJRGroup(line) {
                            Image(systemName: "tram.fill").resizable().scaledToFit()
                                .foregroundStyle(.white)
                                .frame(width: symbolSize * 0.8, height: symbolSize * 0.8)
                                .frame(width: symbolSize, height: symbolSize)
                                .background(.black)
                        } else if let mark = LCDOperatorMark(line: line, size: symbolSize) {
                            mark
                        } else if let square = line.connectionSquare(joban: joban) {
                            Rectangle().fill(square).frame(width: symbolSize, height: symbolSize)
                        } else {
                            LineSymbolBadge(symbol: line.lineSymbol, color: line.color, dimension: symbolSize,
                                            styleOverride: line.badgeStyleId, lineId: line.id)
                        }
                    }
                    .frame(width: symbolSize, height: step)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(names[index].indices, id: \.self) { row in
                            let alias = row > 0 && viaNames[line.id] != nil
                            let pointSize = paired ? rowHeight * (alias ? aliasScale : 0.94)
                                : size * (alias ? 0.82 : ginzaJapanese ? 0.9 : 1)
                            let name = names[index][row]
                            let font: Font = if language.isLatin {
                                LCDFont.latin(size: pointSize, weight: .bold)
                            } else if ginzaJapanese {
                                LCDFont.fixedGothic(size: pointSize, weight: alias ? .bold : .heavy)
                            } else {
                                LCDFont.gothic(size: pointSize, weight: .bold)
                            }
                            let label = LCDMapLabel(text: name, font: font, anchor: .leading)
                            if centerConnections {
                                // Let the longest row set the width of the group under the stop.
                                // The canvas still condenses names that exceed the station pitch.
                                Text(verbatim: name).font(font).lineLimit(1).hidden()
                                    .frame(height: step).overlay(label)
                            } else {
                                label.frame(height: rowHeight)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 1)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: bottom ? .bottom : .top)
    }
}
