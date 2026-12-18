import SwiftUI
import Backbone

// MARK: - Keihin-Tohoku Line LCD View

/// Simulation of the E233-1000 series in-car LCD (16:9), two-tier travel times.
struct KeihinTohokuLineLCDView: View {
    @Environment(\.lcdItinerary) private var itinerary
    @Environment(\.lcdCar) private var lcdCar
    @Environment(\.rinkaiReports) private var reports
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation
    var numbered = false

    private static let designWidth: CGFloat = 360
    private static let designHeight: CGFloat = designWidth * 9 / 16
    // The numbered panel's divider sits at y=128 on a 720×405 screen.
    private func headerHeight(_ language: TrainLCDLanguage) -> CGFloat {
        // The original English departure places the divider just below
        // the clock, at the same height as the later numbered panel.
        numbered || (language.isLatin && atOrigin) ? 64 : Self.designHeight * 0.3
    }
    private static let barGray = Color(hex: "#CFD3D8")
    private static let stationGreen = Color(hex: "#248459")

    var body: some View {
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let scale = geo.size.width / Self.designWidth
                let language = context.language
                let markerLit = state.currentStationIndex != nil || context.isLit(period: 0.5)
                VStack(spacing: 0) {
                    header(language: language, now: context.date)
                        .frame(height: headerHeight(language))
                    let lines = journey.lcdTransfers(at: headlineStation)
                    let formation = LCDFormation(journey: journey, state: state, orientation: orientation)
                    let notices = informationRows(language: language, at: context.date)
                    let route = itinerary?.journey ?? journey
                    let page = context.informationPage(overview: route.line.id == "Railway:JR-East.KeihinTohoku" || route.journeyStations.count > 8,
                                                       transfers: !lines.isEmpty || formation?.platform != nil,
                                                       disruptionPages: notices.count)
                    if let side = formation?.arrivalSide, showingDoorNotice(at: context.date) {
                        // When forward points right, the viewer faces the train’s left side.
                        doorNotice(thisSide: (orientation == .right) == (side == .left))
                    } else if case .disruption(let index) = page {
                        serviceInformation(notices[index], language: language, page: index + 1, count: notices.count)
                    } else if page == .transfers {
                        LCDTransferGuide(station: headlineStation, lines: lines, language: language,
                                         car: lcdCar.number,
                                         formation: formation)
                    } else {
                        LCDRouteBoard(layout: .keihin, journey: route, state: itinerary?.state ?? state, lineColor: lineColor,
                                      orientation: orientation, language: language, now: context.date, markerLit: markerLit,
                                      closeUp: page == .local, numbered: numbered)
                            .frame(maxHeight: .infinity)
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

    private func informationRows(language: TrainLCDLanguage, at date: Date) -> [[String]] {
        let english = language.isLatin
        var rows = MetroServiceReport.jrEastNotices(reports, at: date).map { $0.values(english: english) }
        if let status = state.lcdServiceStatus {
            // A delay on this train is distinct from a line-wide incident.
            rows.insert([english ? journey.line.nameEn : journey.line.name,
                         destinationLabel(language: english ? .en : .ja),
                         english ? "This train · " + status.en : "この電車　" + status.ja, "—"], at: 0)
        }
        return rows
    }

    private func serviceInformation(_ values: [String], language: TrainLCDLanguage, page: Int, count: Int) -> some View {
        let english = language.isLatin
        let headings = english ? ["Line", "Direction", "Status", "Cause"] : ["路線名", "方面", "状況", "原因"]
        return VStack(spacing: 0) {
            HStack(spacing: 18) {
                LCDMapLabel(text: "運 行 情 報", font: LCDFont.gothic(size: 9, weight: .medium))
                    .frame(width: 42)
                LCDMapLabel(text: "Train Information", font: LCDFont.latin(size: 9.5))
                    .frame(width: 70)
            }
            .offset(x: 3, y: 0.5)
            .frame(width: 168, height: 12)
            .background(LinearGradient(colors: [Color(hex: "#DC80A1"), Color(hex: "#F7BCD1"), Color(hex: "#F7BCD1"), Color(hex: "#DC80A1")],
                                       startPoint: .top, endPoint: .bottom), in: Capsule())
            .padding(.top, numbered ? 4 : 5)
            VStack(spacing: 0) {
                ForEach(headings.indices, id: \.self) { index in
                    HStack(spacing: 0) {
                        LCDMapLabel(text: headings[index], font: english ? LCDFont.latin(size: 11) : LCDFont.gothic(size: 10), anchor: .leading)
                            .padding(.horizontal, 2.5).frame(width: 50)
                            .background(Color(hex: "#BBCBDC"))
                        Rectangle().fill(.black).frame(width: 0.5)
                        LCDMapLabel(text: values[index], font: english ? .system(size: 11.5, weight: .medium, design: .monospaced) : LCDFont.gothic(size: 10), anchor: .leading)
                            .scaleEffect(x: english ? 0.75 : 1, y: 1, anchor: .leading)
                            .padding(.horizontal, 8.5)
                    }
                    .frame(height: 14)
                    if index < 3 { Rectangle().fill(.black).frame(height: 0.5) }
                }
            }
            .frame(width: 272)
            .overlay(Rectangle().strokeBorder(.black, lineWidth: 0.5))
            .padding(.top, numbered ? 20 : 19)
        }
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(hex: "#EFF4F8"))
        .overlay(alignment: .bottomTrailing) {
            // Both generations use a folded page counter, even for one notice.
            Text(verbatim: "\(page)／\(count)")
                .font(LCDFont.latin(size: 9))
                .foregroundStyle(.black)
                .lineLimit(1).minimumScaleFactor(0.55)
                .frame(width: 20, height: 15, alignment: .top)
                .background(Color(hex: "#ADB6BD"), in: RoundedRectangle(cornerRadius: 2))
                .overlay(alignment: .bottomTrailing) {
                    Path { path in
                        path.addLines([.zero, CGPoint(x: 6, y: 0), CGPoint(x: 0, y: 6)])
                        path.closeSubpath()
                    }
                    .fill(.white)
                    .frame(width: 6, height: 6)
                }
                .compositingGroup()
                .shadow(color: .black.opacity(0.4), radius: 0.5, x: 1.5, y: 1.5)
                .padding(.trailing, 10)
                .padding(.bottom, 3)
        }
    }

    // The notice is bilingual in a single frame. Reserve the final two
    // language intervals so the map and platform still get their turns.
    private func showingDoorNotice(at date: Date) -> Bool {
        journey.imminentArrival(from: state, at: date, within: Int(2 * LCDLanguageRotation.flipSeconds)) != nil
    }

    private func doorNotice(thisSide: Bool) -> some View {
        ZStack {
            Color(hex: "#E3E9F1")
            HStack(spacing: 0) {
                ForEach([false, true], id: \.self) { right in
                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(Color(hex: "#515962"))
                        .overlay(RoundedRectangle(cornerRadius: 2.5).stroke(.white, lineWidth: 1.6))
                        .frame(width: 58, height: 91)
                        .overlay(alignment: .top) {
                            RoundedRectangle(cornerRadius: 2).fill(Color(hex: "#DCE5F0"))
                                .frame(width: 36, height: 37).padding(.top, 9)
                        }
                        .overlay {
                            Capsule().fill(.white).frame(width: 2, height: 9)
                                .offset(x: right ? -24 : 24, y: 5)
                        }
                }
            }
            .shadow(color: .black.opacity(0.45), radius: 1.5)
            .offset(y: -3)
            doorCaption(thisSide ? "こちら側のドアが開きます" : "反対側のドアが開きます",
                        size: 17)
                .offset(y: -23.5)
            doorCaption(thisSide ? "Doors on this side will open." : "Doors on the opposite side will open.",
                        size: 13, isLatin: true)
                .scaleEffect(x: 0.98, y: 1)
                .offset(y: 51.5)
        }
        .frame(maxHeight: .infinity)
    }

    private func doorCaption(_ text: String, size: CGFloat, isLatin: Bool = false) -> some View {
        outlinedText(text, size: size, isLatin: isLatin, doorMessage: true)
            .lineLimit(1).minimumScaleFactor(0.75)
            .compositingGroup().shadow(color: .black.opacity(0.55), radius: 1)
    }

    // MARK: - Header (gray bar)

    private var atOrigin: Bool {
        journey.line.id == "Railway:JR-East.KeihinTohoku" && journey.service.originatesAtStart
            && state.currentStationIndex != nil
            && headlineStation?.id == journey.service.timetable.first?.stationId
    }

    private func header(language: TrainLCDLanguage, now: Date) -> some View {
        let phase = LCDPhase.of(journey: journey, state: state, now: now, nextStop: headlineStation)
        let label = language.headline(phase) {
            switch $0 {
            case .next: return "つぎは"
            case .approaching: return "まもなく"
            case .dwelling: return "ただいま"
            }
        }
        let originalEnglish = !numbered && language.isLatin
        let originalJapanese = !numbered && language == .ja
        let boxWidth: CGFloat = numbered ? 218 : originalEnglish || originalJapanese ? 198 : 202
        return VStack(spacing: 1) {
            let destination = atOrigin ? "" : destinationLabel(language: language)
            if language.isLatin {
                // The original 13-point strip cannot fit both the macron and
                // the tail of the y in Ōmiya at the normal cap height.
                let macron = destination.contains("Ō")
                let descender = destination.contains(where: { "gjpqy".contains($0) })
                let fit: CGFloat = numbered ? (macron && descender ? 0.93 : 1)
                    : macron ? (descender ? 0.8 : 0.9) : descender ? 0.94 : 1
                LCDMapLabel(text: destination, font: LCDFont.latin(size: 14, weight: .bold),
                            tracking: numbered ? 0.25 : 0.45, anchor: .leading)
                    .scaleEffect(x: 1, y: fit)
                    .offset(y: descender ? (macron ? 0.25 : 0) : macron && !numbered ? 1 : 0.5)
                    .padding(.leading, 2)
                    .frame(width: boxWidth, height: numbered ? 15 : 13)
            } else if originalJapanese {
                LCDMapLabel(text: destination, font: LCDFont.gothic(size: 12.5, weight: .semibold), anchor: .leading)
                    .padding(.leading, 3)
                    .frame(width: boxWidth, height: 13)
            } else {
                Text(verbatim: destination)
                    .font(LCDFont.gothic(size: numbered ? 13 : 11, weight: .bold))
                    .foregroundColor(.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: boxWidth, height: 12, alignment: .leading)
            }
            stationBox(language: language, width: boxWidth)
                .overlay(alignment: .bottomTrailing) {
                    if language == .ja && phase != .next {
                        Text(verbatim: atOrigin ? "行" : "です")
                            .font(LCDFont.gothic(size: numbered ? 13 : 14, weight: numbered ? .bold : .semibold))
                            .foregroundStyle(.black)
                            .offset(x: atOrigin ? 17 : numbered ? 29 : 31, y: -2)
                    }
                }
        }
        .offset(x: numbered ? (language == .ja && phase != .next && !atOrigin ? 3 : 11) : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, numbered ? 2.5 : 2)
        .overlay(alignment: .topLeading) {
            outlinedType(language: language)
                .lineLimit(1)
                .frame(width: 68, height: 31, alignment: .topLeading)
                .minimumScaleFactor(0.5)
                .padding(.top, language.isLatin ? 0 : originalJapanese ? 2 : 4)
                .padding(.leading, numbered || originalJapanese ? 5 : 7)
        }
        .overlay(alignment: .bottomLeading) {
            if originalEnglish && phase == .dwelling && !atOrigin {
                // The unnumbered display has two fixed baselines aligned
                // with the left edge of the service title.
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(["Now", "Stopping at"], id: \.self) { caption in
                        LCDMapLabel(text: caption, font: LCDFont.latin(size: 14.5, weight: .bold), anchor: .leading)
                            .frame(width: 73, height: 13.5)
                    }
                }
                .padding(.leading, 5)
                .padding(.bottom, 2.5)
            } else {
                Text(verbatim: atOrigin ? (language.isLatin ? "for" : "") : language.isLatin && phase == .dwelling ? "Now\nStopping at" : label)
                    .font(language.isLatin ? LCDFont.latin(size: numbered ? 16.5 : 14.5, weight: .bold)
                          : LCDFont.gothic(size: originalJapanese ? 14.5 : 13, weight: originalJapanese ? .semibold : .bold))
                    .lineLimit(2).minimumScaleFactor(0.5)
                    .foregroundStyle(.black)
                    .frame(width: originalEnglish ? 72 : 66, height: originalEnglish ? 27 : 25, alignment: .bottomTrailing)
                    .padding(.leading, originalEnglish ? (atOrigin ? 6 : 4) : originalJapanese ? 11 : numbered && language.isLatin ? 8 : 6)
                    .padding(.bottom, originalEnglish ? 2 : numbered && language.isLatin ? 7 : 5)
            }
        }
        .overlay(alignment: .topTrailing) {
            carColumn(language: language, now: now)
                .padding(.top, 4)
                .padding(.trailing, numbered || originalEnglish || originalJapanese ? 5 : 7)
        }
        .background(
            LinearGradient(
                stops: [
                    .init(color: Color(hex: "#FCFCFD"), location: 0.0),
                    .init(color: Self.barGray, location: 0.55),
                    .init(color: Color(hex: "#F4F5F7"), location: 1.0),
                ],
                startPoint: .top, endPoint: .bottom
            )
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(hex: "#7A7E85"))
                .frame(height: 0.8)
        }
    }

    /// Train type in line color with white outline, wrapped every 2 kanji in CJK.
    @ViewBuilder
    private func outlinedType(language: TrainLCDLanguage) -> some View {
        if language.isLatin && !numbered && (typeNameEn == "Local" || typeNameEn == "Rapid") {
            outlinedText(typeNameEn, size: 22, isLatin: true)
                .scaleEffect(x: typeNameEn == "Rapid" ? 1.12 : 1.2, y: 1.12, anchor: .leading)
        } else if language.isLatin {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(typeNameEn.split(separator: " ").map(String.init).enumerated()), id: \.offset) { _, word in
                    outlinedText(word, size: min(numbered ? 24 : 22, 27 / CGFloat(max(1, typeNameEn.split(separator: " ").count))), isLatin: true)
                }
            }
        } else {
            let localized = language.typeName(journey.displayTrainType(at: state))
            let chars = Array(localized)
            let lines = stride(from: 0, to: chars.count, by: 2).map {
                String(chars[$0..<min($0 + 2, chars.count)])
            }
            let height: CGFloat = numbered || language == .ja ? 40 : 37
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    outlinedText(line, size: min(20, height / CGFloat(max(1, lines.count))), isLatin: false)
                }
            }
        }
    }

    private func outlinedText(_ text: String, size: CGFloat, isLatin: Bool = false, doorMessage: Bool = false) -> some View {
        let font = isLatin ? Font.system(size: size, weight: .heavy) : LCDFont.gothic(size: size, weight: .heavy)
        let rapid = journey.displayTrainType(at: state) == .rapid && journey.line.id == "Railway:JR-East.KeihinTohoku"
        let typeColor = rapid ? Color(hex: "#E34B49") : lineColor
        // SwiftUI has no glyph stroke; stack offset white copies behind.
        return ZStack {
            ForEach(0..<8, id: \.self) { i in
                let angle = CGFloat(i) * .pi / 4
                Text(text)
                    .font(font)
                    .foregroundColor(.white)
                    .offset(x: cos(angle) * 1.1, y: sin(angle) * 1.1)
            }
            Text(text)
                .font(font)
                .foregroundColor(doorMessage ? Color(hex: "#C81B1E") : typeColor)
        }
        .frame(height: size * (doorMessage ? 1.3 : 0.94))
        .italic(isLatin && !doorMessage)
    }

    private static let boxHeight: CGFloat = 44

    private func stationBox(language: TrainLCDLanguage, width: CGFloat) -> some View {
        HStack(spacing: 0) {
            if let station = headlineStation {
                let name = atOrigin ? destination(language) : station.keihinDisplayName(language)
                let spaced = language == .ja && name.count == 2
                let target = atOrigin ? (journey.service.throughDestination == nil ? journey.destinationStation : nil) : station
                let badge = numbered ? target?.keihinNumber : nil
                if let badge {
                    KeihinNumberBadge(number: badge)
                        .padding(.leading, 3.5)
                }
                if badge == "09", language == .en || language == .ja {
                    VStack(spacing: 0) {
                        LCDMapLabel(text: name,
                                    font: language == .en ? LCDFont.latin(size: 32, weight: .medium) : LCDFont.gothic(size: 23, weight: .bold),
                                    color: Self.stationGreen, tracking: language == .en ? -1.4 : 0)
                            .frame(height: 26)
                        LCDMapLabel(text: language == .en ? "( Motomachi・China Town )" : "（元町・中華街）",
                                    font: language == .en ? LCDFont.latin(size: 15, weight: .bold) : LCDFont.gothic(size: 12, weight: .bold),
                                    color: Self.stationGreen)
                            .frame(height: 14)
                    }
                    .padding(.horizontal, language == .en ? 4 : 6)
                    .offset(y: -1)
                } else {
                    let modern = badge != nil && language.isLatin
                    // Leave room for both the macron and the descender in Ōmiya.
                    let descends = language.isLatin && name.contains(where: { "gjpqy".contains($0) })
                    let originalEnglish = !numbered && language.isLatin
                    // The old panel sets capitals low in the box. Leave room
                    // below the baseline for names such as Higashi-Kanagawa.
                    let baseline: CGFloat = if originalEnglish {
                        descends ? 0 : name.first == "Ō" ? 1 : 2.5
                    } else if descends {
                        name.first == "Ō" || !modern ? -2 : name.count > 11 ? 0 : -2.5
                    } else {
                        modern || (language.isLatin && name.first == "Ō") ? 1 : language.isLatin ? -1 : 0
                    }
                    // JK13 leaves a narrow gap beside the badge and a wider
                    // margin after the compressed station name.
                    let longNumberedName = modern && name.count > 11
                    let inset: CGFloat = originalEnglish && name.count > 11 ? 4 : 5
                    let modernSize: CGFloat = name.count > 11 ? 33 : descends ? 35.5 : 38
                    let latinFont = modern
                        ? LCDFont.latin(size: modernSize, weight: .medium)
                        : LCDFont.latin(size: descends ? 35 : originalEnglish && !name.contains("Ō") ? 39 : 38, weight: .heavy)
                    // On the original panel, two kanji with a full-width space
                    // occupy the same three cells as 桜木町.
                    let originalJapanese = !numbered && language == .ja
                    LCDMapLabel(text: spaced ? name.map(String.init).joined(separator: "　") : name,
                                font: language.isLatin ? latinFont
                                    : LCDFont.gothic(size: originalJapanese ? 38.5 : badge == nil ? 35 : 32, weight: .bold),
                                color: Self.stationGreen, tracking: modern ? -1.2 : 0)
                        .scaleEffect(x: modern && name.count <= 8 ? 0.87 : 1, y: 1)
                        .offset(y: baseline)
                        .padding(.leading, longNumberedName ? 1.75 : inset)
                        .padding(.trailing, longNumberedName ? 7.5 : inset)
                }
            }
        }
        .frame(width: width, height: Self.boxHeight)
        .background(Color.white)
        .overlay(
            Rectangle().strokeBorder(
                LinearGradient(
                    colors: [Color(hex: "#D8DADD"), Color(hex: "#6E7176")],
                    startPoint: .top, endPoint: .bottom
                ),
                lineWidth: 1.5
            )
        )
    }

    private func carColumn(language: TrainLCDLanguage, now: Date) -> some View {
        let originalEnglish = !numbered && language.isLatin
        let originalJapanese = !numbered && language == .ja
        return VStack(alignment: .trailing, spacing: 1) {
            HStack(alignment: language.isLatin ? .top : .center, spacing: numbered || originalEnglish ? 2 : 4) {
                if language != .ja {
                    Text(verbatim: language.carLabel)
                        .font(language.isLatin ? LCDFont.latin(size: 8, weight: .bold)
                              : LCDFont.gothic(size: numbered ? 7 : 8, weight: numbered ? .bold : .regular))
                        .padding(.top, language.isLatin ? 1 : 0)
                }
                Text(verbatim: "\(lcdCar.number)")
                    .font(LCDFont.latin(size: numbered ? 18 : originalEnglish || originalJapanese ? 17 : 15, weight: .bold))
                    .frame(width: numbered ? 23 : originalEnglish || originalJapanese ? 22 : 21, height: numbered ? 23 : 20)
                    .background(.white, in: RoundedRectangle(cornerRadius: 2))
            }
            if language == .ja {
                Text(verbatim: language.carLabel)
                    .font(LCDFont.label(language, size: 6, weight: .bold))
            }
            Spacer(minLength: 0)
            // The original Japanese departure hides the clock. The English
            // Tamachi and Tsurumi departures retain Time below the car.
            if !atOrigin || numbered || originalEnglish {
                VStack(alignment: language.isLatin ? .center : .trailing, spacing: 1) {
                    Text(verbatim: language.clockLabel)
                        .font(language.isLatin ? LCDFont.latin(size: numbered ? 7 : 6.5, weight: numbered ? .bold : .regular) : LCDFont.gothic(size: originalJapanese ? 7 : 8))
                    Text(verbatim: LCDClock.formatter.string(from: now))
                        .font(LCDFont.latin(size: numbered ? 13 : 12))
                        .padding(.horizontal, 2)
                        .background(.white, in: RoundedRectangle(cornerRadius: 2))
                }
            }
        }
        .font(LCDFont.gothic(size: 8))
        .foregroundStyle(.black)
        .padding(.bottom, numbered ? 1 : originalEnglish || originalJapanese ? 2 : 4)
    }

    private func destination(_ language: TrainLCDLanguage) -> String {
        if journey.service.throughDestination == nil, let station = journey.destinationStation {
            return station.keihinDisplayName(language)
        }
        return language.destinationName(journey)
    }

    /// Service destination shown above the station box.
    private func destinationLabel(language: TrainLCDLanguage) -> String {
        let name = destination(language)
        if journey.lcdNextChange(state) != nil {
            return language.changeLabel(name)
        }
        switch language {
        case .ja: return "\(name)　行"
        case .en: return "for \(name)"
        case .zh: return "开往\(name)"
        case .ko: return "\(name)행"
        }
    }

    private var headlineStation: Station? {
        journey.scheduledCall(from: state.currentStationIndex ?? state.segmentTo)
    }

    private var typeNameEn: String { journey.displayTrainType(at: state).displayNameEn }

}

private struct KeihinNumberBadge: View {
    let number: String
    // JR East station numbering, including the later Takanawa Gateway addition.
    private static let hubs = [
        "01": "OFN", "12": "YHM", "16": "KWS", "20": "SGW", "21": "TGW",
        "23": "HMC", "24": "SMB", "26": "TYO", "27": "KND", "28": "AKB",
        "30": "UEN", "32": "NPR", "38": "ABN", "43": "URW", "47": "OMY"
    ]

    var body: some View {
        let hub = Self.hubs[number]
        VStack(spacing: 0) {
            if let hub {
                Text(verbatim: hub).font(LCDFont.badge(size: 8, weight: .bold))
                    .foregroundStyle(.white).frame(height: 9)
            }
            VStack(spacing: 0) {
                Text(verbatim: "JK").font(LCDFont.badge(size: 8, weight: .bold)).frame(height: 8)
                Text(verbatim: number).font(LCDFont.badge(size: 12, weight: .bold)).frame(height: 11)
            }
            .foregroundStyle(Color(hex: "#323438"))
            .frame(width: 26, height: 26)
            .background(.white, in: RoundedRectangle(cornerRadius: 2))
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Color(hex: "#00B2E5"), lineWidth: 2.4))
        }
        .padding(.bottom, hub == nil ? 0 : 2)
        .frame(width: 30)
        .background(hub == nil ? Color.clear : Color(hex: "#363941"), in: RoundedRectangle(cornerRadius: 4))
        .offset(y: hub == nil ? 3.5 : 0)
    }
}

extension Station {
    var keihinNumber: String? {
        guard id.hasPrefix("Station:JR-East.KeihinTohoku."), stationCode.hasPrefix("JK"),
              stationCode.count == 4, stationCode.suffix(2).allSatisfy(\.isNumber) else { return nil }
        return String(stationCode.suffix(2))
    }

    func keihinDisplayName(_ language: TrainLCDLanguage) -> String {
        let label = language.name(self)
        guard language == .en, id.hasPrefix("Station:JR-East.KeihinTohoku.") else { return label }
        switch label {
        case "Ofuna": return "Ōfuna"
        case "Hongodai": return "Hongōdai"
        case "Konandai": return "Kōnandai"
        case "Yokodai": return "Yōkōdai"
        case "Ishikawacho": return "Ishikawachō"
        case "Sakuragicho": return "Sakuragichō"
        case "Omori": return "Ōmori"
        case "Oimachi": return "Ōimachi"
        case "Hamamatsucho": return "Hamamatsuchō"
        case "Yurakucho": return "Yūrakuchō"
        case "Tokyo": return "Tōkyō"
        case "Oji": return "Ōji"
        case "Higashi-Jujo": return "Higashi-Jūjō"
        case "Omiya": return "Ōmiya"
        default: return label
        }
    }
}

/// The pre-numbering E233 transfer key uses color chips for JR services,
/// subway roundels in Tokyo, and train pictograms for other operators.
struct KeihinConnections: View {
    let lines: [TrainLine]
    let language: TrainLCDLanguage
    let station: Station
    var numbered = false

    var departingOmiya = false

    private enum Symbol {
        case line(TrainLine)
        case shinkansen(LCDTransferSign.Shinkansen)
        case uenoTokyo
    }

    private struct Entry {
        let symbol: Symbol
        let rows: [String]
    }

    private var entries: [Entry] {
        // E233-1000, car 10, 22:07 for Ōfuna (MaedaAkihiko, March 2022).
        // These are the route map captions only. The full transfer guide
        // and journey planner retain the complete set of connections.
        let omiya = numbered && station.keihinNumber == "47"
        let urawa = departingOmiya && station.keihinNumber == "43"
        if departingOmiya && station.keihinNumber == "46" { return [] }
        let order = omiya || urawa
            ? ["JR-East.Utsunomiya", "JR-East.Takasaki", "JR-East.SaikyoKawagoe",
               "JR-East.KawagoeOmiya", "JR-East.ShonanShinjuku", "Tobu.TobuUrbanPark", "SaitamaTransit.NewShuttle"]
            : ["JR-East.Tokaido", "JR-East.ShonanShinjuku", "JR-East.YokosukaSobu",
                     "Keikyu.Main", "Tokyu.Toyoko", "Sotetsu.Main", "Minatomirai.Minatomirai",
                     "YokohamaMunicipal.Blue", "Tokyu.TokyuTamagawa", "Tokyu.Ikegami"]
        func rank(_ line: TrainLine) -> Int {
            order.firstIndex(where: { line.id == "Railway:" + $0 }) ?? order.count
        }
        let yokohama = station.id == "Station:JR-East.KeihinTohoku.Yokohama"
        let tokyo = station.id == "Station:JR-East.KeihinTohoku.Tokyo"
        let sorted = lines.sorted { rank($0) < rank($1) }
        var result: [Entry] = []
        var showedUenoTokyo = false
        for sign in LCDTransferSign.connections(at: station.id, lines: sorted) {
            let line: TrainLine
            switch sign {
            case .shinkansen(let group):
                // Keep the badge on the first row and right-align the continuation,
                // as on the English Yokohama Subway sign.
                let rows: [String]
                switch (language, group) {
                case (.ja, .east) where omiya: rows = ["東北・山形・秋田・", "北海道・上越・", "北陸新幹線"]
                case (.en, .east) where omiya: rows = ["Tōhoku, Yamagata,", "Akita, Hokkaidō,", "Jōetsu & Hokuriku", "Shinkansen"]
                case (.en, .east): rows = ["Tohoku, Joetsu &", "Hokuriku Shinkansen"]
                case (.en, .tokaido): rows = ["Tokaido & Sanyo", "Shinkansen"]
                default: rows = [group.name(language)]
                }
                result.append(Entry(symbol: .shinkansen(group), rows: rows))
                continue
            case .line(let value):
                line = value
            }
            if departingOmiya && omiya && line.id == "Railway:JR-East.ShonanShinjuku" { continue }
            if urawa && line.id == "Railway:JR-East.Takasaki" { continue }
            // Tokyo platforms 7–8 share the northbound Ueno–Tokyo sign.
            if tokyo && (language == .ja || language == .en) {
                switch line.id {
                case "Railway:JR-East.Takasaki", "Railway:JR-East.Utsunomiya", "Railway:JR-East.JobanRapid":
                    if !showedUenoTokyo {
                        result.append(Entry(symbol: .uenoTokyo, rows: [language == .ja ? "上野東京ライン" : "Ueno-Tōkyō Line"]))
                        showedUenoTokyo = true
                    }
                    continue
                case "Railway:JR-East.ChuoLtdExp" where lines.contains(where: { $0.id == "Railway:JR-East.ChuoRapid" }):
                    continue
                case "Railway:JR-East.ChuoRapid":
                    result.append(Entry(symbol: .line(line), rows: [language == .ja ? "中央線" : "Chūō Line"]))
                    continue
                case "Railway:JR-East.YokosukaSobu":
                    result.append(Entry(symbol: .line(line), rows: [language == .ja ? "横須賀・総武快速線" : "Yokosuka & Sōbu Rapid"]))
                    continue
                default: break
                }
            }
            let name = language.lineName(line)
            let rows: [String]
            switch (language, line.id) {
            case (.ja, "Railway:JR-East.Utsunomiya") where urawa: rows = ["宇都宮線", "（東北線）"]
            case (.ja, "Railway:JR-East.Utsunomiya") where omiya: rows = ["宇都宮線（東北線）"]
            case (.ja, "Railway:JR-East.KawagoeOmiya") where omiya: rows = ["川越線"]
            case (.en, "Railway:JR-East.KawagoeOmiya") where omiya: rows = ["Kawagoe Line"]
            case (.en, "Railway:TokyoMonorail.HanedaAirport"): rows = ["Tokyo", "Monorail", "Haneda Airport", "Line"]
            case (.ja, "Railway:YokohamaMunicipal.Blue"): rows = ["横浜市営地下鉄", "(ブルーライン)"]
            case (.en, "Railway:YokohamaMunicipal.Blue"): rows = ["Yokohama Subway", "Blue Line"]
            case (.ja, "Railway:JR-East.YokosukaSobu"): rows = ["横須賀線"]
            case (.en, "Railway:JR-East.YokosukaSobu"): rows = ["Yokosuka Line"]
            case (.en, "Railway:JR-East.ShonanShinjuku"): rows = ["Shōnan-", "Shinjuku Line"]
            case (.en, "Railway:JR-East.Tokaido"): rows = ["Tōkaidō Line"]
            case (.en, "Railway:Tokyu.Toyoko"): rows = ["Tōkyū Tōyoko Line"]
            case (.en, "Railway:Tokyu.TokyuTamagawa"): rows = ["Tōkyū", "Tamagawa", "Line"]
            case (.en, "Railway:Tokyu.Ikegami"): rows = ["Tōkyū", "Ikegami Line"]
            case (.ja, "Railway:Keikyu.Main"): rows = ["京急線"]
            case (.ja, "Railway:Sotetsu.Main"): rows = ["相鉄線"]
            case (.en, "Railway:Keikyu.Main"): rows = ["Keikyū Line"]
            case (.en, "Railway:Sotetsu.Main"): rows = ["Sōtetsu Line"]
            default: rows = language.isLatin && lines.count < 4 ? name.lcdRows(after: 11) : [name]
            }
            result.append(Entry(symbol: .line(line), rows: rows))
            // The two passenger-facing routes share the Tokaido tracks here.
            if yokohama && line.id == "Railway:JR-East.Tokaido" && (language == .ja || language == .en) {
                result.append(Entry(symbol: .uenoTokyo, rows: [language == .ja ? "上野東京ライン" : "Ueno-Tōkyō Line"]))
            }
        }
        return result
    }

    var body: some View {
        let items = entries
        let rows = items.reduce(0) { $0 + $1.rows.count }
        // The two-line subway sign uses the small Yokohama lettering even
        // when it is the only connection at Sakuragichō.
        let subway = (language == .ja || (language == .en && !numbered))
            && lines.contains { $0.id == "Railway:YokohamaMunicipal.Blue" }
        // At Kamata the numbered signs are 17 pixels high on a 22-pixel
        // baseline at 1080 wide. The older panel spaces its larger signs out.
        let japanese = language == .ja
        // The original English panel has no footer. Its eleven Yokohama
        // rows extend almost to the bottom of the display.
        let originalEnglish = !numbered && language == .en
        let available: CGFloat = originalEnglish ? 52 : 50
        let step = min(subway ? 5.4 : numbered && japanese ? 7.3 : 7.6,
                       available / CGFloat(max(1, rows)))
        let size = numbered && japanese ? min(5.8, step * 0.95) : step * 0.91
        let gap: CGFloat = (japanese || originalEnglish) && !numbered && rows <= 5 ? 1.6 : 0
        VStack(alignment: .leading, spacing: gap) {
            ForEach(items.indices, id: \.self) { i in
                let item = items[i]
                HStack(alignment: .top, spacing: 0.7) {
                    switch item.symbol {
                    case .line(let line):
                        symbol(line, size: size)
                    case .shinkansen(let group):
                        group.icon(size: size)
                    case .uenoTokyo:
                        if numbered {
                            // At Yokohama the through service carries both line codes.
                            HStack(spacing: 0.4) {
                                if station.keihinNumber == "12" {
                                    codeBadge("JT", color: Color(hex: "#F68B1E"), size: size)
                                }
                                codeBadge("JU", color: Color(hex: "#F68B1E"), size: size)
                            }
                        } else {
                            VStack(spacing: 0) {
                                Color(hex: "#ED7D16")
                                Color(hex: "#17255E")
                            }
                            .frame(width: size, height: size)
                        }
                    }
                    VStack(spacing: 0) {
                        ForEach(item.rows.indices, id: \.self) { j in
                            // Shōnan- / Shinjuku Line shares a left edge. In
                            // Tōkyū / Tamagawa / Line only the last row moves right.
                            let trailing = j > 0 && !(numbered && japanese && station.keihinNumber == "47") && (!originalEnglish ||
                                (j == item.rows.count - 1 && !item.rows[j - 1].hasSuffix("-")))
                            LCDMapLabel(text: item.rows[j], font: language.isLatin
                                        ? LCDFont.latin(size: size, weight: .regular)
                                        : LCDFont.gothic(size: size, weight: .bold),
                                        anchor: trailing ? .trailing : .leading)
                                .frame(height: step)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 1)
        .frame(height: available, alignment: .top)
    }

    private func codeBadge(_ code: String, color: Color, size: CGFloat) -> some View {
        LCDMapLabel(text: code, font: LCDFont.badge(size: size * 0.63, weight: .bold))
            .padding(.horizontal, size * 0.14)
            .frame(width: size, height: size)
            .background(.white)
            .overlay(Rectangle().strokeBorder(color, lineWidth: size * 0.1))
    }

    @ViewBuilder
    private func symbol(_ line: TrainLine, size: CGFloat) -> some View {
        if let mark = LCDOperatorMark(line: line, size: size) {
            mark
        } else if numbered, line.id == "Railway:JR-East.KawagoeOmiya" {
            Color(hex: "#00B2BD").frame(width: size, height: size)
        } else if numbered, line.isJR || line.id == "Railway:TWR.Rinkai" || line.id.hasPrefix("Railway:TokyoMonorail."),
           line.hasLCDLineSymbol {
            codeBadge(line.lineSymbol, color: line.color, size: size)
        } else if line.id == "Railway:JR-East.ShonanShinjuku" {
            VStack(spacing: 0) {
                Color(hex: "#E98B32")
                Color(hex: "#2666A7")
            }
            .frame(width: size, height: size)
        } else if line.id.hasPrefix("Railway:JR-East.") {
            Rectangle().fill(line.color).frame(width: size, height: size)
        } else if line.id.hasPrefix("Railway:TokyoMetro.") || line.id.hasPrefix("Railway:Toei.") {
            LineSymbolBadge(symbol: line.lineSymbol, color: line.color, dimension: size,
                            styleOverride: line.badgeStyleId, lineId: line.id)
        } else {
            KeihinTransferTrain(size: size)
        }
    }
}

/// E233 private railway tile shared by the route strip and platform guide.
struct KeihinTransferTrain: View {
    let size: CGFloat

    var body: some View {
        Canvas { context, bounds in
            context.scaleBy(x: bounds.width / 20, y: bounds.height / 20)
            context.fill(Path(CGRect(x: 0, y: 0, width: 20, height: 20)), with: .color(.black))
            // At 14–17 pixels the black gaps on either side of the cab
            // and between the rails need to survive downsampling.
            let cab = CGRect(x: 4.5, y: 1, width: 11, height: 14.5)
            context.fill(Path(roundedRect: cab, cornerRadius: 2.5), with: .color(.white))
            var rails = Path()
            for x: CGFloat in [7, 13] {
                rails.move(to: CGPoint(x: x, y: 14))
                rails.addLine(to: CGPoint(x: x < 10 ? 4 : 16, y: 20))
            }
            context.stroke(rails, with: .color(.white), lineWidth: 2.1)
            let window = CGRect(x: 6, y: 4.5, width: 8, height: 4)
            context.fill(Path(roundedRect: window, cornerRadius: 0.8), with: .color(.black))
            for x: CGFloat in [6, 12] {
                context.fill(Path(ellipseIn: CGRect(x: x, y: 11.5, width: 2, height: 2)), with: .color(.black))
            }
        }
        .frame(width: size, height: size)
    }
}
