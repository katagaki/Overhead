import SwiftUI
import Backbone

// MARK: - Vertical Dash Line

/// A vertical line through the center of its rect, for dashed stroking.
private struct VerticalDashLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}

// MARK: - Vertical LCD Line

struct VerticalLCDLine: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    var selectedCar: Int?
    /// Stops the rider can still act on; these rows become tappable.
    var selectableIndices: Set<Int> = []
    var onSelectStation: ((Int) -> Void)?

    var lcdVisible = true
    @State private var expandedLegs: Set<Int> = []

    private let disclosureHeight: CGFloat = 44
    private let stationSpacing: CGFloat = 72
    private let trackWidth: CGFloat = 3
    private let timeColumnWidth: CGFloat = 44
    // Station number badges are 28pt tall; circles/track center on this so badge and dot line up.
    private let markerHeight: CGFloat = 28
    private let circleRadius: CGFloat = 9
    private let terminalRadius: CGFloat = 12
    private let currentRadius: CGFloat = 12
    /// Color of the line each station actually belongs to (composite journeys resolve per-leg after a 乗り換え).
    private func stationColor(_ station: Station) -> Color {
        StaticTrainData.line(containingStationId: station.id)?.trainLine.color ?? lineColor
    }

    /// Track and dots follow the train's own line where it runs through another's.
    private func trackColor(_ station: Station) -> Color {
        LCDBandSegments.line(station, on: journey)?.color ?? lineColor
    }

    var body: some View {
        let stations = journey.journeyStations
        let timetable = journey.journeyTimetable
        let transferIds = Set(journey.transferStationIds)

        let boundaries = stations.indices.filter {
            $0 == 0 || $0 == stations.count - 1 || transferIds.contains(stations[$0].id)
        }
        let served = Set(journey.serviceCallIDs)
        let position = state.currentStationIndex ?? state.segmentFrom

        VStack(spacing: 0) {
            ForEach(boundaries.indices, id: \.self) { leg in
                let start = boundaries[leg]
                stationRow(index: start, stations: stations, timetable: timetable, transferIds: transferIds)
                if leg + 1 < boundaries.count {
                    let end = boundaries[leg + 1]
                    let calls = ((start + 1)...end).filter { $0 == end || served.contains(stations[$0].id) }
                    legRows(start: start, calls: calls, position: position, stations: stations, timetable: timetable)
                }
            }
        }
        .onChange(of: journey.id) { expandedLegs.removeAll() }
    }

    // MARK: - Station Row

    @ViewBuilder
    private func stationRow(index: Int, stations: [Station],
                            timetable: [TimetableEntry], transferIds: Set<String>) -> some View {
        let station = stations[index]
        let isFirst = index == 0
        let isLast = index == stations.count - 1
        let isTerminal = isFirst || isLast
        let frac = stations.count > 1 ? Double(index) / Double(stations.count - 1) : 0
        let isPast = frac <= state.progress + 0.005
        let isCurrent = state.currentStationIndex == index
        let isTransfer = transferIds.contains(station.id)
        let leg = stations.prefix(index).filter { transferIds.contains($0.id) }.count
        let target = isTransfer && index < stations.count - 1
            ? transferTarget(at: station, nextStation: stations[index + 1])
            : nil
        let segFrac = segmentFillFraction(stationIndex: index, totalStations: stations.count)
        let rowColor = trackColor(station)
        // Track below a row runs toward the NEXT station, so it takes that station's color.
        let segColor = index < stations.count - 1 ? trackColor(stations[index + 1]) : rowColor
        let isSelectable = selectableIndices.contains(index)
        let bottomSpan = target == nil ? markerHeight : stationSpacing

        let row = HStack(alignment: .top, spacing: 0) {
            timeColumn(for: station, timetable: timetable, isPast: isPast, isCurrent: isCurrent,
                       preferArrival: isTransfer)
                // Same height as the marker so the time centers on the dot.
                .frame(width: timeColumnWidth, height: markerHeight)

            stationCircle(
                isPast: isPast,
                isCurrent: isCurrent,
                isTerminal: isTerminal,
                color: rowColor
            )
            .frame(width: 40, height: markerHeight, alignment: .center)

            VStack(alignment: .leading, spacing: 5) {
                stationLabel(
                    station: station,
                    isPast: isPast,
                    isCurrent: isCurrent,
                    isTerminal: isTerminal,
                    isTransfer: isTransfer,
                    color: stationColor(station),
                    platform: isFirst ? journey.boardingTrack(leg: 0) : nil
                )
                if isFirst { boardingAdvice(leg: 0).padding(.leading, 8) }
                if !isFirst,
                   let arrival = journey.platformArrival(at: station.id, leg: leg), arrival.side != nil {
                    stationInfo {
                        PlatformDirections(arrival: arrival, presentation: .arrival)
                    }
                    .padding(.leading, 8)
                }
            }
            .padding(.bottom, isLast || bottomSpan == markerHeight ? 0 : 14)

            Spacer()

            if isSelectable {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(height: markerHeight)
            }
        }
        .frame(minHeight: isLast ? 0 : bottomSpan, alignment: .top)
        .background(alignment: .topLeading) {
            if !isLast {
                GeometryReader { bounds in
                    trackSegment(fillFraction: target == nil ? 1 : (isCurrent ? 1 : min(1, segFrac * 2)),
                                 color: target?.line.color ?? segColor,
                                 transferFrom: isTransfer ? rowColor : nil)
                        // Overrun the next marker so rounded caps never notch at a seam.
                        .frame(width: trackWidth,
                               height: bounds.size.height + trackWidth)
                        .padding(.top, markerHeight / 2)
                        .padding(.leading, timeColumnWidth + 20 - trackWidth / 2)
                }
            }
        }
        .overlay(alignment: .topLeading) {
            if let target {
                Image(systemName: target.station.id == station.id ? "hourglass" : "figure.walk")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.secondary)
                    .opacity(isPast ? 0.5 : 1.0)
                    .frame(width: timeColumnWidth, height: markerHeight, alignment: .center)
                    .padding(.top, stationSpacing / 2)
            }
        }

        if isSelectable {
            Button {
                onSelectStation?(index)
            } label: {
                row.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Replan.Station.Hint")
            .id("station_\(index)")
        } else {
            row
                .id("station_\(index)")
        }

        // Boarding point after the transfer: own dot and departure time
        if let target {
            transferBoardingRow(
                station: station,
                target: target,
                next: index < stations.count - 1 ? stations[index + 1] : nil,
                timetable: timetable,
                isPast: isPast,
                isCurrent: isCurrent
            )
        }
    }

    // MARK: - Stops between boarding and alighting

    @ViewBuilder
    private func legRows(start: Int, calls: [Int], position: Int, stations: [Station], timetable: [TimetableEntry]) -> some View {
        if let end = calls.last {
            let active = start <= position && position < end && state.status != .arrived
            let remaining = calls.filter { $0 > position }
            let count = active ? remaining.count : calls.count
            let next = active ? remaining.first : nil
            let expanded = expandedLegs.contains(start)
            let colors = calls.map { trackColor(stations[$0]) }
            VStack(spacing: 0) {
                if active && count == 1 {
                    let stop = stations[end]
                    LCDTimeline(every: 1) { clock in
                        if LCDPhase.of(journey: journey, state: state, now: clock.date, nextStop: stop) == .approaching {
                            Text("Journey.LegApproaching \(stop.localizedName)")
                        } else {
                            Text("Journey.LegNext \(stop.localizedName)")
                        }
                    }
                    .padding(.leading, timeColumnWidth + 48)
                    .frame(maxWidth: .infinity, minHeight: disclosureHeight, alignment: .leading)
                } else if calls.count > 1 {
                    Button {
                        withAnimation(.snappy) {
                            if expanded { expandedLegs.remove(start) }
                            else { expandedLegs.insert(start) }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if active {
                                Text("Journey.RemainingStops \(count)")
                            } else {
                                Text("Journey.CollapsedStops \(count)")
                            }
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                                .frame(width: 20, height: 20)
                                .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                            if !lcdVisible, !expanded, let next {
                                Text("Journey.LegHint \(stations[next].localizedName)").foregroundStyle(.secondary)
                            }
                        }
                        .padding(.leading, timeColumnWidth + 48)
                        .frame(maxWidth: .infinity, minHeight: disclosureHeight, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(position >= end ? .tertiary : .secondary)
                    .accessibilityValue(expanded ? Text("Journey.StopsExpanded") : Text("Journey.StopsCollapsed"))
                    if expanded {
                        ForEach(calls.dropLast(), id: \.self) { index in
                            intermediateRow(index: index, station: stations[index], timetable: timetable,
                                            passed: index <= position, next: index == next)
                        }
                    }
                } else {
                    Color.clear.frame(height: 20)
                }
            }
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            .background(alignment: .leading) {
                legRail(colors: colors, expanded: expanded && count > 1)
                    .padding(.leading, timeColumnWidth + 20 - trackWidth / 2)
            }
            .id("leg_\(start)")
        }
    }

    /// Keep a solid rail through a same-train line change. Anchor each color
    /// at its stop, or distribute the stops along the folded rail.
    private func legRail(colors: [Color], expanded: Bool) -> some View {
        GeometryReader { bounds in
            let height = bounds.size.height + markerHeight / 2
            let intervals = max(1, colors.count - 1)
            let rowHeight = (bounds.size.height - disclosureHeight) / CGFloat(intervals)
            let stops = colors.enumerated().map { index, color in
                let y = index == colors.count - 1 ? height : disclosureHeight + (CGFloat(index) + 0.5) * rowHeight
                return Gradient.Stop(color: color, location: expanded ? y / height : CGFloat(index) / CGFloat(intervals))
            }
            LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
                .frame(width: trackWidth, height: height)
        }
        .frame(width: trackWidth)
    }

    @ViewBuilder
    private func intermediateRow(index: Int, station: Station, timetable: [TimetableEntry], passed: Bool, next: Bool) -> some View {
        let selectable = selectableIndices.contains(index)
        let row = HStack(spacing: 0) {
            timeColumn(for: station, timetable: timetable, isPast: true, isCurrent: next)
                .frame(width: timeColumnWidth)
            Circle()
                .fill(Color(uiColor: .systemBackground))
                .overlay { Circle().strokeBorder(trackColor(station), lineWidth: 2) }
                .frame(width: 10, height: 10)
                .frame(width: 40)
            Text(station.localizedName)
                .fontWeight(next ? .semibold : .regular)
                .foregroundStyle(next ? .primary : .secondary)
                .padding(.leading, 8)
            Spacer()
        }
        .frame(minHeight: 34)
        .opacity(passed ? 0.5 : 1)
        .contentShape(Rectangle())
        if selectable {
            Button { onSelectStation?(index) } label: { row }
                .buttonStyle(.plain)
                .accessibilityHint("Replan.Station.Hint")
        } else {
            row
        }
    }

    // MARK: - Time Column

    @ViewBuilder
    private func timeColumn(for station: Station, timetable: [TimetableEntry], isPast: Bool, isCurrent: Bool, preferArrival: Bool = false) -> some View {
        if let entry = timetable.first(where: { $0.stationId == station.id }),
           let timeStr = preferArrival
                ? (entry.arrivalTime ?? entry.departureTime)
                : (entry.departureTime ?? entry.arrivalTime),
           !timeStr.isEmpty {
            let delayMins = state.delayMinutes

            VStack(spacing: 1) {
                Text(timeStr)
                    .font(.system(size: 13, weight: isCurrent ? .bold : .medium, design: .rounded))
                    .foregroundColor(isPast && !isCurrent ? .secondary : .primary)

                if delayMins > 0 {
                    Text(adjustedTime(timeStr, delayMinutes: delayMins))
                        .font(.system(size: 11, design: .rounded))
                        .foregroundColor(.red)
                }
            }
        } else {
            Color.clear
        }
    }

    // MARK: - Track Segment

    @ViewBuilder
    private func trackSegment(fillFraction: Double, color: Color, transferFrom: Color? = nil) -> some View {
        if let transferFrom {
            let dots = StrokeStyle(lineWidth: trackWidth, lineCap: .round, dash: [1, 8])
            GeometryReader { geo in
                // Anchor both colors at the marker edges, even as progress reveals more dots.
                let height = max(1, geo.size.height)
                let start = UnitPoint(x: 0.5, y: markerHeight / 2 / height)
                let end = UnitPoint(x: 0.5, y: 1 - (markerHeight / 2 + trackWidth) / height)
                ZStack(alignment: .top) {
                    Color(.quaternarySystemFill)
                    LinearGradient(colors: [transferFrom, color], startPoint: start, endPoint: end)
                        .mask(alignment: .top) {
                            Rectangle().frame(height: max(0, height * fillFraction))
                        }
                }
                .mask { VerticalDashLine().stroke(style: dots) }
            }
        } else {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: trackWidth / 2)
                    .fill(Color(.quaternarySystemFill))

                GeometryReader { geo in
                    RoundedRectangle(cornerRadius: trackWidth / 2)
                        .fill(color)
                        .frame(height: max(0, geo.size.height * fillFraction))
                }
            }
        }
    }

    // MARK: - Transfer Target

    /// The same physical station on the line ridden after the transfer,
    /// resolved via the following station's line (e.g. 北千住 JJ05 → C18).
    private func transferTarget(at station: Station, nextStation: Station) -> (station: Station, line: TrainLine)? {
        if let index = journey.transferStationIds.firstIndex(of: station.id),
           let departures = journey.transferDepartures, departures.indices.contains(index),
           let line = StaticTrainData.line(containingStationId: departures[index].station.id, on: journey.serviceDay.midday) {
            return (departures[index].station, line.trainLine)
        }
        guard let nextLine = StaticTrainData.line(containingStationId: nextStation.id, on: journey.serviceDay.midday),
              let target = nextLine.stations.first(where: { StationLinks.isSamePlace($0, station) })
        else { return nil }
        return (target, nextLine.trainLine)
    }

    // MARK: - Transfer Boarding Row

    /// The boarding point on the connecting line, rendered as its own stop.
    @ViewBuilder
    private func transferBoardingRow(
        station: Station,
        target: (station: Station, line: TrainLine),
        next: Station?,
        timetable: [TimetableEntry],
        isPast: Bool,
        isCurrent: Bool
    ) -> some View {
        let bottomSpan = markerHeight

        HStack(alignment: .top, spacing: 0) {
            Group {
                if let entry = timetable.first(where: { $0.stationId == station.id }),
                   let dep = entry.departureTime, !dep.isEmpty {
                    Text(dep)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundColor(isPast ? .secondary : .primary)
                } else {
                    Color.clear
                }
            }
            .frame(width: timeColumnWidth, height: markerHeight)

            Group {
                if isCurrent {
                    // Transfer-to shares the current-station highlight when the transfer is current.
                    stationCircle(isPast: isPast, isCurrent: true, isTerminal: false,
                                  color: target.line.color)
                } else if isPast {
                    // Once passed, fill the dot like any other passed stop.
                    Circle()
                        .fill(target.line.color)
                        .frame(width: circleRadius * 2, height: circleRadius * 2)
                } else {
                    ZStack {
                        Circle()
                            .fill(Color(.systemBackground))
                            .frame(width: circleRadius * 2, height: circleRadius * 2)
                        Circle()
                            .strokeBorder(target.line.color.opacity(0.5), lineWidth: 3)
                            .frame(width: circleRadius * 2, height: circleRadius * 2)
                    }
                }
            }
            .frame(width: 40, height: markerHeight, alignment: .center)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if !target.station.stationCode.isEmpty {
                        StationNumberBadge(
                            code: target.station.stationCode,
                            color: target.line.color,
                            opacity: isPast && !isCurrent ? 0.6 : 1.0,
                            size: .regular,
                            stationName: target.station.name,
                            styleOverride: journey.line.badgeStyleId,
                            lineId: journey.line.id
                        )
                    }
                    Text(target.station.localizedName)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(isPast && !isCurrent ? .secondary : .primary)
                        .lineLimit(1)

                    platformBadge(transferTrack(from: station, boarding: target.station, next: next), color: target.line.color)
                }
                if let index = journey.transferStationIds.firstIndex(of: station.id) {
                    boardingAdvice(leg: index + 1)
                }
            }
            .padding(.leading, 8)

            Spacer()
        }
        .frame(minHeight: bottomSpan, alignment: .top)
        .background(alignment: .topLeading) {
            GeometryReader { bounds in
                trackSegment(fillFraction: 1, color: target.line.color)
                    .frame(width: trackWidth, height: bounds.size.height + trackWidth)
                    .padding(.top, markerHeight / 2)
                    .padding(.leading, timeColumnWidth + 20 - trackWidth / 2)
            }
        }
    }

    // MARK: - Station Circle

    @ViewBuilder
    private func stationCircle(isPast: Bool, isCurrent: Bool, isTerminal: Bool, color: Color? = nil) -> some View {
        let r = isCurrent ? currentRadius : (isTerminal ? terminalRadius : circleRadius)
        let ringColor = color ?? lineColor

        ZStack {
            if isCurrent {
                Circle()
                    .fill(ringColor)
                    .frame(width: r * 2, height: r * 2)
                Circle()
                    .fill(Color.white)
                    .frame(width: r * 0.7, height: r * 0.7)
                    .shadow(color: ringColor, radius: 3)
                Circle()
                    .strokeBorder(ringColor, lineWidth: 2)
                    .frame(width: r * 2 + 10, height: r * 2 + 10)
            } else if isTerminal {
                Circle()
                    .fill(Color(.systemBackground))
                    .frame(width: r * 2, height: r * 2)
                Circle()
                    .strokeBorder(isPast ? ringColor : Color(.systemGray3), lineWidth: 3)
                    .frame(width: r * 2, height: r * 2)
                Circle()
                    .fill(isPast ? ringColor : Color(.systemGray5))
                    .frame(width: r * 2 - 10, height: r * 2 - 10)
            } else if isPast {
                Circle()
                    .fill(ringColor)
                    .frame(width: r * 2, height: r * 2)
            } else {
                Circle()
                    .fill(Color(.systemBackground))
                    .frame(width: r * 2, height: r * 2)
                Circle()
                    .strokeBorder(Color(.systemGray3), lineWidth: 2)
                    .frame(width: r * 2, height: r * 2)
            }
        }
    }

    // MARK: - Station Label

    @ViewBuilder
    private func stationLabel(station: Station, isPast: Bool, isCurrent: Bool, isTerminal: Bool, isTransfer: Bool = false, color: Color? = nil, platform: String? = nil) -> some View {
        let accent = color ?? lineColor
        HStack(spacing: 6) {
            if !station.stationCode.isEmpty {
                StationNumberBadge(
                    code: station.stationCode,
                    color: accent,
                    opacity: isPast && !isCurrent ? 0.4 : 1.0,
                    size: .regular,
                    stationName: station.name,
                    styleOverride: journey.line.badgeStyleId,
                    lineId: journey.line.id
                )
            }

            Text(station.localizedName)
                .font(.system(size: isCurrent || isTerminal || isTransfer ? 18 : 15,
                              weight: isCurrent || isTerminal || isTransfer ? .bold : .medium))
                .foregroundColor(isPast && !isCurrent ? .secondary : .primary)
            platformBadge(platform, color: accent)
        }
        .padding(.leading, 8)
    }

    // MARK: - Platform

    @ViewBuilder
    private func platformBadge(_ track: String?, color: Color) -> some View {
        if let track, !track.isEmpty, track.allSatisfy(\.isNumber) {
            Text("Journey.Platform \(track)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background { RoundedRectangle(cornerRadius: 5).fill(color).brightness(-0.15) }
                .fixedSize()
        }
    }

    private func stationInfo<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5, content: content)
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.bar, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func boardingAdvice(leg: Int) -> some View {
        let end = journey.transferStationIds.indices.contains(leg) ? journey.transferStationIds[leg] : journey.alightingStationId
        let cars = journey.boardingCarCount(leg: leg)
        let arrival = journey.platformArrival(at: end, leg: leg)
        stationInfo {
            if cars == nil && arrival?.side == nil && arrival?.guide?.access.isEmpty != false {
                Label("Journey.BoardingInfoUnavailable", systemImage: "tram.fill")
                    .foregroundStyle(.secondary)
            } else if cars != nil || arrival?.side != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        boardingSummary(cars: cars, side: arrival?.side, leg: leg)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 5) {
                        boardingSummary(cars: cars, side: arrival?.side, leg: leg)
                    }
                }
            }
            if let arrival, arrival.guide?.access.isEmpty == false {
                let car = leg == journey.displayLegIndex(at: state) ? selectedCar : nil
                let hasSummary = cars != nil || arrival.side != nil
                PlatformDirections(arrival: arrival, car: car, presentation: .boarding)
                    .padding(.top, hasSummary ? 5 : 0)
                    .overlay(alignment: .top) {
                        if hasSummary { Divider().opacity(0.55) }
                    }
            }
        }
    }

    @ViewBuilder
    private func boardingSummary(cars: Int?, side: PlatformGuide.DoorSide?, leg: Int) -> some View {
        if let cars {
            PlatformInfoRow(compact: true) {
                Image(systemName: "train.side.front.car")
                    .font(.callout)
                    .accessibilityHidden(true)
            } detail: {
                Text("Platform.Cars \(cars)")
            }
            .foregroundStyle(.secondary)
        }
        if let side {
            let opposite = journey.boardingSide(leg: leg).map { $0 != side } ?? false
            let direction = side == .left ? Text("Platform.ExitLeft") : Text("Platform.ExitRight")
            PlatformInfoRow(compact: true) {
                PlatformDoorIcon()
            } detail: {
                if opposite {
                    Text("Platform.OppositeShort").fontWeight(.semibold)
                } else {
                    Text(side == .left ? "Platform.SideLeft" : "Platform.SideRight" as LocalizedStringKey)
                }
            }
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(direction)
            .accessibilityValue(opposite ? Text("Platform.Opposite") : Text(verbatim: ""))
        }
    }

    /// Use the connecting train’s own platform. Older journeys only have a merged
    /// timetable, where the departure time is stored against the arriving station.
    private func transferTrack(from arrival: Station, boarding: Station, next: Station?) -> String? {
        guard journey.hasSchedule, !journey.line.isCustom,
              let index = journey.transferStationIds.firstIndex(of: arrival.id) else { return nil }
        let track: String?
        if journey.legServices != nil && journey.transferDepartures != nil {
            track = journey.boardingTrack(leg: index + 1)
        } else {
            guard let next,
                  let line = StaticTrainData.line(containingStationId: boarding.id, on: journey.serviceDay.midday),
                  let departure = journey.journeyTimetable.first(where: { $0.stationId == arrival.id })?.departureTime
            else { return nil }
            track = line.boardingPlatform(atStationId: boarding.id, nextStationId: next.id,
                                          departure: departure, calendar: journey.serviceDay.scheduleCalendar)
        }
        // A list of candidate tracks is not a confirmed boarding platform.
        guard let track, !track.isEmpty, track.allSatisfy(\.isNumber) else { return nil }
        return track
    }

    // MARK: - Helpers

    private func segmentFillFraction(stationIndex: Int, totalStations: Int) -> Double {
        let stationFrac = totalStations > 1 ? Double(stationIndex) / Double(totalStations - 1) : 0
        let nextFrac = totalStations > 1 ? Double(stationIndex + 1) / Double(totalStations - 1) : 0

        if state.progress >= nextFrac { return 1.0 }
        if state.progress <= stationFrac { return 0.0 }

        let segRange = nextFrac - stationFrac
        guard segRange > 0 else { return 0 }
        return (state.progress - stationFrac) / segRange
    }

    private func adjustedTime(_ original: String, delayMinutes: Int) -> String {
        guard let secs = TimetableEntry.parseRailTime(original) else { return original }
        let adjusted = secs + delayMinutes * 60
        let h = adjusted / 3600
        let m = (adjusted % 3600) / 60
        return String(format: "%02d:%02d", h, m)
    }
}
