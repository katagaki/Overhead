import Foundation

public struct TimetableEntry: Identifiable, Codable {
    public let id: String
    public let stationId: String
    public let arrivalTime: String?   // "HH:mm" — may be >24:00
    public let departureTime: String? // "HH:mm"

    /// Explicit information for this arrival, including turnbacks without a departure.
    public let arrivalDoorSide: PlatformGuide.DoorSide?

    /// Cars departing this stop. The incoming train may still have a different length.
    public let departureCarCount: Int?

    public init(id: String, stationId: String, arrivalTime: String?, departureTime: String?,
                arrivalDoorSide: PlatformGuide.DoorSide? = nil, departureCarCount: Int? = nil) {
        self.departureCarCount = departureCarCount
        self.arrivalDoorSide = arrivalDoorSide
        self.id = id
        self.stationId = stationId
        self.arrivalTime = arrivalTime
        self.departureTime = departureTime
    }

    /// Compare calls with Journey.railSeconds on the same service day.
    /// A saved 00:15 call follows 23:55 just as a generated 24:15 call does.
    public func arrivalSeconds() -> Int? {
        guard let t = arrivalTime else { return nil }
        return Self.railMinutes(t).map { $0 * 60 }
    }

    public func departureSeconds() -> Int? {
        guard let t = departureTime else { return nil }
        return Self.railMinutes(t).map { $0 * 60 }
    }

    /// HH can exceed 23 (Japanese rail convention).
    public static func parseRailTime(_ timeStr: String) -> Int? {
        let parts = timeStr.split(separator: ":")
        guard parts.count == 2,
              let h = Int(parts[0]),
              let m = Int(parts[1]) else { return nil }
        return h * 3600 + m * 60
    }

    /// Minutes on the service day: before the rollover counts as 24:00+ so post-midnight sorts last.
    public static func railMinutes(_ timeStr: String) -> Int? {
        guard let secs = parseRailTime(timeStr) else { return nil }
        return railMinutes(fromMinutes: secs / 60)
    }

    public static func railMinutes(fromMinutes minutes: Int) -> Int {
        minutes < ServiceDay.rolloverHour * 60 ? minutes + 1440 : minutes
    }
}
