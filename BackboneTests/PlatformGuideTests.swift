import Foundation
import Testing
@testable import Backbone

@Suite("LCD platform guides")
struct PlatformGuideTests {
    private let station = Fixtures.stations[0].id

    @Test func yokohamaThroughRequiresAHandoff() {
        let junction = "Station:JR-East.KeihinTohoku.HigashiKanagawa"
        let yokohama = "Station:JR-East.KeihinTohoku.Yokohama"
        func run(_ a: String, _ b: String, startsHere: Bool = true, continues: Bool = false) -> TrainService {
            TrainService(id: "test", lineId: "Railway:JR-East.KeihinTohoku", trainType: .local,
                         direction: a == junction ? .inbound : .outbound, timetable: [
                            TimetableEntry(id: "1", stationId: a, arrivalTime: nil, departureTime: "10:00"),
                            TimetableEntry(id: "2", stationId: b, arrivalTime: "10:10",
                                           departureTime: continues ? "10:10" : nil)
                         ], destinationStationId: b, originatesAtStart: startsHere)
        }
        #expect(run(yokohama, junction, continues: true).isYokohamaThroughService)
        #expect(run(junction, yokohama, startsHere: false).isYokohamaThroughService)
        #expect(!run(yokohama, junction).isYokohamaThroughService)
        #expect(!run(junction, yokohama).isYokohamaThroughService)
    }

    @Test func simultaneousJunctionDeparturesUseSeparateBoards() {
        let junction = "Station:JR-East.KeihinTohoku.HigashiKanagawa"
        let arrival = TimetableEntry(id: "jk13", stationId: junction, arrivalTime: "07:00", departureTime: nil)
        let start = TimetableEntry(id: "jk12", stationId: "Station:JR-East.KeihinTohoku.Yokohama",
                                   arrivalTime: nil, departureTime: "06:57")
        let train = TrainService(id: "through", lineId: "Railway:JR-East.KeihinTohoku",
                                 trainType: .local, direction: .outbound, timetable: [start, arrival],
                                 destinationStationId: junction, throughDestination: LocalizedText(ja: "八王子"))
        var line = Fixtures.line()
        var three = guide(1)
        three.doorSideA = .left
        var four = guide(2)
        four.doorSideA = .right
        line.platformGuides = [junction + "|3": three, junction + "|4": four]
        line.platforms = [junction + "|A": "4"]
        line.runPlatforms = ["Weekday|A|" + junction + "|Yokohama": ["07:00": "3"]]
        let main = TimetableEntry(id: "main", stationId: junction, arrivalTime: "07:00", departureTime: "07:00")
        #expect(line.doorSide(for: main, ascending: true, calendar: .weekday) == .right)
        #expect(line.doorSide(for: arrival, ascending: true, calendar: .weekday) == nil)
        #expect(line.doorSide(for: arrival, ascending: true, calendar: .weekday, service: train) == .left)
        #expect(line.doorSide(for: arrival, ascending: true, calendar: .saturdayHoliday, service: train) == nil)
    }

    @Test func shortTrainUsesOnlyVerifiedAccessPositions() throws {
        var guide = PlatformGuide(cars: 10, access: [
            .init(position: 1.1, facility: .elevator),
            .init(position: 9.9, facility: .stairs, onboardPosition: 10.3, gateIndex: 0)
        ], gates: [], source: "https://example.org/plan", checked: "2026-12-18")
        #expect(guide.forFormation(cars: 8) == nil)
        for invalid in [[1.1], [1.1, 8], [1.1, 0.5]] {
            guide.eightCarPositions = invalid
            #expect(guide.forFormation(cars: 8) == nil)
        }
        guide.eightCarPositions = [1.1, 7.875]
        let short = try #require(guide.forFormation(cars: 8))
        #expect(short.cars == 8)
        #expect(short.access.last?.keihinCenter(cars: 8) == 7.875)
        #expect(short.access.last?.gateIndex == 0)
        #expect(guide.forFormation(cars: 10)?.access.last?.onboardPosition == 10.3)
    }

    @Test func departureDoorsAreSpecificToCalendarAndFormation() throws {
        let guide = PlatformGuide(cars: 15, access: [
            .init(position: 4.375, facility: .stairsAndEscalator, tenCarDoor: 2,
                  doorsByDeparture: ["SaturdayHoliday|12:24": 1])
        ], tenCarPositions: [0.375], gates: [], source: "https://example.org/plan", checked: "2026-12-19")
        #expect(guide.forFormation(cars: 15, departure: "12:24", calendar: .saturdayHoliday)?.access.first?.door == 1)
        #expect(guide.forFormation(cars: 15, departure: "12:24", calendar: .weekday)?.access.first?.door == nil)
        #expect(guide.forFormation(cars: 10, departure: "12:24", calendar: .saturdayHoliday)?.access.first?.door == 2)
    }

    @Test func boardingRecommendationUsesVerifiedStopsForEachFormation() throws {
        var guide = PlatformGuide(cars: 15, access: [
            .init(position: 5.125, facility: .stairs, door: 1, tenCarDoor: 1),
            .init(position: 6.125, facility: .elevator, door: 1),
            .init(position: 7.625, facility: .stairs),
            .init(position: 9.875, facility: .escalator, door: 4)
        ], gates: [], source: "https://example.org/plan", checked: "2026-12-19")
        #expect(guide.recommendedAccess(car: 7)?.position == 5.125)
        #expect(guide.recommendedAccess(car: 10)?.door == 4)
        #expect(guide.forFormation(cars: 10) == nil)
        guide.tenCarPositions = [1.125, 2.125, 3.625, 10]
        #expect(guide.forFormation(cars: 10) == nil)
        guide.tenCarPositions = [1.125, 2.125, 3.625, 5.875]
        let short = try #require(guide.forFormation(cars: 10))
        #expect(short.recommendedAccess(car: 2)?.position == 1.125)
        #expect(short.recommendedAccess(car: 2)?.door == 1)
        #expect(short.forFormation(cars: 8) == nil)
    }

    @Test func keihinOnlyAllowsEndStairsBeyondTheTrain() {
        let first = PlatformGuide.Access(position: 0.1, facility: .stairs, onboardPosition: -0.3)
        var last = PlatformGuide.Access(position: 9.9, facility: .stairs, onboardPosition: 10.3)
        let lift = PlatformGuide.Access(position: 9.9, facility: .elevator, onboardPosition: 10.3)
        #expect(first.keihinCenter(cars: 10) == -0.3)
        #expect(first.onboardCenter == 0.1)
        #expect(last.keihinCenter(cars: 10) == 10.3)
        #expect(lift.keihinCenter(cars: 10) == lift.position)
        last.onboardPosition = 10.5
        #expect(last.keihinCenter(cars: 10) == last.position)
    }

    @Test func onboardSymbolDoesNotMoveThePhysicalAccessPoint() throws {
        let input = #"{"position":3.15,"facility":"stairsAndEscalator","onboardPosition":3.5}"#
        var point = try JSONDecoder().decode(PlatformGuide.Access.self, from: Data(input.utf8))
        #expect(point.position == 3.15)
        #expect(point.onboardCenter == 3.5)
        point.onboardPosition = 5
        #expect(point.onboardCenter == point.position)
        point.onboardPosition = nil
        #expect(point.onboardCenter == point.position)
    }

    @Test func odakyuTenCarGuideRequiresChiyodaThroughService() throws {
        let oh = "Station:Odakyu.Odawara.YoyogiUehara"
        let metro = "Station:TokyoMetro.Chiyoda.YoyogiUehara"
        let park = "Station:TokyoMetro.Chiyoda.YoyogiKoen"
        let kyodo = "Station:Odakyu.Odawara.Kyodo"
        func run(_ a: String, _ b: String, startsHere: Bool = true, onward: Bool = false,
                 type: TrainService.TrainType = .local) -> TrainService {
            TrainService(id: "test", lineId: "Railway:Odakyu.Odawara", trainType: type,
                         direction: .outbound, timetable: [
                            TimetableEntry(id: "1", stationId: a, arrivalTime: nil, departureTime: "10:00"),
                            TimetableEntry(id: "2", stationId: b, arrivalTime: "10:10", departureTime: nil)
                         ], destinationStationId: b, originatesAtStart: startsHere,
                         throughDestination: onward ? LocalizedText(ja: "綾瀬") : nil)
        }
        #expect(!run(oh, kyodo).isOdakyuChiyodaCommuter)
        #expect(!run(kyodo, oh).isOdakyuChiyodaCommuter)
        #expect(!run(oh, kyodo, onward: true).isOdakyuChiyodaCommuter)
        #expect(run(oh, kyodo, startsHere: false).isOdakyuChiyodaCommuter)
        #expect(run(kyodo, oh, onward: true).isOdakyuChiyodaCommuter)
        #expect(!run(kyodo, oh, onward: true, type: .limitedExpress).isOdakyuChiyodaCommuter)
        let towardOdawara = try #require(TrainService.joining([run(park, metro), run(oh, kyodo, type: .express)],
                                                            lineId: "out", direction: .outbound))
        let towardAyase = try #require(TrainService.joining([run(kyodo, oh), run(metro, park)],
                                                         lineId: "in", direction: .inbound))
        #expect(towardOdawara.isOdakyuChiyodaCommuter)
        #expect(towardAyase.isOdakyuChiyodaCommuter)
    }

    @Test func shimokitazawaUsesTheThroughTrainOnTheOdakyuLeg() throws {
        let stop = "Station:Odakyu.Odawara.ShimoKitazawa"
        let oh = "Station:Odakyu.Odawara.YoyogiUehara"
        let metro = "Station:TokyoMetro.Chiyoda.YoyogiUehara"
        var line = Fixtures.line()
        var outbound = guide(3)
        outbound.chiyodaThroughTypesA = ["Local", "SemiExpress"]
        var inbound = guide(4)
        inbound.chiyodaThroughTypesD = ["Express"]
        line.platformGuides = [stop + "|3": outbound, stop + "|4": inbound]
        func run(_ start: String, _ end: String, _ type: TrainService.TrainType,
                 through: Bool = false) -> TrainService {
            TrainService(id: "test", lineId: line.id, trainType: type, direction: .outbound,
                         timetable: [.init(id: "1", stationId: start, arrivalTime: nil, departureTime: "07:24"),
                                     .init(id: "2", stationId: end, arrivalTime: "07:27", departureTime: nil)],
                         destinationStationId: end, originatesAtStart: !through,
                         throughDestination: through && end == oh ? LocalizedText(ja: "綾瀬") : nil)
        }
        func resolve(_ service: TrainService?, ascending: Bool = true) -> PlatformGuide? {
            line.platformGuide(atStationId: stop, ascending: ascending, cars: 6,
                               departure: "07:27", calendar: .weekday, service: service)
        }
        let local = run(oh, stop, .local, through: true)
        #expect(resolve(nil) == nil)
        #expect(resolve(run(oh, stop, .local)) == nil)
        #expect(resolve(local) == outbound)
        #expect(resolve(local, ascending: false) == nil)
        #expect(resolve(run(stop, oh, .express, through: true), ascending: false) == inbound)
        #expect(resolve(run(oh, stop, .express, through: true)) == nil)
        let chiyoda = run("Station:TokyoMetro.Chiyoda.YoyogiKoen", metro, .local)
        let joined = try #require(TrainService.joining([chiyoda, run(oh, stop, .express)],
                                                       lineId: "joined", direction: .outbound))
        #expect(resolve(joined) == nil)
        line.platformGuides?[stop + "|1"] = guide(1)
        line.runPlatforms = ["Weekday|A|" + stop: ["07:27": "1"]]
        #expect(resolve(local) == guide(1))
    }

    @Test func compactGateCaptionsPreserveFullNames() throws {
        let input = #"{"ja":"甲州街道改札・新南改札","en":"Koshu-kaido • New South","compact":{"ja":"新南方面","en":"New South"}}"#
        let gate = try JSONDecoder().decode(PlatformGuide.Gate.self, from: Data(input.utf8))
        #expect(gate.ja == "甲州街道改札・新南改札")
        #expect(gate.compact?.ja == "新南方面")
        #expect(gate.compact?.en == "New South")
        #expect(try JSONDecoder().decode(PlatformGuide.Gate.self, from: JSONEncoder().encode(gate)) == gate)
    }

    private func guide(_ position: Double) -> PlatformGuide {
        PlatformGuide(cars: 6, access: [.init(position: position, facility: .elevator)],
                      gates: [], source: "https://example.org/plan", checked: "2026-12-16")
    }

    private func lookup(_ line: StaticTrainLine, cars: Int = 6) -> PlatformGuide? {
        line.platformGuide(atStationId: station, ascending: true, cars: cars,
                           departure: "08:12", calendar: .weekday)
    }

    @Test func guideUpdatePreservesInstalledLineUntilReplacementDecodes() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Line.json")
        var line = Fixtures.line()
        let encoder = JSONEncoder()
        let original = try encoder.encode([line])
        try original.write(to: file)

        line.platformGuides = [station + "|*": guide(2.5)]
        let update = try encoder.encode([line])
        let malformed = Data(String(decoding: update, as: UTF8.self)
            .replacingOccurrences(of: #""cars":6"#, with: #""cars":"bad""#).utf8)
        #expect(malformed != update)
        for candidate in [malformed, Data("[]".utf8)] {
            #expect(throws: LineDataError.self) {
                try LineStore.install(candidate, expectedID: line.id, in: directory)
            }
        }
        #expect(throws: LineDataError.self) {
            try LineStore.install(update, expectedID: "Railway:Test.Other", in: directory)
        }
        #expect(try Data(contentsOf: file) == original)
        #expect(!LineStore.failedFolders.contains(directory.lastPathComponent))

        let installed = try LineStore.install(update, expectedID: line.id, in: directory)
        let current = try #require(installed.first)
        #expect(lookup(current) == guide(2.5))
        #expect(try Data(contentsOf: file) == update)
    }

    @Test func intermediateGuidesRequireAnUnbrokenJourney() throws {
        var line = Fixtures.line()
        let stop = line.stations[1].id
        var forward = guide(3.5), reverse = guide(2.5)
        forward.intermediateDirection = .ascending
        reverse.intermediateDirection = .descending
        line.platformGuides = [stop + "|1": forward, stop + "|2": reverse]
        line = try JSONDecoder().decode(StaticTrainLine.self, from: JSONEncoder().encode(line))
        func position(_ path: [Int], ascending: Bool = true, departure: String? = "08:01") -> Double? {
            let calls = path.enumerated().map { i, index in
                TimetableEntry(id: String(i), stationId: line.stations[index].id,
                               arrivalTime: nil, departureTime: "08:0" + String(i))
            }
            let train = TrainService(id: "run", lineId: line.id, trainType: .local,
                                     direction: ascending ? .outbound : .inbound, timetable: calls,
                                     destinationStationId: calls.last!.stationId)
            return line.platformGuide(atStationId: stop, ascending: ascending, cars: 6,
                                      departure: departure, calendar: .weekday,
                                      service: train)?.access.first?.position
        }
        #expect(position([0, 1, 2]) == 3.5)
        #expect(position([2, 1, 0], ascending: false) == 2.5)
        #expect(position([1, 2], departure: "08:00") == nil)
        #expect(position([0, 1]) == nil)
        #expect(position([0, 1, 0]) == nil)
        #expect(position([2, 1, 1], ascending: false) == nil)
        #expect(position([0, 1, 2], departure: nil) == nil)
        #expect(position([0, 1, 2], departure: "08:02") == nil)
        line.platformGuides?[stop + "|3"] = forward
        #expect(position([0, 1, 2]) == nil)
        line.platforms = [stop + "|A": "2"]
        #expect(position([0, 1, 2]) == 2.5)
    }

    @Test func gateGroupsAllowSharedLiftsAndLegacyData() throws {
        let json = """
        {"cars":11,"gates":[{"ja":"南口","en":"South"},{"ja":"北口","en":"North"}],
         "access":[{"position":2,"facility":"stairs","gateIndex":0},
                   {"position":4,"facility":"elevator"},
                   {"position":7,"facility":"stairs","gateIndex":1}],
         "source":"https://example.org/plan","checked":"2026-12-16"}
        """
        func grouped(_ input: String) throws -> Bool {
            try JSONDecoder().decode(PlatformGuide.self, from: Data(input.utf8)).hasGateGroups
        }
        #expect(try grouped(json))
        #expect(try !grouped(json.replacingOccurrences(of: "Index\":1", with: "Index\":2")))
        #expect(try !grouped(json.replacingOccurrences(of: "gateIndex", with: "unknown")))
    }

    @Test func connectingGateKeepsDirectGroupsAndSkipsUnassignedStairs() throws {
        let input = """
        {"cars":11,"gates":[{"ja":"中央改札","en":"Central Gate"}],
         "connectingGate":{"ja":"アトレ1改札","en":"atre1 Gate"},
         "access":[{"position":1,"facility":"stairs","toConnectingGate":true},
                   {"position":2,"facility":"elevator","gateIndex":0},
                   {"position":3,"facility":"stairs"},
                   {"position":4,"facility":"escalator","toConnectingGate":true}],
         "source":"https://example.org/plan","checked":"2026-12-17"}
        """
        var guide = try JSONDecoder().decode(PlatformGuide.self, from: Data(input.utf8))
        #expect(guide.hasGateGroups)
        #expect(guide.connectingAccess == [0, 3])
        #expect(try JSONDecoder().decode(PlatformGuide.self, from: JSONEncoder().encode(guide)) == guide)
        guide.connectingGate = nil
        #expect(guide.connectingAccess.isEmpty)
    }

    @Test func rampOnlyGuideRequiresKnownTrackAndValidCar() throws {
        var line = Fixtures.line()
        var ramp = PlatformGuide(cars: 6, access: [], gates: [], rampPositions: [5.5],
                                 source: "https://example.org/plan", checked: "2026-12-17")
        line.platformGuides = [station + "|1": ramp]
        #expect(lookup(line) == nil)
        line.platforms = [station + "|A": "1"]
        let decoded = try JSONDecoder().decode(StaticTrainLine.self, from: JSONEncoder().encode(line))
        #expect(lookup(decoded) == ramp)
        for invalid in [[], [-0.5], [6.0]] {
            ramp.rampPositions = invalid
            line.platformGuides?[station + "|1"] = ramp
            #expect(lookup(line) == nil)
        }
    }

    @Test func runOverridesDirectionAndSharedGuide() throws {
        var line = Fixtures.line()
        line.platforms = [station + "|A": "1"]
        line.platformGuides = [station + "|*": guide(0.5), station + "|1": guide(1.5), station + "|2": guide(2.5)]
        #expect(lookup(line) == guide(1.5))
        line.runPlatforms = ["Weekday|A|" + station: ["08:12": "2"]]
        let decoded = try JSONDecoder().decode(StaticTrainLine.self, from: JSONEncoder().encode(line))
        #expect(lookup(decoded) == guide(2.5))
        #expect(lookup(decoded, cars: 10) == nil)
    }

    @Test func ambiguousOrMissingTracksRequireExplicitSharedLayout() {
        var line = Fixtures.line()
        #expect(lookup(line) == nil)
        line.platformGuides = [station + "|1": guide(0.5)]
        #expect(lookup(line) == nil)
        line.platforms = [station + "|A": "1・2"]
        #expect(lookup(line) == nil)
        line.platformGuides?[station + "|*"] = guide(4.5)
        #expect(lookup(line) == guide(4.5))
        line.platformGuides?[station + "|*"] = guide(6)
        #expect(lookup(line) == nil)
    }

    @Test func directionResolvesSharedIslandsWithoutInventingATrack() {
        var line = Fixtures.line()
        line.platformGuides = [station + "|@A": guide(2.5), station + "|@D": guide(3.5),
                               station + "|*": guide(4.5), station + "|2": guide(5.5)]
        #expect(lookup(line) == guide(2.5))
        line.platforms = [station + "|A": "1・2"]
        #expect(lookup(line) == guide(2.5))
        #expect(line.platform(atStationId: station, ascending: true) == "1・2")
        #expect(line.platformGuide(atStationId: station, ascending: false, cars: 6,
                                   departure: nil, calendar: .weekday) == guide(3.5))
        line.runPlatforms = ["Weekday|A|" + station: ["08:12": "2"]]
        #expect(lookup(line) == guide(5.5))
    }

    @Test func doorSideRequiresTheMatchingDirectionAndTrack() throws {
        var line = Fixtures.line()
        var one = guide(1)
        one.doorSideA = .left
        var two = guide(2)
        two.doorSideA = .right
        line.platformGuides = [station + "|1": one, station + "|2": two]
        line.platforms = [station + "|A": "1", station + "|D": "1"]
        let stop = TimetableEntry(id: "call", stationId: station, arrivalTime: "08:11", departureTime: "08:12")
        #expect(line.doorSide(for: stop, ascending: true, calendar: .weekday) == .left)
        #expect(line.doorSide(for: stop, ascending: false, calendar: .weekday) == nil)
        line.runPlatforms = ["Weekday|A|" + station: ["08:12": "2"]]
        let decoded = try JSONDecoder().decode(StaticTrainLine.self, from: JSONEncoder().encode(line))
        #expect(decoded.doorSide(for: stop, ascending: true, calendar: .weekday) == .right)
        line.platforms?[station + "|A"] = "1・2"
        line.runPlatforms = nil
        #expect(line.doorSide(for: stop, ascending: true, calendar: .weekday) == nil)
    }

    @Test func arrivalSideAtTerminusMustBeExplicit() throws {
        var line = Fixtures.line()
        var common = guide(1)
        common.doorSideA = .right
        line.platformGuides = [station + "|*": common]
        let stop = TimetableEntry(id: "end", stationId: station, arrivalTime: "08:11", departureTime: nil)
        #expect(line.doorSide(for: stop, ascending: true, calendar: .weekday) == nil)
        let known = TimetableEntry(id: "end", stationId: station, arrivalTime: "08:11", departureTime: nil,
                                   arrivalDoorSide: .left)
        let decoded = try JSONDecoder().decode(TimetableEntry.self, from: JSONEncoder().encode(known))
        #expect(line.doorSide(for: decoded, ascending: true, calendar: .weekday) == .left)
    }

    @Test func afterMidnightCallUsesServiceDayTrack() {
        var line = Fixtures.line()
        var four = guide(1)
        four.doorSideA = .left
        var five = guide(2)
        five.doorSideA = .right
        line.platformGuides = [station + "|4": four, station + "|5": five]
        let key = "Weekday|A|" + station
        line.runPlatforms = [key: ["24:10": "4", "27:59": "5", "28:00": "4"],
                             "SaturdayHoliday|A|" + station: ["24:10": "5"]]
        for time in ["00:10", "24:10"] {
            let stop = TimetableEntry(id: "call", stationId: station, arrivalTime: nil, departureTime: time)
            #expect(line.doorSide(for: stop, ascending: true, calendar: .weekday) == .left)
            #expect(line.doorSide(for: stop, ascending: true, calendar: .saturdayHoliday) == .right)
            #expect(line.platformGuide(atStationId: station, ascending: true, cars: 6,
                                       departure: time, calendar: .weekday) == four)
        }
        func track(_ time: String) -> String? {
            line.platform(atStationId: station, ascending: true, departure: time, calendar: .weekday)
        }
        #expect(track("03:59") == "5")
        #expect(track("04:00") == nil)
        #expect(track("00:11") == nil)
        line.runPlatforms?[key]?["00:10"] = "5"
        #expect(track("00:10") == "5")
        #expect(track("24:10") == "4")
    }

    @Test func boardingAcrossMidnightUsesTheScheduledRevision() {
        let next = Fixtures.stations[1].id
        var revision = ScheduleRevision(validFrom: "2026-12-19")
        revision.platforms = [station + "|A": "3"]
        var base = Fixtures.line(revisions: [revision])
        base.platforms = [station + "|A": "1", station + "|D": "2"]
        func track(_ date: Date, to id: String) -> String? {
            base.applyingRevisions(onDayKey: StaticTrainData.dayKey(for: date))
                .boardingPlatform(atStationId: station, nextStationId: id, departureAt: date)
        }
        let late = Fixtures.jst(2026, 12, 19, 0, 15)
        #expect(track(late, to: next) == "1")
        #expect(track(Fixtures.jst(2026, 12, 19, 8), to: next) == "3")
        #expect(track(late, to: station) == nil)
        #expect(base.boardingPlatform(atStationId: station, nextStationId: station) == nil)
    }

    @Test func arrivalAfterThroughJunctionUsesLocalDirection() {
        var line = Fixtures.line()
        let junction = Station(id: "Station:Partner.C", name: "丙", nameEn: "Charlie",
                               stationCode: "P01", latitude: nil, longitude: nil)
        var partner = StaticTrainLine(id: "Railway:Partner", name: line.name, operatorId: line.operatorId,
                                      colorHex: line.colorHex, stations: [junction], hopTimesMinutes: [],
                                      directions: [], delayInfo: line.delayInfo)
        partner.throughServices = [ThroughService(junctionStationId: junction.id, end: .ascending,
            lineNameJa: "", lineNameEn: "", towardJa: "", towardEn: "", connectingLineId: line.id)]
        let stop = Fixtures.stations[1].id
        let train = TrainService(id: "through", lineId: partner.id + "+" + line.id, trainType: .local,
                                 direction: .inbound, timetable: [
                                    TimetableEntry(id: "0", stationId: junction.id, arrivalTime: nil, departureTime: "08:00"),
                                    TimetableEntry(id: "1", stationId: stop, arrivalTime: "08:10", departureTime: "08:11"),
                                    TimetableEntry(id: "2", stationId: station, arrivalTime: "08:20", departureTime: nil)
                                 ], destinationStationId: station)
        var layout = guide(2.5)
        layout.intermediateDirection = .descending
        line.platformGuides = [stop + "|2": layout]
        func afterJunction(_ incoming: StaticTrainLine?) -> PlatformGuide? {
            line.platformGuide(atStationId: stop, ascending: false, cars: 6, departure: "08:11",
                               calendar: .weekday, service: train, incomingLine: incoming)
        }
        #expect(afterJunction(partner) == nil)
        #expect(line.arrivalAscends(from: junction.id, to: stop, incomingLine: partner) == nil)
        line.throughServices = [ThroughService(junctionStationId: Fixtures.stations[2].id, end: .ascending,
            lineNameJa: "", lineNameEn: "", towardJa: "", towardEn: "", connectingLineId: partner.id)]
        #expect(afterJunction(nil) == nil)
        #expect(afterJunction(partner) == layout)
        #expect(line.arrivalAscends(from: junction.id, to: stop, incomingLine: partner) == false)
        #expect(line.arrivalAscends(from: station, to: stop, incomingLine: nil) == true)
        #expect(line.arrivalAscends(from: junction.id, to: Fixtures.stations[2].id, incomingLine: partner) == nil)
    }

    @Test func revisionCanRetireAnOldLayout() {
        var revision = ScheduleRevision(validFrom: "2026-12-16")
        revision.platformGuides = [:]
        var line = Fixtures.line(revisions: [revision])
        line.platformGuides = [station + "|*": guide(2.5)]
        #expect(lookup(line.applyingRevisions(onDayKey: 20261215)) == guide(2.5))
        #expect(lookup(line.applyingRevisions(onDayKey: 20261216)) == nil)
    }
}

extension PlatformGuideTests {
    @Test func platformRestroomsAreOptional() throws {
        let json = """
        {"cars":8,"gates":[],"access":[{"position":6.25,"facility":"stairsAndEscalator"}],
         "restroomPositions":[6.75],"source":"https://example.org/plan","checked":"2026-12-16"}
        """
        let decoded = try JSONDecoder().decode(PlatformGuide.self, from: Data(json.utf8))
        #expect(decoded.restroomPositions == [6.75])
        #expect(guide(0.5).restroomPositions == nil)
        #expect(try JSONDecoder().decode(PlatformGuide.self, from: JSONEncoder().encode(decoded)) == decoded)
    }

    @Test func platformSlopesFollowTheCarOrder() throws {
        let json = """
        [{"position":3.15,"facility":"stairsAndEscalator","lowerEnd":"lastCar"},
         {"position":4.85,"facility":"elevator"},
         {"position":6.4,"facility":"stairs","lowerEnd":"firstCar"},
         {"position":7,"facility":"escalator"}]
        """
        let access = try JSONDecoder().decode([PlatformGuide.Access].self, from: Data(json.utf8))
        #expect(access.map { $0.slopesDownToRight(reversed: false) } == [true, false, false, false])
        #expect(access.map { $0.slopesDownToRight(reversed: true) } == [false, false, true, true])
    }

    @Test func oneFacilityCanServeSeveralGates() throws {
        let json = """
        {"cars":10,"gates":[{"ja":"西","en":"West"},{"ja":"北","en":"North"},{"ja":"東","en":"East"}],
         "access":[{"position":2,"facility":"stairs","gateIndex":0},
                   {"position":8,"facility":"stairs","gateIndex":1},
                   {"position":9,"facility":"elevator","sharedGateIndices":[1,2]}],
         "source":"https://example.org/plan","checked":"2026-12-16"}
        """
        func diagram(_ indices: String) throws -> PlatformGuide {
            let text = json.replacingOccurrences(of: "[1,2]", with: indices)
            return try JSONDecoder().decode(PlatformGuide.self, from: Data(text.utf8))
        }
        let shared = try diagram("[1,2]")
        #expect(shared.access.count == 3)
        #expect(!shared.hasGateGroups)
        #expect(shared.gateCenters == [2, 8.5, 9])
        let encoded = try JSONEncoder().encode(shared)
        #expect(try JSONDecoder().decode(PlatformGuide.self, from: encoded) == shared)
        for invalid in ["[]", "[2]", "[2,2]", "[2,1]", "[1,3]", "[-1,2]", "[1,2],\"gateIndex\":1"] {
            #expect(try diagram(invalid).gateCenters == nil)
        }
    }

    @Test func mixedGateCentersFollowTheTrain() throws {
        let json = """
        {"cars":10,"gates":[{"ja":"南","en":"South","position":2.6},
                            {"ja":"中央","en":"Central"},{"ja":"北","en":"North","position":9.85}],
         "access":[{"position":8.25,"facility":"stairsAndEscalator","gateIndex":1},
                   {"position":9.6,"facility":"elevator","gateIndex":1}],
         "source":"https://example.org/plan","checked":"2026-12-16"}
        """
        func centers(_ input: String) throws -> [Double]? {
            try JSONDecoder().decode(PlatformGuide.self, from: Data(input.utf8)).gateCenters
        }
        #expect(try centers(json) == [2.6, 8.925, 9.85])
        #expect(try centers(json.replacingOccurrences(of: "gateIndex", with: "unknown")) == nil)
        #expect(try centers(json.replacingOccurrences(of: "2.6", with: "9.8")) == nil)
        #expect(try centers(json.replacingOccurrences(of: "Index\":1", with: "Index\":3")) == nil)
    }

    @Test func directPlatformGatesDoNotRequireStairs() throws {
        let data = Data(#"{"cars":6,"access":[],"gates":[{"ja":"改札","en":"Ticket Gate","position":3.5,"exits":"1・2"}],"checked":"2026-12-16","source":"https://example.org/map"}"#.utf8)
        var line = Fixtures.line()
        let decoder = JSONDecoder()
        line.platformGuides = [station + "|*": try decoder.decode(PlatformGuide.self, from: data)]
        #expect(lookup(line)?.gates.first?.position == 3.5)
        #expect(lookup(line)?.gates.first?.exits == "1・2")
        let invalid = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "3.5", with: "6.5")
        line.platformGuides = [station + "|*": try decoder.decode(PlatformGuide.self, from: Data(invalid.utf8))]
        #expect(lookup(line) == nil)
    }
}
