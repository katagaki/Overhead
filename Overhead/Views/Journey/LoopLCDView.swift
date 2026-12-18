import SwiftUI
import UIKit
import Backbone

// MARK: - Loop LCD View

/// Simulation of the E235 loop-line LCD: stops ride a receding 3D arc as
/// shrinking minute circles, with the next station's transfer guidance on the right.
struct LoopLCDView: View {
    @Environment(\.lcdItinerary) private var itinerary
    @Environment(\.lcdCar) private var lcdCar
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation
    var classicArc = false

    // The E235 overview and its header stripe use a deeper green than
    // the catalog swatch. Keep custom routes in their own colors.
    private var displayColor: Color {
        journey.line.id == "Railway:JR-East.Yamanote" && !journey.line.isCustom ? Color(hex: "#80BF36") : lineColor
    }

    private var earlyArc: Bool { classicArc && !atCall }
    private var numberedArc: Bool { !classicArc && !atCall }

    private static let designWidth: CGFloat = 360
    private static let designHeight: CGFloat = designWidth * 9 / 16
    private static let headerHeight: CGFloat = 58
    private static let maxStops = 5
    private static let markerRed = Color(hex: "#D71920")
    private static let markerRedDim = Color(hex: "#8E161B")

    // Stop layout, dialed in by hand.
    private static let stopT: [CGFloat] = [0.2, 0.33, 0.44, 0.53, 0.62]
    private static let stoppedT: [CGFloat] = [0.2, 0.319, 0.427, 0.527, 0.617]
    // On the stopped Harajuku and Shinjuku maps, names approach the
    // outer edge of the lane independently of the minute circles.
    private static let stoppedLabels: [(point: CGPoint, size: CGFloat)] = [
        (CGPoint(x: 99, y: 111), 22.5), (CGPoint(x: 122, y: 80), 20),
        (CGPoint(x: 154, y: 51.5), 18.4), (CGPoint(x: 192, y: 27), 16),
        (CGPoint(x: 230, y: 11), 13.5)
    ]
    private static let stopRadius: [CGFloat] = [10.7, 10.0, 9.5, 8.2, 7.9]
    private static let labelDX: [CGFloat] = [-2, -6, -11, -11, -4.35]
    private static let labelDY: [CGFloat] = [-2, -3, -5, -9, -12]
    private static let labelSize: [CGFloat] = [21.2, 19.7, 18.4, 17.4, 13.5]
    // E235 near-route panel, Hitachi Review (2021), figure 5. The station
    // squares recede with the names and stay on the outside of the curve.
    private static let arcBadges: [(x: CGFloat, y: CGFloat, side: CGFloat, t: CGFloat, radius: CGFloat)] = [
        (91, 110.75, 20.5, 0.217, 12), (113, 79, 17.5, 0.318, 10),
        (145, 49, 16, 0.427, 9), (184, 25, 14, 0.53, 8.2), (222, 9.5, 12, 0.62, 7.9)
    ]
    // Hitachi Review, January 2017, fig. 5. Coordinates are measured
    // from the edge of the 360-point panel beneath the 62-point header.
    private static let earlyStops: [(circle: CGPoint, radius: CGFloat, label: CGPoint)] = [
        (CGPoint(x: 135, y: 106), 12, CGPoint(x: 102, y: 107)),
        (CGPoint(x: 157, y: 79.5), 10, CGPoint(x: 125, y: 78)),
        (CGPoint(x: 185, y: 54.5), 9, CGPoint(x: 157, y: 49)),
        (CGPoint(x: 216.5, y: 34), 7.75, CGPoint(x: 193, y: 25)),
        (CGPoint(x: 248, y: 19), 6.75, CGPoint(x: 231, y: 9))
    ]
    private static let nextGold = Color(hex: "#EFC13D")

    // Cubic sweep, ends past the white edges so the panel clips them flat.
    private static let arcNear = CGPoint(x: 114, y: 178)
    private static let arcControl1 = CGPoint(x: 113, y: 63)
    private static let arcControl2 = CGPoint(x: 267, y: -5)
    private static let arcFar = CGPoint(x: 401.4, y: -10.3)

    // Eased taper: hold width through the middle, shed it near the tip.
    private static func arcWidth(_ t: CGFloat) -> CGFloat {
        51.4 - 46.8 * pow(t, 1.15)
    }

    var body: some View {
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let scale = geo.size.width / Self.designWidth
                let language = context.language
                let phase: LCDPhase = state.currentStationIndex != nil && !atCall
                    ? .next : LCDPhase.of(journey: journey, state: state, now: context.date, nextStop: headlineStation)
                let markerLit = atCall || context.isLit(period: 0.5)
                VStack(spacing: 0) {
                    let lines = journey.lcdTransfers(at: headlineStation)
                    let formation = LCDFormation(journey: journey, state: state, orientation: orientation)
                    let page = context.informationPage(overview: (itinerary?.journey ?? journey).serviceCallIDs.count > Self.maxStops,
                                                       transfers: !lines.isEmpty || formation?.platform != nil)
                    if page == .transfers, phase == .dwelling, !journey.line.isCustom,
                       journey.line.id == "Railway:JR-East.Yamanote",
                       let station = headlineStation, station.id == "Station:JR-East.Yamanote.Shinagawa",
                       language == .ja || language == .en {
                        shinagawaCard(station, language: language)
                    } else {
                        header(language: language, phase: phase, now: context.date, page: page,
                               mapped: formation?.platform != nil)
                        if page == .transfers {
                            LCDTransferGuide(station: headlineStation, lines: lines, language: language,
                                             car: lcdCar.number,
                                             formation: formation)
                        } else if page == .overview {
                            loopOverview(now: context.date, language: language)
                        } else {
                            arcBody(now: context.date, language: language.isLatin ? .ja : language, markerLit: markerLit)
                                .frame(maxHeight: .infinity)
                        }
                    }
                }
                .frame(width: Self.designWidth, height: Self.designHeight)
                .scaleEffect(scale, anchor: .topLeading)
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .modifier(LCDScreenClip())
            .modifier(LCDBezel())
        }
    }

    /// The first-generation transfer card has a 4:3 composition. Extend its
    /// background to the wide panel while keeping the original badge proportions.
    private func shinagawaCard(_ station: Station, language: TrainLCDLanguage) -> some View {
        let latin = language.isLatin
        let green = Color(hex: "#649644")
        let silver = LinearGradient(colors: [Color(hex: "#A4ADB9"), Color(hex: "#EEF1F4"), Color(hex: "#939AA6")],
                                    startPoint: .leading, endPoint: .trailing)
        let calls = journey.upcomingTimetable(from: state)
        let terminatesNext = calls.count == 2 && journey.isServiceTerminus(stationId: calls.last?.stationId)
        let destination = terminatesNext ? displayName(language.destinationName(journey), language: language)
            : directionName(language).replacingOccurrences(of: "\n", with: " ")
        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 4) {
                VStack(alignment: .leading, spacing: 0) {
                    LCDMapLabel(text: latin ? "For " + destination : destination + (terminatesNext ? "行" : "方面"),
                                font: LCDFont.label(language, size: 11, weight: .bold), anchor: .leading)
                        .frame(height: 15)
                    Spacer(minLength: 0)
                    if latin {
                        ForEach(["Now", "stopping at"], id: \.self) { text in
                            LCDMapLabel(text: text, font: LCDFont.latin(size: 11, weight: .bold), anchor: .leading)
                                .frame(height: 12)
                        }
                    } else {
                        LCDMapLabel(text: headlineLabel(language: language, phase: .dwelling),
                                    font: LCDFont.gothic(size: 15, weight: .bold), anchor: .leading)
                            .frame(height: 20)
                    }
                }
                .frame(width: 54)
                HStack(spacing: 4) {
                    VStack(spacing: 0) {
                        Text(verbatim: Self.hubCodes[station.stationCode] ?? "")
                            .font(LCDFont.badge(size: 7, weight: .bold)).foregroundStyle(.white)
                            .frame(height: 8)
                        StationNumberBadge(code: station.stationCode, color: lineColor, lineId: journey.line.id)
                            .scaleEffect(22.0 / 28).frame(width: 22, height: 22)
                    }
                    .padding(2)
                    .background(.black, in: RoundedRectangle(cornerRadius: 4))
                    LCDMapLabel(text: language.name(station),
                                font: latin ? LCDFont.latin(size: 34, weight: .bold) : LCDFont.gothic(size: 42, weight: .heavy),
                                color: green)
                }
                .padding(.horizontal, 5)
                .frame(width: 166, height: 46)
                .background(Color(hex: "#F9FBFF"))
                .overlay(Rectangle().strokeBorder(.black.opacity(0.45), lineWidth: 1))
                VStack(spacing: 1) {
                    Text(verbatim: String(lcdCar.number))
                        .font(LCDFont.latin(size: 15, weight: .bold))
                        .frame(width: 21, height: 21).background(.white.opacity(0.75))
                    Text(verbatim: latin ? "Car No." : "号車")
                        .font(LCDFont.label(language, size: 7, weight: .bold))
                    Spacer(minLength: 0)
                }
                .frame(width: 28)
                .padding(.leading, 6)
            }
            .padding(.top, 3).padding(.bottom, 2)
            .frame(maxWidth: .infinity).frame(height: 64)
            .background(silver)
            Rectangle().fill(.black.opacity(0.6)).frame(height: 1)
            Text(verbatim: latin ? "Transfer Guide" : "のりかえのご案内")
                .font(LCDFont.label(language, size: 8, weight: .bold))
                .frame(width: 90, height: 12)
                .background(LinearGradient(colors: [Color(hex: "#5867AB"), Color(hex: "#C2D6FF"), Color(hex: "#4559A4")],
                                           startPoint: .top, endPoint: .bottom), in: Capsule())
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 8) {
                shinagawaConnection("東海道・山陽新幹線", "Tokaido·Sanyo Shinkansen", "#006B98")
                HStack(spacing: 12) {
                    shinagawaConnection("東海道線", "Tokaido Line", "#CF742A", code: "JT").frame(width: 125)
                    shinagawaConnection("横須賀線", "Yokosuka Line", "#24538C", code: "JO")
                }
                shinagawaConnection("京急線", "Keikyu Line", "#15151D", commuter: true)
            }
            .frame(width: 230)
            .padding(.top, 13)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.black)
        .background(LinearGradient(colors: [Color(hex: "#EEF5FF"), Color(hex: "#B5C6DF")],
                                   startPoint: .top, endPoint: .bottom))
    }

    private func shinagawaConnection(_ ja: String, _ en: String, _ hex: String,
                                     code: String? = nil, commuter: Bool = false) -> some View {
        HStack(spacing: 4) {
            if let code {
                let border = RoundedRectangle(cornerRadius: 2)
                LCDMapLabel(text: code, font: LCDFont.badge(size: 15, weight: .heavy))
                    .padding(.horizontal, 4)
                    .frame(width: 25, height: 25)
                    .background(.white, in: border)
                    .overlay(border.strokeBorder(Color(hex: hex), lineWidth: 2.5))
            } else {
                Group {
                    if commuter {
                        commuterPictogram
                    } else {
                        expressPictogram
                    }
                }
                .foregroundStyle(.white).frame(width: 25, height: 25).background(Color(hex: hex))
            }
            VStack(spacing: 0) {
                LCDMapLabel(text: ja, font: LCDFont.gothic(size: 14, weight: .bold), anchor: .leading)
                    .frame(height: 15)
                LCDMapLabel(text: en, font: LCDFont.latin(size: 10, weight: .regular), anchor: .leading)
                    .frame(height: 11)
            }
        }
    }

    // The Shinagawa card uses a destination sign above the window and
    // two splayed rails below the commuter train.
    private var commuterPictogram: some View {
        Canvas { context, _ in
            var train = Path(roundedRect: CGRect(x: 6, y: 2.5, width: 13, height: 16), cornerRadius: 3)
            train.addRect(CGRect(x: 10, y: 3.5, width: 5, height: 1))
            train.addRoundedRect(in: CGRect(x: 7, y: 6, width: 11, height: 5.5),
                                 cornerSize: CGSize(width: 0.7, height: 0.7))
            for x in [8.8, 16.2] {
                train.addEllipse(in: CGRect(x: x - 1, y: 14.1, width: 2, height: 2))
            }
            context.fill(train, with: .color(.white), style: FillStyle(eoFill: true))
            var rails = Path()
            rails.move(to: CGPoint(x: 6, y: 22))
            rails.addLine(to: CGPoint(x: 10, y: 17))
            rails.move(to: CGPoint(x: 19, y: 22))
            rails.addLine(to: CGPoint(x: 15, y: 17))
            context.stroke(rails, with: .color(.white), lineWidth: 1.6)
        }
    }

    private var expressPictogram: some View {
        Canvas { context, _ in
            var train = Path()
            train.move(to: CGPoint(x: 4.5, y: 5))
            train.addQuadCurve(to: CGPoint(x: 20.5, y: 5), control: CGPoint(x: 12.5, y: 0.5))
            train.addQuadCurve(to: CGPoint(x: 20.5, y: 20), control: CGPoint(x: 22.5, y: 12.5))
            train.addQuadCurve(to: CGPoint(x: 4.5, y: 20), control: CGPoint(x: 12.5, y: 23.5))
            train.addQuadCurve(to: CGPoint(x: 4.5, y: 5), control: CGPoint(x: 2.5, y: 12.5))
            train.closeSubpath()
            train.addRoundedRect(in: CGRect(x: 8.5, y: 4, width: 8, height: 3),
                                 cornerSize: CGSize(width: 1, height: 1))
            for x: CGFloat in [4.1, 20.9] {
                train.move(to: CGPoint(x: x, y: 6.6))
                train.addLine(to: CGPoint(x: x, y: 9))
                train.addLine(to: CGPoint(x: x < 12 ? 9 : 16, y: 12))
                train.closeSubpath()
            }
            context.fill(train, with: .color(.white), style: FillStyle(eoFill: true))
            var seam = Path()
            seam.move(to: CGPoint(x: 4, y: 17))
            seam.addQuadCurve(to: CGPoint(x: 21, y: 17), control: CGPoint(x: 12.5, y: 19))
            context.stroke(seam, with: .color(Color(hex: "#006B98")), lineWidth: 0.5)
        }
    }

    static let directionHubs: Set<String> = ["東京", "上野", "池袋", "新宿", "渋谷", "品川"]

    private func directionName(_ language: TrainLCDLanguage) -> String {
        guard (language == .ja || language.isLatin), journey.line.id.contains("Yamanote") else {
            return language.destinationName(journey)
        }
        let stops = journey.remainingServiceCalls(from: state)
        // The direction panel already advances to Shinagawa and Tokyo
        // while the main headline still announces Shibuya.
        let onward = stops.dropFirst().filter { Self.directionHubs.contains($0.name) }
        let names = onward.prefix(2).map { displayName(language.name($0), language: language) }
        return names.isEmpty ? displayName(language.destinationName(journey), language: language)
            : names.joined(separator: language.isLatin ? "&\n" : "・")
    }

    // The onboard English display marks long vowels even when the
    // timetable uses the unaccented spelling.
    private static let englishNames = [
        "Tokyo": "Tōkyō", "Otsuka": "Ōtsuka", "Shin-Okubo": "Shin-Ōkubo",
        "Osaki": "Ōsaki", "Hamamatsucho": "Hamamatsuchō", "Yurakucho": "Yūrakuchō"
    ]

    private func displayName(_ name: String, language: TrainLCDLanguage) -> String {
        guard language.isLatin, journey.line.id == "Railway:JR-East.Yamanote" else { return name }
        return Self.englishNames[name] ?? name
    }

    private static let hubCodes = [
        "JY01": "TYO", "JY03": "AKB", "JY05": "UEN", "JY07": "NPR",
        "JY13": "IKB", "JY17": "SJK", "JY20": "SBY", "JY25": "SGW", "JY28": "HMC", "JY29": "SMB"
    ]

    // MARK: - Header

    private func header(language: TrainLCDLanguage, phase: LCDPhase, now: Date, page: LCDInformationPage,
                        mapped: Bool) -> some View {
        let yamanote = journey.line.id == "Railway:JR-East.Yamanote"
        let platform = page == .transfers && yamanote
        // The platform page uses four points of the space above the gate banners.
        let platformMap = platform && mapped
        let inlineCar = (yamanote || page == .overview) && language.isLatin
        // The stopped equipment guide carries the station number and hub
        // code (Hitachi Review, 2021, figure 6). The approach uses the full name area.
        let numbered = (yamanote && (page == .overview || (platformMap && phase == .dwelling)))
            || (page == .local && numberedArc)
        let early = page == .local && earlyArc
        // The Tamachi panel places the stripe at x=86…101 and
        // bottom-aligns a lone JY square with the two-character name.
        let moving = page == .local && numbered
        let movingJapanese = moving && language == .ja
        let englishOverview = yamanote && page == .overview && language == .en
        let stoppedGuide = platformMap && numbered
        let japaneseGuide = stoppedGuide && language == .ja
        let stoppedArc = page == .local && phase == .dwelling
        // On the unnumbered stopped map the stripe spans x=85...100.
        let original = stoppedArc && yamanote && !journey.line.isCustom
        let largeDirection = stoppedGuide || englishOverview || original
        let directionWidth: CGFloat = stoppedGuide ? 81 : (original || platform || early || moving ? 75 : 84)
        let stripeWidth: CGFloat = stoppedGuide ? 14 : (original || platform || early || moving ? 15 : 13)
        let latinSize: CGFloat = switch page {
        case .transfers where platformMap: stoppedGuide ? 41 : 39
        case .overview where englishOverview: 40
        case .overview where numbered: 38
        case .local where stoppedArc: original ? 40 : 37
        case .transfers where platform: 36
        default: 35
        }
        let clock = LCDClock.formatter.string(from: now)
        let paddedClock = clock.count == 4 ? "0" + clock : clock
        return HStack(spacing: 0) {
            VStack(alignment: language.isLatin ? .leading : .trailing, spacing: 1) {
                if language.isLatin {
                    Text(verbatim: "Bound for")
                        .font(LCDFont.latin(size: largeDirection ? 8.5 : 7.5, weight: .bold))
                        .opacity(0.85)
                        .frame(height: 8)
                    let direction = directionName(language)
                    if largeDirection {
                        // Keep the ampersand on the first line. Each hub can
                        // condense independently without shrinking both rows.
                        let hubs = direction.components(separatedBy: "\n").prefix(2)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(hubs.indices, id: \.self) { index in
                                LCDMapLabel(text: hubs[index],
                                            font: LCDFont.latin(size: 13, weight: .bold),
                                            color: .white, anchor: .leading)
                                    .frame(height: englishOverview ? 13 : 12.5)
                            }
                        }
                    } else if yamanote && !direction.contains("\n") {
                        LCDMapLabel(text: direction, font: LCDFont.latin(size: 12, weight: .bold),
                                    color: .white, anchor: .leading)
                            .frame(height: 14)
                    } else {
                        Text(verbatim: direction)
                            .font(LCDFont.latin(size: 12, weight: .bold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .minimumScaleFactor(0.35)
                            .frame(height: platformMap ? 25 : 28, alignment: .bottomLeading)
                    }
                } else {
                    // The platform sign uses a narrow separator between the two hubs.
                    let direction = directionName(language)
                    let narrowSeparator = japaneseGuide || early || movingJapanese || (original && language == .ja)
                    LCDMapLabel(text: narrowSeparator ? direction.replacingOccurrences(of: "・", with: "･") : direction,
                                font: LCDFont.gothic(size: narrowSeparator ? 16 : 15, weight: .heavy),
                                color: .white, anchor: .trailing)
                        .frame(height: narrowSeparator ? 18 : 17)
                    Text(verbatim: language.directionSuffix)
                        .font(LCDFont.label(language, size: narrowSeparator ? 8 : 6.5, weight: .bold))
                        .frame(height: narrowSeparator ? 9 : 7)
                }
            }
            .foregroundColor(.white)
            .frame(width: directionWidth, alignment: language.isLatin ? .leading : .trailing)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.leading, original ? 2.5 : englishOverview ? 5 : 6)
            .padding(.bottom, original ? 2 : englishOverview ? 4 : 3)

            Rectangle()
                .fill(early ? Color(hex: "#6FAD32") : displayColor)
                .frame(width: stripeWidth)
                .padding(.bottom, original ? 1.5 : 3)
                .padding(.leading, moving ? 5 : original ? 7.5 : stoppedGuide ? 5 : englishOverview ? 4 : 7)

            VStack(spacing: 0) {
                HStack {
                    Text((platform || stoppedArc) && language.isLatin && phase == .dwelling ? "Now stopping at" : headlineLabel(language: language, phase: phase))
                        .font(language.isLatin ? LCDFont.latin(size: original ? 14 : stoppedGuide ? 13.5 : platformMap ? 13 : 12, weight: .bold)
                                               : LCDFont.gothic(size: 12, weight: .bold))
                    Spacer(minLength: 3)
                    Text(verbatim: paddedClock)
                        .font(LCDFont.latin(size: numbered && !japaneseGuide ? 15 : 14))
                        .padding(.trailing, original || japaneseGuide || movingJapanese ? 8 : 0)
                        .padding(.trailing, early && !inlineCar ? 30 : (numbered || stoppedArc) && !inlineCar ? 21 : platformMap && inlineCar ? 6 : 0)
                    if inlineCar {
                        HStack(alignment: .top, spacing: 2) {
                            Text(verbatim: "Car No.")
                                .font(LCDFont.latin(size: 5.5))
                                .padding(.top, 2)
                            Text(verbatim: String(lcdCar.number))
                                .font(LCDFont.latin(size: 16))
                                .modifier(CarNumberSkew())
                        }
                        .padding(.horizontal, 5)
                    }
                }
                .foregroundStyle(.white)
                .frame(height: platformMap ? 19 : 16)
                .offset(y: japaneseGuide ? 3 : 0)
                HStack(spacing: 4) {
                    if (!platform || numbered) && !stoppedArc && !early,
                       let station = headlineStation, !station.stationCode.isEmpty {
                        VStack(spacing: 0) {
                            if let hub = Self.hubCodes[station.stationCode], journey.line.id == "Railway:JR-East.Yamanote" {
                                Text(verbatim: hub)
                                    .font(LCDFont.latin(size: 8, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(height: 9)
                            }
                            StationNumberBadge(code: station.stationCode, color: displayColor,
                                               styleOverride: journey.line.badgeStyleId)
                                .frame(width: 28, height: 28)
                        }
                        .background {
                            if numbered {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color(hex: "#25272B"))
                                    .padding(-2)
                            }
                        }
                        .offset(y: moving && Self.hubCodes[station.stationCode] == nil ? 3.5 : 0)
                    }
                    if let station = headlineStation {
                        let name = displayName(language.name(station), language: language)
                        // The capital macron rises above the cap line into “Now stopping at”.
                        // Center the accented name in the space beside the station badge.
                        let macronInset: CGFloat = yamanote && language == .en && name.contains("Ō") ? 4 : 0
                        // Leave space below the j in Shinjuku and above the Ō in Ōsaki.
                        let originalLatin = original && language.isLatin
                        let titleScale: CGFloat = originalLatin ? (macronInset > 0 ? 0.9 : 0.96) : englishOverview ? 0.95 : 1
                        let titleOffset: CGFloat = originalLatin ? (macronInset > 0 ? 3.5 : -2.3)
                            : macronInset + (stoppedGuide && inlineCar ? -3 : inlineCar ? (numbered || platform ? -2 : -1) : 0)
                        let spaced = (stoppedArc || numbered || early) && language == .ja && name.count == 2
                        let spacing: CGFloat = spaced ? (early ? 60 : movingJapanese ? 46 : 40) : (name.count < 4 ? 24 : 4)
                        let japaneseSize: CGFloat = (original || early) && language == .ja ? 41 : numbered && language == .ja ? 40 : (spaced ? 39 : numbered ? 36 : 34)
                        // Short names extend under the clock on the stopped platform
                        // page. Longer names need clearance from the car label.
                        let guideExtension: CGFloat = movingJapanese && spaced ? 13 : japaneseGuide ? (name.count <= 3 ? 14 : 5) : 0
                        Group {
                            if spaced {
                                // Only the gap flexes. Keep both kanji at their natural width.
                                HStack(spacing: 0) {
                                    Text(verbatim: String(name.prefix(1)))
                                    Spacer(minLength: 0).frame(maxWidth: spacing)
                                    Text(verbatim: String(name.suffix(1)))
                                }
                                .font(LCDFont.gothic(size: japaneseSize, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Text(verbatim: name))
                            } else {
                                LCDMapLabel(text: name, font: language.isLatin ? LCDFont.latin(size: latinSize, weight: .bold)
                                                                          : LCDFont.gothic(size: japaneseSize, weight: .bold),
                                            color: .white, tracking: language.isLatin ? (original ? 1.4 : 0) : spacing)
                            }
                        }
                            .padding(.trailing, -guideExtension)
                            .padding(.leading, spaced ? 0 : numbered && !inlineCar ? (stoppedGuide ? 11 : 18) : 0)
                            .padding(.trailing, (stoppedArc || platformMap) && inlineCar ? 22 : englishOverview ? 17 : numbered && inlineCar ? 6 : 0)
                            .padding(.horizontal, yamanote && inlineCar && !numbered && !stoppedArc ? 5 : 0)
                            .scaleEffect(x: 1, y: titleScale)
                            .offset(y: titleOffset)
                    }
                }
                .frame(height: platformMap ? 41 : 40)
            }
            .padding(.leading, 6)

            if !inlineCar {
                VStack(alignment: .center, spacing: -2) {
                    if language.isLatin {
                        Text(verbatim: "Car")
                            .font(LCDFont.latin(size: 6.5, weight: .bold))
                        Text(verbatim: "\(lcdCar.number)")
                            .font(LCDFont.latin(size: 14, weight: .bold))
                    } else {
                        Text(verbatim: "\(lcdCar.number)")
                            .font(.system(size: original || movingJapanese ? 16 : 14, weight: .regular))
                        Text(verbatim: language.carLabel)
                            .font(LCDFont.label(language, size: 6.5, weight: .regular))
                    }
                }
                .foregroundColor(.white)
                .modifier(CarNumberSkew())
                .frame(maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, original || movingJapanese ? 0 : 3)
                .padding(.leading, 8)
                .padding(.trailing, movingJapanese ? 5 : original ? 6 : numbered ? 9 : 3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Pin to the design height: the gothic name's tall line box would
        // otherwise inflate the header, sinking bottom-anchored items under
        // the arc body and pushing the top row off screen.
        .frame(height: Self.headerHeight + (platformMap || early ? 4 : 0))
        .background(Color(hex: early ? "#34332F" : "#08090B"))
    }

    // MARK: - Arc Body

    private func arcBody(now: Date, language: TrainLCDLanguage, markerLit: Bool) -> some View {
        let stopped = atCall
        let stops = arcStops(now: now, stopped: stopped)
        let mirrored = orientation == .right
        let numbered = numberedArc
        let loopStop = stopped && !journey.line.isCustom && journey.line.id == "Railway:JR-East.Yamanote"
        let early = earlyArc
        let positions = loopStop ? Self.stoppedT : Self.stopT
        let control = loopStop ? CGPoint(x: 119, y: 63) : Self.arcControl1

        // On the stopped Harajuku and Shinjuku panels the lane is wider
        // near the bottom but narrows more quickly between minute circles.
        func laneWidth(_ t: CGFloat) -> CGFloat {
            loopStop ? 50 * pow(max(0, 1 - t), 1.85) + 11.5 : Self.arcWidth(t)
        }

        return ZStack {
            Canvas { ctx, size in
                func x(_ p: CGPoint) -> CGPoint {
                    mirrored ? CGPoint(x: size.width - p.x, y: p.y) : p
                }

                // Sample each corner on the taper. The two sides sit at
                // equal fractions of the lane width despite the skew.
                func markerCorner(_ t: CGFloat, side: CGFloat) -> CGPoint {
                    let center = arcPoint(t, control: control)
                    let normal = arcNormal(t, control: control)
                    // The stopped E235 badge spans about 58% of the band
                    // measured normal to the lane at Harajuku and Shinjuku.
                    let offset = side * laneWidth(t) * (loopStop ? 0.29 : 0.31)
                    return x(CGPoint(x: center.x + normal.x * offset,
                                     y: center.y + normal.y * offset))
                }

                let samples = 25
                func bandPath(from t0: CGFloat, to t1: CGFloat,
                              upperScale: CGFloat = 1.0, lowerScale: CGFloat = 1.0) -> Path {
                    var upperEdge: [CGPoint] = []
                    var lowerEdge: [CGPoint] = []
                    for i in 0...samples {
                        let t = t0 + (t1 - t0) * CGFloat(i) / CGFloat(samples)
                        let p = arcPoint(t, control: control)
                        let n = arcNormal(t, control: control)
                        let half = laneWidth(t) / 2
                        upperEdge.append(x(CGPoint(x: p.x - n.x * half * upperScale,
                                                   y: p.y - n.y * half * upperScale)))
                        lowerEdge.append(x(CGPoint(x: p.x + n.x * half * lowerScale,
                                                   y: p.y + n.y * half * lowerScale)))
                    }
                    var band = Path()
                    band.move(to: upperEdge[0])
                    for p in upperEdge.dropFirst() { band.addLine(to: p) }
                    for p in lowerEdge.reversed() { band.addLine(to: p) }
                    band.closeSubpath()
                    return band
                }
                func shadowPath(from t0: CGFloat, to t1: CGFloat) -> Path {
                    var shadow = Path()
                    for i in 0...samples {
                        let t = t0 + (t1 - t0) * CGFloat(i) / CGFloat(samples)
                        let p = arcPoint(t, control: control)
                        let n = arcNormal(t, control: control)
                        let offset = laneWidth(t) / 2 + 1.0
                        let point = x(CGPoint(x: p.x + n.x * offset, y: p.y + n.y * offset))
                        if i == 0 { shadow.move(to: point) } else { shadow.addLine(to: point) }
                    }
                    return shadow
                }
                /// The junction stop before `index`, where the colour turns.
                func boundaryT(_ index: Int) -> CGFloat {
                    positions[min(max(index - 1, 0), positions.count - 1)]
                }

                // One run per line ridden, so the arc changes colour where the
                // train changes line — a 乗り換え or a 直通 junction.
                let runs = LCDBandSegments.runs(stops.map(\.station), fallback: displayColor)
                for run in runs.isEmpty ? [(color: displayColor, range: 0...0)] : runs {
                    // A hair of overlap, or the runs leave a seam between them.
                    let t0 = run.range.lowerBound == 0 ? 0 : boundaryT(run.range.lowerBound) - 0.004
                    let t1 = run.range.upperBound >= stops.count - 1
                        ? 1 : boundaryT(run.range.upperBound + 1)
                    if early && runs.count == 1 && itinerary == nil {
                        // The original edges converge at different rates. Drawing
                        // them independently keeps the distant labels clear.
                        var edge = Path()
                        edge.move(to: x(CGPoint(x: 365.5, y: 0)))
                        edge.addCurve(to: x(CGPoint(x: 147.5, y: 141)),
                                      control1: x(CGPoint(x: 253, y: 13)),
                                      control2: x(CGPoint(x: 177.5, y: 61)))
                        var lane = edge
                        lane.addLine(to: x(CGPoint(x: 91, y: 141)))
                        lane.addCurve(to: x(CGPoint(x: 274.5, y: 0)),
                                      control1: x(CGPoint(x: 125, y: 64.5)),
                                      control2: x(CGPoint(x: 200, y: 20)))
                        lane.closeSubpath()
                        ctx.fill(lane, with: .color(Color(hex: "#60A432")))
                        ctx.stroke(edge, with: .color(Color(hex: "#375421")), lineWidth: 1.7)
                        continue
                    }
                    let color = stops.indices.contains(run.range.lowerBound) &&
                        stops[run.range.lowerBound].id.hasPrefix("Station:JR-East.Yamanote.") ? displayColor : run.color
                    ctx.fill(bandPath(from: t0, to: t1), with: .color(color))
                    ctx.stroke(
                        shadowPath(from: t0, to: t1), with: .color(arcShadow(color)),
                        style: StrokeStyle(lineWidth: 2.0, lineCap: .butt)
                    )
                }

                for (index, stop) in stops.enumerated() {
                    // Leave space behind the first bubble for the moving chevron.
                    let classic = early ? Self.earlyStops[index] : nil
                    let slot = numbered ? Self.arcBadges[index] : nil
                    let t = slot?.t ?? (index == 0 && !stopped ? 0.225 : positions[index])
                    var center = arcPoint(t, control: control)
                    if numbered && index == 0 {
                        center.x += 2.75
                        center.y -= 3
                    }
                    let p = x(classic?.circle ?? center)
                    let radius = loopStop && index == 4 ? 7.15 : (classic?.radius ?? slot?.radius ?? Self.stopRadius[index])
                    let circleRect = CGRect(
                        x: p.x - radius, y: p.y - radius,
                        width: radius * 2, height: radius * 2
                    )
                    if index == 0 && stopped {
                        ctx.drawLayer { layer in
                            var marker = Path()
                            marker.addLines([
                                markerCorner(0.155, side: -1), markerCorner(loopStop ? 0.221 : 0.22, side: -1),
                                x(arcPoint(0.245, control: control)), markerCorner(loopStop ? 0.238 : 0.24, side: 1),
                                markerCorner(loopStop ? 0.16 : 0.162, side: 1)
                            ])
                            marker.closeSubpath()
                            layer.fill(marker.offsetBy(dx: mirrored ? 0.5 : -0.5, dy: 2), with: .color(.black.opacity(0.48)))
                            layer.fill(marker, with: .color(Self.markerRed))
                            layer.stroke(marker, with: .color(.white), lineWidth: 0.9)
                            layer.translateBy(x: p.x, y: p.y)
                            if mirrored { layer.scaleBy(x: -1, y: 1) }
                            layer.rotate(by: .degrees(16))
                            let dotWidth: CGFloat = loopStop ? 8.4 : 8
                            let dot = CGRect(x: -dotWidth / 2, y: -3, width: dotWidth, height: 6)
                            layer.fill(Path(ellipseIn: dot), with: .color(.white))
                        }
                    } else if index == 0 {
                        ctx.fill(Path(ellipseIn: circleRect), with: .color(Self.nextGold))
                        ctx.stroke(
                            Path(ellipseIn: circleRect),
                            with: .color(.white),
                            lineWidth: numbered || early ? 0.95 : 1.6
                        )
                    } else {
                        ctx.fill(Path(ellipseIn: circleRect), with: .color(.white))
                        ctx.stroke(
                            Path(ellipseIn: circleRect),
                            with: .color(.black.opacity(0.15)),
                            lineWidth: 0.6
                        )
                    }

                    if let minutes = stop.minutes {
                        let next = (early || numbered) && index == 0
                        let fontSize = radius * (next && minutes < 10 ? 1.35 : early && minutes < 100 ? 1.12 : 0.95)
                        let value = ctx.resolve(
                            Text(verbatim: "\(minutes)")
                                .font(.system(size: fontSize, weight: next ? .bold : .heavy).monospacedDigit())
                                .foregroundColor(.black)
                        )
                        if minutes >= 100 {
                            let width = value.measure(in: CGSize(width: 1000, height: 100)).width
                            ctx.drawLayer { layer in
                                layer.translateBy(x: p.x, y: p.y)
                                layer.scaleBy(x: min(1, radius * 1.48 / max(1, width)), y: 1)
                                layer.draw(value, at: .zero)
                            }
                        } else {
                            ctx.draw(value, at: p)
                        }
                    }
                    let clearance = Self.arcWidth(t) / 2 + 7
                    if index == stops.count - 1 && stop.minutes != nil {
                        // Both viewing directions put the unit to the right of the last number.
                        let unit = language.isLatin ? "(min)" : "(\(language.minuteLabel))"
                        ctx.draw(
                            ctx.resolve(
                                Text(verbatim: unit)
                                    .font(language.isLatin ? LCDFont.latin(size: 5.5, weight: .bold)
                                                  : LCDFont.gothic(size: 5.5, weight: .bold))
                                    .foregroundColor(.black)
                            ),
                            at: CGPoint(x: p.x + radius + 6, y: p.y),
                            anchor: .center
                        )
                    }

                    let labelDX = Self.labelDX[min(index, Self.labelDX.count - 1)]
                    let labelDY = Self.labelDY[min(index, Self.labelDY.count - 1)]
                    let stoppedLabel = loopStop && language == .ja ? Self.stoppedLabels[index] : nil
                    let labelSize = stoppedLabel?.size ?? (Self.labelSize[index] + (early && index < 2 ? 1 : 0))
                    let title = language.name(stop.station)
                    // Kerning also adds a trailing gap on a right-aligned label.
                    // Insert space only between the two full-width characters.
                    let spacedTitle = language == .ja && title.count == 2
                        ? title.map(String.init).joined(separator: index == 0 ? "\u{2001}" : "\u{2002}\u{2006}")
                        : title
                    let name = ctx.resolve(
                        Text(verbatim: spacedTitle)
                            .font(language.isLatin ? LCDFont.latin(size: labelSize * 0.8, weight: .bold)
                                                   : LCDFont.gothic(size: labelSize, weight: .bold))
                            .foregroundColor(.black)
                    )
                    var labelPoint = CGPoint(
                        x: p.x + (mirrored ? clearance - labelDX : -clearance + labelDX),
                        y: p.y + labelDY
                    )
                    if let stoppedLabel { labelPoint = x(stoppedLabel.point) }
                    if let classic { labelPoint = x(classic.label) }
                    if let slot, let badge = ctx.resolveSymbol(id: index) {
                        let center = x(CGPoint(x: slot.x, y: slot.y))
                        ctx.drawLayer { layer in
                            layer.translateBy(x: center.x, y: center.y)
                            layer.scaleBy(x: slot.side / badge.size.width, y: slot.side / badge.size.height)
                            layer.draw(badge, at: .zero)
                        }
                        labelPoint = x(CGPoint(x: slot.x - slot.side / 2 - 2, y: slot.y))
                    }
                    let labelAnchor: UnitPoint = mirrored ? .leading : .trailing
                    let labelRoom = mirrored
                        ? size.width - labelPoint.x - 4
                        : labelPoint.x - 4
                    let nameWidth = name.measure(in: CGSize(width: 1000, height: 1000)).width
                    // Long names such as 高輪ゲートウェイ occupy four character
                    // widths on the numbered panel, leaving the outer margin clear.
                    let characterLimit: CGFloat = numbered && index == 1 ? 3.6 : 4
                    let available = (numbered || early || loopStop) && language == .ja ? min(labelRoom, labelSize * characterLimit) : labelRoom
                    let labelScale = min(1, max(1, available) / max(1, nameWidth))
                    if labelScale < 1 {
                        ctx.drawLayer { layer in
                            layer.translateBy(x: labelPoint.x, y: labelPoint.y)
                            layer.scaleBy(x: labelScale, y: 1)
                            layer.draw(name, at: .zero, anchor: labelAnchor)
                        }
                    } else {
                        ctx.draw(name, at: labelPoint, anchor: labelAnchor)
                    }
                }

                guard !stopped, !stops.isEmpty else { return }
                var marker = Path()
                if numbered {
                    // The inside end is foreshortened. Mirror the finished outline
                    // so the short end follows the inside of the bend.
                    marker.addLines([
                        x(CGPoint(x: 113.8, y: 124.3)), x(CGPoint(x: 128.9, y: 124.85)),
                        x(CGPoint(x: 139.15, y: 135.25)), x(CGPoint(x: 136.65, y: 142.6)),
                        x(CGPoint(x: 125.15, y: 133.3)), x(CGPoint(x: 110.1, y: 133.3))
                    ])
                } else {
                    let front = [CGPoint(x: 113.65, y: 120.55), CGPoint(x: 127.9, y: 122),
                                 CGPoint(x: 138.6, y: 132)]
                    let back = front.reversed().map { CGPoint(x: $0.x - 4.1, y: $0.y + 9.05) }
                    marker.addLines((front + back).map(x))
                }
                marker.closeSubpath()
                if numbered || early {
                    ctx.fill(marker.offsetBy(dx: 0, dy: 1), with: .color(.black.opacity(0.27)))
                }
                ctx.fill(marker, with: .color(markerLit ? Self.markerRed : Self.markerRedDim))
                ctx.stroke(marker, with: .color(.white), lineWidth: numbered ? 1.7 : (early ? 0.75 : 1.8))
            } symbols: {
                if numbered {
                    ForEach(stops.indices, id: \.self) { index in
                        let station = stops[index].station
                        if station.stationCode.hasPrefix("JY") {
                            // The map uses a tighter corner and taller, narrower
                            // numerals than the badge in the headline.
                            VStack(spacing: 0) {
                                Text(verbatim: "JY")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .frame(height: 9)
                                Text(verbatim: String(station.stationCode.dropFirst(2)))
                                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                    .frame(height: 11)
                            }
                            .fontWidth(.condensed)
                            .foregroundStyle(.black)
                            .frame(width: 28, height: 28)
                            .background(.white)
                            .overlay(RoundedRectangle(cornerRadius: 2.5, style: .circular)
                                .strokeBorder(displayColor, lineWidth: 2.8))
                            .tag(index)
                        } else if !station.stationCode.isEmpty {
                            StationNumberBadge(code: station.stationCode, color: displayColor,
                                               styleOverride: journey.line.badgeStyleId)
                                .frame(width: 28, height: 28)
                                .tag(index)
                        }
                    }
                }
            }

            transferPanel(language: language, numbered: numbered, loopStop: loopStop)
                .frame(
                    maxWidth: .infinity, maxHeight: .infinity,
                    alignment: mirrored ? .topLeading : .topTrailing
                )
                // Short transfer lists start at the same height as the Shinjuku grid.
                .padding(.top, loopStop || early ? 37 : 40)
                .padding(mirrored ? .leading : .trailing, loopStop || early ? 5 : 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        // The arc bezier overshoots the top edge; on screen the Canvas clips
        // it, but ImageRenderer (share/PiP frames) does not — clip explicitly.
        .clipped()
        .overlay(alignment: mirrored ? .bottomLeading : .bottomTrailing) {
            LCDMapLabel(text: "のりかえ、待合せ時間は含まれません。電車により多少時間が異なります。",
                        font: LCDFont.gothic(size: 5.5), color: .black.opacity(0.8),
                        anchor: mirrored ? .leading : .trailing)
                // On the stopped Harajuku and Shinjuku maps the note
                // occupies about 42% of the screen beside the green lane.
                .frame(width: early || loopStop ? 150 : 177, height: 7)
                .opacity(stops.contains { $0.minutes != nil } ? 1 : 0)
                .padding(.horizontal, 5)
                .padding(.bottom, loopStop ? 1 : 2)
        }
    }

    /// The overview follows the direction of travel around both sides of the oval.
    private func loopOverview(now: Date, language: TrainLCDLanguage) -> some View {
        let journey = itinerary?.journey ?? self.journey
        let state = itinerary?.state ?? self.state
        let path = journey.journeyStations
        let focus = state.currentStationIndex ?? state.segmentTo
        let loop = journey.line.id == "Railway:JR-East.Yamanote"
        let all = loop ? StaticTrainData.line(withId: journey.line.id)?.trainLine.stations ?? journey.line.stations
                       : journey.line.stations
        let stations: [Station]
        if loop, path.count > 1,
           let start = all.firstIndex(where: { $0.id == path[0].id }),
           let kanda = all.firstIndex(where: { $0.stationCode == "JY02" }),
           let shinjuku = all.firstIndex(where: { $0.stationCode == "JY17" }),
           kanda < shinjuku {
            // Fixed map, with bends between Tokyo/Kanda and Shin-Okubo/Shinjuku.
            // Only the marker and minutes advance as the train moves.
            let upper = Array(all[kanda..<shinjuku])
            let lower = Array(all[shinjuku...] + all[..<kanda])
            let forward = all[(start + 1) % all.count].id == path[1].id
            stations = forward ? upper + lower : Array(upper.reversed()) + Array(lower.reversed())
        } else {
            let start = max(0, min(focus - 5, path.count - 30))
            stations = Array(path.dropFirst(start).prefix(30))
        }
        let entries = Dictionary((journey.hasSchedule ? journey.upcomingTimetable(from: state) : []).map { ($0.stationId, $0) },
                                 uniquingKeysWith: { first, _ in first })
        let seconds = journey.railSeconds(at: now) - state.delayMinutes * 60
        let remaining = journey.remainingServiceCalls(from: state, includingTransfers: true)
        // Both sides of the loop retain their station dots beyond the
        // roughly half-hour countdown shown on the onboard overview.
        let timedStops = remaining.filter { station in
            guard let entry = entries[station.id],
                  let arrival = entry.arrivalSeconds() ?? entry.departureSeconds() else { return false }
            return !loop || arrival - seconds <= 30 * 60
        }
        let future = Set(timedStops.map(\.id))
        // Each rail gets a minute unit at its last numbered stop, including
        // the Tokyo/Kanda bend when the countdown continues on the other rail.
        let upperIDs = Set(stations.prefix((stations.count + 1) / 2).map(\.id))
        let upperEnd = timedStops.last { upperIDs.contains($0.id) }?.id
        let lowerEnd = timedStops.last { !upperIDs.contains($0.id) }?.id
        let current = headlineStation?.id
        let moving = !atCall
        // On the 360-point panel the two rails are 34 points apart.
        // Use the same centers for the dots, chevrons and station labels.
        let railOffset: CGFloat = 17
        let railWidth: CGFloat = loop ? 13.6 : 13
        let centerShift: CGFloat = language.isLatin ? -1 : 1
        let left = orientation == .left
        return Canvas { ctx, size in
            let half = (stations.count + 1) / 2
            guard half > 0 else { return }
            let pitch = (size.width - 58) / CGFloat(half)
            let mid = size.height / 2 + centerShift
            let oval = CGRect(x: 13, y: mid - railOffset, width: size.width - 26, height: railOffset * 2)
            let track = Path(roundedRect: oval, cornerRadius: 14)
            if itinerary == nil {
                ctx.stroke(track, with: .color(displayColor), lineWidth: railWidth)
            } else {
                // Split the oval at station centers. The lower row runs back
                // across the panel, so its first segment owns the bend.
                for upper in [true, false] {
                    let row = upper ? Array(stations.prefix(half)) : Array(stations.dropFirst(half))
                    guard !row.isEmpty else { continue }
                    let forward = upper == left
                    let ordered = forward ? row : Array(row.reversed())
                    let origin = forward ? 29 : size.width - 29 - CGFloat(row.count) * pitch
                    for run in LCDBandSegments.of(ordered, fallback: displayColor, columnWidth: pitch,
                                                  origin: origin, travelsForward: forward) {
                        var layer = ctx
                        let clip = CGRect(x: run.start, y: upper ? 0 : mid,
                                          width: (run.end ?? size.width) - run.start, height: mid + 2)
                        layer.clip(to: Path(clip))
                        layer.stroke(track, with: .color(run.color), lineWidth: railWidth)
                    }
                }
            }
            // Carry the white direction mark across the entire green band.
            let span: CGFloat = loop ? railWidth / 2 : 6
            for edge in [13.0, size.width - 13] {
                let dy: CGFloat = (edge < size.width / 2) == left ? -1.5 : 1.5
                var joint = Path()
                joint.move(to: CGPoint(x: edge - span, y: mid - dy))
                joint.addLine(to: CGPoint(x: edge, y: mid + dy))
                joint.addLine(to: CGPoint(x: edge + span, y: mid - dy))
                ctx.stroke(joint, with: .color(.white), lineWidth: loop ? 1.35 : 1)
            }
            for (index, station) in stations.enumerated() {
                let upper = index < half
                let slot = upper ? index : 2 * half - 1 - index
                let offset = 29 + (CGFloat(slot) + 0.5) * pitch
                let x = left ? offset : size.width - offset
                let y = mid + (upper ? -railOffset : railOffset)
                let entry = entries[station.id]
                let selected = current == station.id
                let active = future.contains(station.id) && entry != nil
                let reverse = upper ? !left : left
                if selected {
                    // The next minute circle is wider than the passed dot.
                    // Bias the pointer toward the dot so both white rims stay separate.
                    let width: CGFloat = moving ? (loop ? 9.4 : 8) : (loop ? 18.5 : 18)
                    let height: CGFloat = moving || loop ? 15.5 : 14
                    let depth: CGFloat = moving ? (loop ? 0.28 : 0.33) : 0.15
                    let mx = moving ? x + (reverse ? 1 : -1) * (pitch / 2 + 1.5) : x
                    let arrow = LCDPositionArrow(left: reverse, moving: moving, depth: depth)
                        .path(in: CGRect(x: mx - width / 2, y: y - height / 2, width: width, height: height))
                    var marker = ctx
                    // Only the moving E235 chevron extends past the rail.
                    if loop && !moving {
                        let rail = CGRect(x: 0, y: y - railWidth / 2, width: size.width, height: railWidth)
                        marker.clip(to: Path(rail))
                    }
                    marker.fill(arrow, with: .color(Self.markerRed))
                    marker.stroke(arrow, with: .color(.white), lineWidth: loop && !moving ? 2 : 1)
                }
                let timed = active && (!selected || moving)
                let radius: CGFloat = timed ? 5.4 : 2.8
                let dot = Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
                ctx.fill(dot, with: .color(selected && moving ? Self.nextGold : .white))
                if selected && moving {
                    ctx.stroke(dot, with: .color(.white), lineWidth: 0.7)
                }
                if timed, let arrival = entry?.arrivalSeconds() ?? entry?.departureSeconds() {
                    let minutes = max(0, (arrival - seconds + 59) / 60)
                    let unitStation = loop ? (upper ? upperEnd : lowerEnd) : timedStops.last?.id
                    if station.id == unitStation {
                        let unit = language.isLatin ? "(min)" : "(\(language.minuteLabel))"
                        // The unit follows the digits even on the return leg.
                        // Keep clear of the moving chevron at a short service’s last call.
                        let unitOnLeft = selected && moving && reverse
                        let point = CGPoint(x: x + (unitOnLeft ? -pitch : pitch) / 2, y: y + 2)
                        let label = ctx.resolve(Text(verbatim: unit).font(LCDFont.latin(size: 4, weight: .bold)).foregroundColor(.black))
                        let width = label.measure(in: size).width
                        var layer = ctx
                        layer.translateBy(x: point.x, y: point.y)
                        layer.scaleBy(x: min(1, (pitch - 12) / max(1, width)), y: 1)
                        layer.draw(label, at: .zero)
                    }
                    ctx.draw(Text(verbatim: String(minutes)).font(LCDFont.latin(size: minutes > 99 ? 5 : 7, weight: .bold))
                        .foregroundColor(.black), at: CGPoint(x: x, y: y))
                }
            }
        }
        .overlay {
            GeometryReader { geo in
                let half = (stations.count + 1) / 2
                let pitch = (geo.size.width - 58) / CGFloat(max(half, 1))
                ForEach(stations.indices, id: \.self) { index in
                    let upper = index < half
                    let slot = upper ? index : 2 * half - 1 - index
                    let offset = 29 + (CGFloat(slot) + 0.5) * pitch
                    let name = displayName(language.name(stations[index]), language: language)
                    let major = Self.directionHubs.contains(stations[index].name)
                    let labelHeight: CGFloat = upper ? 43 : 39
                    Group {
                        if language.isLatin {
                            let rows = name.lcdRows(after: 13)
                            let font = loop ? LCDFont.latin(size: 8.1, weight: major ? .bold : .medium)
                                            : LCDFont.latin(size: 7.7, weight: .bold)
                            // On the Shibuya overview the second line of Takanawa
                            // Gateway reaches the rail. Stagger along the text
                            // baseline before rotating the pair.
                            let stagger = loop && !upper && rows.count == 2
                            VStack(spacing: stagger ? -0.75 : 0) {
                                ForEach(rows.indices, id: \.self) { row in
                                    LCDMapLabel(text: rows[row], font: font,
                                                anchor: upper ? .leading : .trailing)
                                        .frame(width: labelHeight, height: 8)
                                        .offset(x: stagger ? (row == 0 ? -5 : 5) : 0)
                                }
                            }
                            .rotationEffect(.degrees(-60))
                            .offset(x: upper ? 10 : loop ? -12 : -10,
                                    y: loop ? (upper ? 1 : stagger ? -1.5 : -3) : 0)
                        } else {
                            // The reversed panel puts 高輪ゲートウェイ directly
                            // above the footer. Leave room for the last kana.
                            let verticalHeight: CGFloat = loop && !upper ? 35 : labelHeight
                            VerticalStationName(name: name, fontSize: 8.6,
                                                weight: loop && language == .ja ? (major ? .heavy : .medium) : .bold,
                                                charBox: 8.8, availableHeight: verticalHeight,
                                                color: .black, columnAnchor: upper ? .bottom : .top, gothic: true, splitQualifier: true, justifySplit: false)
                                .frame(width: pitch, height: labelHeight, alignment: upper ? .bottom : .top)
                                .offset(y: loop && language == .ja && upper ? -2 : 0)
                        }
                    }
                    .position(x: left ? offset : geo.size.width - offset,
                              y: geo.size.height / 2 + centerShift + (upper ? -47 : 46))
                }
            }
        }
        .overlay(alignment: .bottomLeading) {
            Text(verbatim: language.isLatin ? "Transfer and waiting times are not included. Times may differ by train." :
                    "のりかえ、待合せ時間は含まれません。電車により多少時間が異なります。")
                .font(LCDFont.gothic(size: 5)).foregroundStyle(.black)
                .scaleEffect(x: loop && language == .ja ? 0.9 : 1, y: 1, anchor: .leading)
                .padding(.leading, 7).padding(.bottom, 2)
                .opacity(!timedStops.isEmpty ? 1 : 0)
        }
        .background(Color(hex: "#F5F7FA"))
    }

    private func arcPoint(_ t: CGFloat, control: CGPoint = Self.arcControl1) -> CGPoint {
        let mt = 1 - t
        let a = mt * mt * mt
        let b = 3 * mt * mt * t
        let c = 3 * mt * t * t
        let d = t * t * t
        return CGPoint(
            x: a * Self.arcNear.x + b * control.x + c * Self.arcControl2.x + d * Self.arcFar.x,
            y: a * Self.arcNear.y + b * control.y + c * Self.arcControl2.y + d * Self.arcFar.y
        )
    }

    private func arcShadow(_ base: Color) -> Color {
        let ui = UIColor(base)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return base
        }
        return Color(hue: h, saturation: s, brightness: b * 0.55, opacity: a)
    }

    private func arcTangent(_ t: CGFloat, control: CGPoint) -> CGPoint {
        let mt = 1 - t
        let a = 3 * mt * mt
        let b = 6 * mt * t
        let c = 3 * t * t
        let dx = a * (control.x - Self.arcNear.x)
            + b * (Self.arcControl2.x - control.x)
            + c * (Self.arcFar.x - Self.arcControl2.x)
        let dy = a * (control.y - Self.arcNear.y)
            + b * (Self.arcControl2.y - control.y)
            + c * (Self.arcFar.y - Self.arcControl2.y)
        let length = max(sqrt(dx * dx + dy * dy), 0.001)
        return CGPoint(x: dx / length, y: dy / length)
    }

    private func arcNormal(_ t: CGFloat, control: CGPoint = Self.arcControl1) -> CGPoint {
        let tangent = arcTangent(t, control: control)
        return CGPoint(x: -tangent.y, y: tangent.x)
    }

    // MARK: - Transfer Panel

    @ViewBuilder
    private func transferPanel(language: TrainLCDLanguage, numbered: Bool, loopStop: Bool) -> some View {
        if let station = headlineStation {
            // Fig. 5 lists Chūō and Ginza in the Kanda corner key. Keep
            // the full set of connections on the dedicated transfer page.
            let lines = transfers(at: station).filter { sign in
                guard earlyArc, station.stationCode == "JY02", case .line(let line) = sign else { return true }
                return line.id != "Railway:JR-East.KeihinTohoku"
            }
            if !lines.isEmpty {
                let align: HorizontalAlignment = orientation == .right ? .leading : .trailing
                VStack(alignment: align, spacing: 2.5) {
                    VStack(alignment: align, spacing: loopStop ? 0.5 : 2) {
                        LCDMapLabel(text: transferStationTitle(station, language: language),
                                    font: LCDFont.gothic(size: loopStop ? 8.5 : 9, weight: .heavy),
                                    anchor: orientation == .right ? .leading : .trailing)
                            .frame(height: 10)
                        Text(verbatim: transferGuideLabel(language: language))
                            .font(language.isLatin ? LCDFont.latin(size: 7, weight: .medium)
                                          : LCDFont.gothic(size: loopStop ? 8.4 : 7.5, weight: .regular))
                            .foregroundColor(.black.opacity(0.75))
                            .frame(height: 8)
                    }
                    .padding(.bottom, 2)

                    // The compact key sits flush with the heading on either panel.
                    let columnCount = lines.count > 3 ? 2 : 1
                    // Leave the footer clear at large interchanges such as Tokyo.
                    let rows = (lines.count + columnCount - 1) / columnCount
                    let rowGap: CGFloat = loopStop ? 2.5 : 2
                    // The classic header leaves 140.5 points for the map.
                    // Keep six Tokyo rows above the nine-point timing note.
                    let gridHeight: CGFloat = earlyArc ? 65 : numbered ? 66 : 70
                    let scale = min(1, gridHeight / (CGFloat(rows) * (10 + rowGap) - rowGap))
                    // The photographed Shinjuku key has a 208-pixel column pitch at 1080 wide.
                    let gridWidth: CGFloat = loopStop ? 137 : 142
                    let keyWidth: CGFloat = lines.count > 3 ? gridWidth : lines.map {
                        CGFloat(arcLineName($0, language: language).count) * 8 + 12
                    }.max() ?? 59
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: columnCount),
                              alignment: align, spacing: rowGap * scale) {
                        ForEach(lines.indices, id: \.self) { index in
                            let line = lines[index]
                            HStack(spacing: (loopStop ? 1.3 : 2) * scale) {
                                arcSymbol(line, numbered: numbered, loopStop: loopStop)
                                    .scaleEffect(scale)
                                    .frame(width: 9 * scale, height: 9 * scale)
                                LCDMapLabel(text: arcLineName(line, language: language),
                                            font: LCDFont.gothic(size: 8 * scale, weight: .bold), anchor: .leading)
                                    .frame(height: 10 * scale)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(width: min(keyWidth, columnCount == 1 ? 86 : gridWidth))
                    .padding(orientation == .right ? .leading : .trailing, loopStop && columnCount == 2 ? 1 : 0)
                }
                .foregroundColor(.black)
                .frame(width: lines.count > 3 ? 142 : 86, alignment: orientation == .right ? .leading : .trailing)
                .offset(y: (numbered || earlyArc) && lines.count <= 3 ? -4 : 0)
            }
        }
    }

    private func transferStationTitle(_ station: Station, language: TrainLCDLanguage) -> String {
        switch language {
        case .ja: return "\(station.name)駅"
        case .en: return station.nameEn.isEmpty ? station.name : station.nameEn
        case .zh: return "\(language.name(station))站"
        case .ko: return "\(language.name(station))역"
        }
    }

    private func transferGuideLabel(language: TrainLCDLanguage) -> String {
        switch language {
        case .ja: return "乗換えのご案内"
        case .en: return "Transfer Guide"
        case .zh: return "换乘指南"
        case .ko: return "환승 안내"
        }
    }

    // MARK: - Data

    private struct ArcStop: Identifiable {
        let id: String
        let station: Station
        let minutes: Int?
    }

    /// Nearest first; while dwelling the current station leads ("ただいま"),
    /// else the nearest upcoming stop leads ("次は").
    private func arcStops(now: Date, stopped: Bool) -> [ArcStop] {
        let journey = itinerary?.journey ?? self.journey
        let state = itinerary?.state ?? self.state
        let stops = journey.remainingServiceCalls(from: state, includingTransfers: true).prefix(Self.maxStops)
        let entries = Dictionary((journey.hasSchedule ? journey.upcomingTimetable(from: state) : []).map { ($0.stationId, $0) },
                                 uniquingKeysWith: { first, _ in first })
        let seconds = journey.railSeconds(at: now) - state.delayMinutes * 60
        return stops.enumerated().map { index, station in
            let entry = entries[station.id]
            let arrival = entry?.arrivalSeconds() ?? entry?.departureSeconds()
            return ArcStop(id: station.id, station: station,
                           minutes: index == 0 && stopped ? nil : arrival.map { max(0, ($0 - seconds + 59) / 60) })
        }
    }

    private func headlineLabel(language: TrainLCDLanguage, phase: LCDPhase) -> String {
        language.headline(phase) { japanese(phase: $0) }
    }

    private func japanese(phase: LCDPhase) -> String {
        switch phase {
        case .next: return "次は"
        case .approaching: return "まもなく"
        case .dwelling: return "ただいま"
        }
    }

    private var atCall: Bool {
        guard let index = state.currentStationIndex else { return false }
        let path = journey.journeyStations
        return path.indices.contains(index) && journey.scheduledCall(from: index)?.id == path[index].id
    }

    private var headlineStation: Station? {
        let stations = journey.journeyStations
        guard !stations.isEmpty else { return nil }
        let index = state.currentStationIndex ?? state.segmentTo
        return journey.scheduledCall(from: index) ?? stations[max(0, min(index, stations.count - 1))]
    }

    // The older curved display groups JR services by route and uses filled
    // squares, train pictograms and subway roundels in the transfer key.
    @ViewBuilder
    private func arcSymbol(_ connection: LCDTransferSign, numbered: Bool, loopStop: Bool) -> some View {
        switch connection {
        case .shinkansen(let group):
            group.icon(size: 9)
        case .line(let line):
            if numbered && line.id.hasPrefix("Railway:JR-East.") && !line.lineSymbol.isEmpty && line.lineSymbol != "JR" {
                LineSymbolBadge(symbol: line.lineSymbol, color: line.color, dimension: 9,
                                styleOverride: line.badgeStyleId, lineId: line.id)
            } else if loopStop && (line.id.hasPrefix("Railway:Keio.") || line.id.hasPrefix("Railway:Odakyu.")) {
                commuterPictogram
                    .frame(width: 25, height: 25)
                    .scaleEffect(9.0 / 25)
                    .frame(width: 9, height: 9)
                    .background(.black)
            } else {
                arcLineSymbol(line)
            }
        }
    }

    @ViewBuilder
    private func arcLineSymbol(_ line: TrainLine) -> some View {
        if let mark = LCDOperatorMark(line: line, size: 9) {
            mark
        } else if line.id == "Railway:JR-East.ShonanShinjuku" {
            VStack(spacing: 0) {
                Color(hex: "#E98B32")
                Color(hex: "#2666A7")
            }
            .frame(width: 9, height: 9)
        } else if line.id.hasPrefix("Railway:JR-East.") {
            Rectangle().fill(line.color).frame(width: 9, height: 9)
        } else if line.id.hasPrefix("Railway:Keio.") || line.id.hasPrefix("Railway:Odakyu.") {
            Image(systemName: "tram.fill").font(.system(size: 7)).foregroundStyle(.white)
                .frame(width: 9, height: 9).background(.black)
        } else {
            LineSymbolBadge(symbol: line.lineSymbol, color: line.color, dimension: 9,
                            styleOverride: line.badgeStyleId, lineId: line.id)
        }
    }

    private func arcLineName(_ connection: LCDTransferSign, language: TrainLCDLanguage) -> String {
        let line: TrainLine
        switch connection {
        case .line(let value): line = value
        case .shinkansen(let group): return group.name(language)
        }
        if language == .ja {
            switch line.id {
            case "Railway:JR-East.ChuoRapid": return "中央線"
            case "Railway:JR-East.ChuoSobuLocal": return "中央線各駅停車"
            case "Railway:Odakyu.Odawara": return "小田急線"
            case "Railway:Toei.Oedo": return "都営大江戸線"
            default: break
            }
        }
        return language.lineName(line)
    }

    private func transfers(at station: Station) -> [LCDTransferSign] {
        let lines = journey.lcdTransfers(at: station)
        guard !journey.line.isCustom else { return lines.map(LCDTransferSign.line) }
        guard station.id == "Station:JR-East.Yamanote.Shinjuku" else {
            return LCDTransferSign.connections(at: station.id, lines: lines)
        }
        let order = ["JR-East.ChuoRapid", "JR-East.ChuoSobuLocal", "JR-East.ShonanShinjuku",
                     "JR-East.SaikyoKawagoe", "Odakyu.Odawara", "Keio.Keio",
                     "TokyoMetro.Marunouchi", "Toei.Shinjuku", "Toei.Oedo"]
        return order.compactMap { key in lines.first { $0.id == "Railway:" + key } }.map(LCDTransferSign.line)
    }

    private struct CarNumberSkew: GeometryEffect {
        func effectValue(size: CGSize) -> ProjectionTransform {
            ProjectionTransform(CGAffineTransform(
                a: 1, b: 0, c: -0.18, d: 1,
                tx: 0.18 * size.height / 2, ty: 0
            ))
        }
    }
}


