import Foundation
import Backbone

// MARK: - Candidate Leg

nonisolated struct CandidateLeg {
    let service: TrainService
    let line: TrainLine
    let fromStation: Station
    let toStation: Station
    let departureSeconds: Int   // seconds since service-day midnight (may exceed 24h)
    let arrivalSeconds: Int

    var throughLine: TrainLine? = nil

    // A replanned leg can share the merged service of the original trip.
    var originalDeparture: Journey.TransferDeparture? = nil
    var originalService: TrainService? = nil

    /// 当駅始発 — the train starts its run at this leg's boarding station.
    var startsHere: Bool {
        service.originatesAtStart && service.timetable.first?.stationId == fromStation.id
    }

    var departureTime: String { CandidateLeg.railTimeString(departureSeconds) }
    var arrivalTime: String { CandidateLeg.railTimeString(arrivalSeconds) }

    static func railTimeString(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 3600, (seconds % 3600) / 60)
    }
}

// MARK: - Train Candidate

nonisolated struct TrainCandidate: Identifiable {
    let id: String
    let legs: [CandidateLeg]
    let isThrough: Bool
    let journeyLine: TrainLine
    let journeyService: TrainService
    let fromStation: Station
    let toStation: Station
    /// False for timetable-ignoring searches: leg seconds are hop-time
    /// estimates from 0, not clock times.
    var hasSchedule: Bool = true
    /// Walk from the 出発 place to the first train, and from the last train
    /// to the 到着 place; 0 when the trip starts or ends at a station.
    var accessSeconds = 0
    var egressSeconds = 0
    /// The day the legs' rail seconds count from: the search anchor's.
    var serviceDay: ServiceDay = .today

    var transferCount: Int { legs.count - 1 }

    /// 始発: the train you board first starts its run where you get on.
    /// Untimed routes have no real service behind them, so they never qualify.
    var startsAtBoarding: Bool {
        hasSchedule && (legs.first?.startsHere ?? false)
    }

    /// IDs are valid on `journeyLine` (the transfer station keeps the arriving leg's ID).
    var transferStationIds: [String] {
        legs.dropLast().map { $0.toStation.id }
    }
    var departureSeconds: Int { legs.first?.departureSeconds ?? 0 }
    var arrivalSeconds: Int { legs.last?.arrivalSeconds ?? 0 }
    var departureTime: String { legs.first?.departureTime ?? "" }
    var arrivalTime: String { legs.last?.arrivalTime ?? "" }

    var durationMinutes: Int {
        max(0, (arrivalSeconds - departureSeconds) / 60)
    }

    /// When you set off and get there, walks included.
    var leaveSeconds: Int { departureSeconds - accessSeconds }
    var reachSeconds: Int { arrivalSeconds + egressSeconds }
    var walksToPlace: Bool { accessSeconds > 0 || egressSeconds > 0 }

    var doorToDoorMinutes: Int {
        max(0, (reachSeconds - leaveSeconds) / 60)
    }

    var leaveDate: Date { serviceDay.date(atRailSeconds: leaveSeconds) }
    var departureDate: Date { serviceDay.date(atRailSeconds: departureSeconds) }
    var arrivalDate: Date { serviceDay.date(atRailSeconds: arrivalSeconds) }
}
