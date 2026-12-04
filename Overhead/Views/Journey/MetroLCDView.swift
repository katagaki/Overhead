import SwiftUI
import Backbone
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Metro LCD View

struct MetroLCDView: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    @Environment(\.motionReduced) private var reduceMotion

    private static let designWidth: CGFloat = 360
    private static let designHeight: CGFloat = designWidth * 9 / 16
    private static let destStripHeight: CGFloat = 25
    private static let headlineHeight: CGFloat = 39
    private static let bandHeight: CGFloat = 16
    private static let codesHeight: CGFloat = 10
    private static let namesHeight: CGFloat = 56
    private static let columnsLeading: CGFloat = 8
    private static let columnsTrailing: CGFloat = 26
    private static let maxColumns = 8
    private static let markerBlue = Color(hex: "#1D2088")
    private static let markerRed = Color(hex: "#D7000F")
    private static let passedGray = Color(hex: "#8E9196")

    var body: some View {
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let scale = geo.size.width / Self.designWidth
                let language = context.language
                let phase = LCDPhase.of(journey: journey, state: state, now: context.date)
                VStack(spacing: 0) {
                    destinationStrip(language: language)
                        .frame(height: Self.destStripHeight)
                    headlineBand(language: language, phase: phase)
                        .frame(height: Self.headlineHeight)
                    progression(now: context.date, language: language)
                        .frame(maxHeight: .infinity)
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
            typeBox(language: language)
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                if language.isLatin {
                    Text(verbatim: "for")
                        .font(LCDFont.latin(size: 11, weight: .heavy))
                    Text(language.destinationName(journey))
                        .font(LCDFont.latin(size: 15, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                } else {
                    Text(language.destinationName(journey))
                        .font(LCDFont.gothic(size: 15, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(verbatim: language.destinationSuffix(japanese: "ゆき"))
                        .font(LCDFont.gothic(size: 15, weight: .heavy))
                }
            }
            .foregroundColor(.black)
            Spacer()
        }
        .padding(.leading, 6)
        .overlay(alignment: .trailing) {
            carBox(language: language)
                .padding(.trailing, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .metalBandGradient(.white)
    }

    private func typeBox(language: TrainLCDLanguage) -> some View {
        Text(language.typeName(ja: typeName, en: typeNameEn))
            .font(language.isLatin ? LCDFont.latin(size: 13, weight: .heavy)
                          : LCDFont.gothic(size: 13, weight: .heavy))
            .foregroundColor(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .modifier(MetroSkewEffect(shear: 0.22))
            .frame(width: 66, height: 19)
            .metalBandGradient(lineColor)
            .clipShape(RoundedRectangle(cornerRadius: 2))
    }

    private func carBox(language: TrainLCDLanguage) -> some View {
        HStack(spacing: 3) {
            Text(verbatim: "\(carNumber)")
                .font(.system(size: 13, weight: .heavy).monospacedDigit())
                .foregroundColor(.white)
                .frame(width: 17, height: 17)
                .background(
                    LinearGradient(
                        colors: [Color(hex: "#32353B"), Color(hex: "#14161A")],
                        startPoint: .top, endPoint: .bottom
                    ),
                    in: RoundedRectangle(cornerRadius: 3)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                )
            Text(verbatim: language.carLabel)
                .font(language.isLatin ? LCDFont.latin(size: 8, weight: .bold)
                              : LCDFont.gothic(size: 8, weight: .bold))
                .foregroundColor(.black)
                .fixedSize()
        }
    }

    // MARK: - Headline Band (silver gradient)

    private func headlineBand(language: TrainLCDLanguage, phase: LCDPhase) -> some View {
        HStack(spacing: 9) {
            // Fixed label zone, trailing-aligned: longer EN text grows leftward
            // and the badge never shifts on flip.
            Text(headlineLabel(language: language, phase: phase))
                .font(language.isLatin ? LCDFont.latin(size: 10, weight: .bold)
                              : LCDFont.gothic(size: 13, weight: .bold))
                .foregroundColor(.black)
                .lineLimit(1)
                .fixedSize()
                .frame(width: 104, alignment: .trailing)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 5)
            if let station = headlineStation {
                if !station.stationCode.isEmpty {
                    if StationNumberBadge.rendersAsCircle(
                        code: station.stationCode, color: stationColor(station),
                        styleOverride: journey.line.badgeStyleId
                    ) {
                        scaledStationBadge(station, dimension: 40)
                            .offset(y: 2.5)
                    } else {
                        scaledStationBadge(station, dimension: 31)
                    }
                }
                HorizontallySquashed {
                    Text(language.name(station))
                        .font(language.isLatin ? LCDFont.latin(size: 32, weight: .heavy)
                                      : LCDFont.gothic(size: 32, weight: .heavy))
                        .foregroundColor(.black)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                // Cap at the slot height so the gothic line box doesn't
                // inflate the row and sink the bottom-anchored label.
                .frame(height: Self.headlineHeight)
                .padding(.trailing, 28)
            } else {
                Spacer(minLength: 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Pin to the design height: the gothic name's tall line box would
        // otherwise inflate the band, pushing the bottom rule under the
        // progression's white background.
        .frame(height: Self.headlineHeight)
        .background(
            LinearGradient(
                stops: [
                    .init(color: Color(hex: "#F4F5F7"), location: 0),
                    .init(color: Color(hex: "#DCDFE4"), location: 0.55),
                    .init(color: Color(hex: "#F7F8FA"), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
        )
        .clipped()
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.black.opacity(0.14))
                .frame(height: 0.6)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(MetalBandGradient.gradient(lineColor))
                .frame(height: 2.5)
        }
    }

    // MARK: - Progression (white area)

    private func progression(now: Date, language: TrainLCDLanguage) -> some View {
        let (builtCols, builtSlot) = columns(now: now)
        let blinkRed = reduceMotion || Int(now.timeIntervalSinceReferenceDate * 2) % 2 == 0
        let mirrored = orientation == .left
        let cols = mirrored ? Array(builtCols.reversed()) : builtCols
        let markerSlot = mirrored ? CGFloat(builtCols.count) - builtSlot : builtSlot
        let leadInset = mirrored ? Self.columnsTrailing : Self.columnsLeading
        let colWidth = (Self.designWidth - Self.columnsLeading - Self.columnsTrailing)
            / CGFloat(max(cols.count, 1))
        let markerCenter = leadInset + markerSlot * colWidth

        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(cols) { col in
                    transferList(col.transfers, language: language)
                        .frame(width: colWidth, alignment: .bottomLeading)
                }
            }
            .padding(.leading, leadInset)
            .padding(.bottom, 3)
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

                DirectionMarker(pointsLeading: mirrored)
                    .fill(blinkRed ? Self.markerRed : Self.markerBlue)
                    .overlay(DirectionMarker(pointsLeading: mirrored).stroke(Color.white, lineWidth: 1.2))
                    .frame(width: 17, height: Self.bandHeight)
                    .offset(x: max(0, markerCenter - 8.5))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: Self.bandHeight)
            .background {
                ZStack(alignment: .leading) {
                    SegmentedBand(
                        segments: LCDBandSegments.of(cols.map(\.station), fallback: lineColor,
                                                     columnWidth: colWidth, origin: leadInset,
                                                     travelsForward: !mirrored),
                        fallback: lineColor
                    ) { color in
                        Rectangle().fill(MetalBandGradient.gradient(color))
                    }
                    // The passed stretch behind the train turns metallic gray.
                    if mirrored {
                        Rectangle()
                            .fill(MetalBandGradient.gradient(Color(hex: "#9DA1A8")))
                            .frame(width: max(0, Self.designWidth - markerCenter))
                            .offset(x: markerCenter)
                    } else {
                        Rectangle()
                            .fill(MetalBandGradient.gradient(Color(hex: "#9DA1A8")))
                            .frame(width: max(0, markerCenter))
                    }
                }
            }
            .compositingGroup()
            .shadow(color: .black.opacity(0.4), radius: 0.8, x: 0, y: 1)
            .overlay(alignment: mirrored ? .bottomLeading : .bottomTrailing) {
                Text(verbatim: language.isLatin ? "min." : language.minuteLabel)
                    .font(language.isLatin ? LCDFont.latin(size: 7.5, weight: .bold)
                                  : LCDFont.gothic(size: 8, weight: .bold))
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.6), radius: 0.5, x: 0, y: 0.8)
                    .padding(mirrored ? .leading : .trailing, language.isLatin ? 6 : 9)
                    .padding(.bottom, 2)
            }

            HStack(spacing: 0) {
                ForEach(cols) { col in
                    Text(hyphenatedCode(col.station))
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(col.isPassed ? Self.passedGray : .black)
                        .frame(width: colWidth)
                }
            }
            .padding(.leading, leadInset)
            .frame(height: Self.codesHeight)
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(Color.black.opacity(0.8))
                .frame(height: 0.8)

            HStack(spacing: 0) {
                ForEach(cols) { col in
                    columnName(col.station, passed: col.isPassed,
                               language: language, colWidth: colWidth)
                        .frame(width: colWidth)
                }
            }
            .padding(.leading, leadInset)
            .frame(height: Self.namesHeight)
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear
                .frame(height: 9)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        .overlay(alignment: .bottomTrailing) {
            Text(verbatim: "運転状況により、多少時間は異なります。")
                .font(LCDFont.gothic(size: 6.5, weight: .bold))
                .foregroundColor(.black)
                .padding(.trailing, 6)
                .padding(.bottom, 2)
        }
    }

    private func minuteBox(_ minutes: Int?) -> some View {
        Text(verbatim: minutes.map(String.init) ?? "")
            .font(.system(size: 10, weight: .heavy).monospacedDigit())
            .foregroundColor(.black)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: 15, height: Self.bandHeight - 2)
            .metalBandGradient(Color(hex: "#EFEFF1"))
            .overlay(Rectangle().strokeBorder(Color.black.opacity(0.22), lineWidth: 0.5))
    }

    private var passedBox: some View {
        Rectangle()
            .fill(Color(hex: "#C9CCD1"))
            .frame(width: 15, height: Self.bandHeight - 2)
    }

    private func transferList(_ lines: [TrainLine], language: TrainLCDLanguage) -> some View {
        VStack(alignment: .leading, spacing: 0.5) {
            ForEach(lines) { line in
                LCDTransferLineName(name: language.lineName(line), fontSize: 6.5,
                                    symbol: line.lineSymbol, badgeColor: line.color,
                                    badgeStyleId: line.badgeStyleId,
                                    badgeLineId: line.id, kerning: -0.3)
            }
        }
        .padding(.horizontal, 1)
    }

    @ViewBuilder
    private func columnName(_ station: Station, passed: Bool, language: TrainLCDLanguage,
                            colWidth: CGFloat) -> some View {
        if language.isLatin {
            RotatedEnglishStationName(name: language.name(station), fontSize: 10.5,
                                      width: colWidth, height: Self.namesHeight - 8,
                                      color: passed ? Self.passedGray : .black,
                                      textAnchor: .leading)
                .padding(.top, 4)
                .frame(height: Self.namesHeight, alignment: .top)
        } else {
            VerticalStationName(name: language.name(station), fontSize: 11.5, charBox: 12,
                                availableHeight: Self.namesHeight - 8,
                                color: passed ? Self.passedGray : .black,
                                columnAnchor: .top, justifiedSingle: true, gothic: true)
                .padding(.top, 4)
                .frame(height: Self.namesHeight, alignment: .top)
        }
    }

    // MARK: - Data

    private struct MetroColumn: Identifiable {
        let id: String
        let station: Station
        let minutes: Int?    // nil for passed and current columns
        let isPassed: Bool
        let isCurrent: Bool  // dwelling here; marker replaces the minute box
        let transfers: [TrainLine]
    }

    private func columns(now: Date) -> ([MetroColumn], CGFloat) {
        let stations = journey.journeyStations
        guard !stations.isEmpty else { return ([], 0) }
        let entries = Dictionary(
            journey.journeyTimetable.map { ($0.stationId, $0) },
            uniquingKeysWith: { a, _ in a }
        )
        let dwellIndex = state.currentStationIndex.map { max(0, min($0, stations.count - 1)) }
        let ref = dwellIndex ?? max(0, min(state.segmentFrom, stations.count - 1))
        let nowSec = journey.railSeconds(at: now)
        let delaySec = state.delayMinutes * 60

        let previous = stations.indices
            .filter { $0 < ref || (dwellIndex == nil && $0 == ref) }
            .filter { entries[stations[$0].id] != nil }
            .suffix(2)

        var cols: [MetroColumn] = previous.map { idx in
            MetroColumn(
                id: stations[idx].id, station: stations[idx], minutes: nil,
                isPassed: true, isCurrent: false,
                transfers: transfers(at: stations[idx])
            )
        }
        if dwellIndex != nil {
            cols.append(MetroColumn(
                id: stations[ref].id, station: stations[ref], minutes: nil,
                isPassed: false, isCurrent: true,
                transfers: transfers(at: stations[ref])
            ))
        }
        let markerSlot = CGFloat(previous.count) + (dwellIndex != nil ? 0.5 : 0)

        let upcoming = stations.indices
            .filter { $0 > ref }
            .compactMap { idx -> MetroColumn? in
                let station = stations[idx]
                guard let entry = entries[station.id] else { return nil }
                let arr = entry.arrivalSeconds() ?? entry.departureSeconds()
                return MetroColumn(
                    id: station.id, station: station,
                    minutes: arr.map { max(0, ($0 + delaySec - nowSec + 59) / 60) },
                    isPassed: false, isCurrent: false,
                    transfers: transfers(at: station)
                )
            }
            .prefix(max(0, Self.maxColumns - cols.count))
        cols.append(contentsOf: upcoming)
        return (cols, markerSlot)
    }

    private func transfers(at station: Station) -> [TrainLine] {
        guard !journey.line.isCustom else { return [] }
        let ridden = Set(journey.line.id.split(separator: "+").map(String.init))
        return Array(
            StaticTrainData.trainLines(atStationNamed: station.name)
                .filter { !ridden.contains($0.id) }
                .prefix(3)
        )
    }

    private func hyphenatedCode(_ station: Station) -> String {
        let code = station.stationCode
        let letters = code.prefix(while: \.isLetter)
        let digits = code.drop(while: \.isLetter)
        guard !letters.isEmpty, !digits.isEmpty else { return code }
        return "\(letters)-\(digits)"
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
        let stations = journey.journeyStations
        guard !stations.isEmpty else { return nil }
        let index = state.currentStationIndex ?? state.segmentTo
        return stations[max(0, min(index, stations.count - 1))]
    }

    private var typeName: String {
        journey.service.trainType == .local ? "各駅停車" : journey.service.trainType.displayNameJa
    }

    /// Raw type names are camel-cased ("CommuterRapid") — space them out.
    private var typeNameEn: String {
        journey.service.trainType.rawValue.reduce(into: "") { result, char in
            if char.isUppercase && !result.isEmpty { result.append(" ") }
            result.append(char)
        }
    }

    private var carNumber: Int {
        Int(journey.id.uuid.0 % 10) + 1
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

// MARK: - Direction Marker

private struct DirectionMarker: Shape {
    var pointsLeading = false

    func path(in rect: CGRect) -> Path {
        let notch = rect.width * 0.42
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - notch, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX - notch, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + notch, y: rect.midY))
        p.closeSubpath()
        return pointsLeading ? p.mirroredHorizontally(in: rect) : p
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
