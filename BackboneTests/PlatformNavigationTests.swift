import Foundation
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

extension PlatformNavigationTests {
    @Test func formationChangesAtTheCouplingStop() throws {
        var line = Fixtures.line()
        line.timetableRuns = [TimetableRun(.weekday, true, 0, true, .local, [480, 490, 500])]
        line.runCarCounts = ["Weekday|A|" + a + "|08:00": [15, 10]]
        let service = try #require(StaticTimetableGenerator.services(for: line, calendar: .weekday).first)
        let journey = Journey(id: UUID(), service: service, line: line.trainLine, boardingStationId: a,
                              alightingStationId: c, startedAt: Date(), serviceDay: ServiceDay(year: 2026, month: 12, day: 18))
        var state = TrainPositionState(progress: 0.4, segmentFrom: 0, segmentTo: 1, segmentProgress: 0.8,
                                       currentStationIndex: nil, nextStationName: "", nextStationNameEn: "",
                                       delayMinutes: 0, estimatedArrival: Date(), status: .onTime, trackingModeRaw: "Timetable")
        #expect(journey.scheduledCarCount(at: state) == 15)
        state.currentStationIndex = 1
        #expect(journey.scheduledCarCount(at: state) == 10)
        #expect(line.arrival(stationID: b, boardingID: a, service: service, calendar: .weekday)?.scheduledCars == 15)
        #expect(line.arrival(stationID: c, boardingID: a, service: service, calendar: .weekday)?.scheduledCars == 10)
    }

    @Test func exactFormationRequiresMatchingCalendarAndLength() throws {
        var line = Fixtures.line()
        let key = "Weekday|A|" + a + "|23:55"
        line.exactStationTimes = [key: [1435, 1445, 1455]]
        line.runCarCounts = [key: [15]]
        let ride = try #require(StaticTimetableGenerator.services(for: line, calendar: .weekday).first)
        #expect(ride.timetable.map(\.departureCarCount) == [15, 15, nil])
        #expect(StaticTimetableGenerator.services(for: line, calendar: .saturdayHoliday).first?.timetable.first?.departureCarCount == nil)
        line.runCarCounts = [key: [15, 15, 10]]
        #expect(StaticTimetableGenerator.services(for: line, calendar: .weekday).first?.timetable.first?.departureCarCount == nil)
    }
}

extension PlatformNavigationTests {
    @Test func reverseExpressKeepsSegmentOffsetsAndRevisionsClearStaleCounts() throws {
        var line = Fixtures.line()
        let key = "Weekday|D|" + c + "|08:00"
        let run = TimetableRun(.weekday, false, 2, true, .express, [480, -1, 500])
        line.timetableRuns = [run]
        line.runCarCounts = [key: [15]]
        let service = try #require(StaticTimetableGenerator.services(for: line, calendar: .weekday).first)
        #expect(service.timetable.map(\.stationId) == [c, a])
        #expect(service.timetable.map(\.departureCarCount) == [15, nil])
        let saved = try JSONEncoder().encode(service)
        #expect(try JSONDecoder().decode(TrainService.self, from: saved).timetable.first?.departureCarCount == 15)
        var revision = ScheduleRevision(validFrom: "2027-03-13")
        revision.timetableRuns = [run]
        line.scheduleRevisions = [revision]
        #expect(line.applyingRevisions(onDayKey: 20270313).runCarCounts == nil)
        revision.runCarCounts = [key: [10]]
        line.scheduleRevisions = [revision]
        #expect(line.applyingRevisions(onDayKey: 20270313).runCarCounts?[key] == [10])
    }
}
