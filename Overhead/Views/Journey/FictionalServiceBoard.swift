import SwiftUI
import Backbone

/// The route follows connections while the header describes the active train.
struct FictionalServiceBoard {
    let calls: [Station]
    let phase: LCDPhase
    let state: TrainPositionState
    let times: [Int?]
    let now: Date

    let multileg: Bool

    func incomingColor(_ index: Int, fallback: Color) -> Color {
        guard multileg, calls.indices.contains(index) else { return fallback }
        return LCDBandSegments.color(calls[index], fallback: fallback)
    }

    init(journey ride: Journey, state position: TrainPositionState, now: Date, itinerary: LCDItinerary?) {
        let journey = itinerary?.journey ?? ride
        let state = itinerary?.state ?? position
        multileg = itinerary != nil
        let stops = journey.remainingServiceCalls(from: state, includingTransfers: true)
        self.state = position
        self.now = now
        calls = stops
        phase = LCDPhase.of(journey: ride, state: position, now: now, nextStop: stops.first)
        let seconds = journey.railSeconds(at: now) - state.delayMinutes * 60
        var entries = journey.upcomingTimetable(from: state)
        times = stops.prefix(5).enumerated().map { index, stop in
            guard journey.hasSchedule, state.status != .suspended,
                  let i = entries.firstIndex(where: { $0.stationId == stop.id }) else { return nil }
            let entry = entries[i]
            entries = entries[entries.index(after: i)...]
            guard index > 0 || state.currentStationIndex == nil,
                  let arrival = entry.arrivalSeconds() ?? entry.departureSeconds() else { return nil }
            return max(0, (arrival - seconds + 59) / 60)
        }
    }

    var caption: (String, String) {
        switch phase {
        case .next: return ("次は", "Next")
        case .approaching: return ("まもなく", "Arriving at")
        case .dwelling: return ("ただいま", "Now at")
        }
    }
}

struct FictionalPanel<Content: View>: View {
    let journey: Journey
    let state: TrainPositionState
    let accent: Color
    let background: Color
    @ViewBuilder let content: (FictionalServiceBoard) -> Content
    @Environment(\.lcdItinerary) private var itinerary
    @Environment(\.lcdCar) private var car

    var body: some View {
        GeometryReader { geo in
            LCDTimeline(every: 1) { context in
                let board = FictionalServiceBoard(journey: journey, state: state, now: context.date, itinerary: itinerary)
                VStack(spacing: 0) {
                    header(board)
                    Rectangle().fill(accent).frame(height: 1.5)
                    content(board).frame(height: 144)
                    footer(board).frame(height: 23)
                }
                .foregroundStyle(.white)
                .frame(width: 360, height: 202.5)
                .background(background)
                .scaleEffect(geo.size.width / 360, anchor: .topLeading)
            }
        }
        .aspectRatio(16.0 / 9, contentMode: .fit)
        .modifier(LCDScreenClip())
        .modifier(LCDBezel())
    }

    private func header(_ board: FictionalServiceBoard) -> some View {
        let type = journey.displayTrainType(at: board.state)
        return HStack(spacing: 7) {
            VStack(spacing: 0) {
                Text(verbatim: type.displayNameJa).font(LCDFont.gothic(size: 13, weight: .bold))
                Text(verbatim: type.displayNameEn).font(LCDFont.latin(size: 8, weight: .bold))
            }
            .foregroundStyle(background)
            .padding(.horizontal, 3)
            .frame(width: 61, height: 27)
            .background(accent, in: RoundedRectangle(cornerRadius: 2))
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: journey.destinationNameJa + " 行き").font(LCDFont.gothic(size: 14, weight: .bold))
                Text(verbatim: "For " + journey.destinationNameEn).font(LCDFont.latin(size: 9))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: LCDClock.formatter.string(from: board.now))
                .font(LCDFont.latin(size: 15, weight: .bold)).monospacedDigit()
            Rectangle().fill(.white.opacity(0.35)).frame(width: 1, height: 21)
            VStack(spacing: 0) {
                Text(verbatim: "号車 Car").font(LCDFont.gothic(size: 7))
                Text(verbatim: String(car.number)).font(LCDFont.latin(size: 15, weight: .bold))
            }
        }
        .lineLimit(1).minimumScaleFactor(0.28)
        .padding(.horizontal, 8).frame(height: 34)
    }

    private func footer(_ board: FictionalServiceBoard) -> some View {
        let status = board.state.lcdServiceStatus
        let lines = journey.lcdTransfers(at: board.calls.first)
        let transfers = !lines.isEmpty
        return HStack(spacing: 7) {
            if let status {
                Text(verbatim: status.ja + "   " + status.en).foregroundStyle(.yellow)
            } else if transfers {
                Text(verbatim: "のりかえ  Transfer").foregroundStyle(accent)
                let pages = (lines.count + 2) / 3
                let page = Int(board.now.timeIntervalSince1970 / 5) % pages
                ForEach(lines.dropFirst(page * 3).prefix(3)) { line in
                    HStack(spacing: 2) {
                        if let mark = LCDOperatorMark(line: line, size: 12) {
                            mark
                        } else {
                            LineSymbolBadge(symbol: line.lineSymbol, color: line.color, dimension: 12,
                                            styleOverride: line.badgeStyleId, lineId: line.id)
                        }
                        Text(verbatim: line.name)
                    }
                }
            } else {
                Text(verbatim: journey.line.name).foregroundStyle(accent)
                Text(verbatim: journey.line.nameEn)
            }
            Spacer(minLength: 0)
        }
        .font(LCDFont.gothic(size: 9, weight: .bold))
        .lineLimit(1).minimumScaleFactor(0.3)
        .padding(.horizontal, 9).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.1))
    }
}
