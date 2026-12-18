import Foundation

public extension Journey {

    /// Scheduled time per station (arrival else departure); skipped stations carry the previous time.
    var scheduledStationTimes: [Date] {
        let timetable = journeyTimetable
        var times: [Date] = []
        var last: Date?
        for station in journeyStations {
            if let entry = timetable.first(where: { $0.stationId == station.id }),
               let secs = entry.arrivalSeconds() ?? entry.departureSeconds() {
                last = railDate(secs)
            }
            times.append(last ?? RailClock.now)
        }
        return times
    }

    /// Scheduled departure and arrival dates from the journey's timetable.
    var scheduledTimes: (departure: Date?, arrival: Date?) {
        let timetable = journeyTimetable
        let depSec = timetable.first.flatMap { $0.departureSeconds() ?? $0.arrivalSeconds() }
        let arrSec = timetable.last.flatMap { $0.arrivalSeconds() ?? $0.departureSeconds() }
        return (depSec.map(railDate), arrSec.map(railDate))
    }

    /// The scheduled call during the last seconds before arrival. The
    /// display clock can cross the arrival before the tracker updates.
    func imminentArrival(from state: TrainPositionState, at date: Date, within seconds: Int) -> TimetableEntry? {
        guard hasSchedule, state.currentStationIndex == nil,
              state.status == .onTime || state.status == .delayed,
              let call = upcomingTimetable(from: state).first,
              let arrival = call.arrivalSeconds() ?? call.departureSeconds() else { return nil }
        let remaining = arrival + state.delayMinutes * 60 - railSeconds(at: date)
        return remaining > 0 && remaining <= seconds ? call : nil
    }

    func railDate(_ seconds: Int) -> Date {
        serviceDay.date(atRailSeconds: seconds)
    }

    func railSeconds(at date: Date) -> Int {
        serviceDay.railSeconds(at: date)
    }
}

extension StaticTrainLine {
    /// Calls shared by all incoming through trains to the published destination.
    /// Never infer an individual connecting run or its times from a junction minute.
    public func commonThroughStops(from junction: String, toward destination: String,
                                   calendar: ScheduleCalendar, trainType: TrainService.TrainType? = nil,
                                   limit: Int) -> [Station] {
        guard limit > 0, !destination.isEmpty, let timetableRuns,
              let start = stations.firstIndex(where: { $0.id == junction }) else { return [] }
        var common: [Station]?
        for run in timetableRuns where !run.startsHere && run.startIndex == start && run.calendar == calendar {
            if let trainType, run.type != trainType { continue }
            let step = run.ascending ? 1 : -1
            guard let last = run.stops.lastIndex(where: { $0 >= 0 }), last > 0,
                  run.stops[0] >= 0, stations.indices.contains(start + step * last) else { continue }
            let name = run.throughDest?.ja ?? stations[start + step * last].name
            guard name == destination else { continue }
            let offsets = run.stops.indices.dropFirst().lazy.filter { run.stops[$0] >= 0 }.prefix(limit)
            let calls = Array(offsets.map { stations[start + step * $0] })
            if let previous = common {
                let count = zip(previous, calls).prefix { $0.id == $1.id }.count
                if count == 0 { return [] }
                common = Array(previous.prefix(count))
            } else {
                common = calls
            }
        }
        return common ?? []
    }
}
