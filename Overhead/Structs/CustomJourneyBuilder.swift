import Foundation
import Backbone

// MARK: - Custom Journey Builder

enum CustomJourneyBuilder {

    enum ScheduledLookup {
        case service(TrainService)
        case noMoreTrainsToday
        case unscheduled
    }

    private static func travelPlan(
        line: CustomLine, fromId: String, toId: String
    ) -> (stations: [Station], hops: [Double])? {
        let stations = line.backboneStations()
        guard let fromIdx = stations.firstIndex(where: { $0.id == fromId }),
              let toIdx = stations.firstIndex(where: { $0.id == toId }),
              fromIdx != toIdx,
              line.hopMinutes.count >= max(fromIdx, toIdx) else { return nil }

        let range = min(fromIdx, toIdx)..<max(fromIdx, toIdx)
        var slice = Array(stations[range.lowerBound...range.upperBound])
        var hops = Array(line.hopMinutes[range])
        var reversed = fromIdx > toIdx

        // The closing hop has no time of its own, so it takes the average, as catalog loops do.
        if line.isLoop, stations.count > 2, line.hopMinutes.count == stations.count - 1 {
            let total = line.hopMinutes.reduce(0, +)
            let seam = total / Double(line.hopMinutes.count)
            let direct = hops.reduce(0, +)
            if total - direct + seam < direct {
                slice = Array(stations[range.upperBound...] + stations[...range.lowerBound])
                hops = Array(line.hopMinutes[range.upperBound...]) + [seam] + Array(line.hopMinutes[..<range.lowerBound])
                reversed.toggle()
            }
        }
        return reversed ? (slice.reversed(), hops.reversed()) : (slice, hops)
    }

    static func scheduledService(
        line: CustomLine, fromId: String, toId: String, at date: Date = RailClock.now
    ) -> ScheduledLookup {
        guard let timetable = line.timetable,
              let plan = travelPlan(line: line, fromId: fromId, toId: toId),
              plan.hops.allSatisfy(CustomLine.isValidHop)
        else { return .unscheduled }

        let calendar = ScheduleCalendar.current(at: date)
        let pattern = timetable.pattern(for: calendar)
        guard let first = CustomLine.railMinutes(pattern.firstDeparture),
              let last = CustomLine.railMinutes(pattern.lastDeparture),
              CustomLine.headwayRange.contains(pattern.headwayMinutes)
        else { return .unscheduled }

        let nowMin = jstMinutes(from: date)
        var departure = first
        if nowMin > first {
            let steps = Int(ceil(Double(nowMin - first) / Double(pattern.headwayMinutes)))
            departure = first + steps * pattern.headwayMinutes
            guard departure <= last else { return .noMoreTrainsToday }
        }

        var offsets: [Int] = [0]
        var running = 0.0
        for hop in plan.hops {
            running += hop
            offsets.append(Int(running.rounded()))
        }

        let serviceId = "custom.\(line.id).\(fromId).\(toId).\(departure)"
        let entries = plan.stations.enumerated().map { index, station in
            let minute = departure + offsets[index]
            let time = railTimeString(minute)
            return TimetableEntry(
                id: "\(serviceId)_\(index)",
                stationId: station.id,
                arrivalTime: index == 0 ? nil : time,
                departureTime: index == plan.stations.count - 1 ? nil : time
            )
        }

        return .service(TrainService(
            id: serviceId,
            lineId: line.id,
            trainType: .local,
            direction: .outbound,
            timetable: entries,
            destinationStationId: toId
        ))
    }

    static func untimedService(line: CustomLine, fromId: String, toId: String) -> TrainService? {
        guard let plan = travelPlan(line: line, fromId: fromId, toId: toId) else { return nil }
        let serviceId = "custom.untimed.\(line.id).\(fromId).\(toId)"
        let entries = plan.stations.enumerated().map { index, station in
            TimetableEntry(
                id: "\(serviceId)_\(index)",
                stationId: station.id,
                arrivalTime: nil,
                departureTime: nil
            )
        }
        return TrainService(
            id: serviceId,
            lineId: line.id,
            trainType: .local,
            direction: .outbound,
            timetable: entries,
            destinationStationId: toId
        )
    }

    // MARK: Helpers

    private static func railTimeString(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    private static func jstMinutes(from date: Date) -> Int {
        ServiceDay.railSeconds(at: date) / 60
    }
}
