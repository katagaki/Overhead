import Foundation

public struct StationTimetableData: Codable {
    public let stationId: String
    public let railDirection: String
    public let railDirectionNames: LocalizedText
    public let departures: [StationDeparture]

    public init(stationId: String, railDirection: String, railDirectionNames: LocalizedText, departures: [StationDeparture]) {
        self.stationId = stationId
        self.railDirection = railDirection
        self.railDirectionNames = railDirectionNames
        self.departures = departures
    }

    public var localizedDirectionName: String { railDirectionNames.localized }
}
