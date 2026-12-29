import Foundation

public struct OnboardRoute {
    public let stations: [Station]
    public let calls: [Int]
    public let callIndex: Int
    public let position: Double

    public var focus: Int { calls[callIndex] }
    public var station: Station { stations[focus] }
    public var skipsBeforeCall: Int {
        callIndex == 0 ? 0 : focus - calls[callIndex - 1] - 1
    }

    public func upcomingStations(limit: Int) -> Range<Int> {
        guard limit > 0 else { return focus..<focus }
        let nextPhysicalIndex = min(focus, Int(position) + 1)
        let first = max(focus - limit + 1, nextPhysicalIndex)
        return first..<(first + min(limit, stations.count - first))
    }

    public var stopPosition: Double {
        guard callIndex > 0 else { return 0 }
        let previous = calls[callIndex - 1]
        let progress = (position - Double(previous)) / Double(focus - previous)
        return Double(callIndex - 1) + min(1, max(0, progress))
    }

    public init?(journey: Journey, state: TrainPositionState) {
        let path = journey.journeyStations
        var (route, target) = journey.linearServiceRoute(state, expand: journey.transferStationIds.isEmpty, path: path)
        guard route.indices.contains(target) else { return nil }
        if !journey.transferStationIds.isEmpty {
            let changes = Set(journey.transferStationIds)
            let pivot = state.currentStationIndex ?? state.segmentFrom
            guard route.indices.contains(pivot) else { return nil }
            let start = route[...pivot].lastIndex { changes.contains($0.id) } ?? 0
            let end = route[(pivot + 1)...].firstIndex { changes.contains($0.id) } ?? route.count - 1
            route = Array(route[start...end])
            target = min(end, max(start, target)) - start
        }
        var stations = route
        let served = Set(journey.serviceCallIDs)
        var calls = route.indices.filter { served.contains(route[$0].id) }
        guard let next = calls.firstIndex(where: { $0 >= target }) else { return nil }

        // On a loop the remaining calls may wrap past the end of the physical slice.
        if journey.hasSchedule, journey.transferStationIds.isEmpty, journey.service.timetable.count > calls.count {
            let rest = journey.remainingServiceCalls(from: state)
            let visible = calls[next...]
            if rest.count > visible.count, zip(visible, rest).allSatisfy({ route[$0].id == $1.id }) {
                for stop in rest.dropFirst(visible.count) {
                    calls.append(stations.count)
                    stations.append(stop)
                }
            }
        }
        self.stations = stations
        self.calls = calls
        callIndex = next
        if state.currentStationIndex != nil {
            position = Double(target)
        } else {
            guard path.indices.contains(state.segmentFrom) else { return nil }
            let start = route[...target].lastIndex { $0.id == path[state.segmentFrom].id } ?? target
            position = Double(start) + Double(target - start) * min(1, max(0, state.segmentProgress))
        }
    }
}

public extension Journey {
    func linearServiceRoute(_ state: TrainPositionState, expand: Bool) -> (stations: [Station], focus: Int) {
        linearServiceRoute(state, expand: expand, path: journeyStations)
    }

    fileprivate func linearServiceRoute(_ state: TrainPositionState, expand: Bool, path: [Station]) -> (stations: [Station], focus: Int) {
        let focus = state.currentStationIndex ?? state.segmentTo
        guard expand, hasSchedule, path.indices.contains(focus),
              let first = service.timetable.first?.stationId,
              let last = service.timetable.last?.stationId,
              let start = line.stations.firstIndex(where: { $0.id == first }),
              let end = line.stations.firstIndex(where: { $0.id == last }) else { return (path, focus) }
        let ordered = start <= end ? Array(line.stations[start...end]) : Array(line.stations[end...start].reversed())
        var remaining = ordered[...]
        for call in service.timetable {
            guard let stop = remaining.firstIndex(where: { $0.id == call.stationId }) else { return (path, focus) }
            remaining = remaining[(stop + 1)...]
        }
        guard let index = ordered.firstIndex(where: { $0.id == path[focus].id }) else { return (path, focus) }
        return (ordered, index)
    }
}
