import Foundation
import Backbone

/// Headline phase of the in-car LCDs: つぎは → まもなく → ただいま.
enum LCDPhase {
    case next, approaching, dwelling

    var japanese: String {
        switch self {
        case .next: return "つぎは"
        case .approaching: return "まもなく"
        case .dwelling: return "ただいま"
        }
    }

    /// Within this many seconds of the scheduled arrival counts as まもなく.
    static let approachSeconds = 45

    static func of(journey: Journey, state: TrainPositionState, now: Date, nextStop: Station? = nil) -> LCDPhase {
        if state.currentStationIndex != nil { return .dwelling }
        let stations = journey.journeyStations
        guard stations.indices.contains(state.segmentTo) else { return .next }
        let stationId = nextStop?.id ?? stations[state.segmentTo].id
        guard journey.hasSchedule, let entry = journey.upcomingTimetable(from: state).first(where: { $0.stationId == stationId }),
              let arrival = entry.arrivalSeconds() ?? entry.departureSeconds()
        else { return .next }
        let target = arrival + state.delayMinutes * 60
        return journey.railSeconds(at: now) >= target - approachSeconds ? .approaching : .next
    }
}

enum LCDClock {
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "H:mm"
        f.timeZone = TimeZone(identifier: "Asia/Tokyo")
        return f
    }()
}

extension Journey {
    /// The stop to announce: the next scheduled call, or the nearest station on the path.
    func lcdHeadlineStation(_ state: TrainPositionState) -> Station? {
        let stations = journeyStations
        guard !stations.isEmpty else { return nil }
        let index = state.currentStationIndex ?? state.segmentTo
        return scheduledCall(from: index) ?? stations[max(0, min(index, stations.count - 1))]
    }

    var lcdTypeNameJa: String {
        service.trainType == .local ? "各駅停車" : service.trainType.displayNameJa
    }

    /// First leg's line name without a trailing train-type qualifier.
    var lcdStrippedLineName: String {
        let component = line.name.components(separatedBy: "〜").first
            ?? line.name
        // Longest first so 特別快速 strips before 快速
        let suffixes = ["通勤快速", "特別快速", "各駅停車", "快速", "急行", "特急"]
        for suffix in suffixes
        where component.hasSuffix(suffix) && component.count > suffix.count {
            return String(component.dropLast(suffix.count))
        }
        return component
    }

    /// Linear maps keep the stop even when its arrival time is unknown.
    var lcdStationTimes: [String: TimetableEntry] {
        guard hasSchedule else { return [:] }
        return Dictionary(service.timetable.map { ($0.stationId, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Keep skipped stations and the full route supplied by the map layer.
    func lcdLinearRoute(_ state: TrainPositionState, operatorPrefix: String) -> (stations: [Station], focus: Int) {
        lcdLinearRoute(state, expand: line.id.split(separator: "+").contains { $0.hasPrefix(operatorPrefix) })
    }

    func lcdLinearRoute(_ state: TrainPositionState, expand: Bool) -> (stations: [Station], focus: Int) {
        let path = journeyStations
        let focus = state.currentStationIndex ?? state.segmentTo
        guard expand, hasSchedule, path.indices.contains(focus),
              let first = service.timetable.first?.stationId,
              let last = service.timetable.last?.stationId,
              let start = line.stations.firstIndex(where: { $0.id == first }),
              let end = line.stations.firstIndex(where: { $0.id == last }) else { return (path, focus) }
        let ordered = start <= end ? Array(line.stations[start...end]) : Array(line.stations[end...start].reversed())
        // A loop crossing its seam or a turnback cannot be represented
        // by the slice between the first and last calls.
        var remaining = ordered[...]
        for call in service.timetable {
            guard let stop = remaining.firstIndex(where: { $0.id == call.stationId }) else { return (path, focus) }
            remaining = remaining[(stop + 1)...]
        }
        guard let index = ordered.firstIndex(where: { $0.id == path[focus].id }) else { return (path, focus) }
        return (ordered, index)
    }

    // A Chiyoda through train can run in either direction, so Jōban
    // need not be the first line in the service identifier.
    func jobanRoute(_ state: TrainPositionState) -> (stations: [Station], focus: Int) {
        let lines = line.id.split(separator: "+")
        return lcdLinearRoute(state, expand: lines.contains("Railway:JR-East.JobanLocal"))
    }
}
