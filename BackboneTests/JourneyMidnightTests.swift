import Foundation
import Testing
@testable import Backbone

@Suite("Journeys across midnight")
struct JourneyMidnightTests {
    private func lastTrainJourney(on day: ServiceDay, calendar: ScheduleCalendar) throws -> Journey {
        let line = Fixtures.line()
        let service = try #require(StaticTimetableGenerator.services(for: line, calendar: calendar).first)
        return Journey(
            id: UUID(),
            service: service,
            line: line.trainLine,
            boardingStationId: Fixtures.stations[0].id,
            alightingStationId: Fixtures.stations[2].id,
            startedAt: day.date(atRailSeconds: 23 * 3600),
            serviceDay: day
        )
    }

    @Test(arguments: ["00:15", "24:15"])
    func doorNoticeAfterMidnight(time: String) {
        let day = ServiceDay(year: 2026, month: 11, day: 20)
        let line = Fixtures.line().trainLine
        let stops = line.stations
        let calls = [
            TimetableEntry(id: "start", stationId: stops[0].id, arrivalTime: nil, departureTime: "23:55"),
            TimetableEntry(id: "end", stationId: stops[1].id, arrivalTime: time, departureTime: nil)
        ]
        let train = TrainService(id: "last", lineId: line.id, trainType: .local, direction: .outbound,
                                 timetable: calls, destinationStationId: stops[1].id)
        let journey = Journey(id: UUID(), service: train, line: line, boardingStationId: stops[0].id,
                              alightingStationId: stops[1].id, startedAt: day.midday, serviceDay: day)
        let arrival = Fixtures.jst(2026, 11, 21, 0, 15)
        #expect(journey.scheduledTimes.arrival == arrival)
        let state = TrainPositionState(progress: 0.99, segmentFrom: 0, segmentTo: 1, segmentProgress: 0.99,
                                       currentStationIndex: nil, nextStationName: "", nextStationNameEn: "",
                                       delayMinutes: 0, estimatedArrival: arrival, status: .onTime, trackingModeRaw: "Timetable")
        for offset in [-9.0, -8, -4, 0] {
            let notice = journey.imminentArrival(from: state, at: arrival.addingTimeInterval(offset), within: 8)
            #expect(notice?.id == ((-8.0..<0).contains(offset) ? "end" : nil))
        }
    }

    @Test func departureRolloverUsesServiceDayBoundary() {
        let stop = TimetableEntry(id: "call", stationId: "station", arrivalTime: "03:59", departureTime: "04:00")
        #expect(stop.arrivalSeconds() == 27 * 3600 + 59 * 60)
        #expect(stop.departureSeconds() == 4 * 3600)
    }

    @Test func generatedTimesRunPastTwentyFour() throws {
        let journey = try lastTrainJourney(on: ServiceDay(year: 2026, month: 11, day: 20), calendar: .weekday)
        #expect(journey.journeyTimetable.map { $0.arrivalTime ?? $0.departureTime } == ["23:55", "24:05", "24:15"])
    }

    @Test func scheduledTimesLandOnTheNextCalendarDate() throws {
        let journey = try lastTrainJourney(on: ServiceDay(year: 2026, month: 11, day: 20), calendar: .weekday)
        let times = journey.scheduledTimes
        #expect(times.departure == Fixtures.jst(2026, 11, 20, 23, 55))
        #expect(times.arrival == Fixtures.jst(2026, 11, 21, 0, 15))
        #expect(journey.scheduledStationTimes == [
            Fixtures.jst(2026, 11, 20, 23, 55),
            Fixtures.jst(2026, 11, 21, 0, 5),
            Fixtures.jst(2026, 11, 21, 0, 15),
        ])
    }

    @Test func railSecondsKeepCountingAfterMidnight() throws {
        let journey = try lastTrainJourney(on: ServiceDay(year: 2026, month: 11, day: 20), calendar: .weekday)
        let midway = Fixtures.jst(2026, 11, 21, 0, 10)
        #expect(journey.railSeconds(at: midway) == 24 * 3600 + 10 * 60)
        let bravo = try #require(journey.journeyTimetable[1].arrivalSeconds())
        let charlie = try #require(journey.journeyTimetable[2].arrivalSeconds())
        #expect(bravo < journey.railSeconds(at: midway))
        #expect(journey.railSeconds(at: midway) < charlie)
        #expect(journey.railDate(charlie) == Fixtures.jst(2026, 11, 21, 0, 15))
    }

    @Test func journeyStartedAfterMidnightKeepsItsServiceDay() throws {
        let day = ServiceDay(containing: Fixtures.jst(2026, 11, 24, 0, 2))
        #expect(day.key == 20261123)
        let journey = try lastTrainJourney(on: day, calendar: day.scheduleCalendar)
        #expect(journey.scheduledTimes.departure == Fixtures.jst(2026, 11, 23, 23, 40))
        #expect(journey.scheduledTimes.arrival == Fixtures.jst(2026, 11, 24, 0, 0))
    }

    @Test func journeyRoundTripsThroughCodable() throws {
        let journey = try lastTrainJourney(on: ServiceDay(year: 2026, month: 11, day: 20), calendar: .weekday)
        let decoded = try JSONDecoder().decode(Journey.self, from: JSONEncoder().encode(journey))
        #expect(decoded.serviceDay == journey.serviceDay)
        #expect(decoded.scheduledTimes.arrival == Fixtures.jst(2026, 11, 21, 0, 15))
    }

    @Test func throughTrainKeepsItsServiceLine() throws {
        let json = #"{"calendar":"Weekday","ascending":true,"startIndex":0,"stops":[480,490,500],"# +
            #""startsHere":true,"type":"LimitedExpress","terminates":false,"serviceLineId":"Railway:Test.Other"}"#
        let run = try JSONDecoder().decode(TimetableRun.self, from: Data(json.utf8))
        let line = StaticTrainLine(
            id: "Railway:Test.Line", nameJa: "試験線", nameEn: "Test Line",
            operatorId: "Operator:Test", colorHex: "#336699",
            stations: Fixtures.stations, hopTimesMinutes: [10, 10],
            timetableRuns: [run, TimetableRun(.weekday, true, 0, true, .local, [510, 520, 530])],
            directions: [Fixtures.direction(weekday: [], saturdayHoliday: [])],
            delayInfo: Fixtures.delayInfo
        )
        let services = StaticTimetableGenerator.services(for: line, calendar: .weekday)
        #expect(services.map(\.serviceLineId) == ["Railway:Test.Other", nil])
    }
}
