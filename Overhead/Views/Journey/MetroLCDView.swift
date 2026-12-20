import SwiftUI
import Backbone
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Metro LCD View

struct MetroLCDView: View {
    @Environment(\.lcdItinerary) private var itinerary
    @Environment(\.lcdCar) private var lcdCar
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    @Environment(\.metroReports) private var reports
    @Environment(\.motionReduced) private var reduceMotion

    private static let designWidth: CGFloat = 360
    private static let designHeight: CGFloat = designWidth * 9 / 16
    private var chiyodaBadge: Bool {
        chiyoda && headlineStation?.id.hasPrefix("Station:TokyoMetro.Chiyoda.") == true
    }

    private var destStripHeight: CGFloat { ginza ? 23 : chiyodaBadge ? 22.5 : 25 }
    private static let headlineTop = Color(hex: "#F4F5F7")
    private var headlineHeight: CGFloat { 64 - destStripHeight }
    private var bandHeight: CGFloat { chiyoda ? 17 : 16 }
    private var chiyoda: Bool {
        !journey.line.isCustom && journey.line.id.split(separator: "+").contains("Railway:TokyoMetro.Chiyoda")
    }
    private var codesHeight: CGFloat { chiyoda ? 12 : 10 }
    private var namesHeight: CGFloat { ginza ? 61 : chiyoda ? 60 : 53 }
    private static let columnsLeading: CGFloat = 23
    private static let columnsTrailing: CGFloat = 22
    private static let maxColumns = 8
    private static let markerBlue = Color(hex: "#1D2088")
    private static let markerRed = Color(hex: "#D7000F")
    private var passedGray: Color { Color(hex: ginza ? "#ACACAC" : "#8E9196") }
    // On the G09 map the passed G08 code is lighter than the name below it.
    private var passedCodeGray: Color { ginza ? Color(hex: "#C1C1C1") : passedGray }

    // The single passenger-information screen repeats the headline in kana within the Japanese slot.
    // Match by name as well as line so a custom label is never overwritten.
    private func reading(_ context: LCDTimelineContext) -> String? {
        guard context.language == .ja, let station = headlineStation,
              station.id.hasPrefix("Station:TokyoMetro.") else { return nil }
        let interval = context.reduceMotion ? LCDLanguageRotation.reducedMotionFlipSeconds : LCDLanguageRotation.flipSeconds
        let elapsed = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: interval)
        return elapsed >= interval / 2 ? LCDStationReadings.metro[station.name] : nil
    }

    private var ginza: Bool { !journey.line.isCustom && journey.line.id == "Railway:TokyoMetro.Ginza" }

    private var change: Station? { journey.lcdNextChange(state) }

    private func displayDestination(_ language: TrainLCDLanguage) -> String {
        change.map(language.name) ?? language.destinationName(journey)
    }

    var body: some View {
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let scale = geo.size.width / Self.designWidth
                let language = context.language
                let phase = LCDPhase.of(journey: journey, state: state, now: context.date, nextStop: headlineStation)
                VStack(spacing: 0) {
                    // One information monitor. Connections sit above the local map,
                    // and both map scales keep the same service and station header.
                    let route = (itinerary?.journey ?? journey).lcdLinearRoute(itinerary?.state ?? state, operatorPrefix: "Railway:TokyoMetro.")
                    let showNotice = ginza && phase == .next
                    let incidents = ginza ? GinzaServiceInformation.rows(reports, at: context.date, journey: journey, state: state) : []
                    let capacity = GinzaServiceInformation.capacity
                    let page = context.informationPage(overview: route.stations.count >= Self.maxColumns,
                                                       notice: showNotice,
                                                       disruptionPages: (incidents.count + capacity - 1) / capacity)
                    let kana = reading(context)
                    destinationStrip(language: language)
                        .frame(height: destStripHeight)
                        // The single-monitor car plate extends one point into the headline.
                        .zIndex(ginza || chiyodaBadge ? 1 : 0)
                    headlineBand(language: language, phase: phase, kana: kana)
                        .frame(height: headlineHeight)
                    if ginza, phase == .approaching,
                       let diagram = GinzaPlatformDiagram(journey: journey, state: state, orientation: orientation, car: lcdCar.number) {
                        diagram
                    } else if case let .disruption(index) = page {
                        GinzaServiceInformation(rows: incidents, page: index)
                    } else if page == .notice {
                        GinzaSafetyNotice()
                    } else if page == .overview {
                        LCDRouteBoard(layout: .metro, journey: itinerary?.journey ?? journey, state: itinerary?.state ?? state, lineColor: lineColor,
                                      orientation: orientation, language: language, now: context.date,
                                      markerLit: phase == .dwelling || context.isLit(period: 0.5))
                    } else {
                        // The Series 1000 kana headline accompanies romanized stop names at G12.
                        progression(route: route, now: context.date, language: language,
                                    nameLanguage: ginza && kana != nil ? .en : language)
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

    // MARK: - Destination Strip (top, white)

    private func destinationStrip(language: TrainLCDLanguage) -> some View {
        HStack(spacing: 8) {
            if !ginza { typeBox(language: language) }
            if language == .ja, let onward = journey.lcdOnwardLine(state) {
                let name = onward.id == "Railway:JR-East.JobanLocal" ? "JR常磐線"
                    : onward.name.replacingOccurrences(of: "小田急小田原線", with: "小田急線")
                Text(verbatim: name + "直通")
                    .font(LCDFont.gothic(size: chiyodaBadge ? 11.5 : 10, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.45)
                    .foregroundStyle(.black)
            }
            HStack(alignment: .lastTextBaseline, spacing: ginza ? 5 : 4) {
                if language.isLatin {
                    Text(verbatim: change == nil ? "for" : "to")
                        .font(LCDFont.latin(size: ginza ? 16 : 11, weight: .heavy))
                    Text(displayDestination(language))
                        .font(LCDFont.latin(size: ginza ? 16 : 15, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                } else {
                    Text(displayDestination(language))
                        .font(LCDFont.gothic(size: ginza ? 14.6 : 15, weight: ginza ? .bold : .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.18)
                    Text(verbatim: language.destinationSuffix(japanese: change == nil ? "ゆき" : "まで"))
                        .font(LCDFont.label(language, size: ginza ? 14.6 : 15, weight: ginza ? .bold : .heavy))
                }
            }
            .foregroundColor(.black)
            .ginzaFade(language, enabled: ginza && !reduceMotion, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(.trailing, 64)
        .offset(y: ginza ? 3 : chiyodaBadge ? 2.25 : 0)
        .padding(.leading, ginza ? 11 : chiyodaBadge ? 4 : 6)
        .overlay(alignment: .trailing) {
            carBox(language: language)
                .padding(.trailing, ginza ? (language.isLatin ? 20 : 4) : chiyodaBadge ? 4 : 8)
                .offset(y: ginza ? 2.5 : chiyodaBadge ? 2.25 : 0)
                .ginzaFade(language, enabled: ginza && !reduceMotion, alignment: .trailing)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if ginza {
                LinearGradient(stops: [
                    .init(color: .white, location: 0),
                    .init(color: Color(hex: "#E4E4E6"), location: 0.67),
                    .init(color: Color(hex: "#F1F1F3"), location: 1)
                ], startPoint: .top, endPoint: .bottom)
            } else if chiyoda {
                // A straight edge bisects the destination strip behind the lettering.
                Color.white.overlay(alignment: .bottom) {
                    Self.headlineTop.frame(height: destStripHeight / 2)
                }
            } else {
                Color.white.metalBandGradient(.white)
            }
        }
    }

    private func typeBox(language: TrainLCDLanguage) -> some View {
        Text(language.typeName(journey.displayTrainType(at: state), english: typeNameEn))
            .font(language.isLatin ? LCDFont.latin(size: 13, weight: .heavy)
                          : LCDFont.gothic(size: chiyodaBadge ? 14.5 : 13, weight: .heavy))
            .foregroundColor(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .modifier(MetroSkewEffect(shear: language.isLatin ? 0.22 : 0))
            .frame(width: chiyodaBadge ? 68 : 66, height: chiyodaBadge ? 20 : 19)
            .metalBandGradient(journey.displayTrainType(at: state) == .local ? Self.markerBlue : lineColor)
            .clipShape(RoundedRectangle(cornerRadius: 2))
    }

    private func carBox(language: TrainLCDLanguage) -> some View {
        let largePlate = ginza || chiyodaBadge
        return HStack(alignment: largePlate ? (ginza && language.isLatin ? .top : .bottom) : .center, spacing: 3) {
            if ginza && language.isLatin {
                Text(verbatim: language.carLabel)
                    .font(LCDFont.latin(size: 7.5))
                    .foregroundStyle(.black)
                    .fixedSize()
            }
            Text(verbatim: "\(lcdCar.number)")
                .font(largePlate ? LCDFont.latin(size: 20, weight: .bold) : .system(size: 13, weight: .heavy).monospacedDigit())
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: largePlate)
                .frame(width: 20, height: largePlate ? 20 : 17)
                .background(
                    LinearGradient(
                        colors: ginza ? [Color(hex: "#59595D"), .black, Color(hex: "#89898B")]
                                      : [Color(hex: "#32353B"), Color(hex: "#14161A")],
                        startPoint: .top, endPoint: .bottom
                    ),
                    in: RoundedRectangle(cornerRadius: 3)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(ginza ? Color.black.opacity(0.65) : Color.white.opacity(0.18), lineWidth: 0.5)
                )
            if !ginza || !language.isLatin {
                Text(verbatim: language.carLabel)
                    .font(language.isLatin ? LCDFont.latin(size: 8, weight: .bold)
                          : LCDFont.gothic(size: largePlate ? 7 : 8, weight: .bold))
                    .foregroundColor(.black)
                    .fixedSize()
            }
        }
    }

    // MARK: - Headline Band (silver gradient)

    private func headlineBand(language: TrainLCDLanguage, phase: LCDPhase, kana: String?) -> some View {
        return HStack(spacing: ginza ? 5 : 9) {
            // Fixed label zone, trailing-aligned: longer EN text grows leftward
            // and the badge never shifts on flip.
            Text(ginza || kana == nil ? headlineLabel(language: language, phase: phase) : "")
                .font(language.isLatin ? LCDFont.latin(size: ginza ? 16.5 : 10, weight: .bold)
                              : LCDFont.gothic(size: ginza ? 14.5 : 13, weight: .bold))
                .foregroundColor(.black)
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .offset(x: ginza && language == .ja && phase == .approaching ? 2 : 0)
                .frame(width: ginza ? 73 : kana == nil ? 70 : 78, alignment: .trailing)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, ginza ? (language.isLatin ? 7 : 4) : 5)
                .ginzaFade(language, enabled: ginza && !reduceMotion, alignment: .bottomTrailing)
            if let station = headlineStation {
                if !station.stationCode.isEmpty {
                    if ginza, station.stationCode.hasPrefix("G"), station.stationCode.count == 3 {
                        GinzaHeadlineBadge(code: station.stationCode, color: stationColor(station))
                            .offset(y: 2.5)
                    } else if chiyodaBadge, station.stationCode.count == 3, station.stationCode.hasPrefix("C") {
                        // The lower rim runs into the headline rule on the C04 and C05 panels.
                        GinzaHeadlineBadge(code: station.stationCode, color: stationColor(station))
                            .scaleEffect(45.0 / 43.0)
                            .offset(x: -1.5, y: 1.75)
                    } else if StationNumberBadge.rendersAsCircle(
                        code: station.stationCode, color: stationColor(station),
                        styleOverride: journey.line.badgeStyleId
                    ) {
                        scaledStationBadge(station, dimension: 36)
                    } else {
                        scaledStationBadge(station, dimension: 31)
                    }
                }
                let name = kana ?? language.name(station)
                // At the single-monitor cap height, descenders need room above the orange rule.
                // G09 uses widely spaced, heavier kanji at a slightly smaller size.
                let shortKanji = ginza && language == .ja && kana == nil && name.count == 2
                let hasDescender = ginza && language.isLatin && name.contains { "gjpqy".contains($0) }
                let size: CGFloat = if ginza {
                    shortKanji ? 34 : kana == nil ? 35 : 34.5
                } else if chiyodaBadge {
                    kana == nil ? 34 : 35.5
                } else { 32 }
                let baseline: CGFloat = if language.isLatin {
                    hasDescender ? -4 : ginza ? -2 : -1
                } else if ginza && kana != nil {
                    -1.5
                } else if shortKanji {
                    0.5
                } else { chiyodaBadge ? 1 : 0 }
                let chiyodaKana = chiyodaBadge && kana != nil
                LCDMapLabel(text: name,
                            font: language.isLatin ? LCDFont.latin(size: ginza ? 37 : 30, weight: ginza ? .bold : .heavy)
                                                   : LCDFont.gothic(size: size, weight: (ginza && !shortKanji) || chiyodaBadge ? .bold : .heavy),
                            tracking: shortKanji ? 12 : 0)
                .frame(maxWidth: .infinity)
                // Cap at the slot height so the gothic line box doesn't
                // inflate the row and sink the bottom-anchored label.
                .frame(height: headlineHeight)
                // The G18 and G12 kana retain the kanji height with a narrower advance.
                .scaleEffect(x: ginza && kana != nil ? 0.94 : 1, y: 1)
                // Compensate for the trailing kerning included by Canvas.
                .offset(x: shortKanji ? 2.25 : 0, y: baseline)
                // C04 uses the gap next to the badge for the full kana reading.
                .padding(.leading, chiyodaKana ? -6 : 0)
                .ginzaFade(name, enabled: ginza && !reduceMotion)
                .padding(.trailing, ginza ? (language.isLatin ? 18 : 12) : chiyodaBadge ? (chiyodaKana ? 22 : 24) : 28)
            } else {
                Spacer(minLength: 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Pin to the design height: the gothic name's tall line box would
        // otherwise inflate the band, pushing the bottom rule under the
        // progression's white background.
        .frame(height: headlineHeight)
        .background {
            if ginza {
                LinearGradient(stops: [
                    .init(color: Color(hex: "#F1F1F3"), location: 0),
                    .init(color: .white, location: 0.48)
                ], startPoint: .top, endPoint: .bottom)
            } else {
                LinearGradient(
                    stops: [
                        .init(color: Self.headlineTop, location: 0),
                        .init(color: Color(hex: "#E8EDF4"), location: 0.55),
                        .init(color: Color(hex: "#F7F8FA"), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
        }
        .clipped()
        .overlay(alignment: .bottom) {
            if ginza {
                lineColor.frame(height: 1.5)
            } else {
                Rectangle().fill(MetalBandGradient.gradient(lineColor)).frame(height: 2)
            }
        }
    }

    // MARK: - Progression (white area)

    // G09 has a yellow upper rim and an orange lower rim, with a sharp fold at the tip.
    private static let ginzaBand = LinearGradient(stops: [
        .init(color: Color(hex: "#FAD94A"), location: 0),
        .init(color: Color(hex: "#F19B3B"), location: 0.49),
        .init(color: Color(hex: "#EC702C"), location: 0.50),
        .init(color: Color(hex: "#F4B83F"), location: 1)
    ], startPoint: .top, endPoint: .bottom)

    // The single-monitor red chevron has a deeper fold than the orange band.
    private static let ginzaRedChevron = LinearGradient(stops: [
        .init(color: Color(hex: "#F55D26"), location: 0),
        .init(color: Color(hex: "#ED361C"), location: 0.49),
        .init(color: Color(hex: "#5F1009"), location: 0.50),
        .init(color: Color(hex: "#E9321C"), location: 1)
    ], startPoint: .top, endPoint: .bottom)

    // The stopped C04 marker has a sharp blue fold at the tip.
    private static let chiyodaStoppedChevron = LinearGradient(stops: [
        .init(color: Color(hex: "#0958EA"), location: 0),
        .init(color: Color(hex: "#0338DC"), location: 0.49),
        .init(color: Color(hex: "#000E56"), location: 0.50),
        .init(color: Color(hex: "#002DBD"), location: 1)
    ], startPoint: .top, endPoint: .bottom)

    // The highlight ends at the fold through the tip of the arrow.
    private static let gloss = LinearGradient(stops: [
        .init(color: .white.opacity(0.28), location: 0),
        .init(color: .white.opacity(0.04), location: 0.49),
        .init(color: .black.opacity(0.12), location: 0.50),
        .init(color: .clear, location: 1)
    ], startPoint: .top, endPoint: .bottom)

    // On the Chiyoda local map both halves darken toward the arrow tip.
    // The silver tiles have a shallower fold than the route stripe.
    private func mapGradient(_ base: Color, silver: Bool = false) -> LinearGradient {
        guard chiyoda else { return MetalBandGradient.gradient(base) }
        let center = base.luminanceScaled(by: silver ? 0.82 : 0.54)
        return LinearGradient(colors: [base, center, base], startPoint: .top, endPoint: .bottom)
    }

    private func progression(route: (stations: [Station], focus: Int), now: Date, language: TrainLCDLanguage,
                             nameLanguage: TrainLCDLanguage) -> some View {
        let (builtCols, builtSlot) = columns(route: route, now: now)
        let blinkRed = state.currentStationIndex == nil && (reduceMotion || Int(now.timeIntervalSinceReferenceDate * 2) % 2 == 0)
        let mirrored = orientation == .left
        let showsMinutes = builtCols.contains { $0.minutes != nil }
        let cols = mirrored ? Array(builtCols.reversed()) : builtCols
        let markerSlot = mirrored ? CGFloat(builtCols.count) - builtSlot : builtSlot
        let leadInset = ginza ? 22.5 : (mirrored ? Self.columnsTrailing : Self.columnsLeading)
        let colWidth = (Self.designWidth - Self.columnsLeading - Self.columnsTrailing)
            / CGFloat(max(cols.count, 1))
        let between = state.currentStationIndex == nil
        // Leave clearance for the white outline between the 20-point tiles.
        let markerWidth = between ? min(ginza ? 17.5 : 17, colWidth - 22) : 20
        let markerCenter = leadInset + markerSlot * colWidth

        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(cols) { col in
                    transferList(col, language: language, width: colWidth)
                        .frame(width: colWidth, alignment: .bottomLeading)
                }
            }
            .padding(.leading, leadInset)
            .padding(.bottom, ginza ? (language == .ja ? 0.5 : 1) : chiyoda ? 1.5 : 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)

            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    ForEach(cols) { col in
                        Group {
                            if col.isCurrent {
                                Color.clear
                            } else if col.isPassed {
                                passedBox
                            } else {
                                minuteBox(col.minutes)
                            }
                        }
                        .frame(width: colWidth)
                    }
                }
                .padding(.leading, leadInset)

                let stoppedTile = chiyoda && !between
                // G09 and G10 have a thin white rim and near-45° sides.
                // The moving chevron rises eight points from tip to corner.
                let ginzaMoving = ginza && between
                let arrow = LCDPositionArrow(left: mirrored, moving: true,
                                             depth: ginzaMoving ? 0.46 : stoppedTile ? 0.4 : 0.43)
                arrow
                    .fill(blinkRed ? Self.markerRed : chiyoda ? Color(hex: "#0033AD") : Self.markerBlue)
                    .overlay {
                        if stoppedTile {
                            arrow.fill(Self.chiyodaStoppedChevron)
                        } else if ginza || chiyoda {
                            arrow
                                .fill(ginza && blinkRed ? Self.ginzaRedChevron : Self.gloss)
                        }
                    }
                    .overlay(arrow.stroke(Color.white, lineWidth: ginzaMoving ? 0.85 : chiyoda ? 0.8 : 1.2))
                    // On C04 the blue chevron spans the stripe, but its tip
                    // ends inside the same silver tile used for minute counts.
                    .padding(mirrored ? .leading : .trailing, stoppedTile ? 1.5 : 0)
                    .padding(.vertical, stoppedTile ? -0.5 : 0)
                    .frame(width: markerWidth, height: bandHeight)
                    .background {
                        if !between {
                            if chiyoda {
                                mapGradient(Color(hex: "#EFEFF1"), silver: true)
                                    .frame(height: tileHeight)
                            } else {
                                Color.white.opacity(0.75)
                            }
                        }
                    }
                    .offset(x: min(Self.designWidth - markerWidth, max(0, markerCenter - markerWidth / 2)))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: bandHeight)
            .background {
                ZStack(alignment: .leading) {
                    SegmentedBand(
                        segments: LCDBandSegments.of(cols.map(\.station), on: journey, fallback: lineColor,
                                                     columnWidth: colWidth, origin: leadInset,
                                                     travelsForward: !mirrored),
                        fallback: lineColor
                    ) { color in
                        if ginza && itinerary == nil {
                            Rectangle().fill(Self.ginzaBand)
                        } else {
                            Rectangle().fill(mapGradient(color))
                        }
                    }
                    // The passed stretch behind the train turns metallic gray.
                    if !ginza && (state.currentStationIndex == nil || cols.contains(where: \.isPassed)) {
                        Rectangle()
                            .fill(mapGradient(Color(hex: "#9DA1A8"), silver: true))
                            .frame(width: max(0, mirrored ? Self.designWidth - markerCenter : markerCenter))
                            .offset(x: mirrored ? markerCenter : 0)
                    }
                }
            }
            .mask {
                LCDPositionArrow(left: mirrored, moving: false, depth: ginza ? 0.022 : 0.024)
                    .padding(mirrored ? .leading : .trailing, ginza || chiyoda ? 7 : 0)
            }
            .compositingGroup()
            .shadow(color: .black.opacity(0.4), radius: 0.8, x: 0, y: 1)
            .overlay(alignment: mirrored ? .bottomLeading : .bottomTrailing) {
                Text(verbatim: language.isLatin ? "min." : language.minuteLabel)
                    .font(language.isLatin ? LCDFont.latin(size: 7.5, weight: .bold)
                                  : LCDFont.gothic(size: 8, weight: .bold))
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.6), radius: 0.5, x: 0, y: 0.8)
                    .padding(mirrored ? .leading : .trailing, ginza ? (language.isLatin ? 14 : 22) : chiyoda ? (language.isLatin ? 13 : 20) : (language.isLatin ? 9 : 12))
                    .padding(.bottom, 2)
                    .opacity(showsMinutes ? 1 : 0)
            }

            HStack(spacing: 0) {
                ForEach(cols) { col in
                    let chiyodaCode = chiyoda && col.station.stationCode.hasPrefix("C")
                    Text(col.station.lcdHyphenatedCode)
                        .tracking(chiyodaCode ? 0.4 : ginza ? 0.12 : 0)
                        .lineLimit(1).minimumScaleFactor(0.4)
                        .font(ginza || chiyodaCode ? .custom("Futura-Bold", fixedSize: ginza ? 9.5 : 10)
                                    : chiyoda ? LCDFont.badge(size: 10, weight: .bold) : .system(size: 9, weight: .bold))
                        // G09 single monitor: codes occupy 56% of each
                        // eight-stop column and sit just above the rule.
                        .scaleEffect(x: ginza ? 1.21 : 1, y: ginza ? 1.22 : 1)
                        .offset(y: ginza ? 0.4 : 0)
                        .foregroundColor(col.isPassed ? passedCodeGray : .black)
                        .frame(width: colWidth - 2)
                        .padding(.horizontal, 1)
                }
            }
            .padding(.leading, leadInset)
            .frame(height: codesHeight)
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(lineColor)
                .frame(height: 0.8)

            HStack(spacing: 0) {
                ForEach(cols) { col in
                    columnName(col.station, passed: col.isPassed,
                               language: nameLanguage, colWidth: colWidth)
                        .frame(width: colWidth)
                }
            }
            .padding(.leading, leadInset)
            .frame(height: namesHeight)
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear
                .frame(height: ginza ? 14 : chiyoda ? 12 : 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        .overlay(alignment: .bottomTrailing) {
            let ginzaNotice = ginza && !language.isLatin
            let chiyodaNotice = chiyoda && language == .ja
            Text(verbatim: language.isLatin ? "Estimated time required." : ginza ? "運転状況により、多少時間は異なります。" : "運転状況により、\n多少時間は異なります。")
                .font(chiyodaNotice ? LCDFont.fixedGothic(size: 6.5, weight: .bold)
                                     : LCDFont.gothic(size: ginzaNotice ? 6 : 6.5, weight: .bold))
                .foregroundColor(.black)
                .lineSpacing(chiyodaNotice ? 1 : 0)
                .padding(.trailing, ginzaNotice ? 1.5 : chiyodaNotice ? 3 : 6)
                .padding(.bottom, ginzaNotice ? 5 : ginza ? 4 : 2)
                .opacity(showsMinutes ? 1 : 0)
        }
    }

    private var tileHeight: CGFloat { bandHeight - (ginza ? 3.5 : chiyoda ? 4 : 2) }

    private func minuteBox(_ minutes: Int?) -> some View {
        let shortTime = (minutes ?? 0) < 100
        // On the single-screen G10 map the digits occupy about four
        // fifths of the tile height. Keep three-digit times within its rim.
        let stretch: CGSize = if ginza {
            CGSize(width: shortTime ? 1.17 : 1, height: 1.29)
        } else if chiyoda {
            CGSize(width: shortTime ? 1.33 : 1, height: shortTime ? 1.31 : 1.35)
        } else {
            CGSize(width: 1, height: 1)
        }
        return Text(verbatim: minutes.map(String.init) ?? "")
            .font(chiyoda && shortTime ? LCDFont.latin(size: 12, weight: .bold)
                            : .system(size: 12, weight: .bold).monospacedDigit())
            .foregroundColor(.black)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .scaleEffect(x: stretch.width, y: stretch.height)
            .frame(width: 20, height: tileHeight)
            .background {
                if ginza {
                    Color(hex: "#F1F1F1")
                } else {
                    mapGradient(Color(hex: "#EFEFF1"), silver: true)
                }
            }
            .overlay(Rectangle().strokeBorder(Color.black.opacity(ginza ? 0.12 : 0.22), lineWidth: 0.5))
    }

    private var passedBox: some View {
        Group {
            if ginza {
                // The G08 tile on the single-monitor Ginza map darkens
                // gradually toward the middle, then lightens at the bottom.
                LinearGradient(stops: [
                    .init(color: .white, location: 0),
                    .init(color: Color(hex: "#CACACA"), location: 0.56),
                    .init(color: Color(hex: "#DEDEDE"), location: 1)
                ], startPoint: .top, endPoint: .bottom)
            } else {
                Color(hex: "#C9CCD1")
            }
        }
        .frame(width: 20, height: tileHeight)
    }

    private func transferList(_ column: MetroColumn, language: TrainLCDLanguage, width: CGFloat) -> some View {
        let groupJR = ginza || ["Station:TokyoMetro.Chiyoda.ShinOchanomizu",
                                "Station:TokyoMetro.Chiyoda.NishiNippori"].contains(column.station.id)
        // The single monitor builds the stack upwards from the minute band.
        let transfers = ginza ? Array(column.transfers.reversed()) : column.transfers
        var via: [String: String] = [:]
        if language == .ja || language == .en, !transfers.isEmpty {
            let ids = Journey.lcdTransferStationIDs(at: column.station)
            // The grouped JR row uses its first line. Chiyoda repeats the
            // connecting station under both lines at Tameike-sanno.
            let firstJR = groupJR ? transfers.first { $0.id.hasPrefix("Railway:JR-East.") }?.id : nil
            var followingStation: String?
            for line in transfers.reversed() {
                if let firstJR, line.id.hasPrefix("Railway:JR-East."), line.id != firstJR { continue }
                guard let stop = line.stations.first(where: { ids.contains($0.id) }),
                      stop.name != column.station.name else {
                    followingStation = nil
                    continue
                }
                guard !ginza || followingStation != stop.name else { continue }
                followingStation = stop.name
                if language == .ja {
                    // G15 aligns the bracket with the start of the line name.
                    via[line.id] = ginza ? "[\(stop.name)駅]" : "［\(stop.name)駅］"
                } else {
                    via[line.id] = "[\(language.name(stop))]"
                }
            }
        }
        return LCDConnectionStack(lines: transfers, language: language, height: ginza ? 33 : 35,
                                  fontSize: 6.6, bottom: true, viaNames: via, groupJR: groupJR, ginza: ginza,
                                  chiyoda: chiyoda, columnWidth: width)
    }

    @ViewBuilder
    private func columnName(_ station: Station, passed: Bool, language: TrainLCDLanguage,
                            colWidth: CGFloat) -> some View {
        if language.isLatin {
            let name = language.name(station)
            // The G12 local map breaks Mitsukoshimae before the suffix and
            // aligns continuation lines with the far end of the label.
            let rows = ginza && name == "Mitsukoshimae"
                ? ["Mitsukoshi", "mae"] : name.lcdRows(after: 9)
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { i in
                    LCDMapLabel(text: rows[i], font: LCDFont.latin(size: 10.5, weight: .bold),
                                color: passed ? passedGray : .black,
                                anchor: ginza && i > 0 ? .trailing : .leading)
                        .frame(width: namesHeight - 8, height: 11)
                }
            }
            .rotationEffect(.degrees(90))
            .frame(width: colWidth, height: namesHeight - 8)
                .padding(.top, 4)
                .frame(height: namesHeight, alignment: .top)
        } else if language == .ja, station.id.hasPrefix("Station:TokyoMetro."),
                  let parts = Self.mapColumns[station.name] {
            HStack(alignment: .top, spacing: 1) {
                ForEach(parts.reversed(), id: \.self) { part in
                    let qualifier = part.hasPrefix("︿")
                    // Keep both columns of 国会議事堂前 on the same pitch.
                    // The 丸の内 qualifier spans the full height beside 二重橋前.
                    let wide = parts.count == 2
                    let size: CGFloat = if !chiyoda { qualifier ? 10 : 12.7 }
                        else if qualifier { wide ? 12 : 10 }
                        else { wide ? 14.5 : 13.5 }
                    let pitch: CGFloat = qualifier ? (wide ? 10.8 : 9) : 13
                    VerticalStationName(name: part, fontSize: min(size, colWidth / CGFloat(parts.count) - 1),
                                        charBox: chiyoda ? size : (qualifier ? 9 : 12),
                                        availableHeight: chiyoda ? pitch * CGFloat(part.count) : namesHeight - 8,
                                        color: passed ? passedGray : .black, gothic: true, splitQualifier: true)
                }
            }
            .padding(.top, chiyoda ? 1 : 4)
            .frame(height: namesHeight, alignment: .top)
        } else {
            let name = language.name(station)
            // Give each Japanese glyph a full em before fitting the column.
            // Smaller character boxes make adjacent strokes touch in 代々木上原.
            let layout: (size: CGFloat, pitch: CGFloat, height: CGFloat, top: CGFloat) =
                if chiyoda && language == .ja {
                    (15, 15, name.count >= 4 ? 52 : 44.5, 0.75)
                } else if ginza && language == .ja && name.count >= 4 {
                    // On the single monitor, 上野広小路 fills the tall column
                    // with a small gap between each pair of characters.
                    (14, 14, name.count >= 5 ? 55.5 : 52, 0)
                } else if ginza || chiyoda {
                    (14, 12.5, name.count >= 5 ? 55 : 42, ginza ? 1 : 2)
                } else {
                    (12.7, 12, namesHeight - 8, 4)
                }
            VerticalStationName(name: name, fontSize: layout.size, charBox: layout.pitch,
                                availableHeight: layout.height,
                                color: passed ? passedGray : .black,
                                columnAnchor: .top, justifiedSingle: true, gothic: true, splitQualifier: true)
                .scaleEffect(x: ginza && language == .ja ? 1.06 : 1, y: 1)
                .padding(.top, layout.top)
                .frame(height: namesHeight, alignment: .top)
        }
    }

    private static let mapColumns = [
        "明治神宮前": ["明治", "神宮前", "︿原宿﹀"],
        "国会議事堂前": ["国会", "議事堂前"],
        "二重橋前": ["︿丸の内﹀", "二重橋前"]
    ]

    // MARK: - Data

    private struct MetroColumn: Identifiable {
        let id: String
        let station: Station
        let minutes: Int?    // nil for passed and current columns
        let isPassed: Bool
        let isCurrent: Bool  // dwelling here; marker replaces the minute box
        let transfers: [TrainLine]
    }

    private func columns(route: (stations: [Station], focus: Int), now: Date) -> ([MetroColumn], CGFloat) {
        let journey = itinerary?.journey ?? self.journey
        let state = itinerary?.state ?? self.state
        let (stations, focus) = route
        guard stations.indices.contains(focus) else { return ([], 0) }
        let served = Set(journey.serviceCallIDs)
        let entries = journey.lcdStationTimes
        let dwellIndex = state.currentStationIndex == nil ? nil : focus
        let nowSec = journey.railSeconds(at: now)
        let delaySec = state.delayMinutes * 60

        // At a stop the marker occupies the first tile. Backfill near the terminus.
        let remaining = stations[focus...].lazy.filter { served.contains($0.id) }.prefix(Self.maxColumns).count
        let history = max(dwellIndex == nil ? (ginza ? 1 : 2) : 0, Self.maxColumns - remaining)
        let previous = stations.indices.prefix(focus)
            .filter { served.contains(stations[$0].id) }
            .suffix(history)

        var cols: [MetroColumn] = previous.map { idx in
            MetroColumn(
                id: stations[idx].id, station: stations[idx], minutes: nil,
                isPassed: true, isCurrent: false,
                transfers: ginza ? journey.lcdTransfers(at: stations[idx]) : []
            )
        }
        if dwellIndex != nil {
            cols.append(MetroColumn(
                id: stations[focus].id, station: stations[focus], minutes: nil,
                isPassed: false, isCurrent: true,
                transfers: journey.lcdTransfers(at: stations[focus])
            ))
        }
        let markerSlot = CGFloat(previous.count) + (dwellIndex != nil ? 0.5 : 0)

        let upcoming = stations.indices.dropFirst(focus + (dwellIndex == nil ? 0 : 1))
            .compactMap { idx -> MetroColumn? in
                let station = stations[idx]
                guard served.contains(station.id) else { return nil }
                let entry = entries[station.id]
                let arr = entry?.arrivalSeconds() ?? entry?.departureSeconds()
                return MetroColumn(
                    id: station.id, station: station,
                    minutes: arr.map { max(0, ($0 + delaySec - nowSec + 59) / 60) },
                    isPassed: false, isCurrent: false,
                    transfers: journey.lcdTransfers(at: station)
                )
            }
            .prefix(max(0, Self.maxColumns - cols.count))
        cols.append(contentsOf: upcoming)
        return (cols, markerSlot)
    }

    private func headlineLabel(language: TrainLCDLanguage, phase: LCDPhase) -> String {
        language.headline(phase) { japanese(phase: $0) }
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

    /// Raw type names are camel-cased ("CommuterRapid") — space them out.
    private var typeNameEn: String {
        journey.displayTrainType(at: state).rawValue.reduce(into: "") { result, char in
            if char.isUppercase && !result.isEmpty { result.append(" ") }
            result.append(char)
        }
    }

    private func stationColor(_ station: Station) -> Color {
        StaticTrainData.line(containingStationId: station.id)?.trainLine.color ?? lineColor
    }

    @ViewBuilder
    private func scaledStationBadge(_ station: Station, dimension: CGFloat) -> some View {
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

// On the single monitor the circle runs into the orange rule. Its lettering
// is centered in the visible portion, slightly above the circle's center.
private struct GinzaHeadlineBadge: View {
    let code: String
    let color: Color

    var body: some View {
        ZStack {
            Circle().fill(.white)
            Circle().strokeBorder(color, lineWidth: 4.75)
            Text(verbatim: String(code.prefix(1)))
                .font(.custom("Futura-Bold", fixedSize: 15))
                .offset(y: -8)
            Text(verbatim: String(code.dropFirst()))
                .font(.custom("Futura-Bold", fixedSize: 15.5))
                .offset(y: 6)
        }
        .foregroundStyle(.black)
        .frame(width: 43, height: 43)
    }
}

// MARK: - Skew Effect

private struct MetroSkewEffect: GeometryEffect {
    var shear: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(
            a: 1, b: 0, c: -shear, d: 1,
            tx: shear * size.height / 2, ty: 0
        ))
    }
}

// MARK: - Metal Band Gradient

private struct MetalBandGradient: ViewModifier {
    let base: Color

    static func gradient(_ base: Color) -> LinearGradient {
        LinearGradient(
            stops: [
                .init(color: base, location: 0),
                .init(color: base, location: 0.5),
                .init(color: base.luminanceScaled(by: 0.9), location: 0.51),
                .init(color: base, location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
    }

    func body(content: Content) -> some View {
        content.background(Self.gradient(base))
    }
}

private extension View {
    func metalBandGradient(_ base: Color) -> some View {
        modifier(MetalBandGradient(base: base))
    }
}

private extension Color {
    func luminanceScaled(by factor: CGFloat) -> Color {
        #if canImport(UIKit)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: h, saturation: s, brightness: min(1, max(0, b * factor)), opacity: a)
        #else
        return self
        #endif
    }
}

// The Series 1000 single information screen fades its lettering in place.
// The route badge and the silver band stay visible throughout a language change.
private extension View {
    @ViewBuilder
    func ginzaFade<Key: Hashable>(_ key: Key, enabled: Bool, alignment: Alignment = .center) -> some View {
        if enabled {
            ZStack(alignment: alignment) {
                self.id(key).transition(.opacity)
            }
            .animation(.easeInOut(duration: 0.25), value: key)
        } else {
            self
        }
    }
}
