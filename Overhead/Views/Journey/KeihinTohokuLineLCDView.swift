import SwiftUI
import Backbone

// MARK: - Keihin-Tohoku Line LCD View

/// Simulation of the E235-series in-car LCD (16:9), Joban-style stop progression.
struct KeihinTohokuLineLCDView: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    /// LCD chrome color (type text, band, car box); badges keep `lineColor`.
    // Fixed design canvas, scaled to available width.
    private static let designWidth: CGFloat = 360
    private static let designHeight: CGFloat = designWidth * 9 / 16
    private static let headerHeight: CGFloat = designHeight * 0.3
    private static let maxUpcomingStops = 7
    private static let barGray = Color(hex: "#B3B6BB")
    private static let passedBandGray = Color(hex: "#8E9196")
    private static let passedOpacity: CGFloat = 0.4
    private static let markerGreenLight = Color(hex: "#58CB42")
    private static let markerGreenDark = Color(hex: "#1D981A")

    var body: some View {
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let scale = geo.size.width / Self.designWidth
                let language = context.language
                let markerLit = state.currentStationIndex != nil || context.isLit(period: 0.5)
                VStack(spacing: 0) {
                    header(language: language)
                        .frame(height: Self.headerHeight)
                    progression(now: context.date, language: language, markerLit: markerLit)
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

    // MARK: - Header (gray bar)

    private func header(language: TrainLCDLanguage) -> some View {
        VStack(spacing: 1) {
            Text(destinationLabel(language: language))
                .font(language.isLatin ? LCDFont.latin(size: 11, weight: .bold)
                              : LCDFont.gothic(size: 11, weight: .bold))
                .foregroundColor(.black)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: Self.boxWidth, height: 12, alignment: .leading)
            stationBox(language: language)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 2)
        .overlay(alignment: .topLeading) {
            outlinedType(language: language)
                .padding(.top, 4)
                .padding(.leading, 7)
        }
        .overlay(alignment: .topTrailing) {
            carColumn(language: language)
                .padding(.top, 4)
                .padding(.trailing, 7)
        }
        .background(
            LinearGradient(
                stops: [
                    .init(color: Color(hex: "#C8CCD2"), location: 0.0),
                    .init(color: Self.barGray, location: 0.55),
                    .init(color: Color(hex: "#9DA1A8"), location: 1.0),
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
        if language.isLatin {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(typeNameEn.split(separator: " ").map(String.init).enumerated()), id: \.offset) { _, word in
                    outlinedText(word, size: 12, isLatin: true)
                }
            }
        } else {
            let localized = language.typeName(ja: typeName, en: typeNameEn)
            let chars = Array(localized)
            let lines = stride(from: 0, to: chars.count, by: 2).map {
                String(chars[$0..<min($0 + 2, chars.count)])
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    outlinedText(line, size: 15, isLatin: false)
                }
            }
        }
    }

    private func outlinedText(_ text: String, size: CGFloat, isLatin: Bool = false) -> some View {
        let font = isLatin ? LCDFont.latin(size: size, weight: .bold) : LCDFont.gothic(size: size, weight: .heavy)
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
                .foregroundColor(lineColor)
        }
    }

    private static let boxHeight: CGFloat = 44
    private static let boxWidth: CGFloat = 190

    /// White box: badge docked left, name spread across the rest.
    private func stationBox(language: TrainLCDLanguage) -> some View {
        HStack(spacing: 0) {
            if let station = headlineStation {
                if !station.stationCode.isEmpty {
                    scaledStationBadge(station, dimension: Self.boxHeight - 9)
                        .padding(4.5)
                }
                if language.isLatin {
                    HorizontallySquashed {
                        Text(language.name(station))
                            .font(LCDFont.latin(size: 25, weight: .heavy))
                            .foregroundColor(.black)
                            .lineLimit(1)
                    }
                    // The Latin line box hangs a descender's worth of space below
                    // the caps, so centering the box leaves the name riding high.
                    .offset(y: 2)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity)
                } else {
                    spreadName(language.name(station))
                        .padding(.horizontal, 20)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(width: Self.boxWidth, height: Self.boxHeight)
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

    /// Characters spread across the box; long names squash horizontally to
    /// stay on one line.
    private func spreadName(_ name: String) -> some View {
        let chars = Array(name)
        let size: CGFloat = chars.count <= 4 ? 27 : 18
        return SpreadSquashName(chars: chars, size: size, gothic: true)
    }

    private func carColumn(language: TrainLCDLanguage) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: "\(carNumber)")
                .font(.system(size: 15, weight: .heavy))
                .foregroundColor(lineColor)
                .frame(width: 26, height: 20)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 2))
            Text(verbatim: language.carLabel)
                .font(LCDFont.gothic(size: 8, weight: .bold))
                .foregroundColor(.black)
        }
    }

    // MARK: - Progression (white area, Joban-style)

    private func progression(now: Date, language: TrainLCDLanguage, markerLit: Bool) -> some View {
        let (columns, markerSlot) = stops(now: now)
        let colWidth = (Self.designWidth - 20) / CGFloat(max(columns.count, 1))
        let totalWidth = colWidth * CGFloat(max(columns.count, 1))
        let markerCenter = markerSlot * colWidth
        let bandSheen = LinearGradient(
            stops: [
                .init(color: .white.opacity(0.24), location: 0.0),
                .init(color: .white.opacity(0.05), location: 0.45),
                .init(color: .black.opacity(0.08), location: 0.52),
                .init(color: .black.opacity(0.18), location: 1.0),
            ],
            startPoint: .top, endPoint: .bottom
        )

        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(columns) { col in
                    columnName(col.station, language: language, colWidth: colWidth)
                        .frame(width: colWidth, height: 52, alignment: .bottom)
                        .opacity(col.isPassed ? Self.passedOpacity : 1)
                }
            }

            // Station codes horizontally under the names, not badges.
            HStack(spacing: 0) {
                ForEach(columns) { col in
                    Text(hyphenatedCode(col.station))
                        .font(.system(size: 6.5, weight: .heavy))
                        .foregroundColor(.black)
                        .frame(width: colWidth, height: 8)
                        .opacity(col.isPassed ? Self.passedOpacity : 1)
                }
            }

            ZStack(alignment: .leading) {
                ZStack(alignment: .leading) {
                    SegmentedBand(
                        segments: LCDBandSegments.of(columns.map(\.station), fallback: lineColor,
                                                     columnWidth: colWidth,
                                                     // The band overhangs its tail end by 10.
                                                     origin: orientation == .right ? 10 : 0,
                                                     travelsForward: orientation == .right),
                        fallback: lineColor
                    ) { color in
                        YamanoteArrowBandShape(tipOnTrailing: orientation == .right)
                            .fill(color)
                            .overlay(YamanoteArrowBandShape(tipOnTrailing: orientation == .right).fill(bandSheen))
                            .frame(height: 17)
                    }
                    .padding(orientation == .right ? .leading : .trailing, -10)

                    // Passed section behind the train turns metallic gray.
                    if orientation == .right {
                        Rectangle()
                            .fill(Self.passedBandGray)
                            .overlay(bandSheen)
                            .frame(width: max(0, markerCenter + 10), height: 17)
                            .offset(x: -10)
                    } else {
                        Rectangle()
                            .fill(Self.passedBandGray)
                            .overlay(bandSheen)
                            .frame(width: max(0, totalWidth + 10 - markerCenter), height: 17)
                            .offset(x: markerCenter)
                    }
                }
                .compositingGroup()
                .shadow(color: .black.opacity(0.2), radius: 1, x: 0, y: 1)
                HStack(spacing: 0) {
                    ForEach(columns) { col in
                        Group {
                            if col.isCurrent {
                                Color.clear
                            } else {
                                minuteBox(col)
                            }
                        }
                        .frame(width: colWidth)
                        .opacity(col.isPassed ? Self.passedOpacity : 1)
                    }
                }
                currentMarker(lit: markerLit)
                    .offset(x: markerCenter - 27 / 2)
            }
            .frame(height: 21)
            .overlay(alignment: orientation == .right ? .leading : .trailing) {
                Text(verbatim: language.isLatin ? "(min)" : "（\(language.minuteLabel)）")
                    .font(language.isLatin ? LCDFont.latin(size: 6, weight: .bold)
                                  : LCDFont.gothic(size: 6.5, weight: .bold))
                    .foregroundColor(.white)
                    .offset(x: orientation == .right ? -9 : 9)
            }

            HStack(alignment: .top, spacing: 0) {
                ForEach(columns) { col in
                    transferList(col.transfers, language: language)
                        .frame(width: colWidth, alignment: .topLeading)
                        .opacity(col.isPassed ? Self.passedOpacity : 1)
                }
            }
            .padding(.top, 3)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, 10)
        .padding(.top, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        .overlay(alignment: .bottomTrailing) {
            Text(verbatim: "時刻は目安であり、実際とは異なる場合があります。")
                .font(LCDFont.gothic(size: 6))
                .foregroundColor(.black.opacity(0.55))
                .padding(.trailing, 5)
                .padding(.bottom, 2)
        }
    }

    // Long names squash vertically; mixed kanji/katakana names split into
    // parallel columns with the shorter part spaced out, like the real display.
    @ViewBuilder
    private func columnName(_ station: Station, language: TrainLCDLanguage, colWidth: CGFloat) -> some View {
        if language.isLatin {
            AngledEnglishStationName(name: language.name(station), fontSize: 9,
                                     width: colWidth, height: 52,
                                     mirrored: orientation == .right)
        } else {
            VerticalStationName(name: language.name(station), fontSize: 11, charBox: 12,
                                availableHeight: 52, color: .black,
                                columnAnchor: .bottom, gothic: true)
        }
    }

    /// Minute-count box (E235 uses boxes, not the E233's circles).
    private func minuteBox(_ col: LCDStop) -> some View {
        ZStack {
            Rectangle()
                .fill(Color.white)
                .overlay(Rectangle().strokeBorder(Color.black.opacity(0.22), lineWidth: 0.5))
                .frame(width: 16, height: 13)
            if let minutes = col.minutes {
                Text(verbatim: "\(minutes)")
                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                    .foregroundColor(.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 14.5)
            }
        }
    }

    /// Position marker — green with the real display's top/bottom gradient and a
    /// black outline; pulses gently while moving between stops.
    private func currentMarker(lit: Bool) -> some View {
        let flipped = orientation == .right
        let top = lit ? Self.markerGreenLight : Color(hex: "#369426")
        let bottom = lit ? Self.markerGreenDark : Color(hex: "#126110")
        return YamanoteArrowBandShape(tipOnTrailing: flipped)
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: top, location: 0),
                        .init(color: top, location: 0.5),
                        .init(color: bottom, location: 0.72),
                        .init(color: bottom, location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .overlay(YamanoteArrowBandShape(tipOnTrailing: flipped).stroke(Color.black, lineWidth: 1.5))
            .frame(width: 24, height: 18)
    }

    /// Service destination shown above the station box.
    private func destinationLabel(language: TrainLCDLanguage) -> String {
        let name = language.destinationName(journey)
        switch language {
        case .ja: return "\(name)　行"
        case .en: return "for \(name)"
        case .zh: return "开往\(name)"
        case .ko: return "\(name)행"
        }
    }

    private func transferList(_ lines: [TrainLine], language: TrainLCDLanguage) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(lines) { line in
                LCDTransferLineName(name: language.lineName(line), fontSize: 6.5,
                                    symbol: line.lineSymbol, badgeColor: line.color,
                                    badgeStyleId: line.badgeStyleId,
                                    badgeLineId: line.id)
            }
        }
        .padding(.horizontal, 1)
        .padding(.top, 1)
    }

    // MARK: - Data

    private struct LCDStop: Identifiable {
        let id: String
        let station: Station
        let minutes: Int?    // nil for the current column (marker) and passed stops
        let isCurrent: Bool
        let isPassed: Bool
        let transfers: [TrainLine]
    }

    /// Columns and the marker slot (in column-widths from the leading edge).
    private func stops(now: Date) -> ([LCDStop], CGFloat) {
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

        let upcoming = stations[(ref + 1)...]
            .compactMap { station -> LCDStop? in
                guard let entry = entries[station.id] else { return nil }
                let arr = entry.arrivalSeconds() ?? entry.departureSeconds()
                return LCDStop(
                    id: station.id,
                    station: station,
                    minutes: arr.map { max(0, ($0 + delaySec - nowSec + 59) / 60) },
                    isCurrent: false,
                    isPassed: false,
                    transfers: transfers(at: station)
                )
            }
            .prefix(Self.maxUpcomingStops)

        var columns = Array(upcoming.reversed())
        let upcomingCount = columns.count

        if dwellIndex != nil {
            columns.append(LCDStop(
                id: stations[ref].id, station: stations[ref], minutes: nil,
                isCurrent: true, isPassed: false, transfers: transfers(at: stations[ref])
            ))
        }
        let markerSlot = CGFloat(upcomingCount) + (dwellIndex != nil ? 0.5 : 0)

        let passedUpper = dwellIndex != nil ? ref : ref + 1
        let deficit = Self.maxUpcomingStops + 1 - columns.count
        if deficit > 0 {
            let passed = stations[..<passedUpper]
                .filter { entries[$0.id] != nil }
                .suffix(deficit)
                .reversed()
                .map { station in
                    LCDStop(
                        id: station.id, station: station, minutes: nil,
                        isCurrent: false, isPassed: true,
                        transfers: transfers(at: station)
                    )
                }
            columns.append(contentsOf: passed)
        }

        if orientation == .right {
            return (columns.reversed(), CGFloat(columns.count) - markerSlot)
        }
        return (columns, markerSlot)
    }

    /// Other lines serving the same station, excluding the ridden line(s).
    private func transfers(at station: Station) -> [TrainLine] {
        guard !journey.line.isCustom else { return [] }
        let ridden = Set(journey.line.id.split(separator: "+").map(String.init))
        return Array(
            StaticTrainData.trainLines(atStationNamed: station.name)
                .filter { !ridden.contains($0.id) }
                .prefix(3)
        )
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

    private var typeNameEn: String {
        journey.service.trainType.rawValue.reduce(into: "") { result, char in
            if char.isUppercase && !result.isEmpty { result.append(" ") }
            result.append(char)
        }
    }

    /// "JY28" → "JY-28", matching the code style under the names.
    private func hyphenatedCode(_ station: Station) -> String {
        let code = station.stationCode
        let letters = code.prefix(while: \.isLetter)
        let digits = code.drop(while: \.isLetter)
        guard !letters.isEmpty, !digits.isEmpty else { return code }
        return "\(letters)-\(digits)"
    }

    /// Stable 1...10 derived from the journey ID (no real car data).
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

// MARK: - Shapes

/// Horizontal band with an arrow tip on the leading edge (or trailing when `tipOnTrailing`).
private struct YamanoteArrowBandShape: Shape {
    var tipOnTrailing = false

    func path(in rect: CGRect) -> Path {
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
