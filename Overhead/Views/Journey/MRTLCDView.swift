import SwiftUI
import Backbone

// MARK: - MRT LCD View (Singapore STARiS 2.0 — C151B / C151C)

/// Faithful simulation of the SMRT STARiS 2.0 over-door LCD (C151B / C151C),
/// matched to Wikimedia Commons references (STARiS_2.0.jpg, EW11 Lavender, NS20 Novena):
/// - In transit: dark charcoal/black full-bleed canvas, 4-orb glossy horizontal pipe
///   (glossy green passed orbs on silver-white pipe, enlarged orb blinking white ↔ red
///   on the next station, glossy line-colored upcoming orbs on line-colored pipe),
///   lower-left "NEXT STATION" over inline `[CODE] STATION NAME`, and lower-right
///   yellow "Train ends at" + `[CODE] Terminus`.
/// - Dwelling: iconic light silver-mist station arrival card (`[CODE]` over large
///   dark-charcoal station name, matching the NS20 Novena display).
struct MRTLCDView: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    private static let designWidth: CGFloat = 360
    private static let designHeight: CGFloat = designWidth * 9 / 16
    private static let maxOrbs = 4

    private static let bgTop = Color(hex: "#1B1E25")
    private static let bgBottom = Color(hex: "#090B0E")
    private static let passedGreen = Color(hex: "#28C764")
    private static let nextRed = Color(hex: "#E12D43")
    private static let headlineCoral = Color(hex: "#E84552")
    private static let trainEndsYellow = Color(hex: "#E5D85C")

    var body: some View {
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let scale = geo.size.width / Self.designWidth
                let language = context.language
                let phase = LCDPhase.of(journey: journey, state: state, now: context.date)
                let blinkWhite = context.isLit(period: 0.5)

                Group {
                    if phase == .dwelling {
                        dwellingCard(language: language)
                    } else {
                        inTransitView(language: language, phase: phase, blinkWhite: blinkWhite)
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

    // MARK: - In-Transit View (Dark Glossy Pipe + 4 Orbs)

    private func inTransitView(language: TrainLCDLanguage, phase: LCDPhase,
                               blinkWhite: Bool) -> some View {
        VStack(spacing: 0) {
            orbTrack(language: language, blinkWhite: blinkWhite)
                .frame(height: Self.designHeight * 0.56)
            lowerPanel(language: language, phase: phase)
                .frame(maxHeight: .infinity)
        }
        .background(
            LinearGradient(
                stops: [
                    .init(color: Self.bgTop, location: 0.0),
                    .init(color: Color(hex: "#11141A"), location: 0.52),
                    .init(color: Self.bgBottom, location: 1.0),
                ],
                startPoint: .top, endPoint: .bottom
            )
        )
    }

    private func orbTrack(language: TrainLCDLanguage, blinkWhite: Bool) -> some View {
        let (stops, focusSlot) = fourStopModel
        let travelsRight = orientation == .right
        let pipeHeight: CGFloat = 14

        return GeometryReader { geo in
            let count = max(stops.count, 1)
            let slotStep = geo.size.width / CGFloat(count)
            let focusX = (CGFloat(focusSlot) + 0.5) * slotStep
            let pipeY = geo.size.height * 0.43

            let passedPipe = LinearGradient(
                stops: [
                    .init(color: Color(hex: "#8F96A3"), location: 0.0),
                    .init(color: Color(hex: "#F2F5F9"), location: 0.35),
                    .init(color: Color.white, location: 0.5),
                    .init(color: Color(hex: "#B8C0CC"), location: 0.85),
                    .init(color: Color(hex: "#6E7582"), location: 1.0),
                ],
                startPoint: .top, endPoint: .bottom
            )
            let activePipe = LinearGradient(
                stops: [
                    .init(color: Self.nextRed.opacity(0.65), location: 0.0),
                    .init(color: Self.nextRed, location: 0.25),
                    .init(color: Color.white.opacity(0.9), location: 0.5),
                    .init(color: Self.nextRed, location: 0.75),
                    .init(color: Self.nextRed.opacity(0.55), location: 1.0),
                ],
                startPoint: .top, endPoint: .bottom
            )

            ZStack {
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(travelsRight ? passedPipe : activePipe)
                        .frame(width: max(0, focusX), height: pipeHeight)
                    Rectangle()
                        .fill(travelsRight ? activePipe : passedPipe)
                        .frame(width: max(0, geo.size.width - focusX), height: pipeHeight)
                }
                .position(x: geo.size.width / 2, y: pipeY)
                .shadow(color: .black.opacity(0.55), radius: 3, x: 0, y: 2)

                ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                    let cx = (CGFloat(index) + 0.5) * slotStep
                    orbCircle(stop: stop, blinkWhite: blinkWhite)
                        .position(x: cx, y: pipeY)
                    orbLabel(stop: stop, language: language, colWidth: slotStep)
                        .position(x: cx, y: pipeY + 33)
                }
            }
        }
    }

    private func orbCircle(stop: OrbStop, blinkWhite: Bool) -> some View {
        let isFocus = stop.role == .focus
        let diameter: CGFloat = isFocus ? 44 : 31

        return ZStack {
            switch stop.role {
            case .focus:
                // Solid circle alternating white-lit ↔ crimson-red with slight white outline
                let fill = blinkWhite ? Color.white : Self.nextRed
                Circle()
                    .fill(fill.opacity(0.26))
                    .frame(width: diameter + 10, height: diameter + 10)
                    .blur(radius: 3)
                shadedCircle(fill, diameter: diameter)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.2))

            case .passed:
                // Solid green circle with slight white outline
                shadedCircle(Self.passedGreen, diameter: diameter)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))

            case .upcoming:
                // Solid STARiS red circle with slight white outline (red ahead even on green lines)
                shadedCircle(Self.nextRed, diameter: diameter)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
            }
        }
    }

    private func shadedCircle(_ color: Color, diameter: CGFloat) -> some View {
        Circle()
            .fill(color)
            .overlay(
                Circle().fill(LinearGradient(colors: [.white.opacity(0.22), .black.opacity(0.14)],
                                             startPoint: .top, endPoint: .bottom))
            )
            .frame(width: diameter, height: diameter)
    }

    private func orbLabel(stop: OrbStop, language: TrainLCDLanguage, colWidth: CGFloat) -> some View {
        let isFocus = stop.role == .focus
        let rawName = language.name(stop.station)
        let label = language.isLatin ? rawName.uppercased() : rawName

        return Text(label)
            .font(language.isLatin
                  ? LCDFont.latin(size: isFocus ? 10.5 : 8, weight: .bold)
                  : LCDFont.gothic(size: isFocus ? 10.5 : 8, weight: .bold))
            .foregroundColor(isFocus ? .white : .white.opacity(0.72))
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .frame(width: colWidth - 6)
            .shadow(color: .black.opacity(0.85), radius: 1, x: 0, y: 1)
    }

    // MARK: - Lower Panel ("NEXT STATION" + inline `[CODE] NAME` left, "Train ends at" right)

    private func lowerPanel(language: TrainLCDLanguage, phase: LCDPhase) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            // Left: NEXT STATION above `[CODE] STATION NAME` (matching EW11 Lavender)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: phaseLabel(phase, language: language))
                    .font(language.isLatin ? LCDFont.latin(size: 9.5, weight: .bold)
                                  : LCDFont.gothic(size: 9.5, weight: .bold))
                    .tracking(language.isLatin ? 0.5 : 0)
                    .foregroundColor(.white.opacity(0.9))
                    .padding(.leading, headlineStation?.stationCode.isEmpty == false ? 26 : 0)

                if let station = headlineStation {
                    let raw = language.name(station)
                    let display = language.isLatin ? raw.uppercased() : raw
                    HStack(alignment: .center, spacing: 6) {
                        if !station.stationCode.isEmpty {
                            scaledStationBadge(station, dimension: 20)
                        }
                        HorizontallySquashed(maxWidth: 175, alignment: .leading) {
                            Text(display)
                                .font(language.isLatin ? LCDFont.latin(size: 22, weight: .bold)
                                              : LCDFont.gothic(size: 22, weight: .heavy))
                                .foregroundColor(Self.headlineCoral)
                                .lineLimit(1)
                        }
                        .frame(height: 25)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Right: "Train ends at" in yellow + station badge + Terminus
            VStack(alignment: .trailing, spacing: 3) {
                Text(verbatim: trainEndsLabel(language: language))
                    .font(language.isLatin ? LCDFont.latin(size: 8.5, weight: .bold)
                                  : LCDFont.gothic(size: 8.5, weight: .bold))
                    .foregroundColor(Self.trainEndsYellow)

                HStack(spacing: 5) {
                    if let dest = journey.destinationStation, !dest.stationCode.isEmpty {
                        scaledStationBadge(dest, dimension: 16)
                    }
                    Text(language.destinationName(journey))
                        .font(language.isLatin ? LCDFont.latin(size: 14, weight: .bold)
                                      : LCDFont.gothic(size: 14, weight: .heavy))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }

                if let station = headlineStation {
                    let xfers = transfers(at: station)
                    if !xfers.isEmpty {
                        HStack(spacing: 3) {
                            ForEach(xfers) { line in
                                LineSymbolBadge(
                                    symbol: line.lineSymbol,
                                    color: line.color,
                                    dimension: 12,
                                    styleOverride: line.badgeStyleId,
                                    lineId: line.id
                                )
                            }
                        }
                        .padding(.top, 1)
                    }
                }
            }
            .frame(width: 126, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    // MARK: - Dwelling Arrival Card (Matching NS20 Novena Silver-Mist Screen)

    private func dwellingCard(language: TrainLCDLanguage) -> some View {
        let station = headlineStation
        let raw = station.map { language.name($0) } ?? ""
        let display = language.isLatin ? raw.uppercased() : raw

        return ZStack {
            // Soft cloudy silver-mist backdrop (matching NS20 Novena photo)
            LinearGradient(
                stops: [
                    .init(color: Color(hex: "#E1E5EC"), location: 0.0),
                    .init(color: Color(hex: "#CFD5DF"), location: 0.55),
                    .init(color: Color(hex: "#BAC2CF"), location: 1.0),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )

            VStack(spacing: 8) {
                if let station, !station.stationCode.isEmpty {
                    scaledStationBadge(station, dimension: 34)
                        .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 1)
                }

                HorizontallySquashed(maxWidth: 310) {
                    Text(display)
                        .font(language.isLatin ? LCDFont.latin(size: 32, weight: .bold)
                                      : LCDFont.gothic(size: 32, weight: .heavy))
                        .foregroundColor(Color(hex: "#232830"))
                        .lineLimit(1)
                }
                .frame(height: 36)

                if let station {
                    let xfers = transfers(at: station)
                    if !xfers.isEmpty {
                        HStack(spacing: 5) {
                            ForEach(xfers) { line in
                                LineSymbolBadge(
                                    symbol: line.lineSymbol,
                                    color: line.color,
                                    dimension: 15,
                                    styleOverride: line.badgeStyleId,
                                    lineId: line.id
                                )
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 10)
        }
        .overlay(alignment: .bottom) {
            HStack {
                Text(verbatim: language.isLatin ? "NOW AT" : "ただいま")
                    .font(language.isLatin ? LCDFont.latin(size: 8.5, weight: .bold)
                                  : LCDFont.gothic(size: 8.5, weight: .bold))
                    .foregroundColor(Color(hex: "#3A4250"))
                Spacer()
                HStack(spacing: 4) {
                    Text(verbatim: trainEndsLabel(language: language))
                        .font(language.isLatin ? LCDFont.latin(size: 8, weight: .medium)
                                      : LCDFont.gothic(size: 8, weight: .medium))
                        .foregroundColor(Color(hex: "#4B5563"))
                    if let dest = journey.destinationStation, !dest.stationCode.isEmpty {
                        scaledStationBadge(dest, dimension: 13)
                    }
                    Text(language.destinationName(journey))
                        .font(language.isLatin ? LCDFont.latin(size: 9, weight: .bold)
                                      : LCDFont.gothic(size: 9, weight: .bold))
                        .foregroundColor(Color(hex: "#1F242D"))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.45))
        }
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

    // MARK: - Data

    private enum OrbRole { case passed, focus, upcoming }

    private struct OrbStop: Identifiable {
        let id: String
        let station: Station
        let role: OrbRole
    }

    /// 4-orb zoomed-in window: up to 2 passed green orbs + 1 focus orb + 1 upcoming orb
    /// (matching EW11 Lavender's multi-green-passed + red-next layout).
    private var fourStopModel: ([OrbStop], Int) {
        let stations = journey.journeyStations
        guard !stations.isEmpty else { return ([], 0) }
        let entries = Set(journey.journeyTimetable.map(\.stationId))
        let served = stations.filter { entries.contains($0.id) }
        let list = served.isEmpty ? stations : served

        let rawIndex = state.currentStationIndex ?? state.segmentTo
        let targetId = stations[max(0, min(rawIndex, stations.count - 1))].id
        let focusIdx = list.firstIndex(where: { $0.id == targetId }) ?? 0

        let passedStart = max(0, focusIdx - 2)
        var result: [OrbStop] = list[passedStart..<focusIdx].map {
            OrbStop(id: $0.id, station: $0, role: .passed)
        }
        let focusSlot = result.count
        result.append(OrbStop(id: list[focusIdx].id, station: list[focusIdx], role: .focus))

        let remaining = Self.maxOrbs - result.count
        if remaining > 0, focusIdx + 1 < list.count {
            let end = min(list.count, focusIdx + 1 + remaining)
            result.append(contentsOf: list[(focusIdx + 1)..<end].map {
                OrbStop(id: $0.id, station: $0, role: .upcoming)
            })
        }

        if orientation == .left {
            return (result.reversed(), result.count - 1 - focusSlot)
        }
        return (result, focusSlot)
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

    private func phaseLabel(_ phase: LCDPhase, language: TrainLCDLanguage) -> String {
        switch language {
        case .en:
            switch phase {
            case .next: return "NEXT STATION"
            case .approaching: return "ARRIVING AT"
            case .dwelling: return "NOW AT"
            }
        case .zh:
            switch phase {
            case .next: return "下一站"
            case .approaching: return "即将到达"
            case .dwelling: return "本站"
            }
        case .ko:
            switch phase {
            case .next: return "다음역"
            case .approaching: return "곧 도착"
            case .dwelling: return "이번역"
            }
        case .ja:
            switch phase {
            case .next: return "次は"
            case .approaching: return "まもなく"
            case .dwelling: return "ただいま"
            }
        }
    }

    private func trainEndsLabel(language: TrainLCDLanguage) -> String {
        switch language {
        case .en: return "Train ends at"
        case .zh: return "终点站"
        case .ko: return "종착역"
        case .ja: return "終点"
        }
    }

    private var headlineStation: Station? {
        let stations = journey.journeyStations
        guard !stations.isEmpty else { return nil }
        let index = state.currentStationIndex ?? state.segmentTo
        return stations[max(0, min(index, stations.count - 1))]
    }

    private func stationColor(_ station: Station) -> Color {
        StaticTrainData.line(containingStationId: station.id)?.trainLine.color ?? lineColor
    }
}
