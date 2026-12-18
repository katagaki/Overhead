import Testing
@testable import Backbone

@Suite("Journey platform guidance")
struct PlatformNavigationTests {
    let a = Fixtures.stations[0].id
    let b = Fixtures.stations[1].id
    let c = Fixtures.stations[2].id

    private func run(_ destination: String?, side: PlatformGuide.DoorSide? = nil) -> TrainService {
        var calls = [
            TimetableEntry(id: "1", stationId: a, arrivalTime: nil, departureTime: "23:55"),
            TimetableEntry(id: "2", stationId: b, arrivalTime: "24:04",
                           departureTime: destination == nil ? nil : "24:05", arrivalDoorSide: side)
        ]
        if let destination {
            calls.append(TimetableEntry(id: "3", stationId: destination, arrivalTime: "24:15", departureTime: nil))
        }
        return TrainService(id: "local", lineId: "Railway:Test.Line", trainType: .local, direction: .outbound,
                            timetable: calls, destinationStationId: destination ?? b)
    }

    @Test func intermediateCallUsesOriginalDepartureBoard() {
        var line = Fixtures.line()
        line.platforms = [b + "|A": "1・2"]
        line.runPlatforms = ["Weekday|A|" + b: ["24:05": "2"]]
        let stop = line.arrival(stationID: b, boardingID: a, service: run(c, side: .left), calendar: .weekday)
        #expect(stop?.track == "2")
        #expect(stop?.side == .left)
        #expect(line.arrival(stationID: b, boardingID: a, service: run(c), calendar: .saturdayHoliday) == nil)
        #expect(line.arrival(stationID: b, boardingID: c, service: run(c), calendar: .weekday) == nil)
    }

    @Test func terminatingAndReversingTrainsDoNotUseDepartureTracks() {
        var line = Fixtures.line()
        line.platforms = [b + "|A": "1", b + "|D": "2"]
        #expect(line.arrival(stationID: b, boardingID: a, service: run(a), calendar: .weekday) == nil)
        let stop = line.arrival(stationID: b, boardingID: a, service: run(nil, side: .right), calendar: .weekday)
        #expect(stop?.track == nil)
        #expect(stop?.side == .right)
    }

    @Test func physicalAccessFollowsSelectedCar() {
        let guide = PlatformGuide(cars: 6, access: [
            .init(position: 1.4, facility: .stairs, onboardPosition: 1.8),
            .init(position: 3, facility: .elevator),
            .init(position: 5, facility: .stairs)
        ], gates: [], source: "https://example.org", checked: "2026-12-18")
        #expect(guide.nearbyAccess(car: 2).map(\.position) == [1.4, 3])
        #expect(guide.nearbyAccess(car: 6).map(\.position) == [5, 3])
        #expect(guide.nearbyAccess(car: 9) == guide.nearbyAccess(car: nil))
        #expect(guide.nearbyAccess(car: nil).first?.facility == .elevator)
    }
}
