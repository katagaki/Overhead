import Foundation
import AppIntents
import Backbone

@available(iOS 27.3, *)
@AppIntent(.tool)
struct GetNextTrainsIntent {
    static let title: LocalizedStringResource = "Intent.NextTrains.Title"
    static let description = IntentDescription(
        "Intent.NextTrains.Description",
        searchKeywords: ["Intent.Keyword.NextTrain", "Intent.Keyword.Timetable", "Intent.Keyword.Platform"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Intent.NextTrains.Station", description: "Intent.NextTrains.Station.Description")
    var station: StationEntity

    @Parameter(title: "Intent.NextTrains.Toward", description: "Intent.NextTrains.Toward.Description")
    var toward: StationEntity?

    @Parameter(title: "Intent.NextTrains.Line", description: "Intent.NextTrains.Line.Description")
    var line: LineEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Intent.NextTrains.Summary \(\.$station)") {
            \.$toward
            \.$line
        }
    }

    @Dependency var viewModel: JourneyViewModel

    @MainActor
    func perform() async throws -> some ReturnsValue<[DepartureEntity]> {
        let now = RailClock.now
        if let toward, !Self.sharesLine(stationId: station.id, towardId: toward.id) {
            return .result(value: try await routeDepartures(toward: toward, now: now))
        }
        let (stationId, towardId, lineId) = (station.id, toward?.id, line?.id)
        // Generating timetables for every line at a big station is too slow for the main thread.
        let rows = try await Task.detached(priority: .userInitiated) {
            try Self.departures(stationId: stationId, towardId: towardId, lineId: lineId, now: now)
        }.value
        return .result(value: rows.map(\.entity))
    }

    nonisolated static func sharesLine(stationId: String, towardId: String) -> Bool {
        let snapshot = SiriCatalog.snapshot
        guard let from = snapshot.station(for: stationId), let to = snapshot.station(for: towardId) else {
            return false
        }
        return !Set(from.lineIds).isDisjoint(with: to.lineIds)
    }

    /// Toward a station that needs a change or a through service: the first trains of the routes there.
    @MainActor
    private func routeDepartures(toward: StationEntity, now: Date) async throws -> [DepartureEntity] {
        await viewModel.loadLines()
        guard let from = SiriJourneyStarter.station(station.id, in: viewModel),
              let to = SiriJourneyStarter.station(toward.id, in: viewModel)
        else { throw SiriIntentError.unknownStation }
        let candidates = await viewModel.searchTrainCandidates(
            stations: [from, to], anchor: .departure(now), limit: 12
        )
        let minuteStart = now.addingTimeInterval(-now.timeIntervalSince1970.truncatingRemainder(dividingBy: 60))
        var seen = Set<String>()
        var results: [DepartureEntity] = []
        for candidate in candidates where candidate.hasSchedule {
            guard let leg = candidate.legs.first else { continue }
            if let lineId = line?.id, !leg.line.id.split(separator: "+").contains(Substring(lineId)) { continue }
            guard seen.insert("\(leg.service.id)|\(leg.departureSeconds)").inserted else { continue }
            let departure = candidate.serviceDay.date(atRailSeconds: leg.departureSeconds)
            let staticLine = StaticTrainData.line(containingStationId: leg.fromStation.id, on: candidate.serviceDay.midday)
            let timetable = leg.service.timetable
            let next = timetable.firstIndex { $0.stationId == leg.fromStation.id }
                .flatMap { timetable.indices.contains($0 + 1) ? timetable[$0 + 1].stationId : nil }
            let ascending = next.flatMap { staticLine?.ascends(from: leg.fromStation.id, to: $0) }
            let destination = leg.line.stations.first { $0.id == leg.service.destinationStationId }
                ?? candidate.legs.first?.toStation

            let entity = DepartureEntity()
            entity.departure = departure
            entity.minutesUntil = max(0, Int(departure.timeIntervalSince(minuteStart) / 60))
            entity.station = leg.fromStation.localizedName
            entity.line = (staticLine?.trainLine ?? leg.line).localizedName
            entity.direction = ascending.flatMap { asc in
                staticLine?.directions.first { $0.isAscending == asc }?.name.localized
            } ?? ""
            entity.trainType = leg.service.trainType.localizedDisplayName
            entity.destination = LocalizedText(
                ja: leg.service.throughDestinationName ?? destination?.name ?? "",
                en: leg.service.throughDestinationNameEn ?? destination?.nameEn ?? ""
            ).localized
            entity.platform = next.flatMap {
                staticLine?.boardingPlatform(atStationId: leg.fromStation.id, nextStationId: $0,
                                             departureAt: departure)
            }
            results.append(entity)
        }
        guard !results.isEmpty else { throw SiriIntentError.noRoute }
        return Array(results.sorted { $0.departure < $1.departure }.prefix(Self.limit))
    }

    private static let perDirection = 2
    private static let limit = 6

    nonisolated static func departures(
        stationId: String, towardId: String?, lineId: String?, now: Date
    ) throws -> [DepartureRow] {
        let snapshot = SiriCatalog.snapshot
        guard let record = snapshot.station(for: stationId) else { throw SiriIntentError.unknownStation }
        let members = Set(record.memberIds)
        let towardMembers = towardId.flatMap { snapshot.station(for: $0) }.map { Set($0.memberIds) }
        let calendar = ScheduleCalendar.current(at: now)
        let nowMinutes = BoardSnapshotStore.railNowMinutes(at: now)
        let minuteStart = now.addingTimeInterval(-now.timeIntervalSince1970.truncatingRemainder(dividingBy: 60))

        var results: [DepartureRow] = []
        var matchedDirection = false
        for line in SiriCatalog.indexableLines() where record.lineIds.contains(line.id) {
            if let lineId, line.id != lineId { continue }
            guard let index = line.stations.firstIndex(where: { members.contains($0.id) }),
                  let staticLine = StaticTrainData.line(withId: line.id) else { continue }
            let here = line.stations[index]
            // Toward a station on this line: only the direction that reaches it, the short way on a loop.
            var wantAscending: Bool?
            if let towardMembers {
                guard let target = line.stations.first(where: { towardMembers.contains($0.id) }),
                      !members.contains(target.id),
                      let ascending = staticLine.ascends(from: here.id, to: target.id) else { continue }
                wantAscending = ascending
            }
            let timetables = StaticTimetableGenerator.stationTimetables(
                forLineId: line.id, stationId: here.id, calendar: calendar
            )
            for timetable in timetables {
                let ascending = staticLine.directions.first { $0.id == timetable.railDirection }?.isAscending
                if let wantAscending, let ascending, ascending != wantAscending { continue }
                matchedDirection = true
                let upcoming = timetable.departures.filter {
                    (TimetableEntry.railMinutes($0.departureTime) ?? 0) >= nowMinutes
                }.prefix(perDirection)
                for departure in upcoming {
                    guard let minutes = TimetableEntry.railMinutes(departure.departureTime) else { continue }
                    results.append(DepartureRow(
                        departure: minuteStart.addingTimeInterval(TimeInterval((minutes - nowMinutes) * 60)),
                        minutesUntil: minutes - nowMinutes,
                        station: here.localizedName,
                        line: line.localizedName,
                        direction: timetable.localizedDirectionName,
                        trainType: departure.trainType.localizedDisplayName,
                        destination: departure.localizedDestination,
                        platform: ascending.flatMap {
                            staticLine.platform(atStationId: here.id, ascending: $0,
                                                departure: departure.departureTime, calendar: calendar)
                        }
                    ))
                }
            }
        }
        guard !results.isEmpty else {
            throw matchedDirection ? SiriIntentError.noMoreTrains : SiriIntentError.noRoute
        }
        return Array(results.sorted { $0.minutesUntil < $1.minutesUntil }.prefix(limit))
    }
}

nonisolated struct DepartureRow: Sendable {
    let departure: Date
    let minutesUntil: Int
    let station: String
    let line: String
    let direction: String
    let trainType: String
    let destination: String
    let platform: String?

    @available(iOS 27.3, *)
    @MainActor
    var entity: DepartureEntity {
        let entity = DepartureEntity()
        entity.departure = departure
        entity.minutesUntil = minutesUntil
        entity.station = station
        entity.line = line
        entity.direction = direction
        entity.trainType = trainType
        entity.destination = destination
        entity.platform = platform
        return entity
    }
}
