import SwiftUI
import Backbone

private extension TrainLCDLanguage {
    // English route map at https://www.mir.co.jp/en/howto/route_map/
    // Only replace the older data spellings. Preserve overrides and other lines.
    static let txSpellings = [
        "Shin-okachimachi": "Shin-Okachimachi",
        "Minami-senju": "Minami-Senju",
        "Kita-senju": "Kita-Senju",
        "Rokucho": "Rokuchō",
        "Misato-chuo": "Misato-chūō",
        "Minami-nagareyama": "Minami-Nagareyama",
        "Nagareyama-otakanomori": "Nagareyama-ōtakanomori",
        "Kashiwa-tanaka": "Kashiwa-Tanaka",
        "Bampaku-kinen-koen": "Bampaku-kinenkōen",
        "Kenkyu-gakuen": "Kenkyū-gakuen"
    ]

    func txName(_ station: Station) -> String {
        let label = name(station)
        guard self == .en, station.id.hasPrefix("Station:MIR.TsukubaExpress.") else { return label }
        return Self.txSpellings[label] ?? label
    }

    func txDestination(_ journey: Journey) -> String {
        guard journey.service.throughDestination == nil, let station = journey.destinationStation else {
            return destinationName(journey)
        }
        return txName(station)
    }
}

// MARK: - Tsukuba Express LCD View

/// The older narrow strip uses angled bilingual labels. The newer screen
/// adds a service header and vertical Japanese names.
struct TsukubaExpressLCDView: View {
    @Environment(\.lcdItinerary) private var itinerary
    @Environment(\.lcdCar) private var lcdCar
    @AppStorage(LCDLanguageRotation.storageKey) private var languagesRaw = ""
    private var car: Int { lcdCar.number }
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation
    let style: TrainLCDStyle
    private var classic: Bool { style == .tsukubaExpressClassic }
    private var fullWidth: Bool { style == .tsukubaExpressFullWidth }

    @Environment(\.motionReduced) private var reduceMotion

    // TX-3000 can use the whole half-height panel or share it with an ad.
    // Keep the same vertical scale and leave the train centered in both.
    private var designWidth: CGFloat { fullWidth ? 512 : 360 }
    private var designHeight: CGFloat { classic ? 70 : 144 }
    // The TX-3000 can show all twenty stations when no advertisement
    // shares the panel. The narrower layout scrolls a twelve-stop window.
    private var capacity: Int { classic ? 11 : fullWidth ? 20 : 12 }
    private static let gutter: CGFloat = 6
    /// TX05 to TX20 spans eleven 26-point intervals on the TX-3000.
    /// The classic strip reserves more room for its pointed end.
    private var leadIn: CGFloat { classic ? 27 : 16 }
    /// Slack past the last stop, where the band runs on to its cap.
    private static let trailTail: CGFloat = 18
    private var nameRowHeight: CGFloat { classic ? 31 : 58 }
    private var codeRowHeight: CGFloat { classic ? 9 : 12 }
    private var bandHeight: CGFloat { classic ? 12 : 16 }
    private var minuteDiameter: CGFloat { classic ? 10 : fullWidth ? 11.5 : 13 }
    private static let bandPastTop = Color(hex: "#8B90A1")
    private static let bandPastBottom = Color(hex: "#5A5F70")
    private static let passedSlate = Color(hex: "#9296A8")
    private static let ink = Color(hex: "#2B3049")
    private static let markerYellow = Color(hex: "#F2C230")
    private static let markerNavy = Color(hex: "#1B2B7A")
    private static let classicSelectedCar = Color(hex: "#9F3844")
    private static let selectedCar = Color(hex: "#F53824")
    private static let wideSelectedCar = Color(hex: "#CE2930")
    private static let panel = Color(hex: "#EEEFF5")

    private func platform(at station: Station) -> PlatformGuide? {
        let path = journey.journeyStations
        guard !journey.line.isCustom, journey.line.id == "Railway:MIR.TsukubaExpress",
              let line = StaticTrainData.line(withId: journey.line.id, on: journey.serviceDay.midday),
              path.count > 1, let index = path.firstIndex(where: { $0.id == station.id }) else { return nil }
        let start = min(index, path.count - 2)
        guard let ascending = line.ascends(from: path[start].id, to: path[start + 1].id) else { return nil }
        let departure = journey.journeyTimetable.first { $0.stationId == station.id }?.departureTime
        return line.platformGuide(atStationId: station.id, ascending: ascending, cars: 6,
                                  departure: departure, calendar: journey.serviceDay.scheduleCalendar)
    }

    private enum StationPage {
        case transfers([TrainLine])
        case guide
        case route
    }

    // On the TX-3000 the current station remains in the header while
    // connections, the car diagram and the map alternate at a stop.
    private func stationPage(_ context: LCDTimelineContext, station: Station?) -> StationPage {
        guard !classic, !journey.line.isCustom, journey.line.id == "Railway:MIR.TsukubaExpress",
              journey.hasSchedule, state.status == .onTime || state.status == .delayed,
              let station, let call = journey.upcomingTimetable(from: state).first,
              call.stationId == station.id,
              let arrival = call.arrivalSeconds() ?? call.departureSeconds() else { return .route }
        let elapsed = journey.railSeconds(at: context.date) - arrival - state.delayMinutes * 60
        guard elapsed >= 0 else { return .route }
        let slot = elapsed / (context.reduceMotion ? 16 : 10) % 3
        let lines = journey.lcdTransfers(at: station)
        if lines.isEmpty { return slot == 1 ? .route : .guide }
        switch slot {
        case 0: return .transfers(lines)
        case 1: return .guide
        default: return .route
        }
    }

    private func stationTransfers(_ lines: [TrainLine], language: TrainLCDLanguage) -> some View {
        let columns = lines.count > 1 ? 2 : 1
        let rows = (lines.count + columns - 1) / columns
        let width: CGFloat = fullWidth ? 151 : 144
        let height = min(32, 78 / CGFloat(rows))
        let size = min(22, height - 4)
        let secondary: TrainLCDLanguage = language == .en ? .ja : .en
        return VStack(spacing: 2) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(0..<columns, id: \.self) { column in
                        let index = column * rows + row
                        if index < lines.count {
                            let line = lines[index]
                            HStack(spacing: 5) {
                                if line.hasLCDLineSymbol {
                                    LCDMapLabel(text: line.lineSymbol, font: LCDFont.badge(size: size * 0.47, weight: .bold),
                                                color: Self.ink)
                                        .padding(.horizontal, size * 0.16)
                                        .frame(width: size, height: size)
                                        .background(.white, in: Circle())
                                        .overlay(Circle().strokeBorder(line.color, lineWidth: size * 0.13))
                                } else {
                                    Rectangle().fill(line.color).frame(width: size, height: size)
                                }
                                VStack(alignment: .leading, spacing: 0) {
                                    LCDMapLabel(text: language.lineName(line), font: LCDFont.label(language, size: height * 0.41, weight: .bold),
                                                color: Self.ink, anchor: .leading)
                                        .frame(height: height * 0.54)
                                    LCDMapLabel(text: secondary.lineName(line), font: LCDFont.label(secondary, size: height * 0.28, weight: .bold),
                                                color: Self.ink, anchor: .leading)
                                        .frame(height: height * 0.38)
                                }
                            }
                            .frame(width: width, height: height)
                        } else {
                            Color.clear.frame(width: width, height: height)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#E3EBEB"))
    }

    // The classic Moriya footage holds the notice for several language
    // cycles. Reserve the first 15 seconds of the approach for the guide.
    // A station diagram alone cannot tell us which side opens at a turnback.
    private func approachingDoor(at station: Station, guide: PlatformGuide?, now: Date) -> PlatformGuide.DoorSide? {
        let window = classic ? LCDPhase.approachSeconds - 15 : LCDPhase.approachSeconds
        guard !journey.line.isCustom, journey.line.id == "Railway:MIR.TsukubaExpress",
              let call = journey.imminentArrival(from: state, at: now, within: window),
              call.stationId == station.id else { return nil }
        if let side = call.arrivalDoorSide { return side }
        let path = journey.journeyStations
        guard path.indices.contains(state.segmentFrom),
              let line = StaticTrainData.line(withId: journey.line.id, on: journey.serviceDay.midday),
              let ascending = line.ascends(from: path[state.segmentFrom].id, to: station.id) else { return nil }
        if call.departureTime != nil {
            return line.doorSide(for: call, ascending: ascending, calendar: journey.serviceDay.scheduleCalendar)
        }
        // An arrival-only call can be an intermediate stop. Use the untimed
        // directional guide only if this train continues in the same direction.
        guard !journey.isServiceTerminus(stationId: station.id),
              let next = journey.upcomingTimetable(from: state).dropFirst().first,
              next.stationId != station.id,
              line.ascends(from: station.id, to: next.stationId) == ascending else { return nil }
        return ascending ? guide?.doorSideA : guide?.doorSideD
    }

    // The narrow display retains the station header while the two door
    // leaves reveal a passenger. Hold the open pose under Reduce Motion.
    private func classicDoorNotice(_ side: PlatformGuide.DoorSide, context: LCDTimelineContext) -> some View {
        let here = (orientation == .right) == (side == .left)
        let step = Int(context.date.timeIntervalSinceReferenceDate * 2) % 8
        let gap: CGFloat = here ? (context.reduceMotion ? 21 : CGFloat(min(3, step, 8 - step)) * 7) : 0
        return HStack(spacing: 0) {
            Canvas { canvas, size in
                let ink = GraphicsContext.Shading.color(Self.ink)
                let center = size.width / 2
                if gap > 0 {
                    canvas.fill(Path(ellipseIn: CGRect(x: center - 5, y: 9, width: 10, height: 10)), with: ink)
                    var person = Path()
                    person.move(to: CGPoint(x: center, y: 23))
                    person.addLine(to: CGPoint(x: center, y: 33))
                    for sign: CGFloat in [-1, 1] {
                        person.move(to: CGPoint(x: center, y: 32))
                        person.addLine(to: CGPoint(x: center + sign * 6, y: 45))
                        person.move(to: CGPoint(x: center, y: 23))
                        person.addLine(to: CGPoint(x: center + sign * 6, y: 26))
                        person.addLine(to: CGPoint(x: center + sign * 10, y: 20))
                    }
                    canvas.stroke(person, with: ink, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
                for sign: CGFloat in [-1, 1] {
                    var leaf = canvas
                    leaf.translateBy(x: center + sign * gap, y: 0)
                    leaf.scaleBy(x: sign, y: 1)
                    leaf.fill(Path(CGRect(x: 0, y: 0, width: center, height: size.height)), with: .color(Color(hex: "#BFCEE0")))
                    leaf.fill(Path(CGRect(x: 0, y: 0, width: 1, height: size.height)), with: ink)
                    if here {
                        var arrow = Path()
                        arrow.addLines([CGPoint(x: 13, y: 19), CGPoint(x: 21, y: 19), CGPoint(x: 21, y: 14),
                                        CGPoint(x: 30, y: 23), CGPoint(x: 21, y: 32), CGPoint(x: 21, y: 27),
                                        CGPoint(x: 13, y: 27)])
                        arrow.closeSubpath()
                        leaf.fill(arrow, with: .color(Color(hex: "#DEA331")))
                        leaf.stroke(arrow, with: ink, lineWidth: 0.6)
                    }
                }
            }
            .frame(width: 124)
            .clipped()
            VStack(spacing: 0) {
                LCDMapLabel(text: here ? "こちら側のドアが開きます" : "反対側のドアが開きます",
                            font: LCDFont.gothic(size: 13, weight: .bold), color: Self.ink)
                    .frame(height: 16)
                LCDMapLabel(text: here ? "Doors on this side will open." : "Doors on the opposite side will open.",
                            font: LCDFont.latin(size: 11, weight: .bold), color: Self.ink)
                    .frame(height: 13)
                LCDMapLabel(text: "足元にご注意ください", font: LCDFont.gothic(size: 8, weight: .bold),
                            color: Color(hex: "#962E35"))
                    .frame(height: 12)
            }
            .padding(.horizontal, 12)
        }
        .overlay(alignment: .top) { Rectangle().fill(Color(hex: "#962E35")).frame(height: 1) }
    }

    private func mapDoor(_ side: PlatformGuide.DoorSide, language: TrainLCDLanguage) -> some View {
        let here = (orientation == .right) == (side == .left)
        let message: String = switch language {
        case .ja: here ? "こちら側のドアが開きます" : "反対側のドアが開きます"
        case .en: here ? "Doors open on this side" : "Doors open on the opposite side"
        case .zh: here ? "本侧车门将打开" : "对侧车门将打开"
        case .ko: here ? "이쪽 문이 열립니다" : "반대쪽 문이 열립니다"
        }
        return HStack(spacing: 5) {
            doorGraphic(here: here, compact: true)
                .frame(width: 25, height: 19)
            Text(verbatim: message)
                .font(LCDFont.label(language, size: 12, weight: .bold))
        }
        .frame(width: 210, height: 21)
        .background(Color(hex: "#59606A"))
    }

    @ViewBuilder
    private func doorGraphic(here: Bool, compact: Bool) -> some View {
        if here && !reduceMotion {
            LCDTimeline(animationInterval: 1.0 / 30) { context in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4)
                let progress = min(1, max(0, (min(phase, 4 - phase) - 0.2) / 1.2))
                doorPanels(open: progress * progress * (3 - 2 * progress), compact: compact, here: true)
            }
        } else {
            doorPanels(open: here ? 1 : 0, compact: compact, here: here)
        }
    }

    private func doorPanels(open: CGFloat, compact: Bool, here: Bool) -> some View {
        Canvas { canvas, size in
            let width: CGFloat = compact ? 88 : 134
            canvas.scaleBy(x: size.width / width, y: size.height / 69)
            canvas.translateBy(x: width / 2, y: 0)
            let frame = CGRect(x: -43, y: 0.5, width: 86, height: 68)
            canvas.fill(Path(frame), with: .color(Self.ink))
            for sign: CGFloat in [-1, 1] {
                var leaf = canvas
                leaf.clip(to: Path(frame))
                leaf.scaleBy(x: sign, y: 1)
                leaf.translateBy(x: open * 31, y: 0)
                leaf.fill(Path(CGRect(x: 0.6, y: 1, width: 43, height: 67)), with: .color(Color(hex: "#E4E8EB")))
                leaf.fill(Path(CGRect(x: 2, y: 1, width: 3, height: 67)), with: .color(Color(hex: "#EEAB1E")))
                let window = Path(CGRect(x: 7, y: 7, width: 28, height: 28))
                leaf.fill(window, with: .color(Color(hex: "#073344")))
                leaf.stroke(window, with: .color(Self.ink), lineWidth: 1)
                if here && !compact {
                    var arrow = Path()
                    arrow.addLines([CGPoint(x: 66, y: 34), CGPoint(x: 56, y: 24),
                                    CGPoint(x: 56, y: 28), CGPoint(x: 46, y: 28),
                                    CGPoint(x: 46, y: 40), CGPoint(x: 56, y: 40),
                                    CGPoint(x: 56, y: 44)])
                    arrow.closeSubpath()
                    canvas.fill(arrow.applying(CGAffineTransform(scaleX: sign, y: 1)), with: .color(.white))
                }
            }
            canvas.stroke(Path(frame), with: .color(.black), lineWidth: 1)
            if !here {
                canvas.fill(Path(ellipseIn: CGRect(x: -17, y: 19, width: 34, height: 34)), with: .color(Self.selectedCar))
                canvas.fill(Path(CGRect(x: -12, y: 33, width: 24, height: 6)), with: .color(.white))
            }
        }
    }

    private func doorNotice(_ side: PlatformGuide.DoorSide) -> some View {
        let here = (orientation == .right) == (side == .left)
        let background = Color(hex: "#073344")
        return HStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(verbatim: "足元にご注意ください")
                    .font(LCDFont.gothic(size: 8.5, weight: .bold))
                    .foregroundStyle(.white)
                Text(verbatim: "Please mind the gap")
                    .font(LCDFont.latin(size: 9, weight: .bold))
                    .frame(width: 116, height: 11)
                    .foregroundStyle(background)
                    .background(Color(hex: "#F6C044"))
                doorGraphic(here: here, compact: false)
                    .frame(width: 134, height: 69)
            }
            .offset(y: -4)
            VStack(spacing: 1) {
                LCDMapLabel(text: here ? "こちら側のドアが開きます" : "反対側のドアが開きます",
                            font: LCDFont.gothic(size: 15, weight: .bold), color: .white)
                    .frame(height: 19)
                LCDMapLabel(text: here ? "Doors on this side will open." : "Doors on the opposite side will open.",
                            font: LCDFont.latin(size: 11, weight: .bold), color: .white)
                    .frame(width: here ? 128 : 148, height: 14)
            }
            .frame(width: 148)
            .offset(x: -2)
        }
        .offset(x: 7, y: -3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background)
    }

    // TX distinguishes the three faster services by colour on its route map.
    private var serviceColor: Color? {
        guard journey.line.id == "Railway:MIR.TsukubaExpress" else { return nil }
        switch journey.service.trainType {
        case .rapid: return Color(hex: "#C43B30")
        case .commuterRapid: return Color(hex: "#E67600")
        case .sectionRapid: return Color(hex: "#0077CA")
        default: return nil
        }
    }

    private func typeLabel(_ language: TrainLCDLanguage) -> String {
        let type = journey.service.trainType
        switch language {
        case .ja: return type == .local ? "普通" : type.displayNameJa
        case .zh:
            // The Chinese Moriya panel retains 普通 for a local service.
            return type == .local ? "普通" : type.displayNameZhHans
        case .ko: return type.displayNameKo
        case .en:
            if journey.line.id == "Railway:MIR.TsukubaExpress" {
                if type == .sectionRapid { return classic ? "Semi-rapid" : "Semi-Rapid" }
                if type == .commuterRapid && !classic { return "Commuter\nRapid" }
            }
            return type.displayNameEn
        }
    }

    // The narrow panel shades the lower edge. TX-3000 uses solid service colours.
    private func runFill(_ base: Color) -> AnyShapeStyle {
        let base = itinerary == nil ? (serviceColor ?? base) : base
        guard classic else { return AnyShapeStyle(base) }
        return AnyShapeStyle(LinearGradient(colors: [base.lcdTint(saturation: 1.5, brightness: 0.90),
                                base.lcdTint(saturation: 1.6, brightness: 0.70)],
                       startPoint: .top, endPoint: .bottom))
    }

    var body: some View {
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let scale = geo.size.width / designWidth
                let language = context.language
                // Keep both information pages accessible when blinking is disabled.
                let seconds = context.date.timeIntervalSinceReferenceDate
                let guide = Int(seconds / (context.reduceMotion ? 6 : 3)) % 2 != 0
                let kana = language == .ja && journey.line.id == "Railway:MIR.TsukubaExpress"
                    && LCDLanguageRotation.secondHalf(at: context.date, reduceMotion: context.reduceMotion)
                let route = (itinerary?.journey ?? journey).lcdLinearRoute(itinerary?.state ?? state, operatorPrefix: "Railway:MIR.")
                let station = journey.scheduledCall(from: state.currentStationIndex ?? state.segmentTo)
                let phase = LCDPhase.of(journey: journey, state: state, now: context.date, nextStop: station)
                // The classic strip flashes only the selected car, leaving
                // its number and access symbols visible in both states.
                let highlightCar = !classic || context.isLit(period: 1)
                let page: StationPage = if phase == .dwelling {
                    stationPage(context, station: station)
                } else if phase == .approaching {
                    .guide
                } else {
                    .route
                }
                let platformGuide: PlatformGuide? = if case .guide = page {
                    station.flatMap { platform(at: $0) }
                } else { nil }
                let mapOnApproach = fullWidth && phase == .approaching && (platformGuide == nil ||
                    journey.imminentArrival(from: state, at: context.date, within: 30) == nil)
                let arrivalGuide = mapOnApproach ? nil : platformGuide
                let showDoorPage = phase == .approaching && (classic ||
                    journey.imminentArrival(from: state, at: context.date, within: Int(2 * LCDLanguageRotation.flipSeconds)) != nil)
                let door = showDoorPage || mapOnApproach ? station.flatMap {
                    approachingDoor(at: $0, guide: platformGuide, now: context.date)
                } : nil
                VStack(spacing: 0) {
                    if !classic {
                        header(language: language, phase: phase, station: station, kana: kana, side: door, compactDoor: mapOnApproach && !showDoorPage, platformGuide: arrivalGuide != nil && door == nil)
                            .frame(height: arrivalGuide == nil ? 30 : fullWidth ? 31 : 33)
                    }
                    if case .transfers(let lines) = page {
                        stationTransfers(lines, language: language)
                    } else if classic && phase == .next && showsWelcome(context) {
                        welcome(language)
                    } else if let card = classicCard(context, phase: phase, station: station) {
                        switch card.page {
                        case .welcome:
                            welcome(card.language)
                        case .departure:
                            departureNotice
                        case .announcement:
                            classicAnnouncement(card)
                        case .transfers(let lines):
                            VStack(spacing: 0) {
                                classicHeader(card.station, name: stationName(card.station, language: card.language, kana: card.kana),
                                              language: card.language, kana: card.kana, guide: true, phase: .next)
                                classicTransfers(lines, language: card.language)
                            }
                            .background(Color(hex: "#CEDAEC"))
                        case .platform(let guide):
                            arrival(card.station, platform: guide, language: card.language,
                                    kana: card.kana, guide: true, highlightCar: highlightCar, phase: .next)
                        }
                    } else if classic, let door, let station {
                        VStack(spacing: 0) {
                            classicHeader(station, name: stationName(station, language: language, kana: kana),
                                          language: language, kana: kana, guide: true)
                            classicDoorNotice(door, context: context)
                        }
                        .background(Color(hex: "#CEDAEC"))
                    } else if showDoorPage, let door {
                        doorNotice(door)
                    } else if let station, let platform = arrivalGuide {
                        arrival(station, platform: platform, language: language, kana: kana, guide: guide, highlightCar: highlightCar)
                    } else {
                        strip(stations: route.stations, focus: route.focus, now: context.date, language: language, kana: kana && !classic, approaching: phase == .approaching)
                    }
                }
                .frame(width: designWidth, height: designHeight)
                .scaleEffect(scale, anchor: .topLeading)
            }
            .aspectRatio(designWidth / designHeight, contentMode: .fit)
            .modifier(LCDScreenClip())
            .modifier(LCDBezel())
        }
    }

    // Classic TX, Tsukuba → Moriya. The destination occupies the red
    // panel at the origin. Once moving, it gives way to the next call.
    // The recorded run repeats about once per minute. Unavailable
    // connection or platform pages leave the route map on screen.
    private func classicCard(_ context: LCDTimelineContext, phase: LCDPhase, station: Station?) -> ClassicCard? {
        guard classic, journey.line.id == "Railway:MIR.TsukubaExpress",
              state.status != .suspended, state.status != .arrived,
              journey.hasSchedule, let station else { return nil }
        let calls = journey.upcomingTimetable(from: state)
        guard let call = calls.first else { return nil }
        let now = journey.railSeconds(at: context.date) - state.delayMinutes * 60
        let languages = LCDLanguageRotation.selected(raw: languagesRaw)
        let cycle = context.reduceMotion ? 24 : 12
        let slot = cycle / languages.count
        if phase == .dwelling, calls.startIndex == 0, journey.service.originatesAtStart {
            guard let departure = call.departureSeconds(), now <= departure else { return nil }
            // The Tsukuba recording repeats welcome → destination → map
            // about every 50 seconds. The boarding notice occurs only once,
            // inside the final welcome, even when animation is slowed.
            let remaining = departure - now
            let period = context.reduceMotion ? 100 : 50
            let t = (period + 50 - remaining % period) % period
            let language = languages[(t % cycle) / slot]
            if (39...46).contains(remaining) {
                return ClassicCard(page: .departure, station: station, language: language)
            }
            if t < cycle || remaining == 0 {
                return ClassicCard(page: .welcome, station: station, language: language)
            }
            guard t < cycle * 2, let last = journey.destinationStation,
                  journey.isServiceTerminus(stationId: last.id), last.id != station.id else { return nil }
            let kana = language == .ja && t % slot >= (slot + 1) / 2
            return ClassicCard(page: .announcement, station: last, language: language, kana: kana, origin: true)
        }

        guard phase == .next, calls.startIndex > 0 else { return nil }
        let previous = journey.service.timetable[calls.startIndex - 1]
        guard let time = previous.departureSeconds() ?? previous.arrivalSeconds() else { return nil }
        // Anchor to the previous scheduled call so passing a station
        // cannot restart the rotation. Reserve the first slot for the welcome.
        let welcome = calls.startIndex == 1 && journey.service.originatesAtStart
        let interval = context.reduceMotion ? LCDLanguageRotation.reducedMotionFlipSeconds : LCDLanguageRotation.flipSeconds
        let elapsed = now - time - (welcome ? Int(interval) : 0)
        guard elapsed >= 0 else { return nil }
        let t = elapsed % (cycle * 5)
        let page: ClassicCard.Page
        switch t / cycle {
        case 0:
            page = .announcement
        case 3:
            let lines = journey.lcdTransfers(at: station)
            guard !lines.isEmpty else { return nil }
            page = .transfers(lines)
        case 4:
            guard let guide = platform(at: station) else { return nil }
            page = .platform(guide)
        default:
            return nil
        }
        let language = languages[(t % cycle) / slot]
        let kana = language == .ja && t % slot >= (slot + 1) / 2
        return ClassicCard(page: page, station: station, language: language, kana: kana)
    }

    private struct ClassicCard {
        enum Page {
            case welcome, departure, announcement
            case transfers([TrainLine])
            case platform(PlatformGuide)
        }

        let page: Page
        let station: Station
        let language: TrainLCDLanguage
        var kana = false
        var origin = false
    }

    // The classic transfer panel keeps its bilingual legend and train
    // pictogram while the service and next-station header alternate.
    private func classicTransfers(_ lines: [TrainLine], language: TrainLCDLanguage) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Text(verbatim: "のりかえ").font(LCDFont.gothic(size: 10, weight: .bold))
                Path { path in
                    path.addLines([CGPoint(x: 0, y: 4), CGPoint(x: 60, y: 4), CGPoint(x: 53, y: 0)])
                }
                .stroke(lineWidth: 1.4)
                .frame(width: 60, height: 6)
                Text(verbatim: "Transfers").font(LCDFont.latin(size: 8, weight: .bold))
                Text(verbatim: "换乘  환승").font(LCDFont.gothic(size: 7, weight: .bold))
            }
            .frame(width: 88)
            if lines.count == 1, let line = lines.first {
                HStack(spacing: 4) {
                    transferTrain(size: 22)
                    VStack(alignment: .leading, spacing: 0) {
                        LCDMapLabel(text: line.name, font: LCDFont.gothic(size: 11, weight: .bold),
                                    color: Self.ink, anchor: .leading).frame(height: 13)
                        LCDMapLabel(text: TrainLCDLanguage.en.lineName(line), font: LCDFont.latin(size: 8, weight: .bold),
                                    color: Self.ink, anchor: .leading).frame(height: 9)
                        LCDMapLabel(text: [TrainLCDLanguage.zh, .ko].map { $0.lineName(line) }.joined(separator: "   "),
                                    font: LCDFont.gothic(size: 6.5, weight: .bold),
                                    color: Self.ink, anchor: .leading).frame(height: 9)
                    }
                }
                .padding(.leading, 65)
                .padding(.trailing, 10)
            } else {
                // Use two rows for busy interchanges and keep names on one line.
                let columns = (lines.count + 1) / 2
                HStack(spacing: 6) {
                    ForEach(0..<columns, id: \.self) { column in
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(lines.dropFirst(column * 2).prefix(2), id: \.id) { line in
                                HStack(spacing: 3) {
                                    transferTrain(size: 13)
                                    LCDMapLabel(text: language.lineName(line), font: LCDFont.label(language, size: 10, weight: .bold),
                                                color: Self.ink, anchor: .leading).frame(height: 17)
                                }
                            }
                        }
                    }
                }
                .padding(.trailing, 10)
            }
        }
        .foregroundStyle(Self.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) { Rectangle().fill(Color(hex: "#962E35")).frame(height: 1) }
    }

    private func transferTrain(size: CGFloat) -> some View {
        Image(systemName: "tram.fill")
            .resizable().scaledToFit()
            .padding(size * 0.1)
            .frame(width: size, height: size)
            .foregroundStyle(.white)
            .background(Self.ink)
    }

    private var classicPlateColor: Color {
        journey.service.trainType == .rapid ? Color(hex: "#962E35") : serviceColor ?? Color(hex: "#54596E")
    }

    private func classicAnnouncement(_ card: ClassicCard) -> some View {
        let language = card.language
        let reading = card.kana ? LCDStationReadings.tsukubaExpress[card.station.name]?.joined() : nil
        let name = reading ?? language.txName(card.station)
        let prompt = card.origin ? (language == .en ? "For" : language == .zh ? "开往" : "")
            : language == .ko ? "다음은" : language.headline(.next) { _ in "つぎは" }
        let suffix = card.origin ? (language == .ja ? "ゆき" : language == .ko ? "행" : "") : ""
        let wide = name.count <= 4 && (language == .ja || language == .ko)
        return VStack(spacing: 0) {
            HStack(spacing: 5) {
                LCDMapLabel(text: typeLabel(language), font: LCDFont.label(language, size: 13, weight: .bold),
                            color: .white, tracking: language == .ja || language == .zh ? 4 : 0)
                    .padding(.horizontal, 2)
                    .frame(width: 73, height: 16)
                    .background(classicPlateColor)
                if !card.origin {
                    destination(language, kana: card.kana)
                }
            }
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 22)
            .foregroundStyle(Self.ink)
            .background(Color(hex: "#C4D3EA"))
            HStack(spacing: 0) {
                LCDMapLabel(text: prompt, font: LCDFont.label(language, size: language.isLatin ? 15 : 14, weight: .bold),
                            color: .white)
                    .frame(width: card.origin ? 60 : 78)
                // The badge shifts right to make room for the next-stop prompt.
                stationBadge(card.station, size: 28)
                LCDMapLabel(text: name, font: LCDFont.label(language, size: language.isLatin ? 33 : 30, weight: .bold),
                            color: .white, tracking: wide ? 15 : 0)
                    .scaleEffect(x: language.isLatin && name.count < 10 ? 0.9 : 1, y: 1)
                    .padding(.horizontal, 9)
                    .frame(width: card.origin ? 226 : 216)
                    .offset(x: wide ? 6 : 0)
                Text(verbatim: suffix)
                    .font(LCDFont.label(language, size: 12, weight: .bold))
                    .frame(width: card.origin ? 34 : 26)
                    .offset(y: 10)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.45), radius: 0.25, x: 0.7, y: 0.7)
            .offset(y: 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: "#873734"))
            .overlay(alignment: .top) { Color.white.opacity(0.45).frame(height: 0.5) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.3)
    }

    // The classic departure notice replaces the whole panel, including
    // the service header. The three lines share a left edge.
    private var departureNotice: some View {
        let blue = Color(hex: "#345E91")
        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "まもなく発車致します。")
                .foregroundStyle(blue)
            Text(verbatim: "ご乗車になりまして、お待ち下さい。")
            HStack(spacing: 4) {
                Text(verbatim: "This train will depart soon.").foregroundStyle(blue)
                Text(verbatim: "Thank you.")
            }
            .font(LCDFont.latin(size: 10.6, weight: .bold))
        }
        .font(LCDFont.fixedGothic(size: 12, weight: .bold))
        .foregroundStyle(Self.ink)
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#DCE8F4"))
    }

    // Hold the welcome for one more interval after movement starts.
    private func showsWelcome(_ context: LCDTimelineContext) -> Bool {
        guard journey.line.id == "Railway:MIR.TsukubaExpress", journey.hasSchedule,
              journey.service.originatesAtStart, state.status != .suspended,
              let origin = journey.service.timetable.first,
              let departure = origin.departureSeconds() ?? origin.arrivalSeconds(),
              journey.upcomingTimetable(from: state).startIndex == 1 else { return false }
        let elapsed = journey.railSeconds(at: context.date) - departure - state.delayMinutes * 60
        let interval = context.reduceMotion ? LCDLanguageRotation.reducedMotionFlipSeconds : LCDLanguageRotation.flipSeconds
        return elapsed >= 0 && elapsed < Int(interval)
    }

    private func welcome(_ language: TrainLCDLanguage) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                // Keep the same cap height when Commuter Rapid fills the plate.
                LCDMapLabel(text: typeLabel(language),
                            font: LCDFont.label(language, size: 13, weight: .bold), color: .white,
                            tracking: language == .ja && typeLabel(language).count == 2 ? 4 : 0)
                    .padding(.horizontal, 3)
                    .frame(width: 73, height: 16)
                    .background(classicPlateColor)
                if language == .en && journey.lcdNextChange(state) == nil {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(verbatim: "for").font(LCDFont.latin(size: 9, weight: .bold))
                        Text(verbatim: language.txDestination(journey)).font(LCDFont.latin(size: 13.5, weight: .bold))
                    }
                    .offset(y: 1)
                } else {
                    destination(language, kana: false)
                }
            }
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 25)
            .background(Color(hex: "#B3C5DF"))
            Rectangle().fill(Color(hex: "#A73342")).frame(height: 1.5)
            VStack(spacing: 2) {
                LCDMapLabel(text: "つくばエクスプレスをご利用くださいまして、ありがとうございます。",
                            font: LCDFont.fixedGothic(size: 11.5, weight: .bold), color: Self.ink)
                    .frame(width: 316, height: 14)
                Text(verbatim: "Thank you for using the TSUKUBA EXPRESS Line.")
                    .font(LCDFont.latin(size: 10, weight: .bold))
                    .tracking(0.21)
            }
            .offset(y: 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: "#DCE8F4"))
        }
        .foregroundStyle(Self.ink)
        .lineLimit(1).minimumScaleFactor(0.4)
    }

    private var typeBackground: AnyShapeStyle {
        let base = serviceColor ?? Color(hex: classic ? "#54596E" : "#646A74")
        guard classic else { return AnyShapeStyle(base) }
        return AnyShapeStyle(LinearGradient(colors: [base.lcdTint(saturation: 0.91, brightness: serviceColor == nil ? 0.47 : 0.84), base],
                              startPoint: .top, endPoint: .bottom))
    }

    private func header(language: TrainLCDLanguage, phase: LCDPhase, station: Station?, kana: Bool, side: PlatformGuide.DoorSide?, compactDoor: Bool, platformGuide: Bool) -> some View {
        let door = side != nil
        let label = door && language == .en ? "Arriving at" : language.headline(phase) {
            switch $0 {
            case .next: return "次は"
            case .approaching: return "まもなく"
            case .dwelling: return "ただいま"
            }
        }
        let approaching = phase == .approaching
        // The narrow platform page raises the service block and leaves
        // more room between the station name and service label.
        let narrowApproach = approaching && !fullWidth && !door
        let wideApproach = approaching && fullWidth && !door
        let serviceY: CGFloat = !approaching ? 0 : fullWidth ? 1 : door ? 4 : 3
        let twoRows = language == .en && journey.service.trainType == .commuterRapid
        let stationSize: CGFloat = language == .ja ? (fullWidth ? 18.5 : narrowApproach ? 21 : 20) : 17
        return HStack(spacing: 3) {
            // On approach, まもなく lines up with the top of the TX badge.
            if door && language == .en {
                LCDMapLabel(text: label, font: LCDFont.latin(size: 9, weight: .bold), color: .white)
                    .frame(width: 33, height: 11)
                    .offset(y: -3.5)
            } else if approaching && language == .ja {
                LCDMapLabel(text: label, font: LCDFont.label(language, size: 8.5, weight: .bold), color: .white)
                    .frame(width: 30, height: 10)
                    .padding(.leading, 3)
                    .offset(x: narrowApproach ? -1 : 0, y: narrowApproach ? -4.5 : -3.5)
            } else {
                Text(verbatim: label)
                    .font(LCDFont.gothic(size: 9, weight: .bold))
            }
            if let station {
                if !station.stationCode.isEmpty {
                    if wideApproach {
                        // The full-width Kenkyu-gakuen panel has a taller badge than it is wide.
                        stationBadge(station, size: 19, platformHeader: platformGuide)
                            .scaleEffect(x: 0.91, y: 1)
                            .offset(x: -2)
                    } else {
                        stationBadge(station, size: 19, platformHeader: platformGuide)
                            .scaleEffect(x: platformGuide ? 0.95 : 1, y: 1)
                            .offset(x: narrowApproach ? 1 : 0, y: narrowApproach ? 0.5 : approaching ? 1 : 0)
                    }
                }
                let name = kana ? LCDStationReadings.tsukubaExpress[station.name]?.joined() : nil
                LCDMapLabel(text: name ?? language.txName(station), font: LCDFont.label(language, size: stationSize, weight: .bold),
                            color: .white, anchor: .leading)
                    .frame(height: 24)
                    .scaleEffect(x: 1, y: wideApproach && platformGuide && language == .ja ? 1.075 : 1)
                    .offset(x: wideApproach ? -4 : fullWidth ? -2 : 0,
                            y: wideApproach ? -0.5 : door && !fullWidth ? 1 : 0)
                    .padding(.trailing, narrowApproach ? 10 : approaching ? 8 : 0)
            }
            if compactDoor, let side {
                mapDoor(side, language: language)
            } else {
                Text(verbatim: typeLabel(language))
                    .font(LCDFont.label(language, size: twoRows ? 8 : 13, weight: .bold))
                    .tracking(language == .ja && typeLabel(language).count == 2 ? 3 : 0)
                    .lineLimit(twoRows ? 2 : 1)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 3)
                    .frame(width: fullWidth ? 66 : 52, height: 18)
                    .background(typeBackground)
                    .overlay(Rectangle().strokeBorder(.black.opacity(0.35), lineWidth: 0.65))
                    .offset(y: serviceY)
                destination(language, kana: kana, compact: approaching && language == .ja, wideApproach: wideApproach)
                    .frame(width: fullWidth ? 121 : approaching ? 80 : 82, alignment: .leading)
                    .offset(x: narrowApproach || wideApproach ? 2 : 0, y: serviceY + (narrowApproach ? 0.5 : 0))
                VStack(spacing: 0) {
                    Text(verbatim: String(car))
                        .font(LCDFont.latin(size: 12, weight: .bold))
                    Text(verbatim: language.carLabel)
                        .font(LCDFont.label(language, size: 6, weight: .bold))
                }
                .frame(width: 18)
                .offset(x: narrowApproach ? 3 : 0, y: wideApproach ? 1.5 : narrowApproach ? 2.5 : approaching ? 3 : 0)
            }
        }
        .font(language.isLatin ? LCDFont.latin(size: 17, weight: .bold)
                               : LCDFont.gothic(size: 17, weight: .bold))
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.18)
        .padding(.leading, 9)
        .padding(.trailing, fullWidth ? 3 : 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if fullWidth && platformGuide {
                Color(hex: "#333333")
            } else if platformGuide {
                LinearGradient(colors: [Color(hex: "#232329"), Color(hex: "#535256")],
                               startPoint: .top, endPoint: .bottom)
            } else {
                LinearGradient(colors: [Color(hex: "#1D1D23"), Color(hex: "#47464E")],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .overlay(alignment: .top) {
            Self.headerRule(designWidth: designWidth, fullWidth: fullWidth)
        }
    }

    static func headerRule(designWidth: CGFloat, fullWidth: Bool) -> some View {
        // The thin rule widens above the service and destination.
        Path { path in
            let shoulder = designWidth - (fullWidth ? 220 : 173)
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: designWidth, y: 0))
            path.addLine(to: CGPoint(x: designWidth, y: 4))
            path.addLine(to: CGPoint(x: shoulder + 4, y: 4))
            path.addLine(to: CGPoint(x: shoulder, y: 1))
            path.addLine(to: CGPoint(x: 0, y: 1))
            path.closeSubpath()
        }
        .fill(Color(hex: "#C83340"))
        .frame(height: 4)
    }

    private func stationBadge(_ station: Station, size: CGFloat, platformHeader: Bool = false) -> some View {
        Self.stationBadge(station, size: size, classic: classic, platformHeader: platformHeader)
    }

    static func stationBadge(_ station: Station, size: CGFloat, classic: Bool, platformHeader: Bool = false) -> some View {
        let code = station.stationCode
        let weight: Font.Weight = classic ? .regular : .bold
        // On the TX-3000 guide the numerals nearly touch the TX lettering.
        let numberScale: CGFloat = classic ? 0.69 : platformHeader ? 0.68 : 0.63
        return Group {
            if code.hasPrefix("TX") && code.count == 4 {
                VStack(spacing: 0) {
                    LCDMapLabel(text: "TX", font: LCDFont.badge(size: size * 0.32, weight: weight), color: .white)
                        .frame(height: size * 0.32)
                    LCDMapLabel(text: String(code.suffix(2)), font: LCDFont.badge(size: size * numberScale, weight: weight), color: .white)
                        .frame(height: size * 0.54)
                        .offset(y: platformHeader ? -0.35 : 0)
                }
            } else {
                LCDMapLabel(text: code, font: LCDFont.badge(size: size * 0.45, weight: .bold), color: .white)
            }
        }
        .padding(.horizontal, size * 0.08)
        .frame(width: size, height: size)
        .background(Self.markerNavy, in: RoundedRectangle(cornerRadius: size * 0.07))
        .overlay(RoundedRectangle(cornerRadius: size * 0.07).strokeBorder(.white, lineWidth: size * (platformHeader ? 0.055 : 0.035)))
    }

    private func destination(_ language: TrainLCDLanguage, kana: Bool, compact: Bool = false, wideApproach: Bool = false) -> some View {
        // A retained train timetable supplies the real terminus. With only
        // a truncated leg, label the passenger's change without claiming a terminus.
        let change = journey.lcdNextChange(state)
        let destination = change?.name ?? journey.destinationNameJa
        let name = kana ? LCDStationReadings.tsukubaExpress[destination]?.joined() : nil
        return HStack(alignment: .firstTextBaseline, spacing: 2) {
            if let change, !classic {
                // Keep the TX-3000 header at a readable height even for long interchanges.
                let label = language == .ja ? (name ?? destination) : language.changeLabel(language.txName(change))
                let size: CGFloat = compact ? 11.5 : 13
                LCDMapLabel(text: label, font: LCDFont.label(language, size: size, weight: .bold),
                            color: .white, anchor: .leading)
                    .frame(maxWidth: language == .ja ? size * CGFloat(label.count) : nil)
                    .frame(height: size + 2)
                    .alignmentGuide(.firstTextBaseline) { $0.height / 2 + size * 0.4 }
                if language == .ja {
                    Text(verbatim: "まで").font(LCDFont.gothic(size: compact ? 6 : 8, weight: .bold))
                        .fixedSize()
                }
            } else if language == .ja {
                Text(verbatim: name ?? destination)
                Text(verbatim: change == nil ? "ゆき" : "まで").font(LCDFont.gothic(size: compact ? 6 : 8, weight: .bold))
            } else {
                let label = change.map { language.changeLabel(language.txName($0)) }
                    ?? language.destinationLabel(language.txDestination(journey))
                Text(verbatim: label)
            }
        }
        .font(LCDFont.label(language, size: compact ? (wideApproach ? 12 : 11.5) : 13, weight: .bold))
        .lineLimit(1).minimumScaleFactor(0.3)
    }

    private func stationName(_ station: Station, language: TrainLCDLanguage, kana: Bool) -> String {
        (kana ? LCDStationReadings.tsukubaExpress[station.name]?.joined() : nil) ?? language.txName(station)
    }

    private func classicHeader(_ station: Station, name: String, language: TrainLCDLanguage, kana: Bool, guide: Bool, phase: LCDPhase = .approaching) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: typeLabel(language))
                .font(LCDFont.label(language, size: 13, weight: .bold))
                .foregroundStyle(.white)
                .tracking(language == .ja || language == .zh ? 4 : 0)
                .frame(width: 73, height: 16)
                .background(typeBackground)
                .overlay(Rectangle().strokeBorder(Self.ink.opacity(0.55), lineWidth: 0.7))
                .overlay(Rectangle().inset(by: 0.7).strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
            if phase == .approaching && guide && (language == .ja || language == .zh) && journey.lcdNextChange(state) == nil {
                Text(verbatim: language == .zh ? "开往" : "行先")
                    .font(LCDFont.gothic(size: 9, weight: .bold))
                    .offset(y: 1.5)
                Text(verbatim: language.txDestination(journey)).font(LCDFont.gothic(size: 13, weight: .bold))
            } else {
                destination(language, kana: kana)
            }
            Spacer(minLength: 0)
            if guide {
                Text(verbatim: language.headline(phase) { $0 == .next ? "つぎは" : "まもなく" })
                    .font(LCDFont.label(language, size: 9, weight: .bold))
                    .offset(y: language == .zh || language == .ja ? 1.5 : 0)
                stationBadge(station, size: 17)
                Text(verbatim: name).font(LCDFont.label(language, size: 14, weight: .bold))
            }
        }
        .lineLimit(1).minimumScaleFactor(0.3)
        .padding(.leading, 7)
        .padding(.trailing, 19)
        .frame(height: 23)
        .foregroundStyle(Self.ink)
    }

    // The photographed TX-2000 and TX-3000 approaches have different car strips.
    private func arrival(_ station: Station, platform: PlatformGuide, language: TrainLCDLanguage, kana: Bool, guide: Bool, highlightCar: Bool, phase: LCDPhase = .approaching) -> some View {
        let name = stationName(station, language: language, kana: kana)
        return VStack(spacing: 0) {
            if classic {
                classicHeader(station, name: name, language: language, kana: kana, guide: guide, phase: phase)
            }
            if classic && !guide {
                // Short kana readings sit slightly higher than the badge center.
                let shortKana = language == .ja && kana && name.count <= 4
                HStack(spacing: 42) {
                    stationBadge(station, size: 28)
                    if shortKana {
                        classicKana(name)
                            .offset(x: 2, y: -0.9)
                    } else {
                        LCDMapLabel(text: name, font: LCDFont.label(language, size: 30, weight: .bold),
                                    color: .white, tracking: language == .ja && name.count <= 4 ? 15 : 0)
                            .frame(width: min(265, CGFloat(name.count) * (language.isLatin ? 19 : name.count <= 4 ? 45 : 30)))
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.3)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .shadow(color: .black.opacity(0.45), radius: 0.25, x: 0.7, y: 0.7)
                .offset(x: name.count <= 4 ? -12 : 0, y: 1.5)
                .background(Color(hex: "#873734"))
                .overlay(alignment: .top) {
                    Rectangle().fill(Color(hex: "#962E35")).frame(height: 1)
                        .overlay(alignment: .bottom) { Color.white.opacity(0.45).frame(height: 0.5) }
                }
            } else {
                carStrip(platform, highlightCar: highlightCar)
            }
        }
        .background(LinearGradient(colors: [Color(hex: classic ? "#D9E1F0" : "#E5E9F2"), Color(hex: "#BECADA")], startPoint: .top, endPoint: .bottom))
    }

    // The classic card uses a 45-point pitch and a two-stroke り.
    // Hiragino connects its strokes, closing the gap visible on the Moriya strip.
    private func classicKana(_ name: String) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(name.enumerated()), id: \.offset) { _, kana in
                Group {
                    if kana == "り" {
                        Path { path in
                            path.move(to: CGPoint(x: 7.1, y: 2.8))
                            path.addCurve(to: CGPoint(x: 11.8, y: 12.4),
                                          control1: CGPoint(x: 6.2, y: 17),
                                          control2: CGPoint(x: 7.2, y: 23))
                            path.move(to: CGPoint(x: 22.65, y: 2.2))
                            path.addCurve(to: CGPoint(x: 12, y: 28.2),
                                          control1: CGPoint(x: 23.65, y: 20),
                                          control2: CGPoint(x: 22.65, y: 25))
                        }
                        .stroke(.white, lineWidth: 4)
                    } else {
                        LCDMapLabel(text: String(kana), font: LCDFont.gothic(size: 32, weight: .bold), color: .white)
                    }
                }
                .frame(width: 32, height: 32)
                .frame(width: 45, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: name))
    }

    private func carStrip(_ platform: PlatformGuide, highlightCar: Bool) -> some View {
        let right = orientation == .right
        let stations = journey.journeyStations
        let towardAkihabara = (stations.last?.stationCode ?? "") < (stations.first?.stationCode ?? "")
        let ascending = right == towardAkihabara
        let width: CGFloat = classic ? 50 : fullWidth ? 41 : 44
        return VStack(spacing: 0) {
            if !classic {
                if fullWidth {
                    Color(hex: "#E0E8F1").frame(height: 33.5)
                } else {
                    LinearGradient(colors: [Color(hex: "#DEE3EE"), Color(hex: "#F5F6FA")],
                                   startPoint: .top, endPoint: .bottom).frame(height: 32)
                    // The shared display has a faint join above the icons.
                    Color(hex: "#EDEDF1").frame(height: 1.5)
                }
                platformFacilities(platform, ascending: ascending, width: width * CGFloat(platform.cars))
                    .foregroundStyle(.white)
                    // The approach header takes three points from the top of
                    // the platform band. Keep the train and edge at the same height.
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .bottom)
                    .padding(.bottom, 7)
                    .background {
                        // The wide Kenkyu-gakuen panel has a flat platform band.
                        if fullWidth {
                            Color(hex: "#99A3AE")
                        } else {
                            LinearGradient(colors: [Color(hex: "#FAF6F3"), Color(hex: "#CBCAD2"), Color(hex: "#999FB8")],
                                           startPoint: .top, endPoint: .bottom)
                        }
                    }
                    .overlay(alignment: .bottom) { Rectangle().fill(Self.ink).frame(height: 1) }
                    .overlay(alignment: .bottom) {
                        Canvas { context, size in
                            var edge = Path()
                            edge.move(to: CGPoint(x: 0, y: size.height / 2))
                            edge.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                            context.stroke(edge, with: .color(Color(hex: "#F2E5A6")),
                                           style: StrokeStyle(lineWidth: 0.9, dash: [3, 2.5]))
                        }
                        .frame(height: 1).padding(.bottom, fullWidth ? 2.5 : 3.5)
                    }
            }
            if !classic { Color.clear.frame(height: 1.5) }
            HStack(spacing: classic ? 0 : 1) {
                ForEach(1...6, id: \.self) { index in
                    let number = ascending ? index : 7 - index
                    let selected = highlightCar && car == number
                    let shape = TXCarBody(index: index, classic: classic, cabRadius: fullWidth ? 6.8 : 8)
                    VStack(spacing: 0) {
                        if classic {
                            // On the Moriya panel the stripe continues past the
                            // number. Pull the last badge clear of the cab curve.
                            let stripe = Color(hex: "#962E35")
                            Rectangle().fill(stripe)
                                .frame(height: 2)
                                .padding(.horizontal, 1.5)
                                .overlay(alignment: .trailing) {
                                    Text(verbatim: String(number))
                                        .font(LCDFont.latin(size: 8, weight: .bold))
                                        .frame(width: 7, height: 7)
                                        .foregroundStyle(.white)
                                        .background(selected ? Self.classicSelectedCar : stripe)
                                        .padding(.trailing, index == 6 ? 6 : 3)
                                }
                                .frame(height: 7)
                                .offset(y: -1.5)
                            classicFacilities(number, platform: platform, ascending: ascending, selected: selected).frame(height: 17)
                        } else {
                            // The TX-3000 has open, flat-ended figures and a
                            // simple flagged 1 without a horizontal base.
                            let size: CGFloat = fullWidth ? 16.25 : 15.5
                            Text(verbatim: String(number))
                                .font(number == 1 ? .system(size: size, weight: .medium) : .custom("Verdana", fixedSize: size))
                                .scaleEffect(x: fullWidth ? 0.88 : 0.91, y: 1)
                                .offset(y: number == 1 ? -0.75 : -1.35)
                        }
                    }
                    .frame(width: classic ? width : width - 1, height: classic ? 28 : 19)
                    .foregroundStyle(selected ? Color.white : Self.ink)
                    .background {
                        if selected {
                            if classic {
                                Self.classicSelectedCar
                            } else {
                                fullWidth ? Self.wideSelectedCar : Self.selectedCar
                            }
                        } else if classic {
                            LinearGradient(colors: [Color(hex: "#F5F7FC"), Color(hex: "#AFB9CD")],
                                           startPoint: .top, endPoint: .bottom)
                        } else {
                            Color(hex: "#E9EDF5")
                                .overlay(alignment: .top) {
                                    Rectangle().fill(.white).frame(height: 2.4)
                                }
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if !classic {
                            TXCarShade(index: index, radius: shape.cabRadius)
                                .fill(Self.ink.opacity(selected ? 0.2 : 0.11))
                                .frame(height: 3.4)
                        }
                    }
                    // Adjacent classic cars share a seam after clipping.
                    .overlay(shape.stroke(Self.ink, lineWidth: classic ? 1.1 : 1.6))
                    .clipShape(shape)
                    .background {
                        // A light keyline separates the car bodies from the platform.
                        if !classic {
                            shape.stroke(.white, lineWidth: 1.25)
                        }
                    }
                    .overlay(alignment: .top) {
                        if !classic && !fullWidth && selected {
                            Path { path in
                                path.move(to: CGPoint(x: 0, y: 4))
                                path.addLine(to: CGPoint(x: 10, y: 0))
                                path.addLine(to: CGPoint(x: 20, y: 4))
                                path.closeSubpath()
                            }
                            .fill(Self.selectedCar)
                            .frame(width: 20, height: 4).offset(y: -4)
                        }
                    }
                }
            }
            .overlay(alignment: right ? .trailing : .leading) {
                if classic {
                    // The Moriya strip has a broad shaft and a shallow open
                    // head. Fill one outline so the translucent join stays even.
                    Path { path in
                        path.addLines([
                            CGPoint(x: 0, y: 6.25), CGPoint(x: 12.5, y: 6.25),
                            CGPoint(x: 7.3, y: 2.2), CGPoint(x: 9.1, y: 0.3),
                            CGPoint(x: 19, y: 8), CGPoint(x: 9.1, y: 15.7),
                            CGPoint(x: 7.3, y: 13.8), CGPoint(x: 12.5, y: 9.75),
                            CGPoint(x: 0, y: 9.75)
                        ])
                        path.closeSubpath()
                    }
                    .fill(.white.opacity(0.3))
                    .frame(width: 18, height: 16)
                    .scaleEffect(x: right ? 1 : -1)
                    .offset(x: right ? 23 : -23, y: 3)
                } else {
                    // The dark triangle occupies about three quarters of
                    // the car height. Its white rim is thinner than the cab gap.
                    let height: CGFloat = fullWidth ? 14.5 : 14
                    let gap: CGFloat = fullWidth ? 2.5 : 3
                    let arrow = Path { path in
                        path.move(to: .zero)
                        path.addLine(to: CGPoint(x: 8, y: height / 2))
                        path.addLine(to: CGPoint(x: 0, y: height))
                        path.closeSubpath()
                    }
                    arrow.fill(Self.ink)
                        .background(arrow.stroke(.white, style: StrokeStyle(lineWidth: 1.25, lineJoin: .round)))
                        .frame(width: 8, height: height)
                        .scaleEffect(x: right ? 1 : -1, y: 1)
                        .offset(x: (right ? 1 : -1) * (8 + gap))
                }
            }
            .offset(y: fullWidth ? 1.5 : 0)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, classic ? 8 : 0)
        .background {
            if classic {
                Color(hex: "#3D4964")
                    .overlay(alignment: .top) { Rectangle().fill(Color(hex: "#962E35")).frame(height: 1) }
                    .padding(.bottom, 11)
                    // A narrow light gap separates the wheelside edge from the date strip.
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Self.ink).frame(height: 1).padding(.bottom, 8.5)
                    }
            }
        }
        .overlay(alignment: .bottomTrailing) { verificationDate(platform.checked) }
    }

    // Use the review month of this specific platform, not the app release date.
    @ViewBuilder
    private func verificationDate(_ checked: String) -> some View {
        let parts = checked.split(separator: "-")
        if parts.count == 3, let month = Int(parts[1]), (1...12).contains(month) {
            let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            let ja = "\(parts[0])年\(month)月現在"
            let en = "As of \(months[month - 1]) \(parts[0])"
            Text(verbatim: ja + (classic ? "  " : "\n") + en)
                .font(LCDFont.gothic(size: 4.5, weight: .bold))
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Self.ink)
                .padding(.trailing, 4)
                .padding(.bottom, 2)
        }
    }

    private func classicFacilities(_ number: Int, platform: PlatformGuide, ascending: Bool, selected: Bool) -> some View {
        let points = platform.access.filter { min(platform.cars, Int($0.position) + 1) == number }
        // Adjacent stairs and escalators use separate pictograms on TX.
        // Fit the group inside its own car even when a lift is also present.
        let icons = points.flatMap { point -> [PlatformGuide.Facility] in
            point.facility == .stairsAndEscalator ? [.stairs, .escalator] : [point.facility]
        }
        let ordered = ascending ? icons : Array(icons.reversed())
        let slot = (42 - CGFloat(icons.count)) / CGFloat(max(1, icons.count))
        // Leave the group inside the car while preserving the measured offset.
        let count = CGFloat(icons.count)
        let margin = max(0, (42 - count * min(slot, 18) - max(0, count - 1)) / 2)
        let center = points.map(\.position).reduce(0, +) / Double(max(1, points.count))
        let offset = CGFloat(center - Double(number) + 0.5) * 50
        // On the classic panel, single lift and escalator symbols sit
        // slightly inboard of the access point. Mirror only this offset.
        let inset: CGFloat = icons == [.elevator] ? 0.85 : icons == [.escalator] ? 1.25 : 0
        return HStack(spacing: 1) {
            ForEach(ordered.indices, id: \.self) { index in
                let type = ordered[index]
                TXFacilityIcon(type: type, ink: selected ? .white : Self.ink,
                               surface: selected ? Self.classicSelectedCar : .white)
                    .background {
                        // On the Moriya strip the dark figures have a fine
                        // white edge against the silver car body.
                        if !selected {
                            TXFacilityIcon(type: type, ink: .white, surface: .white)
                                .shadow(color: .white, radius: 0, x: -0.6, y: 0)
                                .shadow(color: .white, radius: 0, x: 0.6, y: 0)
                                .shadow(color: .white, radius: 0, x: 0, y: -0.6)
                                .shadow(color: .white, radius: 0, x: 0, y: 0.6)
                        }
                    }
                    .scaleEffect(x: min(slot / 16, type == .stairs ? 1.12 : type == .escalator ? 1.05 : 1),
                                 y: min(slot / 16, type == .stairs ? 1.14 : 1.02))
                    .frame(width: min(slot, 18), height: 17)
                    .offset(x: ascending ? -inset : inset, y: type == .escalator ? 0.35 : 0.8)
            }
        }
        .offset(x: min(margin, max(-margin, offset)) * (ascending ? 1 : -1))
    }

    // On the TX-3000 the symbols float over the train, including between cars.
    // Mirror the positions after spacing the group so the same lift stays put.
    private func platformFacilities(_ platform: PlatformGuide, ascending: Bool, width: CGFloat) -> some View {
        let symbols = platform.txSymbols(width: width)
        return ZStack(alignment: .bottomLeading) {
            ForEach(symbols.indices, id: \.self) { index in
                let symbol = symbols[index]
                let x = ascending ? symbol.center : width - symbol.center
                platformSymbol(symbol.facility, slot: symbol.width)
                    .frame(width: symbol.width)
                    .offset(x: x - symbol.width / 2)
            }
        }
        .frame(width: width, alignment: .bottomLeading)
    }

    @ViewBuilder
    private func platformSymbol(_ type: PlatformGuide.Facility, slot: CGFloat) -> some View {
        if type == .elevator {
            // The lift shaft extends above the adjacent stairs. Leave
            // space for the up/down arrows directly over the cabin.
            // The wide panel outlines the shaft and lintel more heavily.
            let shaft = RoundedRectangle(cornerRadius: fullWidth ? 2 : 1.1)
            let border: CGFloat = fullWidth ? 1.15 : 0.7
            let rim = Self.ink.opacity(fullWidth ? 0.74 : 0.55)
            TXFacilityIcon(type: .elevator, ink: Self.ink, surface: .clear, tallShaft: true)
                .scaleEffect(x: min(1.1, slot / 14), y: fullWidth ? 1.21 : 1.17)
                .offset(y: fullWidth ? 0.7 : -0.7)
                .frame(width: min(slot, 23), height: 23.5)
                .padding(.top, 8)
                .background(Color(hex: "#E3E6EE"))
                .overlay(alignment: .top) {
                    Rectangle().fill(.white).frame(height: 8)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(rim).frame(height: border)
                        }
                }
                .clipShape(shaft)
                .overlay(shaft.strokeBorder(rim, lineWidth: border))
        } else {
            // The TX-3000 uses a side view of the moving handrail
            // and a solid flight of steps against the platform band.
            Canvas { context, size in
                context.scaleBy(x: size.width / 30, y: size.height / 26)
                let recess: GraphicsContext.Shading = fullWidth ? .color(Self.ink) : .linearGradient(
                    Gradient(colors: [Self.ink.opacity(0.14), Self.ink.opacity(0.94)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: 26))
                var path = Path()
                if type == .escalator {
                    // The two rails project to the left of the shaft. Keep
                    // that overhang within the space reserved for this icon.
                    // Clip both rails at the curved corner of the shaft.
                    // The wide panel's recess is narrower than the stair
                    // block. Keep the rounded end anchored on the left.
                    if fullWidth { context.scaleBy(x: 0.94, y: 1) }
                    let bounds = UnevenRoundedRectangle(bottomTrailingRadius: fullWidth ? 2.2 : 1.4)
                        .path(in: CGRect(x: 0, y: 0, width: 30, height: 26))
                    context.clip(to: bounds)
                    let shaftX: CGFloat = fullWidth ? 6.8 : 6
                    context.fill(Path(CGRect(x: shaftX, y: 0, width: 30 - shaftX, height: 26)), with: recess)
                    // The near rail covers the lower half of the far one,
                    // including the rounded end at the top of the slope.
                    var rear = Path()
                    rear.addLines([CGPoint(x: 5.4, y: 5.6), CGPoint(x: 34, y: fullWidth ? 26.7 : 25.1)])
                    // The wide panel shows less of the far rail and a dark
                    // outer edge around both rails at Kenkyu-gakuen.
                    if fullWidth {
                        rear = rear.offsetBy(dx: 0.65, dy: 0.95)
                        context.stroke(rear, with: .color(Self.ink),
                                       style: StrokeStyle(lineWidth: 11.6, lineCap: .round))
                    }
                    context.stroke(rear, with: .color(.white),
                                   style: StrokeStyle(lineWidth: 10.6, lineCap: .round))
                    // At Kenkyu-gakuen the dark line sits inside the white
                    // rim and follows the curve down to the near handrail.
                    var inset = Path()
                    inset.move(to: CGPoint(x: 1.5, y: 7.4))
                    inset.addCurve(to: CGPoint(x: 7.7, y: 2.25),
                                   control1: CGPoint(x: 0.9, y: 3.3),
                                   control2: CGPoint(x: 4.7, y: 0.3))
                    inset.addLine(to: CGPoint(x: 34, y: fullWidth ? 21.65 : 20.2))
                    if fullWidth {
                        inset = inset.offsetBy(dx: 0.65, dy: 0.95)
                        // The outer lip is darker than the strip between the rails.
                        context.stroke(inset.offsetBy(dx: 0, dy: -0.8),
                                       with: .color(Color(hex: "#747F90")), lineWidth: 1.45)
                    }
                    context.stroke(inset, with: .color(Self.ink), lineWidth: 0.75)

                    // The front cap returns to the shaft before the lower
                    // edge slopes down. A round stroke alone fills this notch.
                    // A narrow white seam separates the two dark outlines.
                    path.move(to: CGPoint(x: 29.5, y: fullWidth ? 22.55 : 21.35))
                    path.addLine(to: CGPoint(x: 8.5, y: 7.1))
                    path.addCurve(to: CGPoint(x: 5, y: 15.65),
                                  control1: CGPoint(x: 2.1, y: 3.1),
                                  control2: CGPoint(x: -2.4, y: 14.95))
                    let handrail = path
                    path.addQuadCurve(to: CGPoint(x: 6.5, y: 14.7),
                                      control: CGPoint(x: 5.3, y: 14.3))
                    path.addLine(to: CGPoint(x: 21.5, y: 25.25))
                    path.addLine(to: CGPoint(x: 29.5, y: 25.25))
                    path.closeSubpath()
                    context.fill(path, with: .color(Color(hex: fullWidth ? "#C4CAD6" : "#E7EAF3")))
                    // On wide screens the rear rail already fills the gap with white.
                    // Outlining the whole path leaves a stripe under the slope.
                    if !fullWidth {
                        context.stroke(path, with: .color(.white),
                                       style: StrokeStyle(lineWidth: 1.35, lineJoin: .round))
                    }
                    context.stroke(fullWidth ? path : handrail, with: .color(Self.ink),
                                   style: StrokeStyle(lineWidth: fullWidth ? 1 : 0.8, lineJoin: .round))

                    // The rails end inside the shaft's bottom and right rim.
                    var rim = Path()
                    rim.move(to: CGPoint(x: shaftX, y: 25.7))
                    rim.addLine(to: CGPoint(x: 28.6, y: 25.7))
                    rim.addQuadCurve(to: CGPoint(x: 29.7, y: 24.6),
                                     control: CGPoint(x: 29.7, y: 25.7))
                    rim.addLine(to: CGPoint(x: 29.7, y: 16.5))
                    context.stroke(rim, with: .color(Self.ink), lineWidth: 0.65)
                } else {
                    // On the wide panel the stair recess extends to the right
                    // edge of its slot and sits closer to the platform line.
                    let leading: CGFloat = fullWidth ? 1.55 : 0.3
                    let trailing: CGFloat = fullWidth ? 0 : 0.3
                    context.translateBy(x: leading, y: 0)
                    context.scaleBy(x: (30 - leading - trailing) / 30, y: 1)
                    context.fill(Path(CGRect(x: 0, y: 0, width: 30, height: 26)), with: recess)
                    var nosings = Path()
                    for i in 0..<4 {
                        let height = 7.25 + CGFloat(i) * (fullWidth ? 4.8 : 4.65)
                        let x = 3 + CGFloat(i) * 6.6
                        nosings.move(to: CGPoint(x: x + 0.7, y: 25.3))
                        nosings.addLine(to: CGPoint(x: x + 0.7, y: 26.7 - height))
                        nosings.addLine(to: CGPoint(x: x + 6.6, y: 26.7 - height))
                        path.addRect(CGRect(x: x, y: 26 - height, width: 6.6, height: height - 0.4))
                    }
                    context.fill(path, with: .color(Color(hex: "#F0F2F8")))
                    context.stroke(nosings, with: .color(.white), lineWidth: 1.3)
                    context.stroke(path, with: .color(Self.ink.opacity(0.28)), lineWidth: 0.36)
                }
            }
            .frame(width: slot, height: min(27, slot * 0.95))
            .clipped()
            .offset(y: fullWidth ? (type == .stairs ? 1.35 : type == .escalator ? 0.9 : 0) : 0)
        }
    }

    private func strip(stations: [Station], focus: Int, now: Date, language: TrainLCDLanguage, kana: Bool, approaching: Bool) -> some View {
        let (columns, markerSlot) = fullWidth
            ? mapStops(stations: stations, focus: focus, now: now)
            : stops(stations: stations, focus: focus, now: now)
        let markerTint = state.currentStationIndex != nil || reduceMotion || Int(now.timeIntervalSinceReferenceDate * 2) % 2 == 0
            ? Self.markerYellow : Self.markerNavy
        let usable = designWidth - Self.gutter - leadIn - Self.trailTail - 8
        let colWidth = usable / CGFloat(max(columns.count, 1))
        let markerCenter = markerSlot * colWidth
        let mirrored = orientation == .right

        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(columns) { col in
                    Group {
                        if (classic && language == .ja) || language.isLatin {
                            AngledTXName(en: classic ? TrainLCDLanguage.en.txName(col.station) : language.txName(col.station), ja: col.station.name,
                                         width: colWidth, height: nameRowHeight,
                                         mirrored: mirrored,
                                         color: col.dimmed ? Self.passedSlate : Self.ink)
                        } else {
                            verticalName(col, language: language, kana: kana)
                        }
                    }
                    .frame(width: colWidth, height: nameRowHeight)
                }
            }
            .padding(mirrored ? .trailing : .leading, leadIn)
            .frame(maxWidth: .infinity, alignment: mirrored ? .trailing : .leading)

            HStack(spacing: 0) {
                ForEach(columns) { col in
                    Text(fullWidth ? col.station.lcdHyphenatedCode.replacingOccurrences(of: "-", with: " ") : col.station.lcdHyphenatedCode)
                        .font(LCDFont.badge(size: 6, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .padding(.horizontal, classic ? 0 : 0.9)
                        .frame(width: min(classic ? 20 : 16, colWidth - 1), height: classic ? 8 : 7)
                        .background(col.station.stationCode.isEmpty ? .clear : Self.markerNavy,
                                    in: RoundedRectangle(cornerRadius: 1.5))
                        .opacity(col.dimmed ? 0.45 : 1)
                        .frame(width: colWidth, height: codeRowHeight)
                }
            }
            .padding(mirrored ? .trailing : .leading, leadIn)
            .frame(maxWidth: .infinity, alignment: mirrored ? .trailing : .leading)

            if fullWidth {
                mapBand(columns, width: colWidth, marker: markerCenter, mirrored: mirrored,
                        approaching: approaching, language: language)
            } else {
                colourBand(columns: columns, colWidth: colWidth, markerCenter: markerCenter,
                           mirrored: mirrored, language: language, markerTint: markerTint)
            }

            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(columns.enumerated()), id: \.element.id) { index, col in
                    // TX-3000 captions can extend under a blank neighbouring
                    // stop, as at Kita-senju. Keep the badge on its own grid.
                    let remaining = columns.count - index - 1
                    let rightMargin = mirrored ? Self.trailTail : leadIn
                    let room: CGFloat = if remaining == 0 {
                        // No next badge. Use the space under the end of the band.
                        rightMargin
                    } else if !classic && columns[index + 1].transfers.isEmpty {
                        colWidth * 0.7
                    } else { 0 }
                    let width = max(colWidth, min(42, colWidth + room))
                    // The right-aligned travel note spans up to 72 points.
                    // Keep a gap below dense transfer lists in either direction.
                    let clearance = CGFloat(remaining) * colWidth + rightMargin - (width - colWidth)
                    caption(col, width: width, aboveNote: clearance < 72, language: language)
                        .frame(width: colWidth, alignment: .topLeading)
                }
            }
            .padding(mirrored ? .trailing : .leading, leadIn)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: mirrored ? .topTrailing : .topLeading)
        }
        .overlay(alignment: .bottomTrailing) {
            if !classic && !(fullWidth && approaching) {
                Text(verbatim: timeNote(language))
                    .font(LCDFont.gothic(size: 3.6, weight: .bold))
                    .foregroundStyle(Self.ink)
                    .padding(.bottom, 1.8)
            }
        }
        .padding(.leading, Self.gutter)
        .padding(.trailing, 8)
        .padding(.top, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(colors: [.white, Self.panel],
                           startPoint: .top, endPoint: .bottom)
        )
    }

    private func timeNote(_ language: TrainLCDLanguage) -> String {
        switch language {
        case .ja: return "運転状況により、所要時間は異なります。"
        case .en: return "Travel times may vary."
        case .zh: return "所需时间可能因运行情况而异。"
        case .ko: return "운행 상황에 따라 소요 시간이 달라질 수 있습니다."
        }
    }

    private func verticalName(_ col: LCDStop, language: TrainLCDLanguage, kana: Bool) -> some View {
        let names = (kana ? LCDStationReadings.tsukubaExpress[col.station.name] : nil) ?? [language.name(col.station)]
        let size: CGFloat = kana ? 8.5 : 10.5
        // The two Nagareyama readings share a character pitch. The shorter
        // right column ends above the badge, level with the fifth kana on the left.
        let splitReading = kana && names.count > 1
        return VerticalStationName(name: language.name(col.station), fontSize: size, charBox: size,
                                   availableHeight: nameRowHeight - 2,
                                   color: col.dimmed ? Self.passedSlate : Self.ink,
                                   columnAnchor: splitReading ? .top : .bottom,
                                   justifiedSingle: !splitReading, columnSpacing: splitReading ? 0 : 1,
                                   gothic: true, splitQualifier: true, justifySplit: !splitReading,
                                   customColumns: kana ? names : nil)
            .frame(height: nameRowHeight - 2, alignment: splitReading ? .top : .bottom)
            .frame(height: nameRowHeight, alignment: .bottom)
    }

    /// The line's colour for what is left, grey for what is already run.
    private func colourBand(columns: [LCDStop], colWidth: CGFloat,
                            markerCenter: CGFloat, mirrored: Bool,
                            language: TrainLCDLanguage, markerTint: Color) -> some View {
        let count = CGFloat(max(columns.count, 1))
        let runWidth = colWidth * count
        let lead: CGFloat = classic ? leadIn : 8

        // Only the classic strip bleeds to the rear edge.
        let tail: CGFloat = classic ? Self.trailTail : state.currentStationIndex == nil ? 7 : 0
        let rearBleed: CGFloat = classic ? (mirrored ? Self.gutter : 8) : 0
        // Distances run from the band's leading end, whichever side that is.
        func span(_ from: CGFloat) -> CGFloat {
            mirrored ? -(from + lead) : from + lead
        }
        func centred(_ at: CGFloat, _ width: CGFloat) -> CGFloat {
            mirrored ? -(at + lead - width / 2) : at + lead - width / 2
        }

        return ZStack(alignment: mirrored ? .trailing : .leading) {
            SegmentedBand(
                segments: LCDBandSegments.of(columns.map(\.station), on: journey, fallback: lineColor,
                                             columnWidth: colWidth,
                                             origin: mirrored ? tail + rearBleed : lead,
                                             travelsForward: mirrored),
                fallback: lineColor
            ) { color in
                TXBandShape(pointsLeft: !mirrored, classic: classic)
                    .fill(runFill(color))
                    .overlay {
                        if classic {
                            TXBandShape(pointsLeft: !mirrored, classic: classic).fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: .white.opacity(0.24), location: 0.0),
                                        .init(color: .clear, location: 0.45),
                                        .init(color: .black.opacity(0.14), location: 1.0),
                                    ],
                                    startPoint: .top, endPoint: .bottom
                                )
                            )
                        }
                    }
                    .frame(height: bandHeight)
            }
            .shadow(color: .black.opacity(0.18), radius: 0.8, x: 0, y: 0.8)

            // Everything behind the train, capped where the train stands.
            Rectangle()
                .fill(classic ? AnyShapeStyle(LinearGradient(colors: [Self.bandPastTop, Self.bandPastBottom],
                                                              startPoint: .top, endPoint: .bottom))
                               : AnyShapeStyle(Self.passedSlate))
                // Reach under the point, or its notch shows the run through.
                .frame(width: max(0, runWidth - markerCenter + tail + rearBleed),
                       height: bandHeight)
                .offset(x: span(markerCenter))
            HStack(spacing: 0) {
                ForEach(columns) { col in
                    Group {
                        if col.isCurrent || col.isPassed {
                            Color.clear
                        } else if col.isSkipped {
                            LCDPositionArrow(left: !mirrored, moving: true, depth: classic ? 0.54 : 0.67)
                                .fill(.white)
                                .frame(width: 6, height: classic ? 8 : 9)
                        } else {
                            plate(col)
                        }
                    }
                    .frame(width: colWidth, height: bandHeight)
                }
            }
            .padding(mirrored ? .trailing : .leading, lead)
            .frame(maxWidth: .infinity, alignment: mirrored ? .trailing : .leading)

            Text(verbatim: language.minuteLabel)
                .font(language.isLatin ? LCDFont.latin(size: 6, weight: .bold)
                              : LCDFont.gothic(size: 7, weight: .bold))
                .foregroundColor(.white)
                .frame(width: classic ? lead - 6 : 13, height: bandHeight)
                .padding(mirrored ? .trailing : .leading, classic ? 5 : 0)

            if let gap = columns.firstIndex(where: \.gapBefore) {
                let edge = CGFloat(mirrored ? columns.count - gap : gap + 1) * colWidth
                // The TX-3000 break is vertical at the two edges and bends in the middle.
                Path { path in
                    let start: CGFloat = mirrored ? 2.5 : 5.5
                    path.move(to: CGPoint(x: start, y: 0))
                    path.addCurve(to: CGPoint(x: 8 - start, y: bandHeight),
                                  control1: CGPoint(x: start, y: bandHeight * 0.55),
                                  control2: CGPoint(x: 8 - start, y: bandHeight * 0.45))
                }
                    .stroke(.white, lineWidth: 1.6)
                    .frame(width: 8, height: bandHeight)
                    .offset(x: centred(edge, 8))
            }
            if !classic && state.currentStationIndex != nil {
                let width = min(30, colWidth)
                let depth: CGFloat = 0.22
                LCDPositionArrow(left: !mirrored, moving: false, depth: depth)
                    .fill(Self.markerNavy)
                    .frame(width: width, height: bandHeight)
                    .overlay {
                        // The lamp aligns with the station code, including at TX05.
                        Circle().fill(.white).frame(width: 6, height: 6)
                    }
                    .offset(x: centred(markerCenter, width))
            } else {
                LCDPositionArrow(left: !mirrored, moving: true, depth: 0.42)
                    .fill(markerTint)
                    .overlay(LCDPositionArrow(left: !mirrored, moving: true, depth: 0.42)
                        .stroke(Color.white, lineWidth: 0.8))
                    .frame(width: 11, height: bandHeight + 1.5)
                    .offset(x: centred(markerCenter, 11))
            }
        }
        .padding(mirrored ? .leading : .trailing, Self.trailTail - tail - rearBleed)
        .padding(mirrored ? .trailing : .leading, leadIn - lead)
        .frame(height: bandHeight)
    }

    /// The white minute plate both faces share.
    private func plate(_ col: LCDStop) -> some View {
        Group {
            if let minutes = col.minutes {
                Text(verbatim: "\(minutes)")
                    .font(LCDFont.latin(size: classic ? 6.5 : 7.5, weight: .bold))
                    .foregroundColor(Self.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } else {
                Color.clear
            }
        }
        .frame(width: minuteDiameter, height: minuteDiameter)
        .background {
            if classic {
                LinearGradient(colors: [.white, Color(hex: "#E6E8EF")], startPoint: .top, endPoint: .bottom)
            } else {
                Color.white
            }
        }
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Self.ink.opacity(0.55), lineWidth: 0.5))
    }

    @ViewBuilder
    private func caption(_ col: LCDStop, width: CGFloat, aboveNote: Bool, language: TrainLCDLanguage) -> some View {
        if !col.transfers.isEmpty {
            // TX05 prints the Hibiya connection above Chiyoda on the TX-3000.
            let kitaSenju = !classic && col.station.id == "Station:MIR.TsukubaExpress.KitaSenju"
            let order = ["JJ", "TS", "H", "C"]
            let lines = kitaSenju ? col.transfers.sorted {
                (order.firstIndex(of: $0.lineSymbol) ?? order.count) < (order.firstIndex(of: $1.lineSymbol) ?? order.count)
            } : col.transfers
            LCDConnectionStack(lines: lines, language: language,
                               height: classic ? 14 : (aboveNote ? 18 : 20), fontSize: classic ? 4 : 5,
                               wrapLongEnglishNames: !classic && width < 40,
                               // Moriya shows the operator above the connecting line.
                               lineBreaks: !classic && language == .ja ? ["Railway:Kantetsu.Joso": "関東鉄道"] : [:],
                               captionOverrides: kitaSenju && language == .ja ? [
                                   "Railway:TokyoMetro.Hibiya": "東京メトロ日比谷線",
                                   "Railway:TokyoMetro.Chiyoda": "東京メトロ千代田線"
                               ] : [:])
                .opacity(col.isPassed || (fullWidth && col.isSkipped) ? 0.45 : 1)
                .padding(.top, 1)
                .frame(width: width - 1, alignment: .leading)
        } else {
            // An empty column would ignore its width and shift the row left.
            Color.clear
        }
    }

    // MARK: - Data

    private struct LCDStop: Identifiable {
        let id: String
        let station: Station
        let minutes: Int?
        let isCurrent: Bool
        let isPassed: Bool
        let transfers: [TrainLine]
        var isSkipped = false
        var gapBefore = false
        var dimmed: Bool { isPassed || isSkipped }
    }

    private func mapStops(stations: [Station], focus: Int, now: Date) -> ([LCDStop], CGFloat) {
        let journey = itinerary?.journey ?? self.journey
        let state = itinerary?.state ?? self.state
        guard stations.indices.contains(focus) else { return ([], 0) }
        let line = journey.line.stations
        let route: [Station]
        if journey.line.id == "Railway:MIR.TsukubaExpress", let first = stations.first, let last = stations.last,
           let start = line.firstIndex(where: { $0.id == first.id }),
           let end = line.firstIndex(where: { $0.id == last.id }), start != end {
            route = start < end ? line : line.reversed()
        } else {
            route = stations
        }
        guard let index = route.firstIndex(where: { $0.id == stations[focus].id }) else { return ([], 0) }
        let dwelling = state.currentStationIndex != nil
        let path = journey.journeyStations
        var boundary = index
        if !dwelling, path.indices.contains(state.segmentFrom),
           let from = route[..<index].lastIndex(where: { $0.id == path[state.segmentFrom].id }) {
            boundary = min(index, from + 1 + Int(state.segmentProgress * Double(index - from)))
        }
        let calls = Dictionary(journey.service.timetable.map { ($0.stationId, $0) }, uniquingKeysWith: { a, _ in a })
        let seconds = journey.railSeconds(at: now) - state.delayMinutes * 60
        let start = min(max(0, boundary - 4), max(0, route.count - capacity))
        let window = route[start..<min(route.count, start + capacity)]
        let scheduled = journey.hasSchedule && !calls.isEmpty
        let firstCall = route.firstIndex { calls[$0.id] != nil } ?? route.startIndex
        let lastCall = route.lastIndex { calls[$0.id] != nil } ?? (route.endIndex - 1)
        let columns = window.indices.map { i in
            let station = route[i]
            let call = calls[station.id]
            let arrival = call?.arrivalSeconds() ?? call?.departureSeconds()
            return LCDStop(id: station.id, station: station,
                           minutes: arrival.map { max(0, ($0 - seconds + 59) / 60) },
                           isCurrent: dwelling && i == index, isPassed: i < boundary || i > lastCall,
                           transfers: journey.lcdTransfers(at: station),
                           isSkipped: scheduled && call == nil && (firstCall...lastCall).contains(i))
        }
        let slot = CGFloat(window.endIndex - boundary) - (dwelling ? 0.5 : 0)
        return (orientation == .right ? columns : columns.reversed(), slot)
    }

    private func mapBand(_ columns: [LCDStop], width: CGFloat, marker: CGFloat, mirrored: Bool,
                         approaching: Bool, language: TrainLCDLanguage) -> some View {
        let moving = !columns.contains(where: \.isCurrent)
        let arrow = LCDPositionArrow(left: !mirrored, moving: moving, depth: moving ? 0.42 : 0.2)
        let upcoming = columns.filter { !$0.dimmed && !$0.isCurrent }
        let next = mirrored ? upcoming.first : upcoming.last
        let terminal = mirrored ? upcoming.last : upcoming.first
        let inactive = Color(hex: "#626B77")
        let leading = columns.prefix(while: \.isPassed).count
        let trailing = columns.reversed().prefix(while: \.isPassed).count
        return HStack(spacing: 0) {
            ForEach(columns) { col in
                Group {
                    if col.isSkipped {
                        LCDPositionArrow(left: !mirrored, moving: true, depth: 0.6)
                            .fill(.white.opacity(0.8))
                            .frame(width: 5, height: 9)
                    } else if col.isPassed || col.isCurrent {
                        Circle().fill(.white.opacity(0.7)).frame(width: 5, height: 5)
                    } else if approaching {
                        Circle().fill(col.id == next?.id ? Self.markerYellow : .white)
                            .frame(width: 12, height: 12)
                            .overlay(Circle().stroke(.white, lineWidth: 0.6))
                    } else {
                        plate(col)
                            .overlay {
                                if col.id == terminal?.id && col.minutes != nil {
                                    Text(verbatim: language.minuteLabel)
                                        .font(LCDFont.label(language, size: language.isLatin ? 4.3 : 5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .offset(x: (mirrored ? -1 : 1) * width / 2)
                                }
                            }
                    }
                }
                .frame(width: width, height: bandHeight)
            }
        }
        .background {
            SegmentedBand(segments: LCDBandSegments.of(columns.map(\.station), on: journey,
                                                       fallback: lineColor, columnWidth: width,
                                                       origin: 0, travelsForward: mirrored),
                          fallback: lineColor) { color in
                Rectangle().fill(runFill(color))
            }
            .overlay(alignment: .leading) { inactive.frame(width: CGFloat(leading) * width) }
            .overlay(alignment: .trailing) { inactive.frame(width: CGFloat(trailing) * width) }
        }
        .overlay(alignment: mirrored ? .trailing : .leading) {
            arrow.fill(Self.selectedCar)
                .overlay(arrow.stroke(.white, lineWidth: 0.7))
                .frame(width: moving ? 9 : width, height: bandHeight + 1)
                .overlay {
                    if !moving { Circle().fill(.white).frame(width: 5, height: 5) }
                }
                .offset(x: (mirrored ? -1 : 1) * (marker - (moving ? 9 : width) / 2))
        }
        .padding(mirrored ? .trailing : .leading, leadIn)
        .frame(maxWidth: .infinity, alignment: mirrored ? .trailing : .leading)
    }

    private func stops(stations: [Station], focus: Int, now: Date) -> ([LCDStop], CGFloat) {
        let journey = itinerary?.journey ?? self.journey
        let state = itinerary?.state ?? self.state
        guard stations.indices.contains(focus) else { return ([], 0) }
        let entries = Dictionary(
            journey.service.timetable.map { ($0.stationId, $0) },
            uniquingKeysWith: { a, _ in a }
        )
        // A missing time is not evidence that the train skips this station.
        let scheduled = journey.hasSchedule && !entries.isEmpty
        let dwelling = state.currentStationIndex != nil
        // A timetable segment can span several intermediate stations.
        let path = journey.journeyStations
        let firstAhead: Int
        if !dwelling, path.indices.contains(state.segmentFrom),
           let from = stations[..<focus].lastIndex(where: { $0.id == path[state.segmentFrom].id }) {
            firstAhead = from + 1
        } else {
            firstAhead = dwelling ? focus + 1 : focus
        }
        let nowSec = journey.railSeconds(at: now)
        let delaySec = state.delayMinutes * 60

        let ahead = stations[firstAhead...]
        let limit = classic || dwelling ? capacity - 1 : capacity
        var visible = Array(ahead.prefix(limit))
        // Fold a final non-stop run only if it hides no scheduled stop.
        let fold = scheduled && !classic && ahead.count > visible.count
            && ahead.dropFirst(limit - 1).dropLast().allSatisfy { entries[$0.id] == nil }
            && ahead.last.map { entries[$0.id] != nil } == true
        if fold, let terminal = ahead.last {
            visible.removeLast()
            while let last = visible.last, entries[last.id] == nil { visible.removeLast() }
            visible.append(terminal)
        }
        let upcoming = visible.map { station -> LCDStop in
            let entry = scheduled ? entries[station.id] : nil
            let skipped = scheduled && entry == nil
            let arrival = entry?.arrivalSeconds() ?? entry?.departureSeconds()
            return LCDStop(
                id: station.id,
                station: station,
                minutes: arrival.map { max(0, ($0 + delaySec - nowSec + 59) / 60) },
                isCurrent: false,
                isPassed: false,
                transfers: skipped ? [] : journey.lcdTransfers(at: station),
                isSkipped: skipped,
                gapBefore: fold && station.id == ahead.last?.id
            )
        }

        var columns = Array(upcoming.reversed())
        let upcomingCount = columns.count
        if dwelling {
            columns.append(LCDStop(
                id: stations[focus].id, station: stations[focus], minutes: nil,
                isCurrent: true, isPassed: false, transfers: journey.lcdTransfers(at: stations[focus])
            ))
        }
        let markerSlot = CGFloat(upcomingCount) + (dwelling ? 0.5 : 0)

        let passedUpper = dwelling ? focus : firstAhead
        let deficit = capacity - columns.count
        if deficit > 0 {
            columns.append(contentsOf: stations[..<passedUpper]
                .suffix(deficit)
                .reversed()
                .map { station in
                    LCDStop(id: station.id, station: station, minutes: nil,
                            isCurrent: false, isPassed: true,
                            transfers: scheduled && entries[station.id] == nil ? [] : journey.lcdTransfers(at: station))
                })
        }

        if orientation == .right {
            // The band measures from its trailing end when mirrored, so the
            // slot already counts from the right — don't flip it twice.
            return (columns.reversed(), markerSlot)
        }
        return (columns, markerSlot)
    }
}

// MARK: - TX platform symbols

/// Both generations show a down arrow on the left and an up arrow on the right.
private struct TXFacilityIcon: View {
    let type: PlatformGuide.Facility
    let ink: Color
    let surface: Color
    var tallShaft = false

    var body: some View {
        Canvas { context, _ in
            if tallShaft { context.translateBy(x: 0, y: 1) }
            let color = GraphicsContext.Shading.color(ink)
            func line(_ points: [CGPoint], _ width: CGFloat) {
                var path = Path()
                path.addLines(points)
                context.stroke(path, with: color, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            switch type {
            case .elevator:
                // The TX-3000 shows a nearly square cabin below the arrows.
                let cabin = tallShaft ? CGRect(x: 2.9, y: 5.85, width: 8.2, height: 8.1)
                                      : CGRect(x: 3, y: 5.65, width: 8, height: 7.95)
                context.stroke(Path(roundedRect: cabin, cornerRadius: tallShaft ? 0.65 : 0),
                               with: color, lineWidth: 1)
                let spacing: CGFloat = tallShaft ? 2.18 : 2.2
                for x in [7 - spacing, 7, 7 + spacing] {
                    context.fill(Path(ellipseIn: CGRect(x: x - 0.7, y: tallShaft ? 7.55 : 7.4, width: 1.4, height: 1.4)), with: color)
                    if tallShaft {
                        // On the TX-3000 the three riders have distinct shoulders.
                        line([CGPoint(x: x - 0.65, y: 10.6), CGPoint(x: x - 0.65, y: 9.65),
                              CGPoint(x: x + 0.65, y: 9.65), CGPoint(x: x + 0.65, y: 10.6)], 0.7)
                    } else {
                        line([CGPoint(x: x - 0.45, y: 9.6), CGPoint(x: x + 0.45, y: 9.6)], 0.95)
                    }
                    line([CGPoint(x: x, y: 9.7), CGPoint(x: x, y: 12.4)], tallShaft ? 1.12 : 1)
                }
                // Extend the lift arrows into the clearance above the cabin.
                // The TX-3000 arrowheads span nearly half the cabin each.
                // Their inner ends are staggered so the two arrows stay distinct.
                let wing: CGFloat = tallShaft ? 1.95 : 1.7
                let top: CGFloat = tallShaft ? -0.35 : 0.35
                let bottom: CGFloat = tallShaft ? 4.15 : 3.95
                let depth: CGFloat = tallShaft ? 1.8 : 1.45
                for x: CGFloat in [4.7, 9.3] {
                    let tip = x < 7 ? bottom : top
                    let shoulder = x < 7 ? tip - depth : tip + depth
                    line([CGPoint(x: x, y: top), CGPoint(x: x, y: bottom)], 0.9)
                    line([CGPoint(x: x - wing, y: shoulder), CGPoint(x: x, y: tip),
                          CGPoint(x: x + wing, y: shoulder)], 0.9)
                }
            case .stairs, .stairsAndEscalator:
                // Moriya's stair rail rises about 0.48 dots per column.
                let slope: CGFloat = 0.47
                func level(_ x: CGFloat) -> CGFloat { 13.5 - slope * x }
                line([CGPoint(x: 1, y: level(1)), CGPoint(x: 13, y: level(13))], 1.2)
                // Two walkers on the classic strip, with the forward foot
                // one step above the trailing foot.
                for x: CGFloat in [3.5, 9] {
                    let foot = level(x) - 0.4
                    context.fill(Path(ellipseIn: CGRect(x: x - 0.65, y: foot - 8.2, width: 1.8, height: 1.8)), with: color)
                    line([CGPoint(x: x + 0.2, y: foot - 5.5), CGPoint(x: x, y: foot - 3.2)], 1.5)
                    line([CGPoint(x: x, y: foot - 3.2), CGPoint(x: x - 0.4, y: foot)], 1)
                    line([CGPoint(x: x, y: foot - 3.2), CGPoint(x: x + 1.8, y: foot - 3.2),
                          CGPoint(x: x + 1.8, y: foot - 1)], 1)
                    line([CGPoint(x: x + 0.2, y: foot - 5.4), CGPoint(x: x + 2, y: foot - 4.2)], 0.85)
                }
            case .escalator:
                var rail = Path()
                rail.move(to: CGPoint(x: 2, y: 4))
                rail.addQuadCurve(to: CGPoint(x: 5.2, y: 5), control: CGPoint(x: 4.2, y: 3.9))
                rail.addLine(to: CGPoint(x: 8.9, y: 9))
                rail.addQuadCurve(to: CGPoint(x: 12, y: 10), control: CGPoint(x: 9.9, y: 10.1))
                context.stroke(rail, with: color, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                context.stroke(rail, with: .color(surface), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                context.fill(Path(ellipseIn: CGRect(x: 8.8, y: 2.3, width: 2, height: 2)), with: color)
                line([CGPoint(x: 9.8, y: 5.4), CGPoint(x: 9.8, y: 7.2)], 1.5)
                // The classic panel has a descending arrow below the rider.
                let tip = CGPoint(x: 5.2, y: 12.4)
                line([CGPoint(x: 2, y: 9.2), tip], 1.1)
                line([CGPoint(x: 2.7, y: 12.4), tip, CGPoint(x: 5.2, y: 9.9)], 1.1)
            @unknown default: break
            }
        }
        .frame(width: 14, height: tallShaft ? 16 : 14)
    }
}

// MARK: - Angled bilingual label

/// Romaji leading, kanji trailing, climbing away from the band like the real
/// TX strip sets its stop names.
private struct AngledTXName: View {
    let en: String
    let ja: String
    let width: CGFloat
    let height: CGFloat
    var mirrored = false
    var color: Color = .black

    private static let degrees: CGFloat = 60

    /// The board breaks romaji after its hyphens rather than shrinking it.
    private var romajiLines: [String] {
        en.lcdRows(after: 10)
    }

    var body: some View {
        let run = (height - (height < 40 ? 7 : 12)) / sin(Self.degrees * .pi / 180)
        VStack(alignment: mirrored ? .trailing : .leading, spacing: -0.5) {
            ForEach(Array(romajiLines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(LCDFont.latin(size: height < 40 ? 5.2 : 6.5))
                    .lineLimit(1)
                    .minimumScaleFactor(0.2)
            }
            Text(ja)
                .font(LCDFont.gothic(size: height < 40 ? 4.4 : 5))
                .lineLimit(1)
                .minimumScaleFactor(0.2)
        }
        .foregroundColor(color)
        .frame(width: run, alignment: mirrored ? .trailing : .leading)
        // On a twenty-stop panel the perpendicular distance between
        // neighboring labels is only 20 points. Leave a gap between stacks.
        .scaleEffect(x: 1, y: width < 24 && height > 40 ? 0.9 : 1, anchor: .bottom)
        .rotationEffect(
            .degrees(mirrored ? Self.degrees : -Self.degrees),
            anchor: mirrored ? .bottomTrailing : .bottomLeading
        )
        .frame(width: width, height: height,
               alignment: mirrored ? .bottomTrailing : .bottomLeading)
        .offset(x: mirrored ? -max(0, width / 2 - 5) : max(0, width / 2 - 5))
    }
}

// MARK: - Shapes

// The upper edge of the shadow follows the nose up on both end cars.
// The car body clips its lower edge and the seams between cars stay flat.
private struct TXCarShade: Shape {
    let index: Int
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        guard index == 1 || index == 6 else { return Path(rect) }
        let edge = rect.minY
        var band = Path()
        band.move(to: CGPoint(x: rect.minX, y: edge))
        band.addLine(to: CGPoint(x: rect.maxX - radius, y: edge))
        band.addCurve(to: CGPoint(x: rect.maxX, y: edge - 5.5),
                      control1: CGPoint(x: rect.maxX - radius * 0.45, y: edge),
                      control2: CGPoint(x: rect.maxX, y: edge - 2.5))
        band.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        band.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        band.closeSubpath()
        return index == 1 ? band.mirroredHorizontally(in: rect) : band
    }
}

private struct TXCarBody: Shape {
    let index: Int
    let classic: Bool
    let cabRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        if !classic {
            return UnevenRoundedRectangle(topLeadingRadius: index == 1 ? cabRadius : 2.8,
                                          bottomLeadingRadius: index == 1 ? cabRadius : 2.8,
                                          bottomTrailingRadius: index == 6 ? cabRadius : 2.8,
                                          topTrailingRadius: index == 6 ? cabRadius : 2.8, style: .circular).path(in: rect)
        }
        guard index == 1 || index == 6 else { return Path(rect) }
        // On the narrow strip the cab bows out below the window stripe.
        // Reflect the outline alone so car numbers and icons stay upright.
        var cab = Path()
        cab.move(to: CGPoint(x: rect.minX, y: rect.minY))
        cab.addLine(to: CGPoint(x: rect.maxX - 6, y: rect.minY))
        cab.addCurve(to: CGPoint(x: rect.maxX - 1.5, y: rect.maxY),
                     control1: CGPoint(x: rect.maxX - 1, y: rect.minY + 5),
                     control2: CGPoint(x: rect.maxX + 1, y: rect.maxY - 7))
        cab.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        cab.closeSubpath()
        return index == 6 ? cab : cab.applying(CGAffineTransform(translationX: rect.midX * 2, y: 0)
            .scaledBy(x: -1, y: 1))
    }
}

struct TXBandShape: Shape {
    /// True when the leading (travel-direction) end is the left one.
    var pointsLeft = true
    let classic: Bool

    func path(in rect: CGRect) -> Path {
        guard classic else { return Path(rect) }
        // The narrow strip ends in a point at the destination end.
        let r = rect.height / 2
        var p = Path()
        p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return pointsLeft ? p : p.mirroredHorizontally(in: rect)
    }
}

private extension Color {
    /// The line's own hue, pushed to a fixed brightness for LCD chrome.
    /// Saturation scales from the source so grey lines stay grey.
    func lcdTint(saturation satFactor: CGFloat, brightness: CGFloat) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: h,
                     saturation: min(1, max(0, s * satFactor)),
                     brightness: min(1, max(0, brightness)),
                     opacity: a)
    }
}
