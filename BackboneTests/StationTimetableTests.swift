import Foundation
import Testing
@testable import Backbone

@Suite("Station timetables")
struct StationTimetableTests {

    private static func line(
        isLoop: Bool = false, stations: Int = 3, runs: [TimetableRun] = []
    ) -> StaticTrainLine {
        StaticTrainLine(
            id: "Railway:Test.Timetable", nameJa: "試験線", nameEn: "Test Line",
            operatorId: "Operator:Test", colorHex: "#336699",
            stations: (0..<stations).map {
                Station(id: "s\($0)", name: "駅\($0)", nameEn: "Stop \($0)", nameKo: "역\($0)",
                        stationCode: "", latitude: nil, longitude: nil)
            },
            hopTimesMinutes: Array(repeating: 2, count: stations - 1),
            timetableRuns: runs, isLoop: isLoop,
            directions: [true, false].map {
                StaticLineDirection(id: $0 ? "up" : "down", nameJa: "方面", nameEn: "For", isAscending: $0,
                                    weekday: Fixtures.pattern([]), saturdayHoliday: Fixtures.pattern([]))
            },
            delayInfo: Fixtures.delayInfo
        )
    }

    @Test func loopKeepsBothDirectionsAtTheArrayEnds() {
        let runs = [
            TimetableRun(.weekday, true, 0, true, .local, [480, 482, 484, 486, 488]),
            TimetableRun(.weekday, false, 2, true, .local, [480, 482, 484, 486, 488]),
        ]
        for station in ["s0", "s2"] {
            let loop = StaticTimetableGenerator.stationTimetables(
                for: Self.line(isLoop: true, runs: runs), stationId: station, calendar: .weekday)
            #expect(loop.map(\.railDirection) == ["up", "down"])
        }
        let straight = StaticTimetableGenerator.stationTimetables(
            for: Self.line(runs: [TimetableRun(.weekday, true, 0, true, .local, [480, 482, 484])]),
            stationId: "s2", calendar: .weekday)
        #expect(straight.isEmpty)
    }

    @Test func trainsLeavingInTheSameMinuteAreAllListed() throws {
        let runs = [
            TimetableRun(.weekday, true, 0, true, .local, [495, 500], terminates: true),
            TimetableRun(.weekday, true, 0, false, .express, [495, -1, 500]),
            TimetableRun(.weekday, true, 0, true, .express, [495, -1, 500]),
        ]
        let timetable = try #require(StaticTimetableGenerator.stationTimetables(
            for: Self.line(runs: runs), stationId: "s0", calendar: .weekday).first)
        #expect(Set(timetable.departures.map(\.trainType)) == [.local, .express])
        #expect(timetable.departures.count == 2)
        #expect(timetable.departures.allSatisfy { $0.isFirst && $0.isLast })
        #expect(timetable.departures.first { $0.trainType == .local }?.destination.ko == "역1")
    }

    @Test func loopLegsMergeOnlyWhenTheRideStillPassesTheStop() {
        let line = Self.line(isLoop: true, stations: 30)
        func leg(_ from: Int, _ to: Int) -> StaticTrainData.TransferLeg {
            StaticTrainData.TransferLeg(staticLine: line, fromStation: line.stations[from], toStation: line.stations[to], minutes: 1)
        }
        #expect(!StaticTrainData.ridesThrough(leg(3, 12), leg(12, 20)))
        #expect(StaticTrainData.ridesThrough(leg(3, 8), leg(8, 12)))
        #expect(StaticTrainData.ridesThrough(leg(3, 25), leg(25, 20)))
        #expect(!StaticTrainData.ridesThrough(leg(3, 12), leg(12, 5)))
    }

    @Test func directionNameDropsItsNote() {
        #expect(LocalizedText(ja: "外回り（品川・渋谷方面）").localizedWithoutNote == "外回り")
        #expect(LocalizedText(ja: "Outer Loop (for Shinagawa)").localizedWithoutNote == "Outer Loop")
        #expect(LocalizedText(ja: "외선순환(시나가와 방면)").localizedWithoutNote == "외선순환")
    }
}
