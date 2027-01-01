import SwiftUI
import Backbone

struct HankyuPlatform {
    let stationID: String
    let guide: PlatformGuide
    let reversed: Bool

    static func resolve(journey: Journey, state: TrainPositionState, orientation: TrainLCDOrientation) -> HankyuPlatform? {
        guard !journey.line.isCustom,
              let station = journey.scheduledCall(from: state.currentStationIndex ?? state.segmentTo) else { return nil }
        if let formation = LCDFormation(journey: journey, state: state, orientation: orientation)
            ?? LCDFormation(joban: journey, state: state, orientation: orientation, renewed: true),
           formation.stationID == station.id, let guide = formation.platform, !guide.access.isEmpty {
            return HankyuPlatform(stationID: station.id, guide: guide, reversed: formation.reversed)
        }
        // Joined timetables retain JR's Ōsaki ID. Only borrow R08's layout
        // when this same train continues onto the Rinkai Line.
        let junction = station.id == "Station:JR-East.SaikyoKawagoe.Osaki"
        let lines = journey.line.id.split(separator: "+")
        let rinkai = (junction || station.id.hasPrefix("Station:TWR.Rinkai.")) && lines.contains("Railway:TWR.Rinkai")
        let matsudo = station.id.hasPrefix("Station:Keisei.Matsudo.") && lines.contains("Railway:Keisei.Matsudo")
        let id = rinkai ? "Railway:TWR.Rinkai" : matsudo ? "Railway:Keisei.Matsudo" : journey.line.id
        let ginza = id == "Railway:TokyoMetro.Ginza"
        let path = journey.journeyStations
        let calls = journey.upcomingTimetable(from: state)
        guard rinkai || ginza || matsudo || id == "Railway:MIR.TsukubaExpress",
              path.indices.contains(state.segmentFrom),
              path[state.segmentFrom].id != station.id,
              let call = calls.first, call.stationId == station.id,
              let line = StaticTrainData.line(withId: id, on: journey.serviceDay.midday) else { return nil }
        let previous = path[state.segmentFrom].id
        let incoming = lines.count > 1
            ? StaticTrainData.line(containingStationId: previous, on: journey.serviceDay.midday) : nil
        let guideID: String
        let ascending: Bool
        if junction {
            guard !journey.transferStationIds.contains(station.id),
                  let next = calls.dropFirst().first,
                  let direction = line.arrivalAscends(from: station.id, to: next.stationId,
                      incomingLine: StaticTrainData.line(containingStationId: station.id, on: journey.serviceDay.midday))
            else { return nil }
            ascending = direction
            guideID = "Station:TWR.Rinkai.Osaki"
        } else {
            guard let direction = line.arrivalAscends(from: previous, to: station.id, incomingLine: incoming)
            else { return nil }
            ascending = direction
            guideID = station.id
        }
        guard let guide = line.platformGuide(atStationId: guideID, ascending: ascending, cars: rinkai ? 10 : 6,
                                             departure: call.departureTime, calendar: journey.serviceDay.scheduleCalendar,
                                             service: matsudo && !journey.transferStationIds.contains(station.id)
                                                ? journey.service : nil, incomingLine: incoming),
              !guide.access.isEmpty || guide.rampPositions?.isEmpty == false else { return nil }
        // Car 1 leads toward Ōsaki and Tsukuba, and away from Asakusa.
        // Keisei counts from the front of the train in both directions.
        let firstCarLeads = matsudo || (ginza ? !ascending : ascending)
        return HankyuPlatform(stationID: station.id, guide: guide, reversed: firstCarLeads == (orientation == .right))
    }
}

// MARK: - Hankyu LCD View

/// Hankyu 1000-series half-size ultra-wide LCD with a split header and tinted map.
struct HankyuLCDView: View {
    @Environment(\.lcdItinerary) private var itinerary
    @Environment(\.lcdCar) private var lcdCar
    @Environment(\.self) private var environment
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    private static let designWidth: CGFloat = 360
    private static let designHeight: CGFloat = 100
    private static let headerHeight: CGFloat = 19
    private static let maxStops = 16
    private static let inkBlack = Color(hex: "#23241F")
    private static let tabBlack = Color(hex: "#1C1D23")
    private static let passedGray = Color(hex: "#93A8BB")
    private static let markerRed = Color(hex: "#E60012")

    static var mapBackground: some View {
        LinearGradient(colors: [Color(hex: "#B3D7FA"), Color(hex: "#D6EEFF"), Color(hex: "#CDE9FF")],
                       startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let scale = geo.size.width / Self.designWidth
                let route = mapModel
                let phase = LCDPhase.of(journey: journey, state: state, now: context.date,
                                        nextStop: route.upcoming.first)
                let stopped = phase == .dwelling
                let current = route.upcoming.first
                let next = stopped ? route.upcoming.dropFirst().first : current
                let language = context.language
                let secondHalf = LCDLanguageRotation.secondHalf(at: context.date, reduceMotion: context.reduceMotion)
                let card = stopped && secondHalf
                // On the wide cards, Korean and Chinese occupy the subtitle
                // row beneath the Japanese display. Maps keep their own language.
                let cardLanguage: TrainLCDLanguage = language.isLatin ? .en : .ja
                let kana = cardLanguage == .ja && secondHalf && current.map(Self.hasBadge) != true
                Group {
                    if phase == .approaching, secondHalf, let next, let platform = HankyuPlatform.resolve(journey: journey, state: state, orientation: orientation),
                       platform.stationID == next.id {
                        VStack(spacing: 0) {
                            header(phase: phase, station: next, language: language, kana: false, platformGuide: true)
                                .frame(height: Self.headerHeight)
                            Rectangle().fill(Color(hex: "#E0EF64")).frame(height: 1)
                            platformPanel(platform, language: language)
                        }
                    } else if phase == .approaching, secondHalf, let next {
                        // The 1000 series shows the approach across both panes
                        // at Kanzakigawa, with only the destination in the header.
                        VStack(spacing: 0) {
                            header(phase: phase, station: nil, language: cardLanguage, kana: false)
                                .frame(height: Self.headerHeight)
                            Rectangle().fill(Color(hex: "#8F9296")).frame(height: 1)
                            stationCard(next, language: language, approaching: true)
                        }
                    } else if !stopped, secondHalf, let next {
                        departurePanel(next, upcoming: route.upcoming, phase: phase, language: language, kana: kana)
                    } else {
                        VStack(spacing: 0) {
                            header(phase: stopped && next != nil ? .next : phase, station: next ?? current,
                                   language: card ? cardLanguage : language, kana: kana)
                                .frame(height: Self.headerHeight)
                            Rectangle().fill(Color(hex: "#8F9296")).frame(height: 1)
                            if card, let current {
                                stationCard(current, language: language)
                            } else {
                                map(model: route, language: language, markerLit: stopped || context.isLit(period: 0.5))
                                    .frame(maxHeight: .infinity)
                            }
                        }
                    }
                }
                .frame(width: Self.designWidth, height: Self.designHeight)
                .scaleEffect(scale, anchor: .topLeading)
            }
            .aspectRatio(Self.designWidth / Self.designHeight, contentMode: .fit)
            .modifier(LCDScreenClip())
            .modifier(LCDBezel())
        }
    }

    private static let readings = [
        "梅田": "うめだ", "大阪梅田": "おおさかうめだ", "中津": "なかつ", "十三": "じゅうそう",
        "神崎川": "かんざきがわ", "園田": "そのだ", "塚口": "つかぐち", "武庫之荘": "むこのそう",
        "西宮北口": "にしのみやきたぐち", "夙川": "しゅくがわ", "芦屋川": "あしやがわ",
        "岡本": "おかもと", "御影": "みかげ", "六甲": "ろっこう", "王子公園": "おうじこうえん",
        "春日野道": "かすがのみち", "三宮": "さんのみや", "神戸三宮": "こうべさんのみや",
        "花隈": "はなくま", "高速神戸": "こうそくこうべ", "新開地": "しんかいち",
        "雲雀丘花屋敷": "ひばりがおかはなやしき", "川西能勢口": "かわにしのせぐち",
        "三国": "みくに", "庄内": "しょうない", "服部天神": "はっとりてんじん",
        "曽根": "そね", "岡町": "おかまち", "豊中": "とよなか", "蛍池": "ほたるがいけ",
        "石橋阪大前": "いしばしはんだいまえ", "池田": "いけだ", "山本": "やまもと",
        "中山観音": "なかやまかんのん", "売布神社": "めふじんじゃ", "清荒神": "きよしこうじん",
        "宝塚": "たからづか"
    ]

    private func reading(_ station: Station) -> String? {
        Self.readings[station.name] ?? LCDStationReadings.reading(for: station)
    }

    static var stationPlate: some View {
        let shape = RoundedRectangle(cornerRadius: 3.5, style: .circular)
        return shape.fill(Color.white.opacity(0.8))
            .overlay(shape.strokeBorder(Color(hex: "#8AABCC").opacity(0.52), lineWidth: 0.55))
    }

    private func stationCard(_ station: Station, language: TrainLCDLanguage, approaching: Bool = false) -> some View {
        let secondary = subtitle(station, language: language)
        let korean = approaching && language == .ko && !station.nameKo.isEmpty
        let chinese = approaching && language == .zh && !station.nameZhHans.isEmpty
        // On a numbered card the two smaller lines center on the kanji,
        // excluding the badge and the gap to its left.
        let numbered = Self.hasBadge(station)
        let badgeSize: CGFloat = 27
        let badgeGap: CGFloat = 11
        // On the unnumbered panel the name sits slightly left of the plate center.
        let textOffset: CGFloat = numbered ? -(badgeSize + badgeGap) / 2 : approaching ? -2 : -4.5
        return VStack(spacing: 1) {
            LCDMapLabel(text: reading(station) ?? "", font: LCDFont.gothic(size: 13, weight: .bold),
                        color: Self.inkBlack)
                .frame(width: 240, height: 15)
                .offset(x: textOffset)
            HStack(spacing: badgeGap) {
                LCDMapLabel(text: station.name, font: LCDFont.gothic(size: 34, weight: .bold),
                            color: Self.inkBlack)
                    .frame(width: min(162, CGFloat(station.name.count) * 34))
                hankyuBadge(station, size: badgeSize)
            }
            .offset(x: numbered ? 0 : textOffset)
            .padding(.horizontal, 5)
            .frame(minWidth: 210, minHeight: 40, maxHeight: 40)
            .background(Self.stationPlate)
            LCDMapLabel(text: secondary,
                        font: LCDFont.gothic(size: 13), color: Self.inkBlack,
                        tracking: language == .ko ? 2.8 : language == .zh ? 1 : 0)
                .frame(width: korean || chinese ? 162 : 240, height: 15)
                .overlay {
                    if korean || chinese {
                        HStack(spacing: 0) {
                            LCDMapLabel(text: language.headline(.approaching, japanese: \.japanese),
                                        font: LCDFont.gothic(size: 10), color: Self.inkBlack)
                                .frame(width: 66)
                            Spacer(minLength: 0)
                            if korean {
                                Text(verbatim: "입니다")
                                    .font(LCDFont.gothic(size: 10))
                                    .foregroundStyle(Self.inkBlack)
                                    .frame(width: 66)
                            }
                        }
                        .frame(width: 300)
                    }
                }
                .offset(x: textOffset)
        }
        .overlay {
            if approaching {
                HStack(spacing: 0) {
                    Text(verbatim: LCDPhase.approaching.japanese)
                        .frame(width: 71)
                        .offset(x: 7)
                    Spacer(minLength: 0)
                    Text(verbatim: "です")
                        .frame(width: 71)
                        .offset(x: -14)
                }
                .font(LCDFont.gothic(size: 14, weight: .bold))
                .foregroundStyle(Self.inkBlack)
                .frame(width: Self.designWidth)
            }
        }
        .offset(x: approaching ? 0 : 3, y: numbered ? -0.3 : -0.8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Self.mapBackground)
    }

    nonisolated static func hasBadge(_ station: Station) -> Bool {
        let code = station.stationCode
        return code.hasPrefix("HK") && code.count == 4 && code.suffix(2).allSatisfy(\.isNumber)
    }

    private func hankyuBadge(_ station: Station, size: CGFloat) -> some View {
        Self.hankyuBadge(station, size: size, lineColor: lineColor)
    }

    @ViewBuilder
    static func hankyuBadge(_ station: Station, size: CGFloat, lineColor: Color) -> some View {
        let code = station.stationCode
        if hasBadge(station) {
            // Centre the ink of the two digits. The tabular 1 has extra
            // space on its right, and tracking includes the last digit.
            let tracking = size * 0.035
            let numberOffset = tracking / 2 + (code.hasSuffix("1") ? size * 0.045 : 0)
            ZStack {
                Text(verbatim: "HK").font(LCDFont.badge(size: size * 0.34, weight: .bold))
                    .offset(y: -size * 0.235)
                Text(verbatim: String(code.suffix(2)))
                    .font(LCDFont.badge(size: size * 0.57, weight: .medium))
                    .tracking(tracking)
                    .offset(x: numberOffset, y: size * 0.16)
            }
            .fixedSize()
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(lineColor, in: RoundedRectangle(cornerRadius: size * 0.08))
        }
    }

    private func subtitle(_ station: Station, language: TrainLCDLanguage) -> String {
        // A translated name may be absent from a custom route.
        let localized = language.name(station)
        if localized != station.name || (language == .zh && !station.nameZhHans.isEmpty) { return localized }
        return station.nameEn == station.name ? "" : station.nameEn
    }

    // The train uses the left pane for a separate news feed. Use the
    // journey's upcoming stops here, without inventing news or travel times.
    private func departurePanel(_ next: Station, upcoming: [Station], phase: LCDPhase,
                                language: TrainLCDLanguage, kana: Bool) -> some View {
        let secondary = subtitle(next, language: language)
        // Match this occurrence on loop services and repeated station IDs.
        let calls = (itinerary?.journey ?? journey).upcomingTimetable(from: itinerary?.state ?? state).prefix(upcoming.count)
        let korean = language == .ko && !next.nameKo.isEmpty
        let chinese = language == .zh && !next.nameZhHans.isEmpty
        let title: String = switch language {
        case .ja: "停車駅のご案内"
        case .en: "Upcoming stops"
        case .zh: "停靠站"
        case .ko: "정차역 안내"
        }
        return HStack(spacing: 0) {
            VStack(spacing: 2) {
                Text(verbatim: title)
                    .font(LCDFont.gothic(size: 10, weight: .bold))
                    .frame(height: 16)
                ForEach(upcoming.indices, id: \.self) { index in
                    let stop = upcoming[index]
                    HStack(spacing: 4) {
                        Circle().fill(LCDBandSegments.color(stop, on: journey, fallback: lineColor)).frame(width: 5, height: 5)
                        LCDMapLabel(text: language.name(stop), font: LCDFont.label(language, size: 10, weight: .bold),
                                    color: Self.inkBlack, anchor: .leading)
                        if journey.hasSchedule, index < calls.count,
                           let entry = calls.dropFirst(index).first, entry.stationId == stop.id,
                           let time = entry.arrivalTime ?? entry.departureTime {
                            Text(verbatim: time).font(LCDFont.latin(size: 9, weight: .medium))
                        }
                    }
                    .padding(.horizontal, 5)
                    .frame(height: 23)
                    .background(.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 2))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .frame(width: 138)
            Rectangle().fill(Self.inkBlack.opacity(0.45)).frame(width: 1)
            VStack(spacing: 0) {
                header(phase: phase, station: next, language: language.isLatin ? .en : .ja, kana: kana, compact: true)
                    .frame(height: Self.headerHeight)
                Rectangle().fill(Color(hex: "#8F9296")).frame(height: 1)
                Spacer(minLength: 1)
                LCDMapLabel(text: reading(next) ?? "", font: LCDFont.gothic(size: 8, weight: .bold))
                    .frame(width: 134, height: 15)
                HStack(spacing: 3) {
                    Text(verbatim: phase.japanese).frame(width: 37)
                    HStack(spacing: 3) {
                        LCDMapLabel(text: next.name, font: LCDFont.gothic(size: 23, weight: .bold),
                                    tracking: next.name.count == 2 ? 7 : 0)
                            .frame(width: min(107, CGFloat(next.name.count) * 29))
                        hankyuBadge(next, size: 19)
                    }
                    .frame(width: 136, height: 35)
                    .background(Self.stationPlate)
                    Text(verbatim: "です").frame(width: 37).offset(x: -6)
                }
                .font(LCDFont.gothic(size: 9, weight: .bold))
                HStack(spacing: 2) {
                    if korean || chinese {
                        let prefix = korean && phase == .next ? "다음역은"
                            : language.headline(phase, japanese: \.japanese)
                        LCDMapLabel(text: prefix, font: LCDFont.gothic(size: 8))
                            .frame(width: 36)
                    }
                    LCDMapLabel(text: secondary, font: LCDFont.gothic(size: 10), tracking: korean ? 1.5 : 0)
                    if korean || chinese {
                        LCDMapLabel(text: korean ? "입니다" : "", font: LCDFont.gothic(size: 8))
                            .frame(width: 36)
                    }
                }
                .frame(width: 214, height: 19)
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(Self.inkBlack)
        .background(Self.mapBackground)
    }

    // MARK: - Arrival platform

    private func platformPanel(_ platform: HankyuPlatform, language: TrainLCDLanguage) -> some View {
        let guide = platform.guide
        let left = orientation == .left
        let car = lcdCar.number - 1
        let title: String = switch language {
        case .ja: "ホームのご案内"
        case .en: "Platform guide"
        case .zh: "站台指南"
        case .ko: "승강장 안내"
        }
        let here: String = switch language {
        case .ja: "この車両"
        case .en: "This car"
        case .zh: "本车厢"
        case .ko: "현재 칸"
        }
        let note: String = switch language {
        case .ja: "※ 車両位置はイメージです"
        case .en: "Simulated car position"
        case .zh: "车厢位置仅供参考"
        case .ko: "차량 위치는 예시입니다"
        }
        let width: CGFloat = 286
        let centers = guide.hankyuCenters(width: width)
        let destination = journey.lcdNextChange(state).map { language.name($0) } ?? language.destinationName(journey)
        let (forward, reverse) = platformDirections(at: platform.stationID, destination: destination, language: language)
        return VStack(spacing: 0) {
            LCDMapLabel(text: title, font: LCDFont.gothic(size: 12, weight: .bold))
                .frame(width: 128, height: 16)
                .background(Color(hex: "#F7FFDB"), in: RoundedRectangle(cornerRadius: 2))
                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(.gray.opacity(0.4), lineWidth: 0.5))
                .overlay(alignment: .trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        if lcdCar.simulated {
                            Text(verbatim: note).font(LCDFont.gothic(size: 5))
                        }
                        if !guide.checked.isEmpty {
                            Text(verbatim: guide.checked).font(LCDFont.latin(size: 4.5))
                        }
                    }
                    .offset(x: 108)
                }
            HStack(spacing: 8) {
                platformDirection(left ? forward : reverse, left: true, active: left)
                platformDirection(left ? reverse : forward, left: false, active: !left)
            }
            .padding(.horizontal, 3)
            .frame(height: 14)
            HStack(spacing: 1.6) {
                ForEach(0..<guide.cars, id: \.self) { index in
                    let selected = index == (platform.reversed ? guide.cars - car - 1 : car)
                    let carShape = PlatformCar(first: index == 0, last: index == guide.cars - 1)
                    carShape
                        .fill(Color(hex: selected ? "#F4F8B2" : "#216BB2"))
                        .overlay {
                            if selected {
                                LCDMapLabel(text: here, font: LCDFont.gothic(size: 7, weight: .bold))
                                    .padding(.leading, index == 0 ? 4 : 1)
                                    .padding(.trailing, index == guide.cars - 1 ? 4 : 1)
                            }
                        }
                        .overlay(carShape.stroke(.black.opacity(0.3), lineWidth: 0.5))
                }
            }
            .frame(width: width, height: 15)
            Rectangle().fill(Color(hex: "#145092")).frame(width: 338, height: 2.5)
            ZStack(alignment: .topLeading) {
                ForEach(guide.access.indices, id: \.self) { i in
                    let facility = guide.access[i].facility
                    VStack(spacing: 1) {
                        if facility == .stairsAndEscalator {
                            facilityIcon(.escalator)
                            facilityIcon(.stairs)
                        } else {
                            // Keisei distinguishes up-only escalators by color.
                            // The car chart does not establish the physical slope.
                            let upOnly = platform.stationID.hasPrefix("Station:Keisei.Matsudo.") &&
                                guide.access[i].escalatorDirection == .up
                            facilityIcon(facility, upOnly: upOnly)
                        }
                    }
                    .scaleEffect(x: guide.access[i].slopesDownToRight(reversed: platform.reversed) ? -1 : 1, y: 1)
                    .offset(x: (platform.reversed ? width - centers.access[i] : centers.access[i]) - 7)
                }
                ForEach(centers.ramps.indices, id: \.self) { i in
                    let x = centers.ramps[i]
                    rampIcon
                        .offset(x: (platform.reversed ? width - x : x) - 7)
                }
                ForEach(centers.restrooms.indices, id: \.self) { i in
                    let x = centers.restrooms[i]
                    HStack(spacing: 0.6) {
                        Image(systemName: "figure.stand.dress")
                            .foregroundStyle(Color(hex: "#DF6BA2"))
                            .scaleEffect(x: 0.68, y: 1)
                            .frame(width: 4.5)
                        Rectangle().fill(Color(hex: "#507598")).frame(width: 0.85, height: 9.5)
                        Image(systemName: "figure.stand")
                            .foregroundStyle(Color(hex: "#169FD0"))
                            .scaleEffect(x: 0.78, y: 1)
                            .frame(width: 4.5)
                    }
                    .font(.system(size: 8, weight: .bold))
                    .frame(width: 14, height: 14)
                    .background(.white, in: RoundedRectangle(cornerRadius: 2))
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(.gray, lineWidth: 0.6))
                    .offset(x: (platform.reversed ? width - x : x) - 7)
                }
            }
            .frame(width: width, height: 30, alignment: .topLeading)
            .padding(.top, 1.5)
            Spacer(minLength: 0)
        }
        .padding(.top, 1)
        .foregroundStyle(Self.inkBlack)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#E5F3FF"))
    }

    private func platformDirections(at stationID: String, destination: String,
                                    language: TrainLCDLanguage) -> (String, String?) {
        var forward = language.directionLabel(destination)
        let path = journey.journeyStations
        guard path.indices.contains(state.segmentFrom) else { return (forward, nil) }
        let previous = path[state.segmentFrom]
        guard previous.id != stationID else { return (forward, nil) }

        // Resolve the incoming leg independently of the screen orientation.
        for id in journey.line.id.split(separator: "+") {
            guard let line = StaticTrainData.line(withId: String(id), on: journey.serviceDay.midday),
                  let ascending = line.arrivalAscends(from: previous.id, to: stationID,
                      incomingLine: StaticTrainData.line(containingStationId: previous.id, on: journey.serviceDay.midday)) else { continue }

            // The published loop directions use Tokyo as their starting point.
            // Rotate the hub list to the platform the passenger is approaching.
            if line.id == "Railway:JR-East.Yamanote", line.isLoop,
               let index = line.stations.firstIndex(where: { $0.id == stationID }) {
                let count = line.stations.count
                func label(step: Int) -> String? {
                    let hubs = (1..<count).lazy.map { distance in
                        line.stations[(index + step * distance + count) % count]
                    }.filter { LoopLCDView.directionHubs.contains($0.name) }.prefix(2)
                    let names = hubs.map { language.name($0) }
                    guard names.count == 2 else { return nil }
                    return language.directionLabel(names.joined(separator: language.isLatin ? " & " : "・"))
                }
                let step = ascending ? 1 : -1
                if let ahead = label(step: step), let behind = label(step: -step), ahead != behind {
                    return (ahead, behind)
                }
            }

            func directionLabel(ascending: Bool) -> String? {
                guard let direction = line.directions.first(where: { $0.isAscending == ascending }) else { return nil }
                let label = language.text(direction.name)
                if language == .en, label.hasPrefix("For ") {
                    return language.directionLabel(String(label.dropFirst(4)))
                }
                return label.isEmpty ? nil : label
            }

            // At a change, the header names the passenger's stop. The arrow
            // describes the direction of travel along the incoming platform.
            if journey.lcdNextChange(state)?.id == stationID, let direction = directionLabel(ascending: ascending) {
                forward = direction
            }
            if let reverse = directionLabel(ascending: !ascending) {
                return (forward, reverse == forward ? nil : reverse)
            }
        }
        // Stations at an operator boundary can have different IDs on either side.
        let backward = language.directionLabel(language.name(previous))
        return (forward, backward == forward ? nil : backward)
    }

    private func platformDirection(_ label: String?, left: Bool, active: Bool) -> some View {
        HStack(spacing: 0) {
            if left, label != nil { platformArrow.scaleEffect(x: -1, y: 1) }
            LCDMapLabel(text: label ?? "", font: LCDFont.gothic(size: 6.5, weight: .bold),
                        color: Self.inkBlack, anchor: left ? .leading : .trailing)
            if !left, label != nil { platformArrow }
        }
        .opacity(active ? 1 : 0.16)
    }

    private var platformArrow: some View {
        Path { path in
            path.addLines([CGPoint(x: 0, y: 2.4), CGPoint(x: 4.5, y: 2.4),
                           CGPoint(x: 4.5, y: 0), CGPoint(x: 9, y: 3.8),
                           CGPoint(x: 4.5, y: 7.6), CGPoint(x: 4.5, y: 5.2),
                           CGPoint(x: 0, y: 5.2)])
            path.closeSubpath()
        }
        .fill(Self.inkBlack)
        .frame(width: 9, height: 7.6)
        .padding(.horizontal, 1)
    }

    // The two cabs slope outward at the base of the platform diagram.
    private struct PlatformCar: Shape {
        let first: Bool
        let last: Bool

        func path(in rect: CGRect) -> Path {
            let inset = min(rect.width * 0.09, rect.height * 0.16)
            var path = Path()
            path.move(to: CGPoint(x: rect.minX + (first ? inset : 0), y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - (last ? inset : 0), y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
            return path
        }
    }

    // The Keisei ramp symbol stays upright when the car order reverses.
    // Keep the wheel open around the seat and clear of the solid wedge.
    private var rampIcon: some View {
        Canvas { context, _ in
            context.fill(Path(ellipseIn: CGRect(x: 3.8, y: 1.65, width: 1.8, height: 1.8)),
                         with: .color(.white))
            var wheel = Path()
            wheel.addArc(center: CGPoint(x: 4.85, y: 8.15), radius: 2.45,
                         startAngle: .degrees(18), endAngle: .degrees(240), clockwise: false)
            context.stroke(wheel, with: .color(.white), lineWidth: 0.85)

            var rider = Path()
            rider.addLines([CGPoint(x: 4.75, y: 4.35), CGPoint(x: 5.1, y: 7.1),
                            CGPoint(x: 7.7, y: 7.1), CGPoint(x: 8.6, y: 9.15)])
            context.stroke(rider, with: .color(.white),
                           style: StrokeStyle(lineWidth: 1.38, lineCap: .round, lineJoin: .round))
            var arm = Path()
            arm.addLines([CGPoint(x: 4.8, y: 4.3), CGPoint(x: 6.25, y: 5.6), CGPoint(x: 7.7, y: 5.6)])
            context.stroke(arm, with: .color(.white),
                           style: StrokeStyle(lineWidth: 0.86, lineCap: .round, lineJoin: .round))

            var ramp = Path()
            ramp.addLines([CGPoint(x: 1.5, y: 12.4), CGPoint(x: 12.45, y: 9.7), CGPoint(x: 12.45, y: 12.4)])
            ramp.closeSubpath()
            context.fill(ramp, with: .color(.white))
        }
        .frame(width: 14, height: 14)
        .background(Color(hex: "#114D91"), in: RoundedRectangle(cornerRadius: 1.3))
        .overlay(RoundedRectangle(cornerRadius: 1.3).strokeBorder(.white, lineWidth: 0.7))
    }

    private func facilityIcon(_ facility: PlatformGuide.Facility, upOnly: Bool = false) -> some View {
        let tile = Color(hex: upOnly ? "#E52100" : "#114D91")
        return Group {
            if facility == .stairs {
                // The platform board shows two walkers on a single sloping line.
                Canvas { context, _ in
                    var slope = Path()
                    slope.move(to: CGPoint(x: 1.4, y: 12.5))
                    slope.addLine(to: CGPoint(x: 12.6, y: 6.9))
                    context.stroke(slope, with: .color(.white), lineWidth: 1.2)
                    for x: CGFloat in [4.1, 9.5] {
                        let y = 6.7 - x / 2
                        let direction: CGFloat = x < 7 ? -1 : 1
                        func point(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
                            CGPoint(x: x + dx * direction, y: y + dy)
                        }
                        context.fill(Path(ellipseIn: CGRect(x: x - 0.85, y: y - 0.85, width: 1.7, height: 1.7)),
                                     with: .color(.white))
                        func stroke(_ points: [CGPoint], _ width: CGFloat) {
                            var path = Path()
                            path.addLines(points)
                            context.stroke(path, with: .color(.white),
                                           style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                        }
                        stroke([point(0, 1.8), point(-0.2, 3.9)], 1.4)
                        stroke([point(-1.7, 3.6), point(-1, 2.4), point(0, 1.8),
                                point(1, 3), point(1.6, 3)], 0.75)
                        stroke([point(-1.2, 5.95 + direction * 0.6), point(-0.2, 3.9),
                                point(1.1, 4.5), point(1.1, 5.95 - direction * 0.55)], 1)
                    }
                }
            } else if facility == .elevator {
                Canvas { context, _ in
                    // Down on the left, up on the right. Keep the arrowheads
                    // separate from the roof at the smallest display scale.
                    var arrows = Path()
                    for x: CGFloat in [4.7, 9.3] {
                        let tip: CGFloat = x < 7 ? 5 : 1.6
                        arrows.move(to: CGPoint(x: x, y: 1.6))
                        arrows.addLine(to: CGPoint(x: x, y: 5))
                        arrows.addLines([CGPoint(x: x - 1.6, y: 3.3), CGPoint(x: x, y: tip),
                                         CGPoint(x: x + 1.6, y: 3.3)])
                    }
                    context.stroke(arrows, with: .color(.white), lineWidth: 0.9)
                    context.stroke(Path(CGRect(x: 3.3, y: 6.4, width: 7.4, height: 5.9)),
                                   with: .color(.white), lineWidth: 0.9)
                    for x: CGFloat in [5, 7, 9] {
                        context.fill(Path(ellipseIn: CGRect(x: x - 0.55, y: 7.35, width: 1.1, height: 1.1)),
                                     with: .color(.white))
                        context.fill(Path(CGRect(x: x - 0.55, y: 8.85, width: 1.1, height: 2.55)),
                                     with: .color(.white))
                    }
                }
            } else {
                Canvas { context, _ in
                    // The Jūsō panel has short, rounded landings at both ends.
                    var rail = Path()
                    rail.addLines([CGPoint(x: 3, y: 10.3), CGPoint(x: 4.5, y: 10.3),
                                   CGPoint(x: 9.7, y: 5.2), CGPoint(x: 11, y: 5.2)])
                    context.fill(Path(ellipseIn: CGRect(x: 5.4, y: 2.5, width: 1.7, height: 1.7)),
                                 with: .color(.white))
                    context.fill(Path(roundedRect: CGRect(x: 5.4, y: 4.5, width: 1.7, height: 4),
                                      cornerRadius: 0.55), with: .color(.white))
                    for (width, color) in [(3.2, Color.white), (1.45, tile)] {
                        context.stroke(rail, with: .color(color),
                                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                    }
                }
            }
        }
        .frame(width: 14, height: 14)
        .background(tile)
        .clipShape(RoundedRectangle(cornerRadius: 1.3))
        .overlay(RoundedRectangle(cornerRadius: 1.3).strokeBorder(.white, lineWidth: 0.7))
    }

    // MARK: - Header

    private func header(phase: LCDPhase, station: Station?, language: TrainLCDLanguage, kana: Bool, compact: Bool = false, platformGuide: Bool = false) -> some View {
        let change = journey.lcdNextChange(state)
        func name(_ value: String, at stop: Station?) -> String {
            guard kana else { return value }
            // A through destination may differ from the end of this leg.
            guard let stop, stop.name == value else { return Self.readings[value] ?? value }
            return reading(stop) ?? value
        }
        return HStack(spacing: 5) {
            typeTab(language: language, kana: kana)

            Group {
                if language == .ja {
                    let destination = name(change?.name ?? journey.destinationNameJa, at: change ?? journey.destinationStation)
                    let spacing: CGFloat = !kana && destination.count == 2 ? 5 : 0
                    HStack(alignment: .lastTextBaseline, spacing: 2) {
                        Text(verbatim: destination)
                            .tracking(spacing)
                            .font(LCDFont.gothic(size: 12.5, weight: .bold))
                            .padding(.trailing, -spacing)
                        Text(verbatim: change == nil ? "ゆき" : "まで")
                            .font(LCDFont.gothic(size: 8.5, weight: .bold))
                            .fixedSize()
                            .offset(y: 0.5)
                    }
                } else {
                    let destination = change.map { language.changeLabel(language.name($0)) }
                        ?? language.destinationLabel(language.destinationName(journey))
                    LCDMapLabel(text: destination, font: LCDFont.gothic(size: 11, weight: .bold),
                                color: .white, anchor: .leading)
                }
            }
            .offset(y: language == .ja ? 0.8 : 0)
            .foregroundColor(.white)
            .lineLimit(1)
            // The destination starts at 74 and the diagonal starts at 187.
            // The split-screen page has no next-station field or divider.
            .frame(maxWidth: compact ? .infinity : 110, alignment: .leading)

            if !compact && station == nil {
                Spacer(minLength: 0)
            } else if !compact {
                let showBadge = (state.currentStationIndex != nil || phase == .approaching)
                    && station.map(Self.hasBadge) == true
                Spacer(minLength: 4)
                // The Kobe header leaves a narrower gap either side of
                // the pale station panel than between the tab and destination.
                HStack(alignment: .center, spacing: language == .ja ? 2.5 : 4) {
                    Text(language.headline(phase, japanese: \.japanese))
                        .font(LCDFont.label(language, size: language == .ja ? 9 : 8.5, weight: .bold))
                        .foregroundColor(.white)
                        .offset(y: language == .ja ? 2.3 : 0)
                    HStack(spacing: 2) {
                        let tracking: CGFloat = language == .ja && station?.name.count == 2 && !kana ? 5 : 0
                        LCDMapLabel(text: station.map { name(language.name($0), at: $0) } ?? "",
                                    font: LCDFont.gothic(size: language == .ja ? 12.5 : 12, weight: .bold),
                                    color: Self.inkBlack, tracking: tracking)
                            .offset(x: tracking / 2)
                        if showBadge, let station {
                            hankyuBadge(station, size: 12)
                        }
                    }
                    .padding(.leading, 4)
                    .padding(.trailing, showBadge ? 1.5 : 4)
                    .frame(width: language == .ja ? 92 : 106, height: language == .ja ? 14 : 13)
                    .background(Color(hex: platformGuide ? "#EFFAFF" : "#D6F2FF"))
                    .clipShape(RoundedRectangle(cornerRadius: 1.5))
                    if language == .ja {
                        Text(verbatim: "です")
                            .font(LCDFont.gothic(size: 8.5, weight: .bold))
                            .foregroundColor(.white)
                            .offset(y: 2.3)
                    }
                }
                // Keep つぎは and です at their natural sizes. The destination
                // can condense without shifting the next-station panel.
                .fixedSize(horizontal: true, vertical: false)
                .padding(.trailing, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .lineLimit(1)
        .minimumScaleFactor(0.25)
        .background(Self.headerBackground(journey: journey, lineColor: lineColor, environment: environment,
                                          platformGuide: platformGuide, compact: compact))
    }

    private func typeTab(language: TrainLCDLanguage, kana: Bool) -> some View {
        let readings = [
            "普通": "ふつう", "特急": "とっきゅう", "急行": "きゅうこう", "準急": "じゅんきゅう",
            "快速": "かいそく", "快速急行": "かいそくきゅうこう", "通勤急行": "つうきんきゅうこう",
            "準特急": "じゅんとっきゅう", "通勤特急": "つうきんとっきゅう", "通勤準急": "つうきんじゅんきゅう"
        ]
        let service = journey.displayTrainType(at: state)
        let text: String
        if kana {
            text = readings[typeName] ?? typeName
        } else if language == .ko && service == .local {
            text = "보통"
        } else if language == .zh && service == .local {
            text = "普通"
        } else {
            text = language.typeName(service, local: "普通")
        }
        let tint: Color
        switch service {
        case .semiLimitedExpress, .limitedExpress, .commuterLimitedExpress, .rapidLimitedExpress: tint = Color(hex: "#BD1B20")
        case .express, .commuterExpress, .rapidExpress: tint = Color(hex: "#DF740F")
        // Hankyu's Kobe and Takarazuka service keys distinguish these from local.
        case .semiExpress, .commuterSemiExpress: tint = Color(hex: "#00834F")
        case .rapid: tint = Color(hex: "#0077BC")
        default: tint = Self.tabBlack
        }
        let shape = UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                                          bottomTrailingRadius: 3, topTrailingRadius: 3, style: .circular)
        // Keep the service legible at the same tab width, even for long English names.
        let size: CGFloat
        if language.isLatin && text.count >= 7 {
            size = 10
        } else {
            size = language == .ja && text.count == 2 ? 12.5 : 12
        }
        let tracking: CGFloat = text.count <= 2 ? 13 : 0.4
        return LCDMapLabel(text: text, font: LCDFont.gothic(size: size, weight: .heavy),
                           color: .white, tracking: tracking)
            // Canvas includes the last character’s tracking in the measured width.
            .offset(x: tracking / 2)
            .padding(.horizontal, 4)
            .frame(width: 69, height: 14.5)
            .background(shape.fill(tint))
            .overlay {
                // The left edge runs flush into the bezel, with no vertical seam.
                shape.strokeBorder(Color.white.opacity(0.8), lineWidth: 0.6)
                    .padding(.leading, -1)
                    .clipped()
            }
            .padding(.top, language == .ja ? 3 : 2)
    }

    static func headerBackground(journey: Journey, lineColor: Color, environment: EnvironmentValues,
                                 platformGuide: Bool, compact: Bool) -> some View {
        // The Kobe platform diagram has a cyan header distinct from the map blue.
        let kobe = ["神戸線", "神戸本線", "阪急神戸線", "阪急神戸本線"].contains(journey.line.name)
        let leftColor = kobe ? Color(hex: platformGuide ? "#009CDE" : "#2075E5")
            : lineColor.hsbScaled(saturation: 1, brightness: 1.27)
        let rightColor = kobe ? Color(hex: platformGuide ? "#0081C8" : "#1963C6")
            : lineColor.hsbScaled(saturation: 0.98, brightness: 1.09)
        let left = leftColor.resolve(in: environment)
        let right = rightColor.resolve(in: environment)
        let seam = rightColor.luminanceScaled(by: 0.8).resolve(in: environment)
        let peak = max(left.relativeLuminance, right.relativeLuminance)
        let scale: Float = peak > 0.24 ? 0.24 / peak : 1
        return ZStack {
            if compact {
                right.scaled(by: scale)
            } else {
                left.scaled(by: scale)
                // On the wide map the lighter band continues under the
                // station field. The platform page has its own yellow rule.
                ZStack {
                    DiagonalSplitShape(topFraction: 0.519, bottomFraction: 0.562)
                        .fill(seam.scaled(by: scale))
                    DiagonalSplitShape(topFraction: 0.522, bottomFraction: 0.565)
                        .fill(right.scaled(by: scale))
                }
                .padding(.bottom, platformGuide ? 0 : 1.5)
            }
        }
    }

    // MARK: - Route Map

    private static let captionHeight: CGFloat = 17
    private static let circleRowHeight: CGFloat = 9
    private static let lineHeight: CGFloat = 7.6
    private static let mapBottomInset: CGFloat = 2
    private static let circleCenterFromBottom: CGFloat = mapBottomInset + captionHeight + 1 + circleRowHeight / 2

    private func lineGradient(_ base: Color) -> LinearGradient {
        LinearGradient(
            stops: [
                .init(color: base.hsbScaled(saturation: 0.73, brightness: 1.32), location: 0),
                .init(color: base.hsbScaled(saturation: 0.54, brightness: 1.46), location: 0.27),
                .init(color: base.hsbScaled(saturation: 0.95, brightness: 1.23), location: 0.85),
                .init(color: base.luminanceScaled(by: 1.08), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func map(model: MapModel, language: TrainLCDLanguage, markerLit: Bool) -> some View {
        ZStack(alignment: .bottom) {
            routeLine(model: model)
                .shadow(color: .black.opacity(0.12), radius: 0.4, x: 0, y: 0.35)

            columns(model: model, language: language, markerLit: markerLit)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Self.mapBackground)
    }

    // The 12-station express and 16-station local strips have the same end pins.
    // Shorter routes need enough room for half a label column at either end.
    private static func mapSideInset(count: Int) -> CGFloat {
        let endPin: CGFloat = 19.25
        let pitch = (designWidth - 2 * endPin) / CGFloat(max(1, count - 1))
        return max(5, endPin - pitch / 2)
    }

    private func columns(model: MapModel, language: TrainLCDLanguage, markerLit: Bool) -> some View {
        let inset = Self.mapSideInset(count: model.stops.count)
        let width = (Self.designWidth - 2 * inset) / CGFloat(max(1, model.stops.count))
        return HStack(alignment: .bottom, spacing: 0) {
            ForEach(model.stops) { col in
                VStack(spacing: 1) {
                    stationName(col, language: language)
                        .frame(height: 42, alignment: .bottom)
                    stationCircle(col, markerLit: markerLit)
                        .frame(height: Self.circleRowHeight)
                    Group {
                        if col.isStop {
                            // At the last column only half a pitch and the
                            // right margin remain for the transfer names.
                            let available = col.id == model.stops.last?.id ? width / 2 + inset - 2 : width - 1
                            transferCaption(for: col.station, language: language, width: min(19, available))
                        } else { Color.clear }
                    }
                    .frame(height: Self.captionHeight, alignment: .top)
                }
                .frame(width: width)
            }
        }
        .padding(.horizontal, inset)
        .padding(.bottom, Self.mapBottomInset)
    }

    private func routeLine(model: MapModel) -> some View {
        GeometryReader { geo in
            let count = model.stops.count
            if count > 1 {
                let inset = Self.mapSideInset(count: count)
                let colWidth = (geo.size.width - 2 * inset) / CGFloat(count)
                let centerX = { (i: CGFloat) -> CGFloat in inset + colWidth * (i + 0.5) }
                let x0 = centerX(0)
                let x1 = centerX(CGFloat(count - 1))
                let originX = orientation == .right ? x0 : x1
                let y = geo.size.height - Self.circleCenterFromBottom

                let runs = LCDBandSegments.runs(model.stops.map(\.station), on: journey, fallback: lineColor)

                ZStack {
                    // A run per line ridden, so the track changes colour at a
                    // 乗り換え or a 直通 junction.
                    ForEach(Array(runs.enumerated()), id: \.offset) { _, run in
                        let shift = orientation == .right ? 0 : 1
                        let from = centerX(CGFloat(max(0, run.range.lowerBound - 1 + shift)))
                        let to = centerX(CGFloat(min(count - 1, run.range.upperBound + shift)))
                        Rectangle()
                            .fill(lineGradient(run.color))
                            .frame(width: to - from, height: Self.lineHeight)
                            .position(x: (from + to) / 2, y: y)
                    }
                    let end = orientation == .right ? x1 : x0
                    let direction: CGFloat = orientation == .right ? 1 : -1
                    if model.showsContinuation {
                        let endColor = (orientation == .right ? runs.last : runs.first)?.color ?? lineColor
                        // On the Mukonoso map the four dashes fill the margin
                        // beyond the final pin, with a narrow gap at the bezel.
                        ForEach(1...4, id: \.self) { i in
                            Rectangle()
                                .fill(lineGradient(endColor))
                                .frame(width: 1.75, height: Self.lineHeight)
                                .position(x: end + direction * (3.25 + CGFloat(i) * 3.65), y: y)
                        }
                    }
                    if itinerary == nil, let trainPos = model.trainPos {
                        let markerX = centerX(CGFloat(trainPos))
                        Rectangle()
                            .fill(lineGradient(lineColor.hsbScaled(saturation: 0.84, brightness: 1.06)))
                            .frame(width: abs(markerX - originX), height: Self.lineHeight)
                            .position(x: (originX + markerX) / 2, y: y)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func stationCircle(_ col: MapStop, markerLit: Bool) -> some View {
        if !col.isStop {
            // A faint pin on the limited express strip marks a skipped station.
            Circle().fill(.white.opacity(0.26)).frame(width: 3, height: 3)
        } else {
            stopCircle(col, markerLit: markerLit)
        }
    }

    private func stopCircle(_ col: MapStop, markerLit: Bool) -> some View {
        let markerFill = markerLit ? Self.markerRed : Color.white
        return Circle()
            .fill(col.isMarker ? markerFill : (col.isPassed ? Color(hex: "#ADD4F5") : Color.white))
            .overlay(
                Circle().stroke(
                    col.isMarker ? Color(hex: "#FFDF19") : (col.isPassed ? Self.passedGray : stationColor(col.station)),
                    lineWidth: col.isMarker ? 1.1 : 0.65
                )
            )
            .frame(width: col.isMarker ? 6 : 7, height: col.isMarker ? 6 : 7)
            .overlay {
                if col.isMarker {
                    Circle().stroke(stationColor(col.station).luminanceScaled(by: 0.66), lineWidth: 0.7)
                        .padding(-0.72)
                }
            }
    }

    @ViewBuilder
    private func stationName(_ stop: MapStop, language: TrainLCDLanguage) -> some View {
        let name = language.name(stop.station)
        // On the Shukugawa strip, bypassed four-character names occupy
        // about 21 of the 31 points used for a scheduled stop.
        let tint = stop.isStop ? (stop.isPassed ? Self.passedGray : Self.inkBlack)
                               : Self.passedGray.opacity(0.66)
        if language.isLatin {
            VStack(spacing: 0) {
                ForEach(Array(name.lcdRows(after: 11).enumerated()), id: \.offset) { _, row in
                    LCDMapLabel(text: row, font: LCDFont.latin(size: 6.8, weight: .bold),
                                color: tint, anchor: .trailing)
                        .frame(width: 42, height: 8)
                }
            }
            .rotationEffect(.degrees(90))
            .frame(width: 17, height: 42)
            // Keep the trailing edge at the pin, including on two-line names.
            .scaleEffect(stop.isStop ? 1 : 0.7, anchor: .bottom)
        } else {
            // On the Mukonoso panel, 芦屋川 uses nearly the same pitch as 武庫之荘.
            // Two-character labels keep a wider gap and sit closer to the pin.
            let pitch: CGFloat = name.count == 2 ? 10 : language == .ja && name.count == 3 ? 8.15 : 8.5
            VerticalStationName(name: name, fontSize: 7.6, weight: stop.isMarker ? .heavy : .bold,
                                charBox: pitch, availableHeight: 32, color: tint,
                                columnAnchor: .bottom, gothic: true, splitQualifier: true)
                // Express maps keep passed stops full size and shorten only bypassed labels.
                .scaleEffect(stop.isStop ? 1 : 0.7, anchor: .bottom)
                .offset(y: language == .ja && name.count == 2 ? 1 : 0.6)
        }
    }

    @ViewBuilder
    private func transferCaption(for station: Station, language: TrainLCDLanguage, width: CGFloat) -> some View {
        let transfers = transferLines(at: station)
        if transfers.isEmpty {
            Color.clear
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0.4) {
                    ForEach(transfers.prefix(2), id: \.id) { line in
                        Rectangle().fill(Color(hex: line.colorHex)).frame(width: 1.5, height: 5)
                    }
                }
                // Center the pair of branch bars on the pin at Jūsō.
                .offset(x: transfers.count > 1 ? -0.95 : 0)
                .padding(.bottom, 1.5)
                ForEach(transfers.prefix(2), id: \.id) { line in
                    LCDMapLabel(text: language.isLatin ? line.english : line.name, font: LCDFont.label(language, size: 4.8, weight: .bold),
                                color: Color(hex: line.colorHex), anchor: .leading)
                        .frame(width: width, height: 5.25)
                        // The pin lines up with the middle of the first kanji.
                        .offset(x: language.isLatin ? 0 : -1.25)
                }
            }
            .offset(x: width / 2 - 0.75)
        }
    }

    private func stationColor(_ station: Station) -> Color {
        StaticTrainData.line(containingStationId: station.id)?.trainLine.color ?? lineColor
    }

    // MARK: - Data

    private struct TransferLine {
        let id: String
        let name: String
        let english: String
        let colorHex: String
    }

    private func transferLines(at station: Station) -> [TransferLine] {
        let legIds = Set(journey.line.id.split(separator: "+").map(String.init))
        var seenNames: Set<String> = [journey.line.name]
        var result: [TransferLine] = []
        for line in StaticTrainData.trainLines(atStationId: station.id)
        where !legIds.contains(line.id) && seenNames.insert(line.name).inserted {
            result.append(TransferLine(id: line.id, name: line.name,
                                       english: line.nameEn.isEmpty ? line.name : line.nameEn,
                                       colorHex: line.colorHex))
        }
        // The Kobe Line panel uses short branch names even without a transfer feed.
        if result.isEmpty, journey.line.name.contains("神戸"),
           station.stationCode.isEmpty || station.stationCode.hasPrefix("HK") {
            switch station.name {
            case "十三":
                return [TransferLine(id: "HK-Takarazuka", name: "宝塚線", english: "Takarazuka", colorHex: "#D85B29"),
                        TransferLine(id: "HK-Kyoto", name: "京都線", english: "Kyoto", colorHex: "#008349")]
            case "塚口": return [TransferLine(id: "HK-Itami", name: "伊丹線", english: "Itami", colorHex: "#1458A5")]
            case "西宮北口": return [TransferLine(id: "HK-Imazu", name: "今津線", english: "Imazu", colorHex: "#1458A5")]
            case "夙川": return [TransferLine(id: "HK-Koyo", name: "甲陽線", english: "Koyo", colorHex: "#1458A5")]
            case "新開地": return [TransferLine(id: "Shintetsu", name: "神戸電鉄", english: "Shintetsu", colorHex: "#244884")]
            default: break
            }
        }
        return result
    }

    private struct MapStop: Identifiable {
        let id: String
        let station: Station
        let isPassed: Bool
        let isMarker: Bool
        let isStop: Bool
    }

    private struct MapModel {
        let stops: [MapStop]
        let trainPos: Double?
        let showsContinuation: Bool
        var upcoming: [Station] = []
    }

    private var mapModel: MapModel {
        let journey = itinerary?.journey ?? self.journey
        let state = itinerary?.state ?? self.state
        let (stations, focus) = journey.lcdLinearRoute(state, expand: true)
        guard stations.indices.contains(focus) else {
            return MapModel(stops: [], trainPos: nil, showsContinuation: false)
        }
        let scheduled = journey.hasSchedule ? Set(journey.service.timetable.map(\.stationId)) : []
        func served(_ station: Station) -> Bool { scheduled.isEmpty || scheduled.contains(station.id) }
        let upcoming = stations[focus...].lazy.filter { served($0) }.prefix(3)
        // GPS can advance through several skipped stations. Keep the last
        // scheduled stop in the window until the train reaches the next one.
        let ref = state.currentStationIndex == nil ? max(0, focus - 1) : focus
        let marker = stations[...ref].lastIndex(where: served) ?? ref
        let start = max(0, min(ref - 5, marker, stations.count - Self.maxStops))
        let window = Array(stations[start..<min(start + Self.maxStops, stations.count)])
        let travelPos = Double(marker - start)

        let ordered = window.enumerated().map { offset, station in
            MapStop(
                id: "\(start + offset)-\(station.id)",
                station: station,
                isPassed: start + offset < marker,
                isMarker: start + offset == marker,
                isStop: served(station)
            )
        }
        return MapModel(
            stops: orientation == .right ? ordered : ordered.reversed(),
            trainPos: orientation == .right ? travelPos : Double(window.count - 1) - travelPos,
            showsContinuation: start + window.count < stations.count || window.count == Self.maxStops,
            upcoming: Array(upcoming)
        )
    }

    private var typeName: String {
        journey.displayTrainType(at: state) == .local ? "普通" : journey.displayTrainType(at: state).displayNameJa
    }
}

private struct DiagonalSplitShape: Shape {
    let topFraction: CGFloat
    let bottomFraction: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.width * topFraction, y: 0))
        path.addLine(to: CGPoint(x: rect.width, y: 0))
        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        path.addLine(to: CGPoint(x: rect.width * bottomFraction, y: rect.height))
        path.closeSubpath()
        return path
    }
}

private extension Color.Resolved {
    var relativeLuminance: Float {
        0.2126 * linearRed + 0.7152 * linearGreen + 0.0722 * linearBlue
    }

    func scaled(by factor: Float) -> Color {
        Color(.sRGBLinear, red: Double(linearRed * factor), green: Double(linearGreen * factor),
              blue: Double(linearBlue * factor), opacity: Double(opacity))
    }
}

extension Color {
    /// The same hue and saturation with HSB brightness scaled by `factor`.
    func luminanceScaled(by factor: CGFloat) -> Color {
        hsbScaled(saturation: 1, brightness: factor)
    }

    /// The same hue with HSB saturation and brightness scaled.
    func hsbScaled(saturation satFactor: CGFloat, brightness briFactor: CGFloat) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(
            hue: h,
            saturation: min(1, max(0, s * satFactor)),
            brightness: min(1, max(0, b * briFactor)),
            opacity: a
        )
    }
}
