import Foundation

public struct StationDeparture: Identifiable, Codable {
    public let id: String
    public let departureTime: String       // "HH:mm"
    public let trainType: TrainService.TrainType
    public let destination: LocalizedText
    public let isFirst: Bool
    public let isLast: Bool

    public init(id: String, departureTime: String, trainType: TrainService.TrainType, destination: LocalizedText, isFirst: Bool = false, isLast: Bool) {
        self.id = id
        self.departureTime = departureTime
        self.trainType = trainType
        self.destination = destination
        self.isFirst = isFirst
        self.isLast = isLast
    }

    public var localizedDestination: String { destination.localized }
}
