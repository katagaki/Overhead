import Foundation
import AppIntents
import Backbone

@available(iOS 27.3, *)
@AppIntent(.tool)
struct GetNextTrainsIntent {
    static let title: LocalizedStringResource = "Siri.NextTrains.Title"
    static let description = IntentDescription(
        "Siri.NextTrains.Description",
        searchKeywords: ["Siri.Keyword.NextTrain", "Siri.Keyword.Timetable", "Siri.Keyword.Platform"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Siri.NextTrains.Station", description: "Siri.NextTrains.Station.Description")
    var station: StationEntity

    @Parameter(title: "Siri.NextTrains.Toward", description: "Siri.NextTrains.Toward.Description")
    var toward: StationEntity?

    @Parameter(title: "Siri.NextTrains.Line", description: "Siri.NextTrains.Line.Description")
    var line: LineEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Siri.NextTrains.Summary \(\.$station)") {
            \.$toward
            \.$line
        }
    }

    func perform() async throws -> some ReturnsValue<[DepartureEntity]> {
        let departures = try Self.departures(stationId: station.id, towardId: toward?.id,
                                             lineId: line?.id, now: RailClock.now)
        return .result(value: departures)
    }

    private static let perDirection = 2
    private static let limit = 6

    nonisolated static func departures(
        stationId: String, towardId: String?, lineId: String?, now: Date
    ) throws -> [DepartureEntity] {
        let snapshot = SiriCatalog.snapshot
        guard let record = snapshot.station(for: stationId) else { throw SiriIntentError.unknownStation }
        let members = Set(record.memberIds)
        let towardMembers = towardId.flatMap { snapshot.station(for: $0) }.map { Set($0.memberIds) }
        let calendar = ScheduleCalendar.current(at: now)
        let nowMinutes = BoardSnapshotStore.railNowMinutes(at: now)
        let minuteStart = now.addingTimeInterval(-now.timeIntervalSince1970.truncatingRemainder(dividingBy: 60))

        var results: [DepartureEntity] = []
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
                let upcoming = timetable.departures.filter {
                    (TimetableEntry.railMinutes($0.departureTime) ?? 0) >= nowMinutes
                }.prefix(perDirection)
                for departure in upcoming {
                    guard let minutes = TimetableEntry.railMinutes(departure.departureTime) else { continue }
                    let entity = DepartureEntity()
                    entity.minutesUntil = minutes - nowMinutes
                    entity.departure = minuteStart.addingTimeInterval(TimeInterval((minutes - nowMinutes) * 60))
                    entity.station = here.localizedName
                    entity.line = line.localizedName
                    entity.direction = timetable.localizedDirectionName
                    entity.trainType = departure.trainType.localizedDisplayName
                    entity.destination = departure.localizedDestination
                    entity.platform = ascending.flatMap {
                        staticLine.platform(atStationId: here.id, ascending: $0,
                                            departure: departure.departureTime, calendar: calendar)
                    }
                    results.append(entity)
                }
            }
        }
        guard !results.isEmpty else {
            throw towardId != nil || lineId != nil ? SiriIntentError.noRoute : SiriIntentError.noMoreTrains
        }
        return Array(results.sorted { $0.minutesUntil < $1.minutesUntil }.prefix(limit))
    }
}
