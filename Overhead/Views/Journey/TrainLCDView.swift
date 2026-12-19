import SwiftUI
import Backbone

// MARK: - Train LCD View

struct TrainLCDView: View {
    @Environment(\.lcdItinerary) private var itinerary
    @Environment(\.lcdCar) private var lcdCar
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    private static let designWidth: CGFloat = 360
    private static let designHeight: CGFloat = designWidth * 9 / 16
    private static let headerHeight: CGFloat = designHeight * 0.33
    private static let maxUpcomingStops = 7
    private static let expressRed = Color(hex: "#E60012")
    private static let destinationKerning: CGFloat = 3
    /// Nudges the destination name up off the ゆき baseline.
    private static let destinationLift: CGFloat = -3
    private static let lcdRed = Color(hex: "#D7000F")
    private static let movingMarkerWidth: CGFloat = 19
    private static let passedOpacity: CGFloat = 0.75
    private static let passedBandGray = Color(hex: "#747884")
    /// Header HStack spacing plus the car column's slack left of its white box.
    private static let nameOverhang: CGFloat = 7 + (56 - 18) - 4

    private var change: Station? { journey.lcdNextChange(state) }

    private func displayDestination(_ language: TrainLCDLanguage) -> String {
        change.map(language.name) ?? language.destinationName(journey)
    }

    // The JL tile is grey in the catalog. The train uses a teal service
    // plate even on a through journey whose first leg belongs to another line.
    private var serviceTint: Color {
        guard !journey.line.isCustom, journey.line.id.split(separator: "+").contains("Railway:JR-East.JobanLocal")
        else { return lineColor }
        return Color(hex: "#008C87")
    }

    private var atOrigin: Bool {
        journey.service.originatesAtStart && state.status != .arrived &&
            (state.status == .notStarted || state.currentStationIndex != nil) &&
            headlineStation?.id == journey.service.timetable.first?.stationId
    }

    var body: some View {
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let scale = geo.size.width / Self.designWidth
                let language = context.language
                let phase = LCDPhase.of(journey: journey, state: state, now: context.date, nextStop: headlineStation)
                let markerLit = phase == .dwelling || context.isLit(period: 0.5)
                VStack(spacing: 0) {
                    header(now: context.date, language: language, phase: phase)
                        .frame(height: Self.headerHeight)
                    let lines = journey.lcdTransfers(at: headlineStation)
                    let formation = phase == .approaching || (phase == .dwelling && !atOrigin)
                        ? LCDFormation(joban: journey, state: state, orientation: orientation) : nil
                    let page = context.informationPage(overview: (itinerary?.journey ?? journey).jobanRoute(itinerary?.state ?? state).stations.count > 7,
                                                       transfers: !lines.isEmpty || formation != nil)
                    if page == .transfers {
                        LCDTransferGuide(station: headlineStation, lines: lines, language: language, car: lcdCar.number,
                                         formation: formation, joban: true)
                    } else if page == .overview {
                        if itinerary == nil, let map = JobanCorridorMap(journey: journey, state: state, orientation: orientation,
                                                      now: context.date, markerLit: markerLit) {
                            map
                        } else {
                            LCDRouteBoard(layout: .joban, journey: itinerary?.journey ?? journey, state: itinerary?.state ?? state, lineColor: lineColor,
                                          orientation: orientation, language: language, now: context.date, markerLit: markerLit)
                        }
                    } else if atOrigin {
                        departureCard(language: language.isLatin ? .ja : language)
                    } else {
                        progression(now: context.date, language: language, markerLit: markerLit)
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

    private func departureCard(language: TrainLCDLanguage) -> some View {
        let line = journey.line
        let onward = journey.lcdOnwardLine(state)
        let origin = line.id.split(separator: "+").first.flatMap {
            StaticTrainData.line(withId: String($0), on: journey.serviceDay.midday)?.trainLine
        }
        let shown = onward ?? origin ?? line
        let type = journey.displayTrainType(at: state)
        let message: String
        switch language {
        case .ja: message = "発車までしばらくお待ちください"
        case .en: message = "Please wait for departure."
        case .zh: message = "请稍候，列车即将发车"
        case .ko: message = "출발할 때까지 잠시 기다려 주십시오"
        }
        return VStack(spacing: 4) {
            Text(verbatim: message)
                .font(LCDFont.gothic(size: 13))
                .frame(maxWidth: .infinity)
                .frame(height: 22)
                .background(Color(hex: "#E2EAF3"))
            HStack {
                if language == .ja && onward != nil { Text(verbatim: "この電車は") }
                if shown.hasLCDLineSymbol {
                    LineSymbolBadge(symbol: shown.lineSymbol, color: shown.color, dimension: 19,
                                    styleOverride: shown.badgeStyleId, lineId: shown.id)
                }
                Text(language.lineName(shown))
                if onward != nil && language == .ja { Text(verbatim: "直通") }
                Spacer(minLength: 0)
            }
            .font(LCDFont.gothic(size: 17, weight: .medium))
            .padding(.horizontal, 14)
            .offset(y: 2)
            HStack(spacing: 8) {
                // On the Abiko and Toride cards the four kanji nearly
                // fill the tile. The English type uses a wide, low face.
                VStack(spacing: 1) {
                    LCDMapLabel(text: typeName, font: LCDFont.gothic(size: 29, weight: .bold), color: .white)
                        .frame(width: 120, height: 32)
                    LCDMapLabel(text: type.displayNameEn, font: LCDFont.latin(size: 17, weight: .bold), color: .white)
                        .frame(width: 94, height: 19)
                        .scaleEffect(x: 1.2, y: 1)
                }
                .foregroundStyle(.white)
                .frame(width: 129, height: 62)
                .background(Color(hex: "#152032"))
                VStack(spacing: 1) {
                    if language == .ja {
                        HStack(alignment: .bottom, spacing: 3) {
                            LCDMapLabel(text: displayDestination(language),
                                        font: LCDFont.gothic(size: 39, weight: .bold), color: Color(hex: "#152032"))
                                .frame(height: 43)
                            Text(verbatim: change == nil ? "行" : "まで")
                                .font(LCDFont.gothic(size: 23, weight: .bold))
                                .padding(.bottom, 3)
                        }
                    } else {
                        Text(language.destinationLabel(displayDestination(language)))
                            .font(LCDFont.label(language, size: 40, weight: .bold))
                    }
                    if language.isLatin {
                        Text(verbatim: displayDestination(.ja))
                            .font(LCDFont.latin(size: 16, weight: .bold))
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(verbatim: change == nil ? "for" : "to")
                                .font(LCDFont.latin(size: 11))
                                .fixedSize()
                            // On the Abiko departure card the destination is
                            // broader and lighter than the bold service type.
                            Text(verbatim: displayDestination(.en))
                                .font(LCDFont.latin(size: 16))
                                .tracking(1.25)
                        }
                        .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 8)
            .frame(maxHeight: .infinity)
            .offset(y: -1.5)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.19)
        .foregroundStyle(Color(hex: "#152032"))
        .background(.white)
    }

    // MARK: - Header (black area)

    private func header(now: Date, language: TrainLCDLanguage, phase: LCDPhase) -> some View {
        HStack(alignment: .top, spacing: 7) {
            destinationPlate(language: language)

            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 3) {
                    Text(headlineLabel(language: language, phase: phase))
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .font(language.isLatin ? LCDFont.latin(size: 12, weight: .bold)
                                      : LCDFont.gothic(size: 12, weight: .bold))
                        .offset(x: language.isLatin ? -2 : 0, y: language.isLatin ? -2 : 0)
                    Spacer()
                    Text(verbatim: language.clockLabel)
                        .font(language.isLatin ? LCDFont.latin(size: 10, weight: .medium)
                                      : LCDFont.gothic(size: 8, weight: .medium))
                        .opacity(0.85)
                        .offset(x: 5)
                    Text(verbatim: LCDClock.formatter.string(from: now))
                        .font(LCDFont.latin(size: language.isLatin ? 11 : 12))
                        .foregroundColor(.black)
                        .padding(.horizontal, 1.5)
                        .background(.white, in: RoundedRectangle(cornerRadius: 0.75))
                        .overlay(
                            RoundedRectangle(cornerRadius: 0.75)
                                .strokeBorder(Color.black.opacity(0.2), lineWidth: 0.5)
                        )
                        .offset(x: 5)
                }
                .foregroundColor(.white)

                if let station = headlineStation {
                    HStack(spacing: 6) {
                        if (!atOrigin || language.isLatin) && !station.stationCode.isEmpty {
                            let side: CGFloat = Self.isJobanTile(station) ? 31 : 26
                            let ratio = Self.isJobanTile(station) ? Self.tileRadius : StationNumberBadge.cornerRadiusRatio(
                                code: station.stationCode,
                                color: stationColor(station),
                                styleOverride: journey.line.badgeStyleId
                            )
                            scaledStationBadge(station, dimension: side)
                                .overlay {
                                    // The arch and apple already have their own silhouettes.
                                    if !station.id.hasPrefix("Station:Konan.") {
                                        RoundedRectangle(cornerRadius: side * ratio + 1.5)
                                            .strokeBorder(Color.black, lineWidth: 1.5)
                                            .padding(-1.5)
                                    }
                                }
                        }
                        // Expand short Latin names within the same slot. Reserve
                        // the expansion before fitting longer names like Kita-Kashiwa.
                        let stretch: CGFloat = language.isLatin ? 1.1 : 1
                        let name = language.name(station)
                        let spacing: CGFloat = switch (language, atOrigin, name.count) {
                        case (.en, _, _): 0
                        case (.ja, true, 2): 60
                        case (.ja, true, 3): 34
                        case (_, true, 6...): 0
                        default: Self.nameKerning(name)
                        }
                        let shortDeparture = language == .ja && atOrigin && (2...3).contains(name.count)
                        LCDMapLabel(text: name,
                                    font: language.isLatin ? LCDFont.latin(size: 42, weight: .bold)
                                                           : LCDFont.gothic(size: shortDeparture ? 43 : 38, weight: .semibold),
                                    color: .white, tracking: spacing)
                        // SwiftUI includes the final kern in the measured width.
                        // Center the visible characters for short departure names.
                        .offset(x: atOrigin ? spacing / 2 : 0)
                        .scaleEffect(x: stretch, y: 1)
                        .padding(.horizontal, language.isLatin ? 9 : 0)
                        .frame(maxWidth: .infinity)
                        .frame(height: 47)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Reach under the car column, stopping short of the 号車 box.
                    // Shared by both scripts so the name doesn't shift on flip.
                    .padding(.trailing, -Self.nameOverhang)
                }
            }
            .padding(.top, 2)
            .padding(.bottom, 2)

            carColumn(language: language)
                .padding(.top, 2)
        }
        .padding(.trailing, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#111113"))
    }

    private func destinationPlate(language: TrainLCDLanguage) -> some View {
        let local = language.isLatin && journey.displayTrainType(at: state) == .local
        let destination = displayDestination(language)
        let rows = destination == "Mukogaoka-Yuen" ? ["Mukogaoka-", "yuen"] : destination.lcdRows(after: 9)
        // Both photographed two-line plates end near the same x position.
        // The first line starts beside “for” and the continuation ends
        // against the right inset, even for a short prefix like Yoyogi-.
        let twoLines = language.isLatin && rows.count > 1
        return VStack(spacing: 2) {
            Text(language.typeName(journey.displayTrainType(at: state), english: typeNameEn))
                .font(local ? .system(size: 24, weight: .bold).width(.expanded)
                      : language.isLatin ? LCDFont.latin(size: 24, weight: .bold)
                              : LCDFont.gothic(size: 18, weight: .bold))
                .kerning(language.isLatin ? 0 : typeKerning)
                .padding(.leading, language.isLatin ? 0 : typeKerning)
                .foregroundColor(serviceTint)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                // The expanded system face has no slanted cut. Shear the
                // lettering around its midline and keep the white plate square.
                .scaleEffect(local ? 1.22 : 1)
                .transformEffect(local ? CGAffineTransform(a: 1, b: 0, c: -0.12, d: 1, tx: 1.32, ty: 0) : .identity)
                .frame(maxWidth: language.isLatin ? 88 : .infinity)
                .frame(height: language.isLatin ? 22 : 21)
                .background(.white, in: RoundedRectangle(cornerRadius: 1))
                .overlay(
                    RoundedRectangle(cornerRadius: 1)
                        .strokeBorder(Color.black.opacity(0.18), lineWidth: 0.5)
                )

            if language.isLatin {
                HStack(alignment: .top, spacing: 2) {
                    Text(verbatim: change == nil ? "for" : "to")
                        .font(LCDFont.latin(size: 9, weight: .bold))
                        .fixedSize()
                        .padding(.top, 5)
                    VStack(spacing: 0) {
                        ForEach(rows.indices, id: \.self) { index in
                            LCDMapLabel(text: rows[index], font: LCDFont.latin(size: rows.count == 1 ? 15 : 14, weight: .bold),
                                        color: .white, anchor: index == 0 ? .leading : .trailing)
                                .frame(height: rows.count == 1 ? 18 : 15)
                        }
                    }
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer(minLength: 0)
                LCDMapLabel(text: destination, font: LCDFont.gothic(size: 16, weight: .bold), color: .white,
                            tracking: destination.count > 5 ? 0 : Self.destinationKerning)
                    .frame(height: 18)
                    .shadow(color: .black.opacity(0.85), radius: 1)
                .offset(y: Self.destinationLift)

                Text(verbatim: language.destinationSuffix(japanese: change == nil ? "ゆき" : "まで"))
                    .font(LCDFont.label(language, size: 8, weight: .bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(EdgeInsets(top: language.isLatin ? 2 : 4, leading: 4, bottom: 3, trailing: language.isLatin ? 10 : 12))
        .frame(width: twoLines ? 101 : 99)
        .frame(maxHeight: .infinity)
        .background(PlateShape().fill(plateColor))
    }

    /// 急行 runs are plated in red on the real board, whatever the line color is.
    private var plateColor: Color {
        journey.displayTrainType(at: state) == .express ? Self.expressRed : serviceTint
    }

    @ViewBuilder
    private func carColumn(language: TrainLCDLanguage) -> some View {
        let numberBox = Text(verbatim: "\(lcdCar.number)")
            .font(.system(size: 16, weight: .heavy))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundColor(serviceTint)
            .frame(width: 18, height: 18)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 0.75))
        Group {
            if language.isLatin {
                HStack(alignment: .top, spacing: 3) {
                    Text(verbatim: language.carLabel)
                        .font(LCDFont.latin(size: 9, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .fixedSize()
                    numberBox
                }
            } else {
                VStack(alignment: .trailing, spacing: 2) {
                    numberBox
                    Text(verbatim: language.carLabel)
                        .font(LCDFont.label(language, size: 8, weight: .bold))
                        .foregroundColor(.white)
                }
            }
        }
        .frame(width: 56, alignment: .trailing)
    }

    // MARK: - Progression (white area)

    private func progression(now: Date, language: TrainLCDLanguage, markerLit: Bool) -> some View {
        let (columns, markerSlot) = stops(now: now)
        let colWidth = (Self.designWidth - 46) / CGFloat(max(columns.count, 1))
        let totalWidth = colWidth * CGFloat(columns.count)
        let moving = state.currentStationIndex == nil
        let first = orientation == .right ? columns.first : columns.last
        // At Kita-Kashiwa the moving chevron is about a tenth of a cell
        // toward the small passed dot. Keep the original inset at an open end.
        let bias: CGFloat = first?.isPassed == true ? 4 : 2
        let markerCenter = markerSlot * colWidth + (moving ? (orientation == .right ? -bias : bias) : 0)
        let stoppedWidth: CGFloat = first?.isCurrent == true ? 35 : 27
        let nearest = orientation == .right ? columns.first { !$0.isPassed && !$0.isCurrent }
            : columns.last { !$0.isPassed && !$0.isCurrent }
        let farthest = farthestId(in: columns)
        let end = change?.id ?? journey.serviceCallIDs.last
        let terminates = farthest == end

        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(columns) { col in
                    columnName(col.station)
                        .frame(width: colWidth, height: 59, alignment: .bottom)
                }
            }
            .padding(.bottom, 2)

            ZStack(alignment: .leading) {
                // On short trips the terminus is already visible at departure.
                // Start the band at the marker’s flat back even with wide columns.
                let tailPad: CGFloat = first?.isCurrent == true ? max(0, (colWidth - stoppedWidth) / 2)
                    : terminates ? 0 : max(0, colWidth / 2 - 10)
                ZStack(alignment: .leading) {
                    SegmentedBand(
                        segments: LCDBandSegments.of(columns.map(\.station), on: journey, fallback: lineColor,
                                                     columnWidth: colWidth,
                                                     travelsForward: orientation == .right),
                        fallback: lineColor
                    ) { color in
                        let shape = ArrowBandShape(tipOnTrailing: orientation == .right, square: terminates)
                        shape.fill(color)
                            .frame(height: 20)
                            .padding(orientation == .right ? .leading : .trailing, tailPad)
                    }
                    // The stretch behind the train turns metallic gray, marker to tail edge.
                    if orientation == .right {
                        Rectangle()
                            .fill(Self.passedBandGray)
                            .frame(width: max(0, markerCenter - tailPad), height: 20)
                            .offset(x: tailPad)
                    } else {
                        Rectangle()
                            .fill(Self.passedBandGray)
                            .frame(width: max(0, totalWidth - tailPad - markerCenter), height: 20)
                            .offset(x: markerCenter)
                    }
                }
                .compositingGroup()
                .shadow(color: .black.opacity(0.22), radius: 1, x: 0, y: 1)
                HStack(spacing: 0) {
                    ForEach(columns) { col in
                        Group {
                            if col.isCurrent {
                                Color.clear
                            } else if col.isPassed {
                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 8, height: 8)
                            } else {
                                minuteCircle(col, highlighted: moving && nearest?.id == col.id,
                                             showsUnit: col.id == farthest)
                            }
                        }
                        .frame(width: colWidth)
                    }
                }
                Group {
                    if state.currentStationIndex != nil {
                        currentMarker(width: stoppedWidth)
                            .offset(x: markerCenter - stoppedWidth / 2)
                    } else {
                        movingMarker(lit: markerLit)
                            .offset(x: markerCenter - Self.movingMarkerWidth / 2)
                    }
                }
            }
            .frame(width: totalWidth, height: 23)

            HStack(spacing: 0) {
                ForEach(columns) { col in
                    ZStack {
                        if !col.station.stationCode.isEmpty {
                            scaledStationBadge(col.station, dimension: 11.5)
                        }
                    }
                    .frame(width: colWidth, height: 13)
                }
            }

            HStack(alignment: .top, spacing: 0) {
                ForEach(columns) { col in
                    transferList(col.transfers, language: language.isLatin ? .ja : language)
                        .frame(width: colWidth, alignment: .topLeading)
                        .opacity(col.isPassed ? Self.passedOpacity : 1)
                }
            }
            .padding(.top, 1)
            .frame(maxHeight: .infinity, alignment: .top)
            Text(verbatim: "のりかえ、待合せ時間は含まれません。電車により多少時間が異なります。")
                .font(LCDFont.gothic(size: 6))
                .foregroundColor(.black.opacity(0.55))
                .opacity(columns.contains { $0.minutes != nil } ? 1 : 0)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .frame(height: 8)
        }
        .padding(.horizontal, 10)
        .padding(.top, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
    }

    /// The strip stays Japanese through the English phase, like the real car.
    private func columnName(_ station: Station) -> some View {
        VerticalStationName(name: station.name, fontSize: 15, charBox: 15,
                            availableHeight: 59, color: .black,
                            columnAnchor: .bottom, justifiedSingle: true, gothic: true, splitQualifier: true)
            .offset(y: station.name.count == 1 ? -22 : 0)
    }

    private func minuteCircle(_ col: LCDStop, highlighted: Bool, showsUnit: Bool) -> some View {
        ZStack {
            Circle()
                .fill(highlighted ? Color(hex: "#FFCA39") : Color.white)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: 0.5))
                .frame(width: 18, height: 18)
            if let minutes = col.minutes {
                Text(verbatim: "\(minutes)")
                    .font(LCDFont.latin(size: 11, weight: .bold).monospacedDigit())
                    .foregroundColor(.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 15)
                if showsUnit {
                    // On the last approach the arrow occupies the usual unit
                    // position. Use the space at the square end of the strip.
                    let unitOnLeft = (orientation == .right) != highlighted
                    Text(verbatim: "(分)")
                        .font(LCDFont.gothic(size: 5.2, weight: .bold))
                        .foregroundColor(.white)
                        .offset(x: unitOnLeft ? -14 : 14, y: 4.5)
                }
            }
        }
    }

    private func currentMarker(width: CGFloat) -> some View {
        let flipped = orientation == .right
        return ZStack {
            ArrowBandShape(tipOnTrailing: flipped)
                .fill(Self.lcdRed)
                .overlay(ArrowBandShape(tipOnTrailing: flipped).stroke(Color.white, lineWidth: 1.5))
                .frame(width: width, height: 21)
            Circle()
                .fill(Color.white)
                .frame(width: 8, height: 8)
                .offset(x: flipped ? -2.5 : 2.5)
        }
    }

    /// The in-transit marker: a blinking chevron pointing the direction of travel.
    private func movingMarker(lit: Bool) -> some View {
        let flipped = orientation == .right
        return LCDPositionArrow(left: !flipped, moving: true, depth: 0.25)
            .fill(lit ? Self.lcdRed : Color(hex: "#851019"))
            .overlay(LCDPositionArrow(left: !flipped, moving: true, depth: 0.25).stroke(Color.white, lineWidth: 1.5))
            .frame(width: Self.movingMarkerWidth, height: 23)
    }

    private func transferList(_ lines: [TrainLine], language: TrainLCDLanguage) -> some View {
        // At Kashiwa the Urban Park caption has a short continuation
        // beneath the name, rather than breaking at the script change.
        LCDConnectionStack(lines: lines, language: language, height: 25, fontSize: 5.5, joban: true,
                           lineBreaks: ["Railway:Tobu.TobuUrbanPark": "東武アーバンパーク"])
    }

    private struct LCDStop: Identifiable {
        let id: String
        let station: Station
        let minutes: Int?    // nil for the current column (red marker) and passed stops
        let isCurrent: Bool
        let isPassed: Bool
        let transfers: [TrainLine]
    }

    private func stops(now: Date) -> ([LCDStop], CGFloat) {
        let journey = itinerary?.journey ?? self.journey
        let state = itinerary?.state ?? self.state
        let (stations, focus) = journey.jobanRoute(state)
        guard stations.indices.contains(focus) else { return ([], 0) }
        let served = Set(journey.serviceCallIDs)
        let entries = journey.lcdStationTimes
        let dwelling = state.currentStationIndex != nil
        let nowSec = journey.railSeconds(at: now)
        let delaySec = state.delayMinutes * 60

        let upcoming = stations.dropFirst(focus + (dwelling ? 1 : 0))
            .compactMap { station -> LCDStop? in
                guard served.contains(station.id) else { return nil }
                let entry = entries[station.id]
                let arr = entry?.arrivalSeconds() ?? entry?.departureSeconds()
                return LCDStop(
                    id: station.id,
                    station: station,
                    minutes: arr.map { max(0, ($0 + delaySec - nowSec + 59) / 60) },
                    isCurrent: false,
                    isPassed: false,
                    transfers: journey.lcdTransfers(at: station)
                )
            }
            .prefix(Self.maxUpcomingStops)

        var columns = Array(upcoming.reversed())
        let upcomingCount = columns.count

        if dwelling {
            columns.append(LCDStop(
                id: stations[focus].id, station: stations[focus], minutes: nil,
                isCurrent: true, isPassed: false, transfers: journey.lcdTransfers(at: stations[focus])
            ))
        }
        let markerSlot = CGFloat(upcomingCount) + (dwelling ? 0.5 : 0)

        let passedUpper = focus
        let deficit = Self.maxUpcomingStops + 1 - columns.count
        if deficit > 0 {
            let passed = stations[..<passedUpper]
                .filter { served.contains($0.id) }
                .suffix(deficit)
                .reversed()
                .map { station in
                    LCDStop(
                        id: station.id, station: station, minutes: nil,
                        isCurrent: false, isPassed: true,
                        transfers: journey.lcdTransfers(at: station)
                    )
                }
            columns.append(contentsOf: passed)
        }

        if orientation == .right {
            return (columns.reversed(), CGFloat(columns.count) - markerSlot)
        }
        return (columns, markerSlot)
    }

    private func farthestId(in columns: [LCDStop]) -> String? {
        orientation == .right ? columns.last?.id : columns.first?.id
    }

    private func headlineLabel(language: TrainLCDLanguage, phase: LCDPhase) -> String {
        if language.isLatin && phase == .dwelling { return "Now stopping at" }
        return language.headline(phase) { japanese(phase: $0) }
    }

    private func japanese(phase: LCDPhase) -> String {
        switch phase {
        case .next: return "つぎは"
        case .approaching: return "まもなく"
        case .dwelling: return "ただいま"
        }
    }

    private var headlineStation: Station? {
        journey.scheduledCall(from: state.currentStationIndex ?? state.segmentTo)
    }

    private var typeName: String {
        journey.displayTrainType(at: state) == .local ? "各駅停車" : journey.displayTrainType(at: state).displayNameJa
    }

    /// Raw type names are camel-cased ("CommuterRapid") — space them out.
    private var typeNameEn: String {
        journey.displayTrainType(at: state).rawValue.reduce(into: "") { result, char in
            if char.isUppercase && !result.isEmpty { result.append(" ") }
            result.append(char)
        }
    }

    /// Two-glyph names read cramped at headline size; spread them out.
    private static func nameKerning(_ name: String) -> CGFloat {
        name.count <= 3 ? 16 : 5
    }

    private var typeKerning: CGFloat {
        switch typeName.count {
        case ...2: return 12
        case 3: return 5
        case 4: return 1.5
        default: return 0
        }
    }

    private func stationColor(_ station: Station) -> Color {
        StaticTrainData.line(containingStationId: station.id)?.trainLine.color ?? lineColor
    }

    private static let tileRadius: CGFloat = 0.055

    private static func isJobanTile(_ station: Station) -> Bool {
        station.stationCode.hasPrefix("JL") && station.stationCode.count == 4
    }

    @ViewBuilder
    private func scaledStationBadge(_ station: Station, dimension: CGFloat) -> some View {
        if Self.isJobanTile(station) {
            // The onboard JL tile has a nearly square frame and two tight rows.
            VStack(spacing: 0) {
                LCDMapLabel(text: "JL", font: LCDFont.badge(size: dimension * 0.32, weight: .bold))
                    .frame(height: dimension * 0.28)
                LCDMapLabel(text: String(station.stationCode.suffix(2)),
                            font: LCDFont.badge(size: dimension * 0.47, weight: .bold))
                    .frame(height: dimension * 0.39)
            }
            .frame(width: dimension, height: dimension)
            .background(.white, in: RoundedRectangle(cornerRadius: dimension * Self.tileRadius))
            .overlay(RoundedRectangle(cornerRadius: dimension * Self.tileRadius)
                .strokeBorder(Color(hex: "#929499"), lineWidth: dimension * 0.09))
        } else {
            StationNumberBadge(
                code: station.stationCode,
                color: stationColor(station),
                size: .regular,
                stationName: station.name,
                styleOverride: journey.line.badgeStyleId,
                lineId: journey.line.id
            )
            .scaleEffect(dimension / 28)
            .frame(width: dimension, height: dimension)
        }
    }
}

// MARK: - Shapes

/// Rectangle with an arrow tip on the trailing edge (the destination plate).
private struct PlateShape: Shape {
    func path(in rect: CGRect) -> Path {
        let tip: CGFloat = 9
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - tip, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX - tip, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private struct ArrowBandShape: Shape {
    var tipOnTrailing = false
    var square = false

    func path(in rect: CGRect) -> Path {
        if square { return Path(rect) }
        let tip: CGFloat = 6
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX + tip, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + tip, y: rect.maxY))
        p.closeSubpath()
        return tipOnTrailing ? p.mirroredHorizontally(in: rect) : p
    }
}

extension Path {
    /// The same path flipped about the rect's vertical centerline.
    func mirroredHorizontally(in rect: CGRect) -> Path {
        applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: rect.minX + rect.maxX, ty: 0))
    }
}
