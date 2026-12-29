import Foundation
import Testing
@testable import Backbone

@Suite("Passenger stop announcements")
struct JourneyCallTests {
    private let day = ServiceDay(year: 2026, month: 12, day: 16)

    @Test func skyAccessServiceNames() {
        let sky = "Railway:Keisei.NaritaSkyAccess"
        let main = "Railway:Keisei.Main"
        for type in TrainService.TrainType.allCases {
            let orange = type == .limitedExpress || type == .rapidLimitedExpress
            #expect(type.isAccessExpress(on: sky) == orange)
            #expect(type.isAccessExpress(on: main + "+" + sky) == orange)
            #expect(type.isAccessExpress(on: sky + "+" + main) == orange)
            #expect(!type.isAccessExpress(on: main))
        }
    }

    @Test(arguments: [false, true], [false, true])
    func serviceLineChangesAtOshiage(reverse: Bool, viaSky: Bool) {
        let toei = "Railway:Toei.Asakusa"
        let sky = "Railway:Keisei.NaritaSkyAccess"
        let oshiage = "Railway:Keisei.Oshiage"
        var sections = [toei, oshiage, "Railway:Keisei.Main"]
        if viaSky { sections.append(sky) }
        var ids = ["Toei.Asakusa.Asakusa", "Toei.Asakusa.Oshiage", "Keisei.Oshiage.Aoto",
                   "Keisei.Main.KeiseiTakasago", viaSky ? "Keisei.NaritaSkyAccess.HigashiMatsudo" : "Keisei.Main.KeiseiKoiwa"]
        if reverse {
            sections.reverse()
            ids[1] = "Keisei.Oshiage.Oshiage"
            ids.reverse()
        }
        let stations = ids.map { Station(id: "Station:" + $0, name: $0, nameEn: $0, stationCode: "",
                                         latitude: nil, longitude: nil) }
        let line = TrainLine(id: sections.joined(separator: "+"), name: "直通", nameEn: "Through",
                             operatorId: "test", stations: stations, colorHex: "#112233")
        let calls = stations.map { TimetableEntry(id: $0.id, stationId: $0.id, arrivalTime: nil, departureTime: "10:00") }
        let train = TrainService(id: "airport", lineId: line.id, trainType: .rapidLimitedExpress,
                                 direction: .outbound, timetable: calls, destinationStationId: stations[4].id)
        let trip = Journey(id: UUID(), service: train, line: line, boardingStationId: stations[0].id,
                           alightingStationId: stations[4].id, startedAt: day.midday, serviceDay: day)
        let index = reverse ? 3 : 1
        var approach = position(index)
        approach.currentStationIndex = nil
        let before = trip.airportServiceLine(at: approach)
        let after = trip.airportServiceLine(at: position(index))
        #expect((reverse ? after : before) == toei)
        let keisei = reverse ? before : after
        #expect(train.trainType.isAccessExpress(on: keisei) == viaSky)
        #expect(keisei == (viaSky ? sky : oshiage))
    }

    @Test(arguments: [false, true], [false, true])
    func hokusoAirportContinuation(direct: Bool, inbound: Bool) {
        let codes = inbound ? ["HS14", "KS10"] : ["HS12", "HS14"]
        let stops = codes.map {
            Station(id: "Station:Hokuso.Hokuso." + $0, name: $0, nameEn: $0, stationCode: $0,
                    latitude: nil, longitude: nil)
        }
        let line = TrainLine(id: "Railway:Hokuso.Hokuso", name: "北総線", nameEn: "Hokuso",
                             operatorId: "test", stations: stops, colorHex: "#112233")
        let calls = stops.map { TimetableEntry(id: $0.id, stationId: $0.id, arrivalTime: nil, departureTime: "10:00") }
        let train = TrainService(id: "airport", lineId: line.id, trainType: .limitedExpress,
                                 direction: inbound ? .inbound : .outbound, timetable: calls,
                                 destinationStationId: stops[1].id, originatesAtStart: !inbound || !direct,
                                 throughDestination: !inbound && direct ? LocalizedText(ja: "成田空港") : nil)
        let trip = Journey(id: UUID(), service: train, line: line, boardingStationId: stops[0].id,
                           alightingStationId: stops[1].id, startedAt: day.midday, serviceDay: day)
        #expect(trip.usesHokusoSkyAccess == direct)
        #expect(train.trainType.isAccessExpress(on: trip.airportServiceLine(at: position(0))) == direct)
    }

    @Test(arguments: [false, true], [false, true])
    func partialAirportRoute(inbound: Bool, viaSky: Bool) {
        let main = "Railway:Keisei.Main"
        let route = inbound ? "Railway:Hokuso.Hokuso+" + main : "Railway:Keisei.Oshiage+" + main
        let ids = inbound
            ? ["Hokuso.Hokuso.HS14", "Hokuso.Hokuso.KS10", "Keisei.Main.Aoto"]
            : ["Keisei.Oshiage.Oshiage", "Keisei.Oshiage.Aoto",
               viaSky ? "Keisei.Main.KeiseiTakasago" : "Keisei.Main.NaritaAirport"]
        let stops = ids.map { Station(id: "Station:" + $0, name: $0, nameEn: $0, stationCode: "",
                                      latitude: nil, longitude: nil) }
        let line = TrainLine(id: route, name: "直通", nameEn: "Through",
                             operatorId: "test", stations: stops, colorHex: "#112233")
        let calls = stops.map { TimetableEntry(id: $0.id, stationId: $0.id, arrivalTime: nil, departureTime: "10:00") }
        let train = TrainService(id: "partial", lineId: route, trainType: .limitedExpress,
                                 direction: inbound ? .inbound : .outbound, timetable: calls,
                                 destinationStationId: stops[2].id, originatesAtStart: inbound && !viaSky,
                                 throughDestination: !inbound && viaSky ? LocalizedText(ja: "成田空港") : nil)
        let trip = Journey(id: UUID(), service: train, line: line, boardingStationId: stops[0].id,
                           alightingStationId: stops[2].id, startedAt: day.midday, serviceDay: day)
        for index in 0...2 {
            #expect(train.trainType.isAccessExpress(on: trip.airportServiceLine(at: position(index))) == viaSky)
        }
    }

    @Test(arguments: [false, true], [false, true])
    func airportLiners(inbound: Bool, viaAoto: Bool) {
        let city = ["KeiseiUeno", "Nippori"] + (viaAoto ? ["Aoto"] : [])
        for viaMain in [false, true] {
            let branch = viaMain ? ["KeiseiFunabashi", "Yachiyodai", "KeiseiSakura", "KeiseiNarita"] : []
            let names = city + branch + ["AirportTerminal2", "NaritaAirport"]
            let stops = names.map {
                Station(id: "Station:Keisei.Main." + $0, name: $0, nameEn: $0, stationCode: "",
                        latitude: nil, longitude: nil)
            }
            let line = TrainLine(id: "Railway:Keisei.Main", name: "京成本線", nameEn: "Keisei Main",
                                 operatorId: "Operator:Keisei", stations: stops, colorHex: "#112233")
            let order = inbound ? Array(stops.reversed()) : stops
            let calls = order.map { TimetableEntry(id: $0.id, stationId: $0.id, arrivalTime: nil, departureTime: "10:00") }
            let train = TrainService(id: "liner", lineId: line.id, trainType: .liner,
                                     direction: inbound ? .inbound : .outbound, timetable: calls,
                                     destinationStationId: order.last!.id)
            let trip = Journey(id: UUID(), service: train, line: line, boardingStationId: order[0].id,
                               alightingStationId: order.last!.id, startedAt: day.midday, serviceDay: day)
            #expect(trip.isKeiseiSkyliner == !viaMain)
        }
    }

    @Test(arguments: [false, true])
    func skylinerExtraCall(outbound: Bool) throws {
        let names = ["Aoto", "AirportTerminal2", "NaritaAirport"]
        let main = names.map { Station(id: "Station:Keisei.Main." + $0, name: $0, nameEn: $0,
                                      stationCode: "", latitude: nil, longitude: nil) }
        let sky = ["HS08", "KS41", "KS42"].map {
            Station(id: "sky." + $0, name: $0, nameEn: $0, stationCode: $0, latitude: nil, longitude: nil)
        }
        let line = TrainLine(id: "Railway:Keisei.Main", name: "京成本線", nameEn: "Keisei Main",
                             operatorId: "Operator:Keisei", stations: main, colorHex: "#005AAA")
        let times = outbound ? ["07:36", "08:10", "08:12"] : ["11:12", "10:37", "10:33"]
        let calls = zip(main, times).map { station, time in
            TimetableEntry(id: station.id, stationId: station.id, arrivalTime: time, departureTime: time)
        }
        let ordered = outbound ? calls : Array(calls.reversed())
        let train = TrainService(id: "liner", lineId: line.id, trainType: .liner,
                                 direction: outbound ? .outbound : .inbound, timetable: ordered,
                                 destinationStationId: ordered.last!.stationId)
        let trip = Journey(id: UUID(), service: train, line: line, boardingStationId: ordered[0].stationId,
                           alightingStationId: train.destinationStationId, startedAt: day.midday, serviceDay: day)
        let stops = outbound ? [468, 490, 492] : [633, 637, 660]
        func run(_ minutes: [Int], calendar: ScheduleCalendar = .weekday) -> TimetableRun {
            TimetableRun(calendar, outbound, outbound ? 0 : 2, !outbound, .liner, minutes)
        }
        let match = try #require(trip.skylinerCall(stations: sky, runs: [run(stops)]))
        #expect(match.station.id == "sky.HS08")
        #expect(match.before == main[outbound ? 1 : 0].id)
        #expect(match.seconds == (outbound ? 468 : 660) * 60)
        #expect(trip.skylinerCall(stations: sky, runs: [run(stops, calendar: .saturdayHoliday)]) == nil)
        #expect(trip.skylinerCall(stations: sky, runs: [run(stops), run(stops)]) == nil)
        for index in stops.indices {
            var wrong = stops
            wrong[index] = -1
            #expect(trip.skylinerCall(stations: sky, runs: [run(wrong)]) == nil)
        }
    }

    @Test func optionalFindSignageSurvivesStationRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let legacy = try encoder.encode(Fixtures.stations[0])
        let station = try decoder.decode(Station.self, from: legacy)
        #expect(station.findConnections == nil)
        #expect(station.wheelchairAccessible == nil)
        let marked = Station(id: station.id, name: station.name, nameEn: station.nameEn,
                             stationCode: station.stationCode, latitude: nil, longitude: nil,
                             findConnections: "E-F", wheelchairAccessible: true)
        let restored = try decoder.decode(Station.self, from: encoder.encode(marked))
        #expect(restored.findConnections == "E-F")
        #expect(restored.wheelchairAccessible == true)
        #expect(restored.stationCode == station.stationCode)
    }

    private func journey(scheduled: Bool, reverse: Bool = false, change: Bool = false, short: Bool = false, empty: Bool = false) -> Journey {
        let stations = (0..<5).map { i in
            Station(id: "station-\(i)", name: "駅\(i)", nameEn: "Stop \(i)",
                    stationCode: "X\(i)", latitude: nil, longitude: nil)
        }
        let line = TrainLine(id: "test", name: "試験", nameEn: "Test", operatorId: "test",
                             stations: stations, colorHex: "#008844")
        let calls = reverse ? [4, 2, 0] : [0, 2, 4]
        let entries = calls.map { i in
            TimetableEntry(id: String(i), stationId: stations[i].id, arrivalTime: nil, departureTime: "08:0\(reverse ? 4-i : i)")
        }
        let service = TrainService(id: "express", lineId: line.id, trainType: .express,
                                   direction: .outbound, timetable: empty ? [] : entries, destinationStationId: entries[2].stationId)
        return Journey(id: UUID(), service: service, line: line,
                       boardingStationId: entries[0].stationId, alightingStationId: entries[short ? 1 : 2].stationId,
                       startedAt: day.midday, serviceDay: day, transferStationIds: change ? ["station-2"] : [], hasSchedule: scheduled)
    }

    @Test func tickerAtServiceOrigin() {
        let trip = journey(scheduled: true)
        for status in [TrainPositionState.Status.notStarted, .delayed] {
            let waiting = TrainPositionState(progress: 0, segmentFrom: 0, segmentTo: 1,
                                             segmentProgress: 0, currentStationIndex: nil,
                                             nextStationName: "駅0", nextStationNameEn: "Stop 0",
                                             delayMinutes: status == .delayed ? 1 : 0,
                                             estimatedArrival: day.midday, status: status, trackingModeRaw: "Timetable")
            let display = trip.passengerPosition(waiting, showOriginBeforeDeparture: true)
            #expect(display.currentStationIndex == 0)
            #expect(trip.remainingServiceCalls(from: display).map(\.id) == ["station-0", "station-2", "station-4"])
            #expect(trip.passengerPosition(waiting) == waiting)
            let boardingLater = Journey(id: trip.id, service: trip.service, line: trip.line,
                                        boardingStationId: "station-2", alightingStationId: "station-4",
                                        startedAt: day.midday, serviceDay: day)
            #expect(boardingLater.passengerPosition(waiting, showOriginBeforeDeparture: true) == waiting)
        }
    }

    @Test func tickerLeavesOriginWhenTimetableAdvances() {
        let trip = journey(scheduled: true)
        for mode in ["GPS", "Timetable"] {
            let moving = TrainPositionState(progress: 0.01, segmentFrom: 0, segmentTo: 2,
                                            segmentProgress: 0.02, currentStationIndex: 0,
                                            nextStationName: "駅2", nextStationNameEn: "Stop 2",
                                            delayMinutes: 0, estimatedArrival: day.midday,
                                            status: .onTime, trackingModeRaw: mode)
            let display = trip.passengerPosition(moving, showOriginBeforeDeparture: true)
            #expect(display.currentStationIndex == (mode == "Timetable" ? nil : 0))
            #expect(trip.passengerPosition(moving) == moving)
        }
    }

    private func position(_ index: Int) -> TrainPositionState {
        TrainPositionState(progress: 0.25, segmentFrom: index - 1, segmentTo: index,
                           segmentProgress: 0.9, currentStationIndex: index,
                           nextStationName: "", nextStationNameEn: "", delayMinutes: 3,
                           estimatedArrival: day.midday, status: .delayed, trackingModeRaw: "GPS")
    }

    @Test(arguments: [false, true])
    func transferSwitchesOnlyAtBoarding(scheduled: Bool) throws {
        let old = journey(scheduled: scheduled, change: true)
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let previous = try decoder.decode(Journey.self, from: encoder.encode(old))
        #expect(previous.activeTransfer(at: position(2)) == nil)

        let boarding = Station(id: "boarding", name: "新鎌ヶ谷", nameEn: "Shin-Kamagaya",
                               stationCode: "HS08", latitude: nil, longitude: nil)
        let trip = Journey(id: old.id, service: old.service, line: old.line,
                           boardingStationId: old.boardingStationId, alightingStationId: old.alightingStationId,
                           startedAt: old.startedAt, serviceDay: day, transferStationIds: old.transferStationIds,
                           transferDepartures: [.init(station: boarding, lineId: "Railway:Keisei.NaritaSkyAccess",
                                                      trainType: .limitedExpress)], hasSchedule: scheduled)
        let restored = try decoder.decode(Journey.self, from: encoder.encode(trip))
        var approaching = position(2)
        approaching.currentStationIndex = nil
        #expect(restored.activeTransfer(at: approaching) == nil)
        #expect(restored.activeTransfer(at: position(2))?.station.stationCode == "HS08")
        var moving = position(3)
        moving.currentStationIndex = nil
        #expect(restored.activeTransfer(at: moving)?.trainType == .limitedExpress)
        #expect(restored.activeTransfer(at: position(4))?.lineId == "Railway:Keisei.NaritaSkyAccess")
        #expect(restored.journeyStations[2].id == "station-2")
        #expect(restored.service.timetable[1].stationId == "station-2")
    }

    @Test(arguments: [false, true])
    func metroLegRetainsOnlyItsOwnCalls(scheduled: Bool) throws {
        let old = journey(scheduled: scheduled, change: true)
        let line = TrainLine(id: "Railway:TokyoMetro.Marunouchi+Railway:TokyoMetro.Ginza",
                             name: "試験", nameEn: "Test", operatorId: "test",
                             stations: old.line.stations, colorHex: "#008844")
        let boarding = Station(id: "Station:TokyoMetro.Ginza.AkasakaMitsuke", name: "赤坂見附",
                               nameEn: "Akasaka-mitsuke", stationCode: "G05", latitude: nil, longitude: nil)
        let trip = Journey(id: old.id, service: old.service, line: line,
                           boardingStationId: old.boardingStationId, alightingStationId: old.alightingStationId,
                           startedAt: old.startedAt, serviceDay: day, transferStationIds: old.transferStationIds,
                           transferDepartures: [.init(station: boarding, lineId: "Railway:TokyoMetro.Ginza",
                                                      trainType: .local)], hasSchedule: scheduled)
        var before = position(2)
        before.currentStationIndex = nil
        #expect(trip.displayLegIndex(at: before) == 0)
        #expect(trip.displayLegIndex(at: position(2)) == 1)
        let inbound = try #require(trip.displayLeg(at: before))
        #expect(inbound.journey.line.id == "Railway:TokyoMetro.Marunouchi")
        #expect(inbound.journey.service.trainType == .express)
        #expect(inbound.journey.transferStationIds == ["station-2"])
        #expect(!inbound.journey.isServiceTerminus(stationId: "station-2"))
        #expect(inbound.journey.service.timetable.last?.departureTime == nil)
        #expect(inbound.journey.service.timetable.last?.arrivalTime == "08:02")
        #expect(inbound.journey.journeyStations.last?.id == "station-2")

        let outbound = try #require(trip.displayLeg(at: position(2)))
        #expect(outbound.state.currentStationIndex == 0)
        #expect(outbound.journey.line.id == "Railway:TokyoMetro.Ginza")
        #expect(outbound.journey.service.trainType == .local)
        #expect(outbound.journey.scheduledCall(from: 0)?.stationCode == "G05")
        #expect(outbound.journey.service.timetable.first?.stationId == boarding.id)
        #expect(outbound.journey.service.timetable.first?.departureTime == "08:02")
        #expect(outbound.journey.transferStationIds.isEmpty)
        #expect(outbound.journey.hasSchedule == scheduled)
        var after = position(3)
        after.currentStationIndex = nil
        #expect(trip.displayLegIndex(at: after) == 1)
        #expect(journey(scheduled: scheduled).displayLegIndex(at: after) == 0)
        let moving = try #require(trip.displayLeg(at: after))
        #expect(moving.state.segmentFrom == 0)
        #expect(moving.state.segmentTo == 1)
        #expect(moving.state.delayMinutes == 3)
        #expect(moving.journey.scheduledCall(from: 1)?.id == (scheduled ? "station-4" : "station-3"))
        #expect(trip.journeyStations[2].id == "station-2")
        #expect(journey(scheduled: scheduled).displayLeg(at: before) == nil)
    }

    @Test func untimedTransferWithoutPlaceholderCallsStaysOnOneTrain() throws {
        let old = journey(scheduled: false, change: true, empty: true)
        let line = TrainLine(id: "first+second", name: "試験", nameEn: "Test", operatorId: "test",
                             stations: old.line.stations, colorHex: "#008844")
        let board = Station(id: "boarding", name: "新鎌ヶ谷", nameEn: "Shin-Kamagaya",
                            stationCode: "HS08", latitude: nil, longitude: nil)
        let trip = Journey(id: old.id, service: old.service, line: line, boardingStationId: old.boardingStationId,
                           alightingStationId: old.alightingStationId, startedAt: old.startedAt, serviceDay: day,
                           transferStationIds: old.transferStationIds,
                           transferDepartures: [.init(station: board, lineId: "second", trainType: .local)],
                           hasSchedule: false)
        let first = try #require(trip.displayLeg(at: position(1), lineLookup: { _ in nil }))
        #expect(first.journey.serviceCallIDs == ["station-0", "station-1", "station-2"])
        #expect(first.journey.service.timetable.isEmpty)
        let next = try #require(trip.displayLeg(at: position(2), lineLookup: { _ in nil }))
        #expect(next.journey.serviceCallIDs == ["boarding", "station-3", "station-4"])
        #expect(next.state.currentStationIndex == 0)
    }

    @Test(arguments: [1, 2], [false, true])
    func leavingBeforeOrAtChangeKeepsArrivingTrain(end: Int, through: Bool) throws {
        let old = journey(scheduled: true, change: true)
        let line = TrainLine(id: "test+second", name: "試験", nameEn: "Test", operatorId: "test",
                             stations: old.line.stations, colorHex: "#008844")
        let calls = line.stations.enumerated().map { i, stop in
            TimetableEntry(id: String(i), stationId: stop.id, arrivalTime: nil, departureTime: "08:0\(i)")
        }
        let route = TrainLine(id: "test+b+c+d+e+f", name: "直通", nameEn: "Through",
                              operatorId: "test", stations: Array(line.stations.prefix(4)), colorHex: line.colorHex)
        let run = TrainService(id: "first", lineId: through ? route.id : old.line.id, trainType: .rapid, direction: .outbound,
                               timetable: Array(calls.prefix(4)), destinationStationId: "station-3")
        let trip = Journey(id: old.id, service: old.service, line: line, boardingStationId: old.boardingStationId,
                           alightingStationId: old.alightingStationId, startedAt: old.startedAt, serviceDay: day,
                           transferStationIds: old.transferStationIds,
                           transferDepartures: [.init(station: line.stations[2], lineId: "second", trainType: .local)],
                           legServices: [run, old.service], throughRoutes: through ? [0: route] : nil)
        let saved = try JSONDecoder().decode(Journey.self, from: JSONEncoder().encode(trip))
        var approach = position(2)
        approach.currentStationIndex = nil
        let before = try #require(saved.displayLeg(at: approach, lineLookup: { _ in old.line }))
        #expect(before.journey.line.id == run.lineId)
        #expect(before.journey.destinationStation?.id == "station-3")
        let after = try #require(saved.displayLeg(at: position(2), lineLookup: { _ in nil }))
        #expect(after.journey.line.id == "second")
        let revised = try #require(saved.shortened(to: end))
        #expect(revised.transferStationIds.isEmpty)
        #expect(revised.activeTransfer(at: position(end)) == nil)
        #expect(revised.displayLegIndex(at: position(end)) == 0)
        let arrival = try #require(revised.displayLeg(at: position(end), lineLookup: { _ in old.line }))
        #expect(arrival.journey.service.id == "first")
        #expect(arrival.journey.destinationStation?.id == "station-3")
        #expect(arrival.journey.journeyStations.count == end + 1)
        #expect(arrival.state.currentStationIndex == end)
    }

    @Test func boardingMidRunKeepsTheTrainDestinationAndCallsAfterAlighting() throws {
        let old = journey(scheduled: true, change: true)
        let path = old.journeyStations
        let board = Station(id: "JY01", name: "東京", nameEn: "Tokyo", stationCode: "JY01",
                            latitude: nil, longitude: nil)
        let line = TrainLine(id: "Railway:JR-East.Yamanote", name: "山手線", nameEn: "Yamanote",
                             operatorId: "JR", stations: [path[0], board, path[3], path[4], path[1]], colorHex: "#80BF36")
        let calls = line.stations.enumerated().map { i, stop in
            TimetableEntry(id: String(i), stationId: stop.id, arrivalTime: nil, departureTime: "08:0\(i + 1)")
        }
        let run = TrainService(id: "loop", lineId: line.id, trainType: .local, direction: .inbound,
                               timetable: calls, destinationStationId: path[1].id)
        let trip = Journey(id: old.id, service: old.service, line: old.line, boardingStationId: path[0].id,
                           alightingStationId: path[4].id, startedAt: old.startedAt, serviceDay: day,
                           transferStationIds: [path[2].id],
                           transferDepartures: [.init(station: board, lineId: line.id, trainType: .local)],
                           legServices: [old.service, run])
        let saved = try JSONDecoder().decode(Journey.self, from: JSONEncoder().encode(trip))
        let display = try #require(saved.displayLeg(at: position(2), lineLookup: { _ in line }))
        #expect(display.journey.journeyStations.map(\.id) == [board.id, path[3].id, path[4].id])
        #expect(display.journey.remainingServiceCalls(from: display.state).map(\.id) == [board.id, path[3].id, path[4].id, path[1].id])
        #expect(display.journey.destinationStation?.id == path[1].id)
        #expect(display.journey.service.timetable.first?.stationId != board.id)
        #expect(display.journey.service.direction == .inbound)
        #expect(saved.journeyStations.map(\.id) == path.map(\.id))
    }

    @Test func expressBeforeShortTransferKeepsIntermediateStations() throws {
        let old = journey(scheduled: true)
        let path = old.journeyStations
        let line = TrainLine(id: "express+local", name: "試験", nameEn: "Test",
                             operatorId: "test", stations: path, colorHex: "#008844")
        let calls = [0, 3, 4].map { i in
            TimetableEntry(id: String(i), stationId: path[i].id, arrivalTime: nil, departureTime: "08:0\(i)")
        }
        let merged = TrainService(id: "combined", lineId: line.id, trainType: .rapid, direction: .outbound,
                                  timetable: calls, destinationStationId: path[4].id)
        let first = TrainService(id: "rapid", lineId: "express", trainType: .rapid, direction: .outbound,
                                 timetable: Array(calls.prefix(2)), destinationStationId: path[3].id)
        let second = TrainService(id: "local", lineId: "local", trainType: .local, direction: .outbound,
                                  timetable: Array(calls.suffix(2)), destinationStationId: path[4].id)
        let trip = Journey(id: old.id, service: merged, line: line, boardingStationId: path[0].id,
                           alightingStationId: path[4].id, startedAt: old.startedAt, serviceDay: day,
                           transferStationIds: [path[3].id],
                           transferDepartures: [.init(station: path[3], lineId: "local", trainType: .local)],
                           legServices: [first, second])
        #expect(trip.journeyStations.map(\.id) == path.map(\.id))
        let passing = trip.passengerPosition(position(1))
        #expect(passing.currentStationIndex == nil)
        let leg = try #require(trip.displayLeg(at: passing, lineLookup: { _ in nil }))
        #expect(leg.journey.scheduledCall(from: leg.state.segmentTo)?.id == path[3].id)
        let next = try #require(trip.displayLeg(at: position(3), lineLookup: { _ in nil }))
        #expect(next.journey.service.trainType == .local)
        #expect(next.state.currentStationIndex == 0)
    }

    @Test func sixLineThroughRouteKeepsSkippedStationsAndArrivingJunctionIDs() throws {
        var sections: [(StaticTrainLine, TrainService)] = []
        for i in 0..<6 {
            let stops = (0...2).map { j in
                Station(id: "\(i)-\(j)", name: "駅\(2*i+j)", nameEn: "", stationCode: "",
                        latitude: nil, longitude: nil)
            }
            let line = StaticTrainLine(
                id: "line\(i)", nameJa: "線\(i)", nameEn: "Line \(i)", operatorId: "test",
                colorHex: "#112233", stations: i < 2 ? Array(stops.reversed()) : stops,
                hopTimesMinutes: [1, 1], directions: [Fixtures.direction(weekday: [], saturdayHoliday: [])],
                delayInfo: Fixtures.delayInfo
            )
            let entries = [0, 2].map { j in
                TimetableEntry(id: stops[j].id, stationId: stops[j].id, arrivalTime: nil, departureTime: "08:00")
            }
            sections.append((line, TrainService(id: "run\(i)", lineId: line.id, trainType: .express,
                                                direction: .outbound, timetable: entries, destinationStationId: stops[2].id)))
        }
        let route = try #require(TrainLine.throughRoute(sections))
        #expect(route.stations.map(\.name) == (0...12).map { "駅\($0)" })
        let calls = try #require(TrainService.joining(sections.map { $0.1 }, lineId: route.id, direction: .outbound))
        #expect(calls.timetable.map(\.stationId) == stride(from: 0, through: 12, by: 2).map { route.stations[$0].id })
        sections.remove(at: 2)
        #expect(TrainLine.throughRoute(sections) == nil)
    }

    @Test func throughTrainChangesTypeOnlyAtTheJunction() throws {
        let old = journey(scheduled: true)
        let stations = old.journeyStations
        func run(_ start: Int, _ end: Int, _ type: TrainService.TrainType) -> TrainService {
            let calls = (start...end).map { index in
                TimetableEntry(id: String(index), stationId: index == start && start != 0 ? "other-\(index)" : stations[index].id,
                               arrivalTime: "08:0\(index)", departureTime: "08:0\(index + 1)",
                               arrivalDoorSide: index == end ? .left : nil)
            }
            return TrainService(id: "run-\(start)", lineId: "line-\(start)", trainType: type,
                                direction: .outbound, timetable: calls, destinationStationId: stations[end].id)
        }
        let runs = [run(0, 1, .local), run(1, 3, .rapid), run(3, 4, .local)]
        let service = try #require(TrainService.joining(runs, lineId: old.line.id, direction: .outbound))
        let trip = Journey(id: old.id, service: service, line: old.line, boardingStationId: stations[0].id,
                           alightingStationId: stations[4].id, startedAt: old.startedAt, serviceDay: day)
        let saved = try JSONDecoder().decode(Journey.self, from: JSONEncoder().encode(trip))
        #expect(saved.service.timetable.map(\.stationId) == stations.map(\.id))
        #expect(saved.service.timetable[1].arrivalDoorSide == .left)
        #expect(saved.service.timetable[1].departureTime == "08:02")
        for index in 1...4 {
            var approaching = position(index)
            approaching.currentStationIndex = nil
            #expect(saved.displayTrainType(at: approaching) == ([2, 3].contains(index) ? .rapid : .local))
            #expect(saved.displayTrainType(at: position(index)) == ([1, 2].contains(index) ? .rapid : .local))
        }
        #expect(saved.transferStationIds.isEmpty)
        #expect(TrainService.joining([], lineId: old.line.id, direction: .outbound) == nil)
    }

    @Test(arguments: [false, true])
    func passedStationsAreNotAnnouncedAsStops(reverse: Bool) {
        let trip = journey(scheduled: true, reverse: reverse)
        let gps = position(1)
        let moving = trip.passengerPosition(gps)
        #expect(moving.currentStationIndex == nil)
        #expect(moving.segmentTo == gps.segmentTo)
        #expect(moving.delayMinutes == 3)
        #expect(trip.scheduledCall(from: moving.segmentTo)?.id == "station-2")
        #expect(trip.scheduledCall(from: 3)?.id == (reverse ? "station-0" : "station-4"))
        #expect(trip.passengerPosition(position(2)) == position(2))
        #expect(trip.scheduledCall(from: 5) == nil)
    }

    @Test(arguments: [false, true])
    func serviceMapFollowsCallsPastEarlyAlighting(reverse: Bool) {
        let trip = journey(scheduled: true, reverse: reverse, short: true)
        let moving = trip.passengerPosition(position(1))
        #expect(trip.remainingServiceCalls(from: moving).map(\.id) == ["station-2", reverse ? "station-0" : "station-4"])
        #expect(trip.remainingServiceCalls(from: position(5)).isEmpty)
    }

    @Test(arguments: [false, true])
    func mapEndsAtChangeUntilBoardingNextTrain(scheduled: Bool) {
        let trip = journey(scheduled: scheduled, change: true)
        let moving = trip.passengerPosition(position(1))
        let before = trip.remainingServiceCalls(from: moving)
        let route = trip.remainingServiceCalls(from: moving, includingTransfers: true)
        #expect(route.map(\.id) == (scheduled ? ["station-2", "station-4"] : ["station-1", "station-2", "station-3", "station-4"]))
        #expect(before.map(\.id) == (scheduled ? ["station-2"] : ["station-1", "station-2"]))
        #expect(trip.remainingServiceCalls(from: position(2)).last?.id == "station-4")
    }

    @Test(arguments: [false, true])
    func onboardExpressShowsTheTrainPastEarlyAlighting(reverse: Bool) throws {
        let trip = journey(scheduled: true, reverse: reverse, short: true)
        let passing = trip.passengerPosition(position(1))
        let route = try #require(OnboardRoute(journey: trip, state: passing))
        #expect(route.stations.count == 5)
        #expect(route.calls == [0, 2, 4])
        #expect(route.station.id == "station-2")
        #expect(route.stations.last?.id == trip.service.destinationStationId)
        #expect(route.position == 0.9)
        #expect(route.stopPosition == 0.45)
        #expect(route.skipsBeforeCall == 1)
        #expect(route.upcomingStations(limit: 4) == 1..<5)
        #expect(route.upcomingStations(limit: 1) == 2..<3)
        let stopped = try #require(OnboardRoute(journey: trip, state: position(2)))
        #expect(stopped.position == 2)
        #expect(stopped.stopPosition == 1)
        #expect(OnboardRoute(journey: trip, state: position(3)) == nil)
    }

    @Test(arguments: [false, true])
    func onboardMapKeepsUntimedStops(reverse: Bool) throws {
        let trip = journey(scheduled: false, reverse: reverse)
        let route = try #require(OnboardRoute(journey: trip, state: position(1)))
        #expect(route.calls == Array(0..<5))
        #expect(route.station.id == (reverse ? "station-3" : "station-1"))
        #expect(route.stopPosition == 1)
    }

    @Test(arguments: [false, true])
    func onboardMapSeparatesConnectingTrains(scheduled: Bool) throws {
        let trip = journey(scheduled: scheduled, change: true)
        var approaching = position(2)
        approaching.currentStationIndex = nil
        let before = try #require(OnboardRoute(journey: trip, state: approaching))
        #expect(before.stations.map(\.id) == ["station-0", "station-1", "station-2"])
        #expect(before.station.id == "station-2")
        let after = try #require(OnboardRoute(journey: trip, state: position(2)))
        #expect(after.stations.map(\.id) == ["station-2", "station-3", "station-4"])
        #expect(after.stopPosition == 0)
    }

    @Test(arguments: [false, true])
    func nonstopExpressKeepsIntermediateStations(reverse: Bool) throws {
        let line = journey(scheduled: true).line
        let path = reverse ? Array(line.stations.reversed()) : line.stations
        let calls = [path[0], path[4]].enumerated().map { i, station in
            TimetableEntry(id: String(i), stationId: station.id, arrivalTime: nil, departureTime: "08:0\(i)")
        }
        let service = TrainService(id: "rapid", lineId: line.id, trainType: .rapid,
                                   direction: reverse ? .inbound : .outbound, timetable: calls,
                                   destinationStationId: path[4].id)
        let trip = Journey(id: UUID(), service: service, line: line, boardingStationId: path[0].id,
                           alightingStationId: path[4].id, startedAt: day.midday, serviceDay: day)
        #expect(trip.physicalStations(isLoop: false).map(\.id) == path.map(\.id))
        #expect(trip.physicalStations(isLoop: true).map(\.id) == calls.map(\.stationId))
        let state = TrainPositionState(progress: 0.2, segmentFrom: 0, segmentTo: trip.journeyStations.count - 1,
                                       segmentProgress: 0.2, currentStationIndex: nil, nextStationName: "",
                                       nextStationNameEn: "", delayMinutes: 0, estimatedArrival: day.midday,
                                       status: .onTime, trackingModeRaw: "Timetable")
        let route = try #require(OnboardRoute(journey: trip, state: state))
        #expect(route.position == 0.8)
        #expect(route.skipsBeforeCall == 3)
        #expect(route.upcomingStations(limit: 4) == 1..<5)
        #expect(route.upcomingStations(limit: 2) == 3..<5)
        #expect(route.focus == 4)
    }

    @Test func loopUsesTheReturnVisitForTimesAndDoors() {
        let line = journey(scheduled: true).line
        let calls = (0...6).map { index in
            TimetableEntry(id: String(index), stationId: line.stations[index % 5].id,
                           arrivalTime: "08:0" + String(index), departureTime: "08:0" + String(index),
                           arrivalDoorSide: index < 5 ? .left : .right)
        }
        let service = TrainService(id: "loop", lineId: line.id, trainType: .local,
                                   direction: .outbound, timetable: calls, destinationStationId: calls[6].stationId)
        for boarding in [0, 2] {
            let ride = Journey(id: UUID(), service: service, line: line,
                               boardingStationId: calls[boarding].stationId, alightingStationId: calls[5].stationId,
                               startedAt: day.midday, serviceDay: day)
            #expect(ride.journeyTimetable.count == 6 - boarding)
            #expect(ride.upcomingTimetable(from: position(0)).first?.arrivalDoorSide == .left)
            var arrival = position(5 - boarding)
            arrival.currentStationIndex = nil
            #expect(ride.upcomingTimetable(from: arrival).first?.arrivalTime == "08:05")
            #expect(ride.upcomingTimetable(from: arrival).first?.arrivalDoorSide == .right)
            #expect(ride.remainingServiceCalls(from: arrival).map(\.id) == ["station-0", "station-1"])
            let map = OnboardRoute(journey: ride, state: arrival)
            #expect(map?.station.id == "station-0")
            #expect(map?.focus == 5 - boarding)
            #expect(map?.stations.last?.id == "station-1")
        }
    }

    @Test(arguments: [false, true])
    func mapCallsFollowTheRideWithoutAUsableSchedule(reverse: Bool) {
        for trip in [journey(scheduled: false, reverse: reverse), journey(scheduled: true, reverse: reverse, empty: true)] {
            #expect(trip.serviceCallIDs == trip.journeyStations.map(\.id))
            #expect(trip.serviceCallIDs.count == 5)
        }
        let express = journey(scheduled: true, reverse: reverse, short: true)
        #expect(express.serviceCallIDs == express.service.timetable.map(\.stationId))
        #expect(express.serviceCallIDs.count == 3)
    }

    @Test(arguments: [false, true])
    func imminentArrivalUsesOnlyTheFinalEightSeconds(reverse: Bool) {
        let trip = journey(scheduled: true, reverse: reverse)
        var approach = position(1)
        approach.currentStationIndex = nil
        // The express skips the adjacent station. The 08:02 stop is three minutes late.
        let arrival = day.date(atRailSeconds: 8 * 3600 + 5 * 60)
        for offset in [-181.0, -8.01, -8, -7, -0.01, 0, 1] {
            let date = arrival.addingTimeInterval(offset)
            let call = trip.imminentArrival(from: approach, at: date, within: 8)
            let expected = (-8.0..<0).contains(offset) ? "station-2" : nil
            #expect(call?.stationId == expected)
        }
        let during = arrival.addingTimeInterval(-1)
        #expect(trip.imminentArrival(from: position(2), at: during, within: 8) == nil)
        let untimed = journey(scheduled: false, reverse: reverse)
        #expect(untimed.imminentArrival(from: approach, at: during, within: 8) == nil)
    }

    @Test(arguments: [TrainPositionState.Status.suspended, .notStarted, .arrived])
    func inactiveTrainDoesNotAnnounceDoors(status: TrainPositionState.Status) {
        let trip = journey(scheduled: true)
        let state = TrainPositionState(progress: 0.4, segmentFrom: 0, segmentTo: 2, segmentProgress: 0.9,
                                       currentStationIndex: nil, nextStationName: "", nextStationNameEn: "",
                                       delayMinutes: 0, estimatedArrival: day.midday, status: status,
                                       trackingModeRaw: "Timetable")
        let date = day.date(atRailSeconds: 8 * 3600 + 119)
        #expect(trip.imminentArrival(from: state, at: date, within: 8) == nil)
    }

    @Test(arguments: [false, true])
    func terminusFollowsTheTrainBeyondEarlyAlighting(reverse: Bool) {
        let ride = journey(scheduled: true, reverse: reverse, short: true)
        let last = ride.service.destinationStationId
        #expect(ride.isServiceTerminus(stationId: last))
        #expect(!ride.isServiceTerminus(stationId: ride.alightingStationId))
        #expect(!ride.isServiceTerminus(stationId: nil))

        var train = ride.service
        train.throughDestination = LocalizedText(ja: "川越", en: "Kawagoe")
        let through = Journey(id: ride.id, service: train, line: ride.line,
                              boardingStationId: ride.boardingStationId, alightingStationId: last,
                              startedAt: day.midday, serviceDay: day)
        #expect(through.remainingServiceCalls(from: position(2)).last?.id == last)
        #expect(!through.isServiceTerminus(stationId: last))
        #expect(through.destinationNameEn == "Kawagoe")
    }

    @Test(arguments: [false, true])
    func throughMapStopsAtFirstDisagreement(reverse: Bool) {
        var partner = Fixtures.line()
        let stations = partner.stations
        let index = reverse ? 2 : 0
        let junction = stations[index].id
        let terminal = stations[2 - index]
        func stops(_ limit: Int = 3) -> [Station] {
            partner.commonThroughStops(from: junction, toward: terminal.name, calendar: .weekday, limit: limit)
        }
        #expect(stops().isEmpty)
        partner.timetableRuns = [
            TimetableRun(.weekday, !reverse, index, false, .local, [480, 482, 484]),
            TimetableRun(.weekday, !reverse, index, true, .express, [490, -1, 494]),
            TimetableRun(.saturdayHoliday, !reverse, index, false, .express, [500, -1, 504])
        ]
        #expect(stops() == [stations[1], terminal])
        #expect(stops(1) == [stations[1]])
        #expect(stops(0).isEmpty)
        partner.timetableRuns?.append(TimetableRun(.weekday, !reverse, index, false, .express, [510, -1, 514]))
        #expect(stops().isEmpty)
        let express = partner.commonThroughStops(from: junction, toward: terminal.name,
                                                 calendar: .weekday, trainType: .express, limit: 3)
        #expect(express == [terminal])
        let missing = partner.commonThroughStops(from: junction, toward: terminal.name,
                                                 calendar: .weekday, trainType: .rapid, limit: 3)
        #expect(missing.isEmpty)
    }

    @Test func manualProgressKeepsUnscheduledStops() {
        let trip = journey(scheduled: false)
        #expect(trip.scheduledCall(from: 1)?.id == "station-1")
        #expect(trip.passengerPosition(position(1)) == position(1))
    }
}
