import SwiftUI
import Backbone

// MARK: - Keisei LCD View

/// 京成 3000/3100 series in-car LCD: a white destination strip over a deep blue
/// headline band, then a board of every remaining stop above a blue run bar.
struct KeiseiLCDView: View {
    @Environment(\.lcdItinerary) private var itinerary
    @Environment(\.lcdCar) private var lcdCar
    let journey: Journey
    let state: TrainPositionState
    let transfer: Journey.TransferDeparture?
    let walkingChange: (arrivalID: String, line: TrainLine)?
    let orientation: TrainLCDOrientation

    let wide: Bool

    // The two sizes keep a common vertical scale. The 17-inch display
    // extends the run bar by two columns without stretching its circles.
    private var designWidth: CGFloat { wide ? 480 : 360 }
    private static let designHeight: CGFloat = 270
    private static let destRowHeight: CGFloat = 37
    private static let headlineHeight: CGFloat = 45
    private static let footerHeight: CGFloat = 15
    private var maxColumns: Int { wide || hokusoOrigin ? 9 : 7 }
    private var boardInset: CGFloat { wide ? 31 : 28 }
    private static let boardTopPad: CGFloat = 5
    /// The islands on the top bar float on the chrome with a hairline gap.
    private static let islandGap: CGFloat = 2
    private var nameRowHeight: CGFloat { wide ? 86 : 85 }
    private static let badgeRowHeight: CGFloat = 15
    private static let bandHeight: CGFloat = 13
    /// The box tracks the badge above it, so the two read as one column.
    private static let stopSize = CGSize(width: 16, height: 10)
    private static let markerRed = Color(hex: "#BE2C18")
    private static let boardInk = Color(hex: "#11223F")
    // The 17-inch board uses indigo for the station rings and car number.
    private var badgeInk: Color { wide ? Color(hex: "#151F59") : Self.boardInk }
    private static let boardBackground = Color(hex: "#FDFDFF")
    private static let footerBackground = Color(hex: "#EDF0F6")

    private var headlineColor: Color { Color(hex: wide ? "#193184" : "#15305B") }

    var body: some View {
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let scale = geo.size.width / designWidth
                let language = context.language
                let originCalls = departure ? airportMapCalls() : nil
                let uenoAccess = originCalls != nil && journey.boardingStationId == "Station:Keisei.Main.KeiseiUeno"
                let boardLanguage: TrainLCDLanguage = uenoAccess ? .ja : language
                let route = serviceBoard(uenoAccess: uenoAccess, now: context.date)
                let phase = route.approachPhase ?? LCDPhase.of(journey: journey, state: state, now: context.date, nextStop: route.stops.first)
                let markerLit = state.currentStationIndex != nil || context.isLit(period: 0.5)
                let alternate = LCDLanguageRotation.secondHalf(at: context.date, reduceMotion: context.reduceMotion)
                let transferRotation = wide && !departure && phase == .next && showsTsudanumaTransfers(route)
                let showMap = wide && alternate && (departure || phase == .next)
                Group {
                    if hokusoOrigin, let destination = journey.destinationStation, route.columns.count == 9 {
                        hokusoDeparture(route, destination: destination, language: language)
                    } else if showMap, let calls = departure ? originCalls : airportMapCalls() {
                        KeiseiAirportMap(language: language, calls: calls)
                    } else if !wide, alternate, phase == .next,
                       continuesOntoAsakusa(route.stops.first) {
                        oshiagePanel(language: language)
                    } else {
                        VStack(spacing: 0) {
                            destinationRow(language: hanedaDeparture ? .ja : boardLanguage, uenoAccess: uenoAccess)
                                .frame(height: Self.destRowHeight)
                            Group {
                                if uenoAccess {
                                    accessDepartureHeadline(language: language)
                                } else if hanedaDeparture {
                                    hanedaDepartureHeadline(language: language)
                                } else if uenoMainDeparture && (language == .ja || language == .en) {
                                    uenoDepartureHeadline(language: language)
                                } else if departure {
                                    departureHeadline(language: language)
                                } else {
                                    headline(phase: phase, language: language, station: route.stops.first, transferRotation: transferRotation)
                                }
                            }
                            .frame(height: Self.headlineHeight)
                            if transferRotation && alternate {
                                tsudanumaTransfers
                            } else {
                                board(route, language: boardLanguage, markerLit: markerLit, uenoAccess: uenoAccess)
                                    .frame(maxHeight: .infinity)
                            }
                            Rectangle()
                                .fill(Self.boardInk)
                                .frame(height: 1.5)
                        }
                    }
                }
                .frame(width: designWidth, height: Self.designHeight)
                .scaleEffect(scale, anchor: .topLeading)
            }
            .aspectRatio(designWidth / Self.designHeight, contentMode: .fit)
            .modifier(LCDScreenClip())
            .modifier(LCDBezel())
        }
    }

    // Only show the airport pair when both terminals are on this train.
    private func airportMapCalls() -> Set<String>? {
        guard accessExpress, journey.hasSchedule, !journey.line.isCustom,
              change == nil,
              journey.destinationStation?.stationCode == "KS42",
              journey.service.throughDestination == nil else { return nil }
        let stops = Set(journey.service.timetable.map(\.stationId))
        // Joined timetables retain the arriving operator's ID at each boundary.
        // In particular, Keikyu's Sengakuji has no Keikyu station number.
        var codes = Set<String>()
        for station in journey.line.stations where stops.contains(station.id) {
            switch station.id {
            case "Station:Toei.Asakusa.Oshiage": codes.insert("KS45")
            default:
                if !station.keiseiDisplayCode.isEmpty { codes.insert(station.keiseiDisplayCode) }
            }
        }
        guard codes.isSuperset(of: ["KS10", "KS41", "KS42"]) else { return nil }
        return codes
    }

    // The 3000 series shows both branch directions together on approach.
    // Check the actual stopping column so a through train never advertises itself.
    private func showsTsudanumaTransfers(_ route: ServiceBoard) -> Bool {
        guard !journey.line.isCustom, let stop = route.stops.first,
              stop.id == "Station:Keisei.Main.KeiseiTsudanuma",
              let column = route.columns.first(where: { $0.station.id == stop.id && !$0.isPassed }) else { return false }
        let lines = Set(column.transfers.map(\.id))
        return lines.isSuperset(of: ["Railway:Keisei.Chiba", "Railway:Keisei.Matsudo"])
    }

    private func branchBadge(size: CGFloat, announcement: Bool = false) -> some View {
        Text(verbatim: "KS")
            .font(LCDFont.badge(size: size * (announcement ? 0.54 : 0.44), weight: .bold))
            .scaleEffect(x: announcement ? 0.72 : 1, y: 1)
            .foregroundStyle(badgeInk)
            .frame(width: size, height: size)
            .background(.white, in: Circle())
            .overlay(Circle().strokeBorder(badgeInk, lineWidth: size * (announcement ? 0.12 : 0.14)))
    }

    private var tsudanumaTransfers: some View {
        // All four scripts stay on the same page while the headline cycles.
        func direction(_ title: String, english: String, chinese: String, korean: String,
                       widths: (CGFloat, CGFloat, CGFloat), gap: CGFloat) -> some View {
            HStack(spacing: 3) {
                branchBadge(size: 24, announcement: true)
                VStack(alignment: .leading, spacing: 0) {
                    LCDMapLabel(text: title, font: LCDFont.gothic(size: 21.5, weight: .semibold),
                                color: .black, anchor: .leading)
                        .frame(height: 22)
                    // Each language is condensed independently on the longer second line.
                    HStack(spacing: gap) {
                        LCDMapLabel(text: english, font: LCDFont.latin(size: 15, weight: .medium),
                                    color: badgeInk, anchor: .leading)
                            .frame(width: widths.0)
                            .offset(x: 1, y: 0.5)
                        LCDMapLabel(text: chinese, font: LCDFont.gothic(size: 14, weight: .semibold),
                                    color: badgeInk, anchor: .leading)
                            .frame(width: widths.1)
                            .scaleEffect(x: 1, y: 0.91)
                        LCDMapLabel(text: korean, font: LCDFont.gothic(size: 15.5, weight: .semibold),
                                    color: badgeInk, anchor: .leading)
                            .frame(width: widths.2)
                            .scaleEffect(x: 1, y: 0.87)
                    }
                    .frame(height: 16)
                    .offset(y: -1)
                }
            }
            .frame(width: 389, alignment: .leading)
        }
        return VStack(spacing: 0) {
            Self.footerBackground.frame(height: 6)
            VStack(spacing: 1) {
                LCDMapLabel(text: "乗り換えのご案内", font: LCDFont.gothic(size: 18.75, weight: .semibold), color: .white)
                    .frame(height: 21)
                // KS26 gives the three scripts distinct widths.
                HStack(spacing: 16) {
                    LCDMapLabel(text: "An announcement for transfers",
                                font: LCDFont.latin(size: 17.5, weight: .medium), color: .white)
                        .frame(width: 240)
                    LCDMapLabel(text: "换车指南", font: LCDFont.gothic(size: 16, weight: .medium), color: .white)
                        .frame(width: 63)
                    LCDMapLabel(text: "환승 안내", font: LCDFont.gothic(size: 18, weight: .semibold), color: .white)
                        .frame(width: 68)
                        .scaleEffect(x: 1, y: 0.9)
                }
                .frame(height: 19)
            }
            .frame(maxWidth: .infinity).frame(height: 45).background(headlineColor)
            HStack(spacing: 8) {
                Canvas { context, _ in
                    var body = Path(roundedRect: CGRect(x: 17, y: 8, width: 38, height: 42), cornerRadius: 6)
                    // The short crossbar joins the rails below the cab.
                    body.addRect(CGRect(x: 24, y: 48, width: 24, height: 6))
                    context.fill(body, with: .color(headlineColor))
                    var rails = Path()
                    for x in [24.0, 48.0] {
                        let end: CGFloat = x < 36 ? 13 : 59
                        rails.move(to: CGPoint(x: x, y: 50))
                        rails.addLine(to: CGPoint(x: end, y: 62))
                        rails.addLine(to: CGPoint(x: end + (x < 36 ? 7 : -7), y: 62))
                        rails.addLine(to: CGPoint(x: x + (x < 36 ? 7 : -7), y: 50))
                        rails.closeSubpath()
                    }
                    context.fill(rails, with: .color(headlineColor))
                    var windows = Path(CGRect(x: 21, y: 16.5, width: 30, height: 14.5))
                    windows.addRect(CGRect(x: 29, y: 10, width: 14, height: 3.5))
                    for x in [22.5, 44.0] {
                        windows.addEllipse(in: CGRect(x: x, y: 38, width: 5, height: 5))
                    }
                    context.fill(windows, with: .color(Self.footerBackground))
                }
                .frame(width: 72, height: 69)
                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(headlineColor, lineWidth: 0.6))
                .offset(x: -0.75, y: -0.5)
                VStack(spacing: 3.5) {
                    direction("ちはら台方面", english: "for Chiharadai", chinese: "千原台方向",
                              korean: "지하라다이 방면", widths: (96, 68, 108), gap: 9)
                    direction("新鎌ヶ谷・松戸方面", english: "for Shin-Kamagaya・Matsudo", chinese: "新镰谷・松户方向",
                              korean: "신카마가야・마쓰도 방면", widths: (151, 83, 117), gap: 7)
                }
                .offset(y: -0.75)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: 1.5)
            .background(Self.footerBackground)
        }
    }

    // MARK: - Oshiage through service

    private static let asakusaRed = Color(hex: "#B43238")

    // The 15-inch 3000 series alternates its map with a multilingual
    // through-service panel before the handoff at Oshiage (KS45 / A20).
    private func continuesOntoAsakusa(_ stop: Station?) -> Bool {
        guard stop?.id == "Station:Keisei.Oshiage.Oshiage",
              !journey.line.isCustom, state.status == .onTime || state.status == .delayed,
              change?.id != stop?.id else { return false }
        // A single-line timetable ends at KS45 and carries the off-line
        // destination separately. A stitched service retains the next call.
        if journey.service.destinationStationId == stop?.id {
            return journey.service.throughDestinationName?.isEmpty == false
        }
        let calls = journey.upcomingTimetable(from: state)
        guard calls.first?.stationId == stop?.id else { return false }
        return calls.dropFirst().first?.stationId.hasPrefix("Station:Toei.Asakusa.") == true
    }

    private var destinationBadge: Station? {
        if let change { return change }
        guard let through = journey.service.throughDestination else { return journey.destinationStation }
        // A partial timetable ends at the handoff. Resolve the advertised
        // destination only within this network (Narita Airport is also JO37).
        guard !journey.line.isCustom, !through.ja.isEmpty,
              let origin = StaticTrainData.line(containingStationId: journey.service.destinationStationId,
                                                on: journey.serviceDay.midday),
              Self.throughLines.contains(origin.id) else { return nil }
        // Oshiage is A20 from Keikyu and KS45 from the Keisei side.
        let fromKeikyu = origin.id.hasPrefix("Railway:Keikyu.")
        for id in Self.throughLines {
            if fromKeikyu && id == "Railway:Keisei.Oshiage" { continue }
            if let station = StaticTrainData.line(withId: id, on: journey.serviceDay.midday)?
                .stations.first(where: { $0.name == through.ja && !$0.keiseiDisplayCode.isEmpty }) {
                return station
            }
        }
        return nil
    }

    private static let throughLines = [
        "Railway:Keisei.Main", "Railway:Keisei.Oshiage", "Railway:Toei.Asakusa",
        "Railway:Keikyu.Main", "Railway:Keikyu.Airport", "Railway:Keikyu.Kurihama",
        "Railway:Keikyu.Zushi", "Railway:Keisei.NaritaSkyAccess", "Railway:Hokuso.Hokuso",
        "Railway:Keisei.Chiba", "Railway:Keisei.Chihara", "Railway:Keisei.Matsudo",
        "Railway:Keisei.HigashiNarita", "Railway:Shibayama.Shibayama"
    ]

    // The two timetables spell the same shared stations differently.
    private func displayName(_ station: Station, _ language: TrainLCDLanguage) -> String {
        if language == .en {
            switch (station.stationCode, station.name) {
            case ("KS10", "京成高砂"): return "Keisei-Takasago"
            // Older Matsudo journey snapshots used a space at this interchange.
            case ("KS26", "京成津田沼") where station.nameEn == "Keisei Tsudanuma": return "Keisei-Tsudanuma"
            case ("HS12", "千葉ニュータウン中央"): return "Chiba Newtown Chūō"
            case ("HS14", "印旛日本医大"): return "Imba-Nihon-idai"
            default: break
            }
        }
        if language == .zh, hanedaDeparture, let name = Self.hanedaChineseNames[station.stationCode] {
            return name
        }
        return language.name(station)
    }

    private func displayDestination(_ language: TrainLCDLanguage) -> String {
        if let change { return displayName(change, language) }
        if let through = journey.service.throughDestination {
            // Through headsigns can use a different romanization from the
            // same stop on the board. Keep all other timetable wording.
            if language == .en, ["京成高砂", "京成津田沼", "印旛日本医大"].contains(through.ja),
               let station = destinationBadge {
                return displayName(station, language)
            }
        } else if let station = journey.destinationStation {
            return displayName(station, language)
        }
        return language.destinationName(journey)
    }

    private func oshiagePanel(language: TrainLCDLanguage) -> some View {
        let navy = Self.boardInk
        let red = Self.asakusaRed
        let english = language.isLatin
        let destination = displayDestination(language)
        let spaced = language == .ja && destination.count == 3
        let name = spaced ? destination.map(String.init).joined(separator: "　") : destination
        let title = language.destinationSuffix(japanese: change == nil ? "行" : "まで")
        let left = orientation == .left
        let incomingX: CGFloat = left ? 264 : 96
        let outgoingX: CGFloat = left ? 96 : 264
        return ZStack {
            Self.boardBackground
            headlineColor.frame(height: 82).position(x: 180, y: 41)
            LCDMapLabel(text: plateText(language).replacingOccurrences(of: "\n", with: " "),
                        font: LCDFont.gothic(size: 18, weight: .bold), color: .white)
                .frame(width: 44, height: 23).frame(width: 51).background(activeType == .rapid ? Color(hex: "#CA3941") : typeColor).position(x: 33, y: 15)
            HStack(spacing: 4) {
                if let station = destinationBadge {
                    scaledStationBadge(station, dimension: 17)
                }
                LCDMapLabel(text: english ? (change == nil ? "for " : "to ") + name : name,
                            font: LCDFont.gothic(size: 18, weight: .bold), color: navy)
                    // The A01 panel spaces the three kanji at a 32-point pitch.
                    .frame(width: spaced ? 81 : min(english ? 195 : 174, CGFloat(name.count) * 18), height: 23)
                if !english {
                    Text(verbatim: title).font(LCDFont.gothic(size: 11, weight: .bold)).foregroundStyle(navy)
                        .offset(y: 2)
                }
            }
            .offset(x: spaced ? -5 : 0)
            .frame(width: 236, height: 23).background(Self.boardBackground).position(x: 180, y: 15)
            HStack(alignment: .lastTextBaseline, spacing: 1) {
                if english {
                    LCDMapLabel(text: "Car \(lcdCar.number)", font: LCDFont.latin(size: 14, weight: .bold), color: navy)
                } else {
                    Text(verbatim: String(lcdCar.number)).font(LCDFont.latin(size: 19, weight: .bold))
                    Text(verbatim: language.carLabel).font(LCDFont.label(language, size: 11, weight: .bold))
                }
            }
            .foregroundStyle(navy)
            .frame(width: 46, height: 23).background(Self.boardBackground).position(x: 324, y: 15)
            Rectangle().fill(red).frame(width: 58, height: 1).position(x: 29, y: 50)
            LCDMapLabel(text: phaseLabel(.next, language: language), font: LCDFont.label(language, size: 14, weight: .bold), color: .white)
                .frame(width: 54, height: 18).position(x: 34, y: 68)
            junctionBadges(size: 42).position(x: 106, y: 58)
            LCDMapLabel(text: english ? "Oshiage" : language == .ko ? "오시아게" : "押　上",
                        font: LCDFont.label(language, size: english ? 28 : 32, weight: .semibold), color: .white,
                        tracking: language == .ja || language == .zh ? 2 : 0)
                .frame(width: 136, height: 35).position(x: 222, y: english ? 43 : 44)
            LCDMapLabel(text: english ? "(SKYTREE)" : language == .ko ? "(스카이트리 앞)" : language == .zh ? "（晴空塔前）" : "（スカイツリー前）",
                        font: LCDFont.gothic(size: 18, weight: .semibold), color: .white)
                .frame(width: 150, height: 20).position(x: 222, y: 71)
            Rectangle().fill(red).frame(width: 47, height: 1).position(x: 324, y: 50)
            // The aircraft is a side profile with a swept tail on the red rule.
            Path { path in
                path.addLines([CGPoint(x: 313, y: 44), CGPoint(x: 316, y: 44),
                               CGPoint(x: 321, y: 48), CGPoint(x: 332, y: 48)])
                path.addQuadCurve(to: CGPoint(x: 337, y: 50), control: CGPoint(x: 335, y: 48))
                path.addLine(to: CGPoint(x: 327, y: 51))
                path.addLine(to: CGPoint(x: 320, y: 54))
                path.addLine(to: CGPoint(x: 317, y: 54))
                path.addLine(to: CGPoint(x: 321, y: 51))
                path.addLine(to: CGPoint(x: 316, y: 50))
                path.closeSubpath()
            }
            .fill(red)
            .accessibilityHidden(true)
            if language == .ja {
                Text(verbatim: "です").font(LCDFont.gothic(size: 14, weight: .bold)).foregroundStyle(.white).position(x: 316, y: 68)
            }
            LCDMapLabel(text: "押上から都営浅草線に乗り入れます。", font: LCDFont.gothic(size: 17.5, weight: .bold), color: navy)
                .frame(width: 291, height: 23).position(x: 180, y: 106)
            LCDMapLabel(text: "This train provides direct service to the Toei Asakusa Line from Oshiage.",
                        font: LCDFont.latin(size: 9, weight: .bold), color: navy)
                .frame(width: 292, height: 12).position(x: 180, y: 122)
            LCDMapLabel(text: "从押上开始电车驶入都营浅草线。 / 오시아게에서 도영 아사쿠사선과 직통 운행합니다.",
                        font: LCDFont.gothic(size: 9.6, weight: .semibold), color: navy)
                .frame(width: 342, height: 13).position(x: 180, y: 134)
            Text(verbatim: "押上").font(LCDFont.gothic(size: 17, weight: .bold)).position(x: 180, y: 162)
            LCDMapLabel(text: "Oshiage / 押上 / 오시아게", font: LCDFont.gothic(size: 9, weight: .bold))
                .frame(width: 76, height: 12).position(x: 180, y: 176)
            junctionBadges(size: 18.5, reversed: left).position(x: 180, y: 190.5)
            HStack(spacing: 0) {
                navy.frame(width: 180)
                LCDPositionArrow(left: false, moving: false, depth: 0.055).fill(red).frame(width: 164)
            }
            .frame(height: 22).scaleEffect(x: left ? -1 : 1, y: 1).position(x: left ? 188 : 172, y: 211)
            Color.white.frame(width: 25, height: 15).position(x: 180, y: 211)
            junctionCaption("京成線", "Keisei Line / 京成线 / 게이세이선", color: navy, left: left)
                .position(x: incomingX, y: 234)
            junctionCaption("都営浅草線", "Toei Asakusa Line / 都营浅草线 / 도영 아사쿠사선", color: red, left: !left)
                .position(x: outgoingX, y: 234)
        }
        .frame(width: 360, height: 270)
        .foregroundStyle(.black)
    }

    // A through train serves both station numbers. A terminating train
    // or a passenger transfer only serves its own side of the junction.
    private func showsOshiagePair(_ station: Station) -> Bool {
        guard station.id == "Station:Toei.Asakusa.Oshiage" || station.id == "Station:Keisei.Oshiage.Oshiage",
              !journey.line.isCustom, !journey.transferStationIds.contains(station.id) else { return false }
        let lines = journey.line.id.split(separator: "+")
        if lines.contains("Railway:Toei.Asakusa") && lines.contains("Railway:Keisei.Oshiage") { return true }
        return journey.service.destinationStationId == station.id &&
            journey.service.throughDestinationName?.isEmpty == false
    }

    private func junctionBadges(size: CGFloat, reversed: Bool = false) -> some View {
        // Only the pair over the route follows the two colored segments.
        // Keep both codes readable when the arrow points left.
        let keisei = stationRing("KS45", dimension: size, ink: Self.boardInk)
        let asakusa = stationRing("A20", dimension: size, ink: Self.asakusaRed)
        return HStack(spacing: size * 0.1) {
            (reversed ? asakusa : keisei)
                .overlay(Circle().stroke(.white, lineWidth: size / 60))
            (reversed ? keisei : asakusa)
                .overlay(Circle().stroke(.white, lineWidth: size / 60))
        }
    }

    private func junctionCaption(_ name: String, _ translations: String, color: Color, left: Bool) -> some View {
        VStack(spacing: 0) {
            LCDMapLabel(text: name, font: LCDFont.gothic(size: 12, weight: .heavy), color: color,
                        anchor: left ? .leading : .trailing).frame(height: 14)
            LCDMapLabel(text: translations, font: LCDFont.gothic(size: 9.5, weight: .bold), color: color,
                        anchor: left ? .leading : .trailing)
                .frame(width: name == "京成線" ? 107 : 140, height: 10)
                .frame(maxWidth: .infinity, alignment: left ? .leading : .trailing)
        }
        .frame(width: 140)
    }

    // MARK: - Destination row

    /// Three islands — type, destination, car — floating on the chrome blue.
    private func destinationRow(language: TrainLCDLanguage, uenoAccess: Bool) -> some View {
        HStack(spacing: Self.islandGap) {
            if uenoAccess {
                VStack(spacing: 0) {
                    LCDMapLabel(text: "アクセス特急", font: LCDFont.gothic(size: 19, weight: .bold), color: .white)
                        .frame(width: 76, height: 21)
                    LCDMapLabel(text: "Access特急", font: LCDFont.gothic(size: 10, weight: .semibold), color: .white)
                        .frame(width: 70, height: 11)
                }
                .frame(width: 80, height: 33)
                .background(typeColor)
            } else {
                typePlate(language: language)
            }
            if departure {
                Self.boardBackground.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                destinationIsland(language: language)
            }
            carBox(language: language)
        }
        .padding(.horizontal, Self.islandGap)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(headlineColor)
    }

    // Only the 17-inch reference shows the blank upper island at origin.
    // Boarding an already-running train must still show the current station.
    private var departure: Bool {
        guard wide, journey.service.originatesAtStart, state.status != .arrived,
              state.currentStationIndex == 0 || state.status == .notStarted,
              let origin = journey.service.timetable.first else { return false }
        return origin.stationId == journey.boardingStationId
    }

    // At the airport the Main Line and Sky Access use distinct departure boards.
    private var naritaMainDeparture: Bool {
        departure && !journey.isKeiseiSkyliner && journey.boardingStationId == "Station:Keisei.Main.NaritaAirport"
    }

    private var uenoMainDeparture: Bool {
        naritaMainDeparture && change == nil &&
            journey.service.destinationStationId == "Station:Keisei.Main.KeiseiUeno" &&
            journey.service.throughDestinationName?.isEmpty != false
    }

    // Adapt the 3700 series English wording to the 3000 series departure header.
    private func uenoDepartureHeadline(language: TrainLCDLanguage) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(Self.markerRed).frame(width: 26, height: 1.5).offset(y: 4)
            if let station = destinationBadge {
                outlinedBadge(station, dimension: 43, outline: .white, width: 0.75)
            }
            VStack(spacing: 0) {
                Text(verbatim: language.isLatin ? "京成本線経由 / via Keisei Main Line" : "京成本線経由 / けいせいほんせんけいゆ")
                    .font(LCDFont.label(language, size: 10, weight: .bold))
                    .frame(height: 13)
                    .offset(x: -14)
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(verbatim: "上　野").font(LCDFont.gothic(size: 30, weight: .bold))
                    Text(verbatim: "行").font(LCDFont.gothic(size: 22, weight: .bold))
                    Spacer(minLength: 8)
                    if language.isLatin {
                        Text(verbatim: "for").font(LCDFont.latin(size: 14, weight: .medium))
                        Text(verbatim: "Ueno").font(LCDFont.latin(size: 26, weight: .semibold))
                    } else {
                        Text(verbatim: "う え の").font(LCDFont.gothic(size: 21, weight: .semibold))
                        Text(verbatim: "ゆき").font(LCDFont.gothic(size: 14, weight: .bold))
                    }
                }
                .frame(height: 31)
            }
            .padding(.horizontal, 35)
        }
        .lineLimit(1)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(headlineColor)
    }

    // Keisei company guide 2020, p. 35. The two terminal rings and Japanese
    // route stay in place as the secondary destination changes language.
    private func accessDepartureHeadline(language: TrainLCDLanguage) -> some View {
        let via = switch language {
        case .ja: "なりたスカイアクセスせんけいゆ"
        case .en: "via Narita SKY ACCESS Line"
        case .ko: "나리타 스카이 액세스선 경유"
        case .zh: "经由成田SKY ACCESS线"
        }
        let subtitle = switch language {
        case .ja: "なりたくうこう ゆき"
        case .en: "for Narita Airport"
        case .ko: "나리타공항 행"
        case .zh: "开往 成田机场"
        }
        return HStack(spacing: 0) {
            Self.markerRed.frame(width: 28, height: 1.5).offset(y: 4)
            HStack(spacing: 3) {
                ForEach(["KS41", "KS42"], id: \.self) { code in
                    stationRing(code, dimension: 39, ink: badgeInk)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 0.8).padding(-0.8))
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                LCDMapLabel(text: "成田スカイアクセス線経由 / \(via)",
                            font: LCDFont.gothic(size: 10, weight: .bold), color: .white, anchor: .leading)
                    .frame(width: 293, height: 13).padding(.leading, 12)
                HStack(alignment: .bottom, spacing: 8) {
                    Text(verbatim: "成田空港").font(LCDFont.gothic(size: 30, weight: .bold))
                    Text(verbatim: "行").font(LCDFont.gothic(size: 22, weight: .bold))
                    Spacer(minLength: 4)
                    LCDMapLabel(text: subtitle, font: LCDFont.gothic(size: 20, weight: .semibold),
                                color: .white, anchor: .trailing)
                        .frame(width: 160, height: 24)
                }.frame(height: 31)
            }
            .padding(.leading, 15).padding(.trailing, 23)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(headlineColor)
    }

    // Hokuso safety report 2024, p. 11. This older 4:3 departure screen
    // fits nine stops and branches the transfer strip off the origin marker.
    private var hokusoOrigin: Bool {
        !wide && journey.line.id == "Railway:Hokuso.Hokuso" &&
            journey.boardingStationId == "Station:Hokuso.Hokuso.KS10" &&
            journey.service.destinationStationId == "Station:Hokuso.Hokuso.HS14" &&
            journey.service.throughDestination == nil && journey.transferStationIds.isEmpty &&
            journey.service.trainType == .local && journey.service.originatesAtStart &&
            journey.service.timetable.first?.stationId == journey.boardingStationId &&
            state.status != .arrived && (state.currentStationIndex == 0 || state.status == .notStarted)
    }

    private func hokusoDeparture(_ route: ServiceBoard, destination: Station, language: TrainLCDLanguage) -> some View {
        let blue = Color(hex: "#185A9B")
        let cyan = Color(hex: "#009BC6")
        let font = LCDFont.label(language, size: 17, weight: .bold)
        return VStack(spacing: 0) {
            HStack(spacing: 2) {
                LCDMapLabel(text: plateText(language), font: font, color: .white)
                    .padding(.horizontal, 3)
                    .frame(width: 48, height: 23).background(typeColor)
                Self.boardBackground
                HStack(spacing: 1) {
                    if language.isLatin {
                        Text(verbatim: "Car").font(LCDFont.latin(size: 10))
                    }
                    Text(verbatim: String(lcdCar.number)).font(LCDFont.latin(size: 18))
                    if !language.isLatin {
                        Text(verbatim: language.carLabel).font(LCDFont.label(language, size: 10, weight: .medium))
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: 44, height: 23).foregroundStyle(Self.boardInk).background(Self.boardBackground)
            }
            .frame(height: 23).padding(.horizontal, 12).padding(.vertical, 2).background(blue)
            HStack(spacing: 0) {
                Self.markerRed.frame(width: 61, height: 1.3).offset(y: -6)
                stationRing(destination.stationCode, dimension: 41, ink: cyan)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 0.7).padding(-0.7))
                    .offset(y: 3)
                if language == .ja {
                    LCDMapLabel(text: destination.name, font: LCDFont.gothic(size: 37, weight: .semibold), color: .white)
                        .frame(width: 154, height: 46)
                        .padding(.leading, 11)
                        .offset(y: 2)
                    Text(verbatim: "行").font(LCDFont.gothic(size: 20, weight: .semibold))
                        .offset(y: 10)
                    VStack(spacing: 6) {
                        Self.markerRed.frame(width: 44, height: 1.3)
                        Text(verbatim: "です").font(LCDFont.gothic(size: 14, weight: .semibold))
                    }.padding(.leading, 6).offset(y: 8)
                } else {
                    let name = displayName(destination, language)
                    let title = language.isLatin ? "for " + name : name + " " + language.destinationSuffix(japanese: "行")
                    LCDMapLabel(text: title, font: language.isLatin ? LCDFont.latin(size: 26, weight: .bold)
                                : LCDFont.gothic(size: 28, weight: .bold), color: .white)
                        .padding(.horizontal, 12)
                }
            }
            .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 55, maxHeight: 55, alignment: .leading).background(blue)
            HStack(spacing: 0) {
                ForEach(route.columns) { col in
                    VStack(spacing: 0) {
                        VerticalStationName(name: col.station.name, fontSize: 18, weight: .medium,
                                            charBox: 21, availableHeight: 84, color: .black, columnAnchor: .top,
                                            justifiedSingle: true, gothic: true, customColumns: [col.station.name])
                            .frame(height: 84)
                        stationRing(col.station.stationCode, dimension: 14,
                                    ink: col.station.stationCode == "KS10" ? badgeInk : cyan)
                    }.frame(width: 36)
                }
            }.padding(.top, 8).padding(.bottom, 3)
            HStack(spacing: 0) {
                ForEach(route.columns) { col in
                    Rectangle().fill(col.id == journey.boardingStationId ? Self.markerRed : .white)
                        .frame(width: 14, height: 11).frame(width: 36)
                }
            }.frame(maxWidth: .infinity, minHeight: 14, maxHeight: 14).background(blue)
            hokusoTransferStrip(route, language: language, blue: blue)
        }.background(Self.boardBackground)
    }

    private func hokusoTransferStrip(_ route: ServiceBoard, language: TrainLCDLanguage, blue: Color) -> some View {
        let right = orientation == .right
        let origin = route.columns.first { $0.station.id == journey.boardingStationId }
        let names = origin.map { stop in
            stop.transfers.map { transferCaption($0, at: stop.station, language: language) }
        } ?? []
        return ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: 44, y: 0))
                path.addLine(to: CGPoint(x: 58, y: 0))
                path.addLine(to: CGPoint(x: 99, y: 42))
                path.addLine(to: CGPoint(x: 360, y: 42))
                path.addLine(to: CGPoint(x: 360, y: 57))
                path.addLine(to: CGPoint(x: 92, y: 57))
                path.closeSubpath()
            }
            .fill(LinearGradient(colors: [Self.boardBackground, blue], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.6)))
            .overlay {
                Path { edges in
                    edges.move(to: CGPoint(x: 44, y: 0))
                    edges.addLine(to: CGPoint(x: 92, y: 57))
                    edges.move(to: CGPoint(x: 58, y: 0))
                    edges.addLine(to: CGPoint(x: 99, y: 42))
                }.stroke(blue, lineWidth: 1)
            }
            .scaleEffect(x: right ? 1 : -1)
            HStack(alignment: .top, spacing: 0) {
                ForEach(route.columns) { col in
                    let first = col.id == journey.boardingStationId
                    let lines = col.transfers.filter { first || $0.id != "Railway:Keisei.NaritaSkyAccess" }
                    let rows = lines.map { captionRows($0, at: col.station, language: language) }
                    let step = min(9, (first ? 44 : 30) / CGFloat(max(1, rows.joined().count)))
                    VStack(spacing: 0) {
                        if !lines.isEmpty {
                            transferIcon
                            ForEach(lines.indices, id: \.self) { index in
                                let line = lines[index]
                                HStack(alignment: .top, spacing: 0.5) {
                                    if let mark = LCDOperatorMark(line: line, size: step - 1) {
                                        mark
                                    } else if line.hasLCDLineSymbol {
                                        LineSymbolBadge(symbol: line.lineSymbol, color: line.color, dimension: step - 1,
                                                        styleOverride: line.badgeStyleId, lineId: line.id)
                                    }
                                    VStack(spacing: 0) {
                                        ForEach(rows[index].indices, id: \.self) { row in
                                            LCDMapLabel(text: rows[index][row],
                                                        font: LCDFont.gothic(size: step - 0.5, weight: .bold),
                                                        color: .black, anchor: .leading)
                                                .frame(height: step)
                                        }
                                    }
                                }
                                .frame(width: first ? 46 : 42)
                                .offset(x: first ? (right ? -5 : 5) : 0)
                            }
                        }
                    }.frame(width: 36, alignment: .top)
                }
            }.padding(.horizontal, 18).padding(.top, 1)
            HStack(spacing: 3) {
                Text(verbatim: "!").font(LCDFont.latin(size: 8, weight: .bold)).foregroundStyle(blue)
                    .frame(width: 9, height: 9).background(Color.orange, in: Circle())
                LCDMapLabel(text: ([language.transferLabel] + names).joined(separator: "  "),
                            font: LCDFont.gothic(size: 10, weight: .bold), color: .white, anchor: .leading)
            }
            .frame(width: 253, height: 15).offset(x: right ? 102 : 5, y: 42)
        }.frame(width: 360, height: 65)
    }

    // Hokuso safety report 2026, p. 12. The departing local shows both
    // airport terminals and keeps the Japanese headline during translation.
    private var hanedaDeparture: Bool {
        departure && change == nil && journey.boardingStationId.hasPrefix("Station:Hokuso.Hokuso.") &&
            journey.destinationNameJa == "羽田空港第1・第2ターミナル"
    }

    private func hanedaDepartureHeadline(language: TrainLCDLanguage) -> some View {
        let translation = switch language {
        case .ja: "はねだくうこう ゆき"
        case .en: "for Haneda Airport"
        case .ko: "하네다공항 행"
        case .zh: "开往 羽田机场"
        }
        return HStack(spacing: 0) {
            Self.markerRed.frame(width: 30, height: 1.5).offset(y: 4)
            HStack(spacing: 3) {
                ForEach(["KK16", "KK17"], id: \.self) { code in
                    stationRing(code, dimension: 43, ink: Color(hex: "#009ACB"))
                        .overlay(Circle().strokeBorder(.white, lineWidth: 0.7).padding(-0.7))
                }
            }
            HStack(alignment: .lastTextBaseline, spacing: 9) {
                Text(verbatim: "羽田空港").font(LCDFont.gothic(size: 37, weight: .bold))
                Text(verbatim: "行").font(LCDFont.gothic(size: 28, weight: .bold))
            }
            .foregroundStyle(.white)
            .fixedSize()
            .padding(.horizontal, 6)
            LCDMapLabel(text: translation, font: language.isLatin ? LCDFont.latin(size: 23, weight: .bold)
                        : LCDFont.gothic(size: 24, weight: .semibold), color: .white, anchor: .trailing)
                .frame(height: 29)
                .offset(y: 6)
                .padding(.trailing, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(headlineColor)
    }

    private func departureHeadline(language: TrainLCDLanguage) -> some View {
        let destination = displayDestination(language)
        let reading = language == .ja ? LCDStationReadings.keisei[destination] : nil
        return HStack(spacing: 4) {
            if language.isLatin {
                Text(verbatim: change == nil ? "for" : "to")
                    .font(LCDFont.latin(size: 14, weight: .bold))
                    .frame(width: 28)
            } else {
                Rectangle().fill(Self.markerRed).frame(width: 26, height: 1.5).offset(y: 4)
            }
            if let station = destinationBadge, !station.keiseiDisplayCode.isEmpty {
                outlinedBadge(station, dimension: 43, outline: .white, width: 0.75)
            }
            LCDMapLabel(text: destination,
                        font: language.isLatin ? LCDFont.latin(size: 34, weight: .bold)
                                               : LCDFont.gothic(size: 43, weight: .semibold),
                        color: .white, anchor: .leading)
                // Reserve four full-width kanji before fitting the reading into the remaining space.
                .frame(width: reading == nil ? nil : min(168, CGFloat(destination.count) * 42))
            if !language.isLatin {
                Text(verbatim: language.destinationSuffix(japanese: change == nil ? "行" : "まで"))
                    .font(LCDFont.label(language, size: 29, weight: .bold))
                    .padding(.horizontal, reading == nil ? 0 : 6)
                    .offset(y: 5.5)
            }
            if let reading {
                LCDMapLabel(text: reading, font: LCDFont.gothic(size: 29, weight: .semibold),
                            color: .white, anchor: .leading)
                    .frame(maxWidth: CGFloat(reading.count) * 26)
                    .offset(y: 7)
                Text(verbatim: change == nil ? "ゆき" : "まで")
                    .font(LCDFont.gothic(size: 18, weight: .semibold))
                    .offset(y: 12)
            }
        }
        .lineLimit(1)
        .foregroundStyle(.white)
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(headlineColor)
    }

    private var change: Station? { journey.lcdNextChange(state) }

    private func destinationIsland(language: TrainLCDLanguage) -> some View {
        let destinationName = change?.name ?? journey.destinationNameJa
        let reading = language == .ja ? LCDStationReadings.keisei[destinationName] : nil
        // On the wide panel the station and 行 sit on the same lower baseline.
        // Let the reading absorb the tighter spacing before the car box.
        let wideReading = wide && reading != nil
        // The 15-inch board fits four kanji tightly against 行, with the
        // reading on the same baseline as the destination at Funabashi.
        let compactReading = !wide && reading != nil
        return HStack(spacing: 4) {
            if let destination = destinationBadge,
               !destination.keiseiDisplayCode.isEmpty {
                let badge = outlinedBadge(destination, dimension: 26.5, outline: .white, width: 1)
                if wideReading {
                    badge.scaleEffect(x: 1.07, y: 1).offset(x: 4, y: 1)
                } else {
                    badge.offset(x: compactReading ? 1 : 0)
                }
            }
            HStack(alignment: .center, spacing: compactReading ? 0.25 : 3) {
                if language.isLatin {
                    Text(verbatim: change == nil ? "for" : "to")
                        .font(LCDFont.latin(size: 10, weight: .bold))
                        .foregroundColor(Self.boardInk)
                }
                // Without a reading the destination can use the rest of the island.
                let localizedName = displayDestination(language)
                let nameWidth = CGFloat(localizedName.count) * (wideReading ? 31 : compactReading ? 25.75 : 25)
                let expand = !language.isLatin && reading == nil
                LCDMapLabel(text: localizedName,
                            font: language.isLatin ? LCDFont.latin(size: 20, weight: .bold)
                                                   : LCDFont.gothic(size: reading != nil ? 29.5 : 28, weight: .semibold),
                            color: Self.boardInk, anchor: .leading)
                    .frame(width: language.isLatin || expand ? nil : min(wide ? 124 : 103, nameWidth))
                    .frame(maxWidth: expand ? nameWidth : nil)
                    .frame(height: 25)
                    .padding(.leading, wideReading ? 12 : 0)
                    .offset(y: wideReading ? 1 : 0)
                if !language.isLatin {
                    Text(verbatim: language.destinationSuffix(japanese: change == nil ? "行" : "まで"))
                        .font(LCDFont.label(language, size: wideReading ? 22 : compactReading ? 21 : 20, weight: .semibold))
                        .fixedSize()
                        .foregroundColor(Self.boardInk)
                        .offset(y: wideReading ? 4 : compactReading ? 3.5 : 5)
                }
                if let reading {
                    // On the 15-inch display the small kana suffix abuts the
                    // reading and shares its baseline even when space is tight.
                    HStack(spacing: wide ? 3 : 0.5) {
                        LCDMapLabel(text: reading, font: LCDFont.gothic(size: wide ? 17 : 16.75, weight: .medium),
                                    color: Self.boardInk, anchor: .leading)
                            .frame(maxWidth: CGFloat(reading.count) * 17, maxHeight: 19)
                            .padding(.leading, wide ? 9 : 0)
                            .padding(.trailing, wide ? 9 : 0)
                            .offset(y: wide ? 7 : 6.25)
                        LCDMapLabel(text: change == nil ? "ゆき" : "まで",
                                    font: LCDFont.gothic(size: wide ? 12 : 13, weight: .medium),
                                    color: Self.boardInk, anchor: .leading)
                            .frame(width: wide ? 22 : 17, height: 15)
                            .offset(y: wide ? 8.5 : 8)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Self.boardBackground)
    }

    private var activeType: TrainService.TrainType {
        transfer?.trainType ?? journey.displayTrainType(at: state)
    }

    private var accessExpress: Bool {
        activeType.isAccessExpress(on: journey.airportServiceLine(at: state))
    }

    private var airportRapid: Bool {
        activeType == .rapidLimitedExpress && journey.airportServiceLine(at: state) == "Railway:Toei.Asakusa"
    }

    private func plateText(_ language: TrainLCDLanguage) -> String {
        if journey.isKeiseiSkyliner {
            switch language {
            case .ja: return "スカイライナー"
            case .ko: return "스카이라이너"
            case .en, .zh: return "Skyliner"
            }
        }
        if airportRapid {
            switch language {
            case .ja: return "エアポート\n快特"
            case .en: return "Airport\nLtd. Exp."
            case .ko: return "공항\n쾌특"
            case .zh: return "机场\n快特"
            }
        }
        if accessExpress {
            switch language {
            case .ja: return "アクセス\n特急"
            case .en: return "Access\nExpress"
            case .ko: return "액세스\n특급"
            case .zh: return "Access\n特快"
            }
        }
        // Keisei's stops guide distinguishes green and red Limited Express by color.
        let line = journey.airportServiceLine(at: state)
        if line.hasPrefix("Railway:Keisei.") || line.hasPrefix("Railway:Hokuso.") {
            switch (activeType, language) {
            case (.local, .zh): return "慢车"
            case (.rapidLimitedExpress, .ja): return "快速特急"
            case (.rapidLimitedExpress, .en): return "Limited Express"
            case (.rapidLimitedExpress, .ko): return "쾌속특급"
            case (.rapidLimitedExpress, .zh): return "快车特快"
            case (.limitedExpress, .zh): return "特快"
            case (.rapid, .zh): return "快车"
            case (.commuterLimitedExpress, .en): return "Commuter Express"
            case (.commuterLimitedExpress, .zh): return "通勤特快"
            default: break
            }
        }
        if activeType == .local {
            switch language {
            case .ja, .zh: return "普通"
            case .ko: return "보통"
            case .en: return "Local"
            }
        }
        return language.typeName(activeType)
    }

    private func typePlate(language: TrainLCDLanguage) -> some View {
        let typeName = plateText(language)
        let twoLines = typeName.contains("\n")
        let kana = ["急行": "きゅうこう", "特急": "とっきゅう", "普通": "ふつう", "快速": "かいそく",
                    "快特": "かいとく", "快速特急": "かいそくとっきゅう", "通勤特急": "つうきんとっきゅう"]
        return VStack(spacing: 0) {
            if journey.isKeiseiSkyliner {
                LCDMapLabel(text: typeName, font: language == .en || language == .zh
                            ? LCDFont.latin(size: 13, weight: .bold)
                            : LCDFont.gothic(size: 14, weight: .bold), color: .white)
                    .frame(height: 21)
            } else if language == .ja, !twoLines, let reading = kana[typeName] {
                if typeName.count == 2 {
                    HStack(spacing: wide ? 22 : 7) {
                        Text(verbatim: String(typeName.prefix(1)))
                        Text(verbatim: String(typeName.suffix(1)))
                    }
                    .font(LCDFont.gothic(size: 20, weight: .bold))
                    .fixedSize()
                    .frame(height: 20)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: typeName))
                } else {
                    LCDMapLabel(text: typeName, font: LCDFont.gothic(size: 20, weight: .bold), color: .white)
                        .frame(height: 20)
                }
                LCDMapLabel(text: reading, font: LCDFont.gothic(size: 11.5, weight: .semibold), color: .white)
                    .frame(height: 11)
            } else {
                Text(verbatim: typeName)
                    .font(language.isLatin ? LCDFont.latin(size: 11, weight: .bold)
                          : LCDFont.gothic(size: twoLines ? 12 : (wide ? 19 : 17), weight: .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(language.isLatin || twoLines ? 2 : 1)
                    .lineSpacing(-1)
            }
        }
            .minimumScaleFactor(0.6)
            .foregroundColor(.white)
            .padding(.horizontal, 3)
            .frame(width: wide ? 80 : 58)
            .frame(maxHeight: .infinity)
            .background(typeColor)
            .overlay(Rectangle().strokeBorder(Color.white, lineWidth: 0.8))
    }

    private func carBox(language: TrainLCDLanguage) -> some View {
        VStack(spacing: -0.5) {
            LCDMapLabel(text: "Car No.", font: LCDFont.latin(size: wide ? 12 : 11), color: badgeInk)
                .frame(width: wide ? 37 : 29, height: 12)
                .offset(y: 1.5)
            HStack(alignment: .firstTextBaseline, spacing: 0.5) {
                Text(verbatim: "\(lcdCar.number)")
                    .font(LCDFont.latin(size: wide ? 20 : 18))
                if !language.isLatin {
                    Text(verbatim: language.carLabel)
                        .font(LCDFont.label(language, size: wide ? 10.5 : 9, weight: .medium))
                }
            }
        }
        .foregroundColor(badgeInk)
        .fixedSize()
        .frame(width: wide ? 40 : 31, height: Self.destRowHeight - 4, alignment: .center)
        .frame(maxHeight: .infinity)
        .background(Self.boardBackground)
    }

    // MARK: - Headline

    private func headline(phase: LCDPhase, language: TrainLCDLanguage, station: Station?, transferRotation: Bool) -> some View {
        let japaneseTransfer = transferRotation && language == .ja
        return HStack(spacing: 3) {
            LCDMapLabel(text: phaseLabel(phase, language: language),
                        font: language.isLatin ? LCDFont.latin(size: 12, weight: .bold)
                                               : LCDFont.gothic(size: japaneseTransfer ? 19.5 : 17.5, weight: .medium),
                        color: .white)
                .frame(width: transferRotation ? 74 : 55, height: 19)
                .padding(.bottom, 3)
                .overlay(alignment: .bottom) {
                    // The KS26 rule runs from the edge to just before the code ring.
                    Rectangle().fill(Self.markerRed)
                        .frame(height: transferRotation ? 2 : 1.5)
                        .offset(x: transferRotation ? -2 : 0)
                        .padding(.leading, transferRotation ? -1 : 0)
                }
                .offset(y: japaneseTransfer ? -6 : -7)
            if let station {
                if !station.keiseiDisplayCode.isEmpty {
                    if transferRotation {
                        // The KS26 transfer headline has a wider ring and taller code.
                        stationRing(station.keiseiDisplayCode, dimension: 40, ink: badgeInk, announcement: true)
                            .overlay(Circle().strokeBorder(.white, lineWidth: 0.7).padding(-0.7))
                            .scaleEffect(x: 1.07, y: 1)
                    } else {
                        outlinedBadge(station, dimension: 40, outline: .white, width: 0.7)
                    }
                }
                let reading = language == .ja ? LCDStationReadings.keisei[station.name] : nil
                HStack(alignment: .center, spacing: japaneseTransfer ? 5 : 3) {
                    LCDMapLabel(text: displayName(station, language),
                                font: language.isLatin ? LCDFont.latin(size: 29, weight: .bold)
                                                       : LCDFont.gothic(size: 43, weight: .semibold),
                                color: .white, anchor: .leading)
                        .frame(width: reading == nil ? nil : min(transferRotation ? 188 : wide ? 205 : 137, CGFloat(station.name.count) * 38))
                    if let reading {
                        LCDMapLabel(text: reading, font: LCDFont.gothic(size: 28, weight: .semibold),
                                    color: .white, anchor: .leading)
                            .offset(y: japaneseTransfer ? 8 : 7)
                    }
                }
                .padding(.leading, japaneseTransfer ? 2 : 0)
                .foregroundColor(.white)
                .frame(height: 40)
            }
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(headlineColor)
    }

    private func phaseLabel(_ phase: LCDPhase, language: TrainLCDLanguage) -> String {
        language.headline(phase, japanese: \.japanese)
    }

    // MARK: - Board

    // Six characters fit in one column, even when the script changes
    // within the name (ユーカリが丘 and 空港第2ビル).
    private func stationColumns(_ name: String) -> [String]? {
        if name.count <= 6 { return [name] }
        // The middle dot in 第1・第2 would otherwise split the script
        // detector into three runs and flatten the whole name into one column.
        let terminal = "ターミナル"
        if name.hasPrefix("羽田空港第"), name.hasSuffix(terminal) {
            return [String(name.dropLast(terminal.count)), terminal]
        }
        if name == "千葉ニュータウン中央" { return ["千葉ニュー", "タウン中央"] }
        return nil
    }

    private static let hanedaChineseNames = ["HS13": "印西牧原", "HS12": "千叶新城中央"]

    private static let airportNames = ["KS34": "うすい", "KS35": "佐倉", "KS37": "酒々井", "KS40": "成田"]

    private static let accessDepartureNames = ["KS01": "上野", "KS06": "関屋", "KS08": "御花茶屋"]

    // The 3000 series pairs terminal numbers with a smaller vertical label.
    @ViewBuilder
    private func boardName(_ station: Station, airport: Bool, uenoAccess: Bool, hanedaChinese: Bool) -> some View {
        let names = airport ? Self.airportNames : uenoAccess ? Self.accessDepartureNames : [:]
        let name = hanedaChinese ? displayName(station, .zh) : names[station.stationCode] ?? station.name
        let terminal = airport && ["KS41", "KS42"].contains(station.stationCode)
        let height = airport ? nameRowHeight - 3 : nameRowHeight
        HStack(alignment: .top, spacing: 1) {
            VerticalStationName(name: name, fontSize: wide ? 20.5 : 21, weight: .semibold, charBox: 21,
                                availableHeight: height, color: .black,
                                columnAnchor: .top, justifiedSingle: true, gothic: true, splitQualifier: true,
                                customColumns: stationColumns(name))
            if terminal {
                let text = station.stationCode == "KS41" ? "（第２・第３ターミナル）" : "（第１ターミナル）"
                VerticalStationName(name: text, fontSize: 11, weight: .medium, charBox: 11,
                                    availableHeight: height, color: .black,
                                    columnAnchor: .top, justifiedSingle: true, gothic: true, splitQualifier: true, customColumns: [text])
            }
        }
    }

    private func board(_ route: ServiceBoard, language: TrainLCDLanguage, markerLit: Bool, uenoAccess: Bool) -> some View {
        let columns = route.columns
        let airport = naritaMainDeparture
        let colWidth = (designWidth - 2 * boardInset) / CGFloat(max(columns.count, 1))

        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(columns) { col in
                    boardName(col.station, airport: airport, uenoAccess: uenoAccess,
                              hanedaChinese: hanedaDeparture && language == .zh)
                        .frame(width: colWidth, height: nameRowHeight, alignment: .top)
                        .opacity(col.isPassed ? 0.42 : col.isStop ? 1 : 0.65)
                }
            }
            .frame(maxWidth: .infinity, alignment: rowAlignment)

            HStack(spacing: 0) {
                ForEach(columns) { col in
                    // Even an unnumbered stop occupies one full column.
                    Color.clear
                        .frame(width: colWidth, height: Self.badgeRowHeight)
                        .overlay {
                            outlinedBadge(col.station, dimension: Self.badgeRowHeight,
                                          outline: .white, width: 1)
                        }
                        .opacity(col.isPassed ? 0.42 : col.isStop ? 1 : 0.65)
                }
            }
            .frame(maxWidth: .infinity, alignment: rowAlignment)
            .padding(.bottom, wide ? 1 : 1.5)

            band(columns: columns, colWidth: colWidth, markerSlot: route.marker, markerLit: markerLit, insetOrigin: airport || uenoAccess)
                .padding(.horizontal, -boardInset)

            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(columns.enumerated()), id: \.element.id) { index, col in
                    // Leave a visible gutter before the next badge even on the
                    // scaled 17-inch board. Only the last column uses the inset.
                    let last = index == columns.count - 1
                    let gap: CGFloat = !last && !columns[index + 1].transfers.isEmpty ? 3.25 : 1.5
                    let available = colWidth - gap + (last ? boardInset : 0)
                    transferList(col.transfers, at: col.station, language: language,
                                 width: min(available, wide ? 50 : 46))
                        .frame(width: colWidth, alignment: .top)
                        .opacity(col.isPassed ? 0.42 : col.isStop ? 1 : 0.65)
                }
            }
            .frame(maxWidth: .infinity, alignment: rowAlignment)
            .padding(.top, 0.7)
            .frame(maxHeight: .infinity, alignment: .top)
            footer(route.stops, language: language, uenoAccess: uenoAccess)
                .padding(.horizontal, -boardInset)
        }
        .padding(.horizontal, boardInset)
        .padding(.top, Self.boardTopPad)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Self.boardBackground)
    }

    /// Travel runs toward the leading edge, as the real board reads.
    private var rowAlignment: Alignment { orientation == .right ? .leading : .trailing }

    private func band(columns: [LCDStop], colWidth: CGFloat, markerSlot: Int?,
                      markerLit: Bool, insetOrigin: Bool) -> some View {
        ZStack {
            // The airport service departure strip ends half a column beyond the train.
            let base = Color(hex: wide ? "#102878" : "#123164")
            let segments = itinerary == nil ? [] : LCDBandSegments.of(
                columns.map(\.station), on: journey, fallback: base, columnWidth: colWidth,
                origin: boardInset, travelsForward: orientation == .right)
            SegmentedBand(segments: segments, fallback: base) { Rectangle().fill($0) }
                .padding(orientation == .right ? .leading : .trailing, insetOrigin ? boardInset : 0)
            HStack(spacing: 0) {
                ForEach(Array(columns.enumerated()), id: \.element.id) { index, col in
                    stopBox(col, isMarker: index == markerSlot, markerLit: markerLit)
                        .frame(width: colWidth, height: Self.bandHeight)
                }
            }
            .frame(maxWidth: .infinity, alignment: rowAlignment)
            // The bar runs full-bleed; its boxes keep the board's own inset so
            // each one centres under its badge.
            .padding(.horizontal, boardInset)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.bandHeight)
    }

    @ViewBuilder
    private func stopBox(_ col: LCDStop, isMarker: Bool, markerLit: Bool) -> some View {
        if col.isStop || isMarker {
            let markerFill = markerLit ? Self.markerRed : Color(hex: "#8A1424")
            Rectangle()
                .fill(isMarker ? markerFill : Color.white)
                .frame(width: Self.stopSize.width, height: Self.stopSize.height)
                // The red mark needs its own edge against the bar.
                .overlay {
                    if isMarker {
                        Rectangle().strokeBorder(Color.white, lineWidth: 0.65)
                    } else {
                        Rectangle().strokeBorder(Self.boardInk.opacity(0.22), lineWidth: 0.5)
                    }
                }
                .overlay {
                    if isMarker && state.currentStationIndex == nil {
                        LCDPositionArrow(left: orientation == .left, moving: true, depth: 0.45)
                            .fill(.white).frame(width: 6, height: 7)
                    }
                }
        } else {
            Color.clear
        }
    }

    // The Main Line is shared between Aoto and Takasago. A through
    // train using that section still offers the branch beyond each junction.
    private func sharedTrackBranch(at station: Station) -> (riding: String, toward: String)? {
        guard station.stationCode == "KS09" || station.stationCode == "KS10",
              journey.transferStationIds.isEmpty else { return nil }
        var legs = journey.line.id.split(separator: "+")
        // Even a joined timetable can end on the Aoto–Takasago section.
        // Include the headsign's continuation when choosing the opposite branch.
        if let onward = onwardLine(at: station, among: []) {
            legs.append(Substring(onward))
        }
        guard legs.contains("Railway:Keisei.Main") else { return nil }
        if station.stationCode == "KS09" {
            return legs.contains("Railway:Keisei.Oshiage") ? ("Railway:Keisei.Oshiage", "KS01") : nil
        }
        guard let branch = legs.first(where: {
            $0 == "Railway:Keisei.NaritaSkyAccess" || $0 == "Railway:Hokuso.Hokuso"
        }) else { return nil }
        return (String(branch), "KS22")
    }

    private func transferCaption(_ line: TrainLine, at station: Station, language: TrainLCDLanguage) -> String {
        if station.id == "Station:Keisei.Chiba.KeiseiChiba", line.id.hasPrefix("Railway:ChibaMonorail.") {
            switch language {
            case .en: return "Chiba Urban Monorail"
            case .ko: return "치바 도시 모노레일"
            case .zh: return "千叶都市单轨电车"
            case .ja: return "千葉都市モノレール"
            }
        }
        if line.id == "Railway:Keisei.Main", let branch = sharedTrackBranch(at: station),
           let target = line.stations.first(where: { $0.stationCode == branch.toward }) {
            let name = language.name(target)
            return language.isLatin ? "For \(name)" : language.directionLabel(name)
        }
        guard language == .ja || language == .en else { return language.lineName(line) }
        if station.stationCode == "A15", line.id == "Railway:JR-East.YokosukaSobu" {
            return language.isLatin ? "JR Sōbu Rapid Line" : "JR総武快速線"
        }
        if line.lineSymbol == "TD" { return language.isLatin ? "Tobu Line" : "東武線" }
        // The KS26 board gives the direction of the Chiba branch.
        if station.stationCode == "KS26", line.id == "Railway:Keisei.Chiba" {
            return language.isLatin ? "For Chiharadai" : "ちはら台方面"
        }
        if line.id == "Railway:Keisei.Matsudo" {
            return language.isLatin ? "Matsudo Line" : "松戸線"
        }
        switch line.id {
        case "Railway:TokyoMonorail.HanedaAirport":
            return language.isLatin ? "Tokyo Monorail" : "東京モノレール"
        case "Railway:JR-East.Narita", "Railway:JR-East.NaritaAbikoBranch", "Railway:JR-East.NaritaAirportBranch":
            return language.isLatin ? "JR Narita Line" : "JR成田線"
        case "Railway:Keisei.NaritaSkyAccess":
            return language.isLatin ? "Sky Access" : "成田スカイアクセス線"
        default:
            return language.lineName(line)
        }
    }

    private func captionRows(_ line: TrainLine, at station: Station, language: TrainLCDLanguage) -> [String] {
        let label = transferCaption(line, at: station, language: language)
        // Keep each part of a long name together beside the line badge.
        if language == .ja {
            switch label {
            case "日暮里・舎人ライナー": return ["日暮里・舎人", "ライナー"]
            case "千葉都市モノレール": return ["千葉都市", "モノレール"]
            case "成田スカイアクセス線": return ["成田スカイ", "アクセス線"]
            default: return [label]
            }
        }
        // Keep the operator prefix together on narrow Korean captions.
        if language == .ko, label.count > 6, label.hasPrefix("게이세이") {
            return ["게이세이", String(label.dropFirst(4)).trimmingCharacters(in: .whitespaces)]
        }
        // Keep the hyphen with the first row when it balances a long
        // interchange name, e.g. “Keisei Higashi-” above “Narita Line”.
        guard language == .en else { return [label] }
        // Allow a second line beside the badge before the letters get
        // too narrow. The wider panel has four extra points per caption.
        return label.lcdRows(after: wide ? 13 : 12)
    }

    // The small transfer sign has one windscreen and two splayed rails.
    private var transferIcon: some View {
        Canvas { context, _ in
            let ink = GraphicsContext.Shading.color(.black)
            context.stroke(Path(CGRect(x: 0.3, y: 0.3, width: 10, height: 10)), with: ink, lineWidth: 0.6)
            // KS22 and KS26 show a narrow destination panel above the windscreen.
            context.fill(Path(roundedRect: CGRect(x: 2.45, y: 1.5, width: 5.7, height: 6.25),
                              cornerRadius: 0.85), with: ink)
            let paper = GraphicsContext.Shading.color(.white)
            context.fill(Path(CGRect(x: 4.25, y: 1.94, width: 2.1, height: 0.46)), with: paper)
            context.fill(Path(CGRect(x: 3.2, y: 2.98, width: 4.2, height: 2)), with: paper)
            for x: CGFloat in [3.6, 7] {
                context.fill(Path(ellipseIn: CGRect(x: x - 0.46, y: 5.83, width: 0.92, height: 0.92)), with: paper)
                var rail = Path()
                rail.move(to: CGPoint(x: x, y: 7.5))
                rail.addLine(to: CGPoint(x: x < 5 ? 2.15 : 8.45, y: 9))
                context.stroke(rail, with: ink, lineWidth: 0.95)
            }
        }
        .frame(width: 10.6, height: 10.6)
        .accessibilityHidden(true)
    }

    // The 3000 series airport departure shows branch directions in plain text.
    // Leave the full list in place for a passenger's selected interchange.
    private func airportDirections(_ lines: [TrainLine], at station: Station,
                                   language: TrainLCDLanguage) -> [String]? {
        guard naritaMainDeparture, walkingChange?.arrivalID != station.id,
              !journey.transferStationIds.contains(station.id) else { return nil }
        switch station.id {
        case "Station:Keisei.Main.KeiseiNarita":
            let branch = "Railway:Keisei.HigashiNarita"
            guard lines.contains(where: { $0.id == branch }),
                  let data = StaticTrainData.line(withId: branch, on: journey.serviceDay.midday),
                  data.throughServices.contains(where: { $0.connectingLineId == "Railway:Shibayama.Shibayama" })
            else { return nil }
            switch language {
            case .ja: return ["東成田方面", "芝山鉄道線"]
            case .en: return ["For Higashi-", "Narita", "Shibayama", "Railway"]
            case .ko: return ["히가시나리타 방면", "시바야마 철도선"]
            case .zh: return ["东成田方向", "芝山铁道线"]
            }
        case "Station:Keisei.Main.AirportTerminal2":
            guard lines.contains(where: { $0.id == "Railway:Keisei.NaritaSkyAccess" }) else { return nil }
            switch language {
            case .ja: return ["成田", "スカイアクセス線", "北総線"]
            case .en: return ["Narita", "Sky Access", "Hokuso Line"]
            case .ko: return ["나리타", "스카이액세스선", "호쿠소선"]
            case .zh: return ["成田机场线", "北总线"]
            }
        default: return nil
        }
    }

    private func transferList(_ lines: [TrainLine], at station: Station, language: TrainLCDLanguage,
                              width: CGFloat) -> some View {
        let directions = airportDirections(lines, at: station, language: language)
        // The KS22 transfer board uses taller letters inside the JR and
        // Tobu plates. Preserve the badge outlines and the caption spacing.
        func plateLetterScale(_ line: TrainLine) -> CGSize {
            // At 17 inches the J in JM otherwise meets the left border.
            let width: CGFloat = line.lineSymbol == "JM" ? 0.88 : 1
            return CGSize(width: width, height: 1.2)
        }
        // Takasaki and Utsunomiya share the orange JU badge at Ueno.
        let jrLines = lines.filter { $0.id.hasPrefix("Railway:JR-East.") }
        var symbols = Set<String>()
        let jr = jrLines.filter { $0.hasLCDLineSymbol && symbols.insert($0.lineSymbol).inserted }
        // Keisei lists the monorail once at Chiba, where its two routes
        // use the same interchange. Preserve both routes in journey planning.
        let monorail = lines.first { $0.id.hasPrefix("Railway:ChibaMonorail.") }
        let others = lines.filter {
            !$0.id.hasPrefix("Railway:JR-East.") &&
            (station.id != "Station:Keisei.Chiba.KeiseiChiba" || !$0.id.hasPrefix("Railway:ChibaMonorail.") || $0.id == monorail?.id)
        }
        // These connections are signage only, outside the local timetable.
        let shinkansen: LCDTransferSign.Shinkansen? = switch station.id {
        case "Station:Keisei.Main.KeiseiUeno" where !jrLines.isEmpty: .east
        case "Station:Keikyu.Main.Shinagawa" where !jrLines.isEmpty: .tokaido
        default: nil
        }
        // Branches sharing a code (JO at Narita) keep a single caption.
        // At Chiba the unnumbered lines still count toward the group.
        let single = jrLines.count == 1 || (jr.count == 1 && jrLines.allSatisfy(\.hasLCDLineSymbol))
        let jrLabels = single ? captionRows(jrLines[0], at: station, language: language)
                              : [language.jrLinesLabel]
        let stacked = jr.count > 3 || (jr.count == 3 && language.isLatin)
        let jrRows = jrLines.isEmpty ? 0 : jrLabels.count + (stacked ? 1 : 0)
        let rows = directions?.count ?? max(1, others.reduce(jrRows + (shinkansen == nil ? 0 : 1)) { $0 + captionRows($1, at: station, language: language).count })
        // Reserve the train pictogram and the footer even in dense transfer columns.
        let step = min(wide ? 8 : 7.6, (wide ? 38 : 39) / CGFloat(rows))
        let size = step - (wide ? 0.8 : 0.6)
        func caption(_ labels: [String]) -> some View {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(labels.indices, id: \.self) { index in
                    LCDMapLabel(text: labels[index], font: language.isLatin
                                ? LCDFont.latin(size: size, weight: .bold)
                                : LCDFont.fixedGothic(size: size, weight: language == .ja && labels[index].count <= 6 ? .bold : .semibold),
                                color: .black, anchor: .leading)
                        .frame(height: step)
                }
            }
        }
        // The train pictogram sits under the stop. Captions start at its left edge.
        return VStack(alignment: .leading, spacing: 0) {
            if !lines.isEmpty {
                transferIcon
                    .scaleEffect(wide ? 0.93 : 1, anchor: .top)
                    .padding(.bottom, wide ? 0.3 : 0.85)
                if let directions {
                    caption(directions)
                        .padding(.trailing, language == .ja ? 0 : 3)
                } else {
                    if !jrLines.isEmpty {
                        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0.5))
                                             : AnyLayout(HStackLayout(alignment: .top, spacing: 0.6))
                        layout {
                            HStack(spacing: 0.4) {
                                ForEach(jr) { line in
                                    // The Funabashi display prints JO in navy beside the yellow JB plate.
                                    let navyJO = station.stationCode == "KS22" && line.lineSymbol == "JO"
                                    LineSymbolBadge(symbol: line.lineSymbol, color: navyJO ? Color(hex: "#15305B") : line.color,
                                                    dimension: min(size, 37 / CGFloat(jr.count)),
                                                    styleOverride: line.badgeStyleId, lineId: line.id,
                                                    symbolScale: plateLetterScale(line))
                                }
                            }
                            caption(jrLabels)
                        }
                        .frame(height: step * CGFloat(jrRows))
                    }
                    if let shinkansen {
                        HStack(spacing: 1) {
                            shinkansen.icon(size: size)
                            caption([language.isLatin ? "Shinkansen" : language == .ko ? "신칸센" : language == .zh ? "新干线" : "新幹線"])
                        }
                    }
                    ForEach(others) { line in
                        let labels = captionRows(line, at: station, language: language)
                        // Align “Toneri Liner” with “Nippori-”. Longer continuations
                        // can use half the badge width and still clear the next column.
                        let outdent = language == .en && labels.count == 2 && labels[1].count > 12 && line.hasLCDLineSymbol
                        HStack(alignment: .top, spacing: 0.4) {
                            if (station.stationCode == "KS26" && line.id == "Railway:Keisei.Chiba") ||
                                line.id == "Railway:Keisei.Matsudo" {
                                branchBadge(size: size)
                            } else if let mark = LCDOperatorMark(line: line, size: size) {
                                mark
                            } else if line.hasLCDLineSymbol {
                                LineSymbolBadge(symbol: line.lineSymbol, color: line.color, dimension: size,
                                                styleOverride: line.badgeStyleId, lineId: line.id,
                                                symbolScale: line.lineSymbol == "TD" ? plateLetterScale(line) : CGSize(width: 1, height: 1))
                            }
                            caption(outdent ? [labels[0]] : labels)
                        }
                        if outdent {
                            caption([labels[1]])
                                .padding(.leading, size / 2)
                        }
                    }
                }
            }
        }
        .foregroundColor(Self.boardInk)
        .frame(width: width, alignment: .leading)
        .offset(x: width / 2 - 5)
    }

    // The white stem tapers almost the full height of the navy disc.
    private var noticeMark: some View {
        let diameter: CGFloat = wide ? 12 : 11
        return Canvas { context, _ in
            context.scaleBy(x: diameter / 11, y: diameter / 11)
            var mark = Path()
            mark.move(to: CGPoint(x: 4.55, y: 1.35))
            mark.addQuadCurve(to: CGPoint(x: 6.45, y: 1.35), control: CGPoint(x: 5.5, y: -0.1))
            mark.addLine(to: CGPoint(x: 5.85, y: 7.6))
            mark.addLine(to: CGPoint(x: 5.15, y: 7.6))
            mark.closeSubpath()
            mark.addEllipse(in: CGRect(x: 4.85, y: 8.65, width: 1.3, height: 1.3))
            context.fill(mark, with: .color(.white))
        }
        .frame(width: diameter, height: diameter)
        .background(Self.boardInk, in: Circle())
        .accessibilityHidden(true)
    }

    /// 「◯◯の次は◯◯にとまります。」— the strip along the foot of the board.
    @ViewBuilder
    private func footer(_ stops: [Station], language: TrainLCDLanguage, uenoAccess: Bool) -> some View {
        if stops.count == 2 {
            let here = stops[0], next = stops[1]
            let compactJapanese = !wide && language == .ja
            // The compact Japanese notice keeps the same stroke weight
            // across station names and the connecting text.
            let prose = LCDFont.gothic(size: wide ? 11.3 : 9.5,
                                       weight: compactJapanese ? .semibold : .medium)
            HStack(spacing: language.isLatin ? 3 : compactJapanese ? 0 : 0.5) {
                noticeMark
                    .padding(.trailing, language == .ja ? 1 : 0)
                if language.isLatin {
                    Text(verbatim: "The stop after")
                        .font(LCDFont.latin(size: 8, weight: .medium))
                    footerStation(here, language: language)
                    Text(verbatim: uenoMainDeparture ? "will be" : "is")
                        .font(LCDFont.latin(size: 8, weight: .medium))
                    footerStation(next, language: language)
                    if uenoMainDeparture {
                        Text(verbatim: ".").font(LCDFont.latin(size: 8, weight: .medium))
                            .padding(.leading, -3)
                    }
                } else {
                    footerStation(here, language: language, name: uenoAccess ? Self.accessDepartureNames[here.stationCode] : nil)
                    Text(verbatim: language.nextStopConnector)
                        .font(prose)
                        .scaleEffect(x: 1, y: compactJapanese ? 1.13 : 1)
                    footerStation(next, language: language)
                    Text(verbatim: language.nextStopSuffix)
                        .font(prose)
                        .scaleEffect(x: 1, y: compactJapanese ? 1.13 : 1)
                }
            }
            .foregroundColor(Self.boardInk)
            .lineLimit(1).minimumScaleFactor(0.25)
            // Center the visible notice at KS22, allowing for the unused
            // space after the Japanese full stop. Keep long names inside the panel.
            .padding(.leading, compactJapanese ? 9 : 0)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .frame(height: Self.footerHeight)
            .offset(y: wide ? 0.4 : compactJapanese ? 1.4 : 1)
        }
    }

    private func footerStation(_ station: Station, language: TrainLCDLanguage, name: String? = nil) -> some View {
        HStack(spacing: language == .ja ? (wide ? 3 : 0.5) : 1) {
            if showsOshiagePair(station) {
                junctionBadges(size: wide ? 12 : 11)
            } else if !station.keiseiDisplayCode.isEmpty {
                scaledStationBadge(station, dimension: wide ? 12 : 11)
            }
            Text(name ?? displayName(station, language))
                .font(language.isLatin ? LCDFont.latin(size: 8.5, weight: .bold)
                              : LCDFont.gothic(size: wide ? 11.3 : 9.5, weight: .bold))
                .scaleEffect(x: 1, y: !wide && language == .ja ? 1.13 : 1)
        }
    }

    // MARK: - Data

    private struct LCDStop: Identifiable {
        let id: String
        let station: Station
        /// Passed-through stations keep their name and badge but take no box.
        let isStop: Bool
        let isPassed: Bool
        let transfers: [TrainLine]
    }

    private struct ServiceBoard {
        var columns: [LCDStop] = []
        var marker: Int?
        var stops: [Station] = []
        var approachPhase: LCDPhase?
    }

    private func serviceBoard(uenoAccess: Bool, now: Date) -> ServiceBoard {
        let journey = itinerary?.journey ?? self.journey
        let state = itinerary?.state ?? self.state
        // Keep the train's stops past the passenger's destination even
        // when the selected display is used on a different operator.
        var (stations, focus) = journey.lcdLinearRoute(state, expand: !journey.line.isCustom)
        guard stations.indices.contains(focus) else { return ServiceBoard() }
        var scheduled = Set(journey.service.timetable.map(\.stationId))
        var approachPhase: LCDPhase?
        // Expanding Main Line IDs would show the entire Funabashi branch
        // on a Skyliner. Keep only confirmed calls in timetable order.
        let mainLineSkyliner = journey.line.id == "Railway:Keisei.Main" && journey.isKeiseiSkyliner
        if mainLineSkyliner {
            let before = stations[..<focus].filter { scheduled.contains($0.id) }.count
            stations.removeAll { !scheduled.contains($0.id) }
            guard stations.indices.contains(before) else { return ServiceBoard() }
            focus = before
            if let call = journey.skylinerCall(),
               let insert = stations.firstIndex(where: { $0.id == call.before }) {
                stations.insert(call.station, at: insert)
                scheduled.insert(call.station.id)
                let remaining = call.seconds + state.delayMinutes * 60 - journey.railSeconds(at: now)
                if insert < focus || (insert == focus && (state.currentStationIndex != nil || remaining <= 0)) {
                    focus += 1
                } else if insert == focus {
                    approachPhase = remaining <= LCDPhase.approachSeconds ? .approaching : .next
                }
            }
        }
        func serves(_ station: Station) -> Bool {
            !journey.hasSchedule || scheduled.isEmpty || scheduled.contains(station.id)
        }
        // GPS follows physical segments, including stations the express skips.
        // Only the marker follows those segments. The announcement follows the timetable.
        // Keep timetable and GPS matching on the arriving ID. Only the
        // departing board uses the boarding station, including its transfers.
        func displayed(_ station: Station) -> Station {
            if let transfer, station.id == stations.first?.id,
               journey.transferStationIds.contains(station.id) { return transfer.station }
            return station
        }
        let stops = stations[focus...].lazy.filter(serves).prefix(2).map(displayed)
        var ref = focus
        if state.currentStationIndex == nil {
            let path = journey.journeyStations
            if mainLineSkyliner {
                ref = max(0, focus - 1)
            } else if path.indices.contains(state.segmentFrom),
               let from = stations[...focus].lastIndex(where: { $0.id == path[state.segmentFrom].id }) {
                ref = from
            }
        }

        // Resolve the riding line independently of the map window.
        let legs = journey.line.id.split(separator: "+")
        let changes = journey.transferStationIds
        let activeLine: String?
        if let transfer {
            activeLine = transfer.lineId
        } else if !changes.isEmpty, legs.count == changes.count + 1 {
            let leg = change.flatMap { changes.firstIndex(of: $0.id) } ?? changes.count
            activeLine = String(legs[leg])
        } else {
            activeLine = nil
        }

        let airportDeparture = naritaMainDeparture
        func column(_ station: Station, passed: Bool) -> LCDStop {
            let stopsHere = serves(station)
            let label = displayed(station)
            // The departure station has a marker but no interchange list on this board.
            let origin = airportDeparture && station.id == journey.boardingStationId
            // The Ueno departure diagram includes faded interchanges at
            // Machiya and Sekiya. Only scheduled calls get a stop box.
            var connections = (stopsHere || uenoAccess) && !origin ? transfers(at: label, riding: activeLine) : []
            // Walking changes can have different station IDs on each side
            // (JR Tsudanuma → Shin-Tsudanuma). Add only the selected connection.
            if stopsHere, !passed, let walkingChange, station.id == walkingChange.arrivalID,
               walkingChange.line.id != (activeLine ?? journey.line.id),
               !connections.contains(where: { $0.id == walkingChange.line.id }) {
                connections.append(walkingChange.line)
            }
            return LCDStop(
                id: station.id, station: label, isStop: stopsHere, isPassed: passed,
                transfers: connections
            )
        }

        let ahead = stations[ref...].prefix(maxColumns).map { column($0, passed: false) }
        let deficit = maxColumns - ahead.count
        let behind = deficit > 0
            ? stations[..<ref].suffix(deficit).map { column($0, passed: true) }
            : []

        // The board reads toward the destination: the run trails to the right.
        let all = Array((behind + ahead).reversed())
        let slot = ahead.count - 1
        if orientation == .right {
            return ServiceBoard(columns: all.reversed(), marker: all.count - 1 - slot, stops: Array(stops), approachPhase: approachPhase)
        }
        return ServiceBoard(columns: all, marker: slot, stops: Array(stops), approachPhase: approachPhase)
    }

    // A timetable may stop at the junction even though the
    // passenger stays aboard. Use the first connecting line, since the
    // destination can be another line further on (e.g. Chiharadai).
    private func onwardLine(at station: Station, among lines: [TrainLine]) -> String? {
        guard station.id == journey.service.destinationStationId, walkingChange?.arrivalID != station.id,
              change?.id != station.id, !journey.transferStationIds.contains(station.id),
              let destination = journey.service.throughDestinationName, !destination.isEmpty,
              let origin = StaticTrainData.line(containingStationId: station.id, on: journey.serviceDay.midday)
        else { return nil }
        let branches = origin.throughServices.filter { $0.junctionStationId == station.id }
        if branches.count == 1 { return branches.first?.connectingLineId }
        // Both routes join the Main Line toward Aoto. A through headsign
        // still leaves the opposite branch toward Funabashi as a connection.
        if branches.isEmpty, station.stationCode == "KS10",
           origin.id == "Railway:Hokuso.Hokuso" || origin.id == "Railway:Keisei.NaritaSkyAccess" {
            return "Railway:Keisei.Main"
        }
        // From the Chiba Line at KS26, trains can continue to Ueno or Matsudo.
        let matches = lines.filter { line in
            branches.contains { $0.connectingLineId == line.id } &&
            line.stations.contains { $0.name == destination }
        }
        return matches.count == 1 ? matches.first?.id : nil
    }

    private func transfers(at station: Station, riding line: String?) -> [TrainLine] {
        // The KS20 stop box has no rail pictogram on the local display.
        // Nishi-Funabashi is a walk away. Keep that link for journey planning.
        if station.id == "Station:Keisei.Main.KeiseiNishifuna" { return [] }
        // A through Access Express uses the Main Line between Aoto and
        // Takasago. At the airport the two routes meet again, so exclude
        // only the branch serving this call, not every earlier leg.
        let airportBranch: String? = switch station.id {
        case "Station:Keisei.NaritaSkyAccess.ShinKamagaya" where journey.isKeiseiSkyliner:
            "Railway:Keisei.NaritaSkyAccess"
        case "Station:Keisei.NaritaSkyAccess.AirportTerminal2", "Station:Keisei.NaritaSkyAccess.NaritaAirport":
            "Railway:Keisei.NaritaSkyAccess"
        case "Station:Keisei.Main.AirportTerminal2", "Station:Keisei.Main.NaritaAirport":
            journey.isKeiseiSkyliner ? "Railway:Keisei.NaritaSkyAccess" : "Railway:Keisei.Main"
        default: nil
        }
        let branch = sharedTrackBranch(at: station)
        let riding = line ?? airportBranch ?? branch?.riding
        var lines = journey.lcdTransfers(at: station, riding: riding)
        if journey.usesHokusoSkyAccess || (hanedaDeparture && ["HS05", "HS12"].contains(station.stationCode)) {
            lines.removeAll { $0.id == "Railway:Keisei.NaritaSkyAccess" }
        }
        // A timetable can end at KS45/A20 and carry the onward destination
        // separately. Both sides of the paired badge are then the same ride.
        if showsOshiagePair(station) {
            lines.removeAll { $0.id == "Railway:Toei.Asakusa" || $0.id == "Railway:Keisei.Oshiage" }
        } else if branch == nil, !lines.isEmpty, let onward = onwardLine(at: station, among: lines) {
            lines.removeAll { $0.id == onward }
        }
        // The onboard KS16 panel advertises the Toei connection only.
        if station.id == "Station:Keisei.Main.KeiseiYawata" {
            return lines.filter { $0.id == "Railway:Toei.Shinjuku" }
        }
        // Keisei orders the JR symbols by interchange. Keep the same order
        // when the captions wrap or the train runs in the other direction.
        let order: [String]
        switch station.keiseiDisplayCode {
        case "A18": order = ["G", "TS"]
        case "A20" where showsOshiagePair(station): order = ["Z", "TS"]
        case "A07", "A08", "A09": order = ["JY", "JK"]
        case "A10": order = ["JY", "JK", "JT", "JO", "JJ", "G", "U"]
        case "A14": order = ["H", "Z"]
        case "KK01": order = ["JY", "JK", "JT", "JO", "JJ"]
        case "KS01", "KS02": order = ["JY", "JK", "JJ", "JU", "G", "H"]
        case "KS22", "KS59": order = ["JO", "JB"]
        case "KS45": order = ["Z", "A", "TS"]
        case "KS88": order = ["JJ", "JL"]
        default: return lines
        }
        func rank(_ line: TrainLine) -> Int { order.firstIndex(of: line.lineSymbol) ?? order.count }
        return lines.sorted { rank($0) < rank($1) }
    }

    private var typeColor: Color {
        if accessExpress { return Color(hex: "#E07800") }
        switch activeType {
        case .local: return Color(hex: "#171719")
        case .limitedExpress: return Color(hex: "#D4492A")
        case .rapidLimitedExpress: return Color(hex: "#168052")
        case .commuterLimitedExpress: return Color(hex: "#269AC7")
        case .rapid: return Color(hex: "#D95185")
        case .express where journey.airportServiceLine(at: state).hasPrefix("Railway:Keikyu"):
            return Color(hex: "#1266AD")
        case .express, .sectionExpress, .rapidExpress, .commuterExpress:
            return Color(hex: "#E07800")
        case .sectionRapid, .commuterRapid, .specialRapid:
            return Color(hex: "#0E7A46")
        default: return Color(hex: "#2B2E33")
        }
    }

    /// The badge plus a matching outline, so it separates from the ground.
    @ViewBuilder
    private func outlinedBadge(_ station: Station, dimension: CGFloat,
                               outline: Color, width: CGFloat) -> some View {
        if showsOshiagePair(station) {
            junctionBadges(size: dimension)
        } else {
            scaledStationBadge(station, dimension: dimension)
                .overlay(Circle().strokeBorder(outline, lineWidth: width).padding(-width))
        }
    }

    @ViewBuilder
    private func scaledStationBadge(_ station: Station, dimension: CGFloat) -> some View {
        let asakusa = station.id.hasPrefix("Station:Toei.Asakusa.") || station.id == "Station:Keikyu.Main.Sengakuji"
        stationRing(station.keiseiDisplayCode, dimension: dimension,
                    ink: asakusa ? Self.asakusaRed : badgeInk)
    }

    private func stationRing(_ code: String, dimension: CGFloat, ink: Color, announcement: Bool = false) -> some View {
        Self.stationRing(code, dimension: dimension, ink: ink, badgeInk: badgeInk, wide: wide, announcement: announcement)
    }

    @ViewBuilder
    static func stationRing(_ code: String, dimension: CGFloat, ink: Color, badgeInk: Color,
                            wide: Bool, announcement: Bool = false) -> some View {
        if !code.isEmpty {
            let prefix = code.prefix(while: \.isLetter)
            let number = code.dropFirst(prefix.count)
            // The 15-inch headline at Funabashi has nearly equal cap and
            // numeral heights. Keep the smaller board and footer rings clear.
            let compactHeadline = !wide && dimension == 40 && prefix == "KS"
            // KS01 and KS34 fill more of the destination ring than the
            // small route codes. Preserve the outer diameter.
            let destinationKS = dimension == 26.5 && prefix == "KS"
            let prefixHeight: CGFloat = destinationKS ? 0.385 : announcement ? 0.415 : compactHeadline ? 0.39 : 0.35
            let prefixWidth: CGFloat = destinationKS ? 0.56 : announcement ? 0.555 : compactHeadline ? 0.47 : 0.49
            let digitHeight: CGFloat = destinationKS ? 0.395 : announcement ? 0.41 : compactHeadline ? 0.39 : 0.38
            let rowHeight = dimension * (destinationKS ? 0.312 : 0.33)
            // Keep the square corners of KS inside the curved rim, even
            // when the footer is rasterized at a fractional screen scale.
            VStack(spacing: 0) {
                if !prefix.isEmpty {
                    LCDMapLabel(text: String(prefix), font: LCDFont.badge(size: dimension * prefixHeight, weight: .bold),
                                color: badgeInk)
                        .frame(width: dimension * prefixWidth, height: rowHeight)
                }
                if !number.isEmpty {
                    LCDMapLabel(text: String(number), font: LCDFont.badge(size: dimension * digitHeight, weight: .bold),
                                color: badgeInk)
                        .frame(width: dimension * (destinationKS ? 0.51 : 0.5), height: rowHeight)
                }
            }
            .offset(y: announcement ? 1 : destinationKS ? 0.5 : 0)
            .frame(width: dimension, height: dimension)
            .background(.white, in: Circle())
            .overlay(Circle().strokeBorder(ink, lineWidth: dimension * (announcement ? 0.096 : destinationKS ? 0.099 : 0.105)))
        }
    }
}

extension Station {
    // The Keikyu record has no KK number. Both operators advertise A07.
    // Preserve the arriving station ID for timetable and GPS lookups.
    var keiseiDisplayCode: String {
        id == "Station:Keikyu.Main.Sengakuji" ? "A07" : stationCode
    }
}
