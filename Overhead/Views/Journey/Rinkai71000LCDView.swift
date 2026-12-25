import SwiftUI
import Backbone

struct Rinkai71000LCDView: View {
    @Environment(\.lcdItinerary) private var itinerary
    @Environment(\.lcdCar) private var lcdCar
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    private static let designWidth: CGFloat = 360
    private static let designHeight: CGFloat = designWidth * 9 / 16
    private static let headerHeight: CGFloat = 58
    private static let railHeight: CGFloat = 7
    private static let barFoot: CGFloat = 2
    private static let maxUpcomingStops = 7
    private static let typeGreenTop = Color(hex: "#2F8A76")
    private static let typeGreenBottom = Color(hex: "#48B29C")
    private static let headerBlack = Color(hex: "#17171C")
    private static let markerRed = Color(hex: "#D7000F")
    private static let boxGrayTop = Color(hex: "#FBFBFD")
    private static let boxGrayBottom = Color(hex: "#D3D6DE")
    private static let codeInk = Color(hex: "#1B2233")
    private static let nameRowHeight: CGFloat = 60
    private static let bandHeight: CGFloat = 16
    private static let minuteBox = CGSize(width: 18, height: 13)
    private static let bandTail: CGFloat = 18

    private var railBlue: Color { lineColor.lcdTint(saturation: 1.3, brightness: 0.81) }
    private func bandGradient(_ base: Color) -> LinearGradient {
        LinearGradient(
            colors: [base.lcdTint(saturation: 1.25, brightness: 0.86),
                     base.lcdTint(saturation: 1.3, brightness: 0.56)],
            startPoint: .top, endPoint: .bottom
        )
    }
    private var boardBackground: Color { lineColor.lcdTint(saturation: 0.045, brightness: 0.975) }

    var body: some View {
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let scale = geo.size.width / Self.designWidth
                let language = context.language
                let markerLit = state.currentStationIndex != nil || context.isLit(period: 0.5)
                VStack(spacing: 0) {
                    header(language: language, now: context.date, colonLit: context.isLit(period: 1.0))
                        .frame(height: Self.headerHeight)
                    board(now: context.date, language: language, markerLit: markerLit)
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

    private func header(language: TrainLCDLanguage, now: Date, colonLit: Bool) -> some View {
        VStack(spacing: 0) {
            LinearGradient(
                stops: [
                    .init(color: Self.headerBlack, location: 0),
                    .init(color: railBlue, location: 0.14),
                    .init(color: railBlue, location: 0.86),
                    .init(color: Self.headerBlack, location: 1)
                ],
                startPoint: .leading, endPoint: .trailing
            )
            .frame(height: Self.railHeight)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.white.opacity(0.8))
                    .frame(height: 0.7)
            }
            content(language: language)
                .frame(maxHeight: .infinity)
                .background(Self.headerBlack)
                .overlay(alignment: .topLeading) { typeTag(language: language) }
                .overlay(alignment: .topTrailing) { carBox(language: language) }
                .overlay(alignment: .bottomTrailing) { headerClock(now: now, colonLit: colonLit) }
        }
    }

    private func headerClock(now: Date, colonLit: Bool) -> some View {
        let text = LCDClock.formatter.string(from: now)
        let parts = text.split(separator: ":", maxSplits: 1)
        return HStack(spacing: 0.5) {
            if parts.count == 2 {
                Text(verbatim: String(parts[0]))
                Text(verbatim: ":")
                    .opacity(colonLit ? 1 : 0)
                Text(verbatim: String(parts[1]))
            } else {
                Text(verbatim: text)
            }
        }
        .font(LCDFont.latin(size: 12.5, weight: .bold).monospacedDigit())
        .foregroundColor(.white)
        .padding(.trailing, 6)
        .padding(.bottom, 3)
    }

    private func content(language: TrainLCDLanguage) -> some View {
        let prefix: String? = switch language {
        case .en: "for"
        case .zh: "开往"
        case .ja, .ko: nil
        }
        return HStack(alignment: .bottom, spacing: 7) {
            Text(language.lineName(journey.line))
                .font(language.isLatin ? LCDFont.latin(size: 14, weight: .bold)
                              : LCDFont.gothic(size: 17, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(width: 80, alignment: .leading)
                .padding(.bottom, Self.barFoot)

            Rectangle()
                .fill(railBlue)
                .overlay(Rinkai71000BarOutline().stroke(Color.white.opacity(0.55), lineWidth: 0.6))
                .frame(width: 13)
                .frame(maxHeight: .infinity)
                .padding(.top, 7)

            HStack(alignment: .bottom, spacing: 6) {
                if let destination = journey.destinationStation,
                   !destination.stationCode.isEmpty {
                    VStack(spacing: 1) {
                        if let prefix {
                            Text(verbatim: prefix)
                                .font(language.isLatin ? LCDFont.latin(size: 10, weight: .bold)
                                              : LCDFont.gothic(size: 10, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                        }
                        scaledStationBadge(destination, dimension: 24)
                    }
                    .padding(.bottom, 2)
                } else if let prefix {
                    Text(verbatim: prefix)
                        .font(language.isLatin ? LCDFont.latin(size: 12, weight: .bold)
                                      : LCDFont.gothic(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.bottom, 4)
                }
                HStack(alignment: .firstTextBaseline, spacing: language.isLatin ? 5 : 8) {
                    HorizontallySquashed(maxWidth: 122, alignment: .leading) {
                        Text(language.destinationName(journey))
                            .font(language.isLatin ? LCDFont.latin(size: 26, weight: .bold)
                                          : LCDFont.gothic(size: 30, weight: .heavy))
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                    .frame(height: 33)
                    if prefix == nil {
                        Text(verbatim: language.destinationSuffix(japanese: "行"))
                            .font(LCDFont.gothic(size: 17, weight: .heavy))
                            .foregroundColor(.white)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.trailing, 42)
            .padding(.bottom, Self.barFoot)
        }
        .padding(.leading, 6)
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func typeTag(language: TrainLCDLanguage) -> some View {
        let plate = UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4)
        return Text(language.typeName(journey.displayTrainType(at: state)))
            .font(language.isLatin ? LCDFont.latin(size: 10, weight: .bold)
                          : LCDFont.gothic(size: 12, weight: .bold))
            .foregroundColor(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .fixedSize()
            .padding(.horizontal, 5)
            .frame(height: 17)
            .background(plate.fill(LinearGradient(
                colors: [Self.typeGreenTop, Self.typeGreenBottom],
                startPoint: .top, endPoint: .bottom
            )))
            .overlay(Rinkai71000CarPlateOutline(radius: 4).stroke(Color.white.opacity(0.8), lineWidth: 0.7))
            .padding(.leading, 6)
    }

    private func carBox(language: TrainLCDLanguage) -> some View {
        let plate = UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4)
        let suffix = language == .zh ? "号车厢" : language.carLabel
        return HStack(alignment: .center, spacing: 2) {
            if language.isLatin {
                VStack(alignment: .trailing, spacing: -1.5) {
                    Text(verbatim: "Car")
                    Text(verbatim: "No.")
                }
                .font(LCDFont.latin(size: 6.5, weight: .bold))
            }
            Text(verbatim: "\(lcdCar.number)")
                .font(LCDFont.latin(size: 15, weight: .bold))
            if !language.isLatin {
                Text(verbatim: suffix)
                    .font(LCDFont.gothic(size: 8.5, weight: .bold))
                    .offset(y: 1.5)
            }
        }
        .foregroundColor(.white)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 5)
        .frame(height: 18)
        .background(
            plate.fill(LinearGradient(
                colors: [Self.headerBlack, Color(hex: "#3E3E48")],
                startPoint: .top, endPoint: .bottom
            ))
        )
        .overlay(Rinkai71000CarPlateOutline(radius: 4).stroke(Color.white.opacity(0.8), lineWidth: 0.7))
        .padding(.trailing, 5)
    }

    private func board(now: Date, language: TrainLCDLanguage, markerLit: Bool) -> some View {
        let routeJourney = itinerary?.journey ?? journey
        let (columns, markerSlot) = stops(now: now)
        let colWidth = (Self.designWidth - 16 - Self.bandTail) / CGFloat(max(columns.count, 1))
        let markerCenter = markerSlot * colWidth

        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(columns) { col in
                    columnName(col.station, language: language)
                        .frame(width: colWidth, height: Self.nameRowHeight, alignment: .center)
                        .opacity(col.isPassed ? 0.4 : 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: rowAlignment)

            HStack(spacing: 0) {
                ForEach(columns) { col in
                    Text(hyphenatedCode(col.station.stationCode))
                        .font(LCDFont.latin(size: 7.5, weight: .bold))
                        .foregroundColor(Self.codeInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(width: colWidth, height: 11)
                        .opacity(col.isPassed ? 0.4 : 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: rowAlignment)

            band(columns: columns, routeJourney: routeJourney, colWidth: colWidth,
                 markerCenter: markerCenter, markerLit: markerLit)

            HStack(alignment: .top, spacing: 0) {
                ForEach(columns) { col in
                    transferList(col.transfers, language: language)
                        .frame(width: colWidth, alignment: .topLeading)
                        .opacity(col.isPassed ? 0.4 : 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: rowAlignment)
            .padding(.top, 2)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, 8)
        .padding(.top, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(boardBackground)
        .overlay(alignment: .bottomTrailing) {
            Text(verbatim: "のりかえ、待合せ時間は含まれません。電車により多少時間が異なります。")
                .font(LCDFont.gothic(size: 5.5))
                .foregroundColor(Self.codeInk)
                .padding(.trailing, 4)
                .padding(.bottom, 2)
        }
    }

    private var rowAlignment: Alignment { orientation == .right ? .trailing : .leading }

    private func band(columns: [LCDStop], routeJourney: Journey, colWidth: CGFloat,
                      markerCenter: CGFloat, markerLit: Bool) -> some View {
        let flipped = orientation == .right
        let runWidth = colWidth * CGFloat(max(columns.count, 1))
        let passedGradient = LinearGradient(
            colors: [Color(hex: "#A5AAB4"), Color(hex: "#7A7F8A")],
            startPoint: .top, endPoint: .bottom
        )

        return ZStack(alignment: flipped ? .trailing : .leading) {
            ZStack(alignment: .leading) {
                SegmentedBand(
                    segments: LCDBandSegments.of(columns.map(\.station), on: routeJourney,
                                                 fallback: lineColor,
                                                 columnWidth: colWidth,
                                                 origin: flipped ? Self.bandTail : 0,
                                                 travelsForward: !flipped),
                    fallback: lineColor
                ) { color in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(bandGradient(color))
                        .frame(maxWidth: .infinity)
                        .frame(height: Self.bandHeight)
                }
                if flipped {
                    Rectangle()
                        .fill(passedGradient)
                        .frame(width: max(0, runWidth - markerCenter), height: Self.bandHeight)
                        .offset(x: Self.bandTail + markerCenter)
                } else {
                    Rectangle()
                        .fill(passedGradient)
                        .frame(width: max(0, markerCenter), height: Self.bandHeight)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .shadow(color: .black.opacity(0.24), radius: 1, x: 0, y: 1)

            HStack(spacing: 0) {
                ForEach(columns) { col in
                    Group {
                        if col.isPassed {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 7, height: 7)
                        } else if col.isCurrent {
                            currentStationBox
                        } else {
                            minuteBox(col, showsUnit: col.id == farthestId(in: columns))
                        }
                    }
                    .frame(width: colWidth, height: Self.bandHeight)
                }
            }
            .frame(width: runWidth, alignment: flipped ? .trailing : .leading)

            if !columns.contains(where: \.isCurrent) {
                marker(lit: markerLit)
                    .offset(x: flipped ? markerCenter - runWidth + 8 : markerCenter - 8)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.bandHeight)
    }

    private var currentStationBox: some View {
        let pointsTrailing = orientation != .right
        return ZStack {
            Rectangle()
                .fill(.white)
                .overlay(Rectangle().strokeBorder(Self.codeInk.opacity(0.28), lineWidth: 0.5))
                .frame(width: Self.minuteBox.width, height: Self.minuteBox.height)
            Rinkai71000TravelChevron(pointsTrailing: pointsTrailing)
                .fill(LinearGradient(colors: [Color(hex: "#F21B24"), Self.markerRed],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: Self.minuteBox.width - 2, height: Self.minuteBox.height - 1)
        }
    }

    private func minuteBox(_ col: LCDStop, showsUnit: Bool) -> some View {
        let unitLeading = showsUnit && orientation == .right
        let unitTrailing = showsUnit && orientation != .right
        return HStack(spacing: 0) {
            if unitLeading {
                Text(verbatim: "分")
                    .font(LCDFont.gothic(size: 9, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 13)
            }
            ZStack {
                Rectangle()
                    .fill(LinearGradient(
                        colors: [Self.boxGrayTop, Self.boxGrayBottom],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .overlay(Rectangle().strokeBorder(Self.codeInk.opacity(0.28), lineWidth: 0.5))
                    .frame(width: Self.minuteBox.width, height: Self.minuteBox.height)
                if let minutes = col.minutes {
                    Text(verbatim: "\(minutes)")
                        .font(LCDFont.latin(size: 12.5, weight: .bold))
                        .foregroundColor(Self.codeInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(width: Self.minuteBox.width - 2)
                }
            }
            if unitTrailing {
                Text(verbatim: "分")
                    .font(LCDFont.gothic(size: 9, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 13)
            }
        }
        // The 分 rides the band beside the last plate, off its own column.
        .offset(x: unitLeading ? -6.5 : unitTrailing ? 6.5 : 0)
    }

    private func marker(lit: Bool) -> some View {
        let pointsTrailing = orientation != .right
        let top = lit ? Color(hex: "#F21B24") : Color(hex: "#9B1018")
        let bottom = lit ? Self.markerRed : Color(hex: "#6B090F")
        return Rinkai71000TravelChevron(pointsTrailing: pointsTrailing)
            .fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
            .overlay(Rinkai71000TravelChevron(pointsTrailing: pointsTrailing)
                .stroke(Color.white, lineWidth: 1.2))
            .frame(width: 16, height: Self.bandHeight + 2)
    }

    private func columnName(_ station: Station, language: TrainLCDLanguage) -> some View {
        HStack(alignment: .center, spacing: 1) {
            VerticalStationName(name: station.name, fontSize: 13, charBox: 12,
                                availableHeight: Self.nameRowHeight, color: .black,
                                columnAnchor: .top, justifiedSingle: true, gothic: true)
                .frame(height: Self.nameRowHeight, alignment: .top)
            let reading = language == .en ? station.nameZhHans : station.nameKo
            if !reading.isEmpty {
                VerticalStationName(name: reading, fontSize: 5.5, weight: .medium, charBox: 6,
                                    availableHeight: Self.nameRowHeight,
                                    color: Self.codeInk.opacity(0.8),
                                    columnAnchor: .top, gothic: true)
                    .frame(height: Self.nameRowHeight, alignment: .center)
            }
        }
    }

    private func transferList(_ lines: [TrainLine], language: TrainLCDLanguage) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(lines) { line in
                LCDTransferLineName(name: language.lineName(line), fontSize: 6,
                                    symbol: line.lineSymbol, badgeColor: line.color,
                                    badgeStyleId: line.badgeStyleId,
                                    badgeLineId: line.id, color: Self.codeInk)
            }
        }
        .padding(.horizontal, 1)
        .padding(.top, 1)
    }

    private struct LCDStop: Identifiable {
        let id: String
        let station: Station
        let minutes: Int?
        let isCurrent: Bool
        let isPassed: Bool
        let transfers: [TrainLine]
    }

    private func stops(now: Date) -> ([LCDStop], CGFloat) {
        let routeJourney = itinerary?.journey ?? journey
        let routeState = itinerary?.state ?? state
        let stations = routeJourney.journeyStations
        guard !stations.isEmpty else { return ([], 0) }
        let entries = Dictionary(
            routeJourney.journeyTimetable.map { ($0.stationId, $0) },
            uniquingKeysWith: { a, _ in a }
        )
        let dwellIndex = routeState.currentStationIndex.map { max(0, min($0, stations.count - 1)) }
        let ref = dwellIndex ?? max(0, min(routeState.segmentFrom, stations.count - 1))
        let nowSec = routeJourney.railSeconds(at: now)
        let delaySec = routeState.delayMinutes * 60

        let upcoming = stations[(ref + 1)...]
            .compactMap { station -> LCDStop? in
                guard let entry = entries[station.id] else { return nil }
                let arrival = entry.arrivalSeconds() ?? entry.departureSeconds()
                return LCDStop(
                    id: station.id,
                    station: station,
                    minutes: arrival.map { max(0, ($0 + delaySec - nowSec + 59) / 60) },
                    isCurrent: false,
                    isPassed: false,
                    transfers: transfers(at: station, on: routeJourney)
                )
            }
            .prefix(Self.maxUpcomingStops)

        var columns: [LCDStop] = []
        if dwellIndex != nil {
            columns.append(LCDStop(
                id: stations[ref].id, station: stations[ref], minutes: nil,
                isCurrent: true, isPassed: false, transfers: transfers(at: stations[ref], on: routeJourney)
            ))
        }
        columns.append(contentsOf: upcoming)
        let markerSlot = dwellIndex != nil ? 0.5 : CGFloat(0)

        let passedUpper = dwellIndex != nil ? ref : ref + 1
        let deficit = Self.maxUpcomingStops + 1 - columns.count
        var leading: [LCDStop] = []
        if deficit > 0 {
            leading = stations[..<passedUpper]
                .filter { entries[$0.id] != nil }
                .suffix(deficit)
                .map { station in
                    LCDStop(id: station.id, station: station, minutes: nil,
                            isCurrent: false, isPassed: true,
                            transfers: transfers(at: station, on: routeJourney))
                }
        }
        let all = leading + columns
        let slot = CGFloat(leading.count) + markerSlot

        if orientation == .right {
            return (all.reversed(), CGFloat(all.count) - slot)
        }
        return (all, slot)
    }

    private func farthestId(in columns: [LCDStop]) -> String? {
        orientation == .right ? columns.first?.id : columns.last?.id
    }

    private func transfers(at station: Station, on routeJourney: Journey) -> [TrainLine] {
        guard !routeJourney.line.isCustom else { return [] }
        let ridden = Set(routeJourney.line.id.split(separator: "+").map(String.init))
        return Array(
            StaticTrainData.trainLines(atStationId: station.id)
                .filter { !ridden.contains($0.id) }
                .prefix(3)
        )
    }

    private func hyphenatedCode(_ code: String) -> String {
        guard let split = code.firstIndex(where: \.isNumber), split != code.startIndex else {
            return code
        }
        return code[..<split] + "-" + code[split...]
    }

    @ViewBuilder
    private func scaledStationBadge(_ station: Station, dimension: CGFloat) -> some View {
        StationNumberBadge(
            code: station.stationCode,
            color: LCDBandSegments.color(station, on: journey, fallback: lineColor),
            size: .regular,
            stationName: station.name,
            styleOverride: journey.line.badgeStyleId,
            lineId: journey.line.id
        )
        .scaleEffect(dimension / 28)
        .frame(width: dimension, height: dimension)
    }
}

private struct Rinkai71000BarOutline: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return p
    }
}

private struct Rinkai71000CarPlateOutline: Shape {
    var radius: CGFloat = 4

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - radius))
        p.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.maxY),
                       control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - radius),
                       control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return p
    }
}

private struct Rinkai71000TravelChevron: Shape {
    var pointsTrailing = true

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
        return pointsTrailing ? p : p.mirroredHorizontally(in: rect)
    }
}

private extension Color {
    func lcdTint(saturation satFactor: CGFloat, brightness: CGFloat) -> Color {
        #if canImport(UIKit)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: h,
                     saturation: min(1, max(0, s * satFactor)),
                     brightness: min(1, max(0, brightness)),
                     opacity: a)
        #else
        return self
        #endif
    }
}
