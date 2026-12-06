import Foundation
import Testing
@testable import Backbone

@Suite("Routing accuracy")
struct RoutingAccuracyTests {

    private static let defaultPrefs = TransitRouter.Preferences(
        transferMinutes: 5,
        walkPace: 1,
        transferAversionMinutes: 5
    )

    @Test func walkSecondsReflectsStreetWalkWithoutTransferBuffer() {
        // 150m street walk at 80 m/min with 1.3 detour factor = 146.25s -> 146s.
        let walk150 = StationLinks.walkSeconds(meters: 150, walkPace: 1)
        #expect(walk150 == 146)

        // Transfer buffer still absorbs the first 200m (freeWalkMeters).
        let transfer150 = StationLinks.transferSeconds(meters: 150, transferMinutes: 5, walkPace: 1)
        #expect(transfer150 == 300)

        // Zero pace or zero meters yields 0s.
        #expect(StationLinks.walkSeconds(meters: 150, walkPace: 0) == 0)
        #expect(StationLinks.walkSeconds(meters: 0, walkPace: 1) == 0)
    }

    @Test func fifoPartitioningFindsOvertakingTrainOnSameStopSequence() {
        // Two trains share the exact same 3 stops A -> B -> C:
        // Train 1 departs A at 08:00, dwells at B, arrives C at 08:25.
        // Train 2 departs A at 08:02, overtakes Train 1, arrives C at 08:15.
        let stations = Fixtures.stations
        let run1 = TimetableRun(.weekday, true, 0, true, .local, [8 * 60, 8 * 60 + 15, 8 * 60 + 25])
        let run2 = TimetableRun(.weekday, true, 0, true, .local, [8 * 60 + 2, 8 * 60 + 8, 8 * 60 + 15])
        let line = StaticTrainLine(
            id: "Railway:Test.Overtake",
            nameJa: "待避線",
            nameEn: "Overtake Line",
            operatorId: "Operator:Test",
            colorHex: "#336699",
            stations: stations,
            hopTimesMinutes: [10, 10],
            timetableRuns: [run1, run2],
            directions: [Fixtures.direction(weekday: [], saturdayHoliday: [])],
            delayInfo: Fixtures.delayInfo
        )

        let net = TransitRouter.Network(lines: [line], calendar: .weekday, links: StationLinks(lines: [line]))
        let results = TransitRouter.search(
            in: net,
            through: [.station(stations[0].id), .station(stations[2].id)],
            anchor: .departAtOrAfter(8 * 3600),
            preferences: Self.defaultPrefs,
            limit: 4
        )

        #expect(!results.isEmpty)
        // Earliest arrival must be the overtaking 08:02 -> 08:15 train.
        #expect(results[0].departure == 8 * 3600 + 2 * 60)
        #expect(results[0].arrival == 8 * 3600 + 15 * 60)
    }

    @Test func nearbyWalkedOriginUsesStreetWalkNotTransferBuffer() {
        // Station A (Line 1) and Station X (Line 2) are ~150m apart (differently named).
        // Line 2 has a direct train X -> C leaving at 08:03 (reachable with ~2.5 min walk,
        // NOT reachable if a 5-min transfer buffer were wrongly applied).
        let stationA = Station(id: "S:L1.A", name: "甲", nameEn: "A", stationCode: "A1",
                               latitude: 35.6800, longitude: 139.7000)
        let stationB = Station(id: "S:L1.B", name: "乙", nameEn: "B", stationCode: "A2",
                               latitude: 35.6900, longitude: 139.7000)
        // ~150m east of A
        let stationX = Station(id: "S:L2.X", name: "別名駅", nameEn: "Nearby", stationCode: "B1",
                               latitude: 35.6800, longitude: 139.70165)
        let stationC = Station(id: "S:L2.C", name: "丙", nameEn: "C", stationCode: "B2",
                               latitude: 35.7000, longitude: 139.70165)

        let line1 = StaticTrainLine(
            id: "Railway:Test.L1", nameJa: "一号線", nameEn: "Line 1",
            operatorId: "Operator:Test", colorHex: "#111111",
            stations: [stationA, stationB], hopTimesMinutes: [10],
            timetableRuns: [TimetableRun(.weekday, true, 0, true, .local, [8 * 60, 8 * 60 + 10])],
            directions: [Fixtures.direction(weekday: [], saturdayHoliday: [])],
            delayInfo: Fixtures.delayInfo
        )
        let line2 = StaticTrainLine(
            id: "Railway:Test.L2", nameJa: "二号線", nameEn: "Line 2",
            operatorId: "Operator:Test", colorHex: "#222222",
            stations: [stationX, stationC], hopTimesMinutes: [10],
            timetableRuns: [
                TimetableRun(.weekday, true, 0, true, .local, [8 * 60 + 3, 8 * 60 + 13]),
                TimetableRun(.weekday, true, 0, true, .local, [8 * 60 + 10, 8 * 60 + 20]),
            ],
            directions: [Fixtures.direction(weekday: [], saturdayHoliday: [])],
            delayInfo: Fixtures.delayInfo
        )

        let lines = [line1, line2]
        let net = TransitRouter.Network(lines: lines, calendar: .weekday, links: StationLinks(lines: lines))
        let results = TransitRouter.search(
            in: net,
            through: [.station(stationA.id), .station(stationC.id)],
            anchor: .departAtOrAfter(8 * 3600),
            preferences: Self.defaultPrefs,
            limit: 4
        )

        #expect(!results.isEmpty)
        // Walking ~150m (~2m26s) from A at 08:00 reaches the 08:03 train at X.
        #expect(results[0].departure == 8 * 3600 + 3 * 60)
        #expect(results[0].arrival == 8 * 3600 + 13 * 60)
    }

    @Test func viaStationTransferRespectsBufferDuringTightening() {
        // Route A -> B (via) -> C where B is a same-name transfer between Line 1 and Line 2.
        // Line 1 arrives B at 08:10.
        // Line 2 has a train leaving B at 08:12 (impossible with 5-min transfer) and 08:16 (valid).
        let a = Station(id: "S:V1.A", name: "甲", nameEn: "A", stationCode: "V1", latitude: 35.68, longitude: 139.70)
        let b1 = Station(id: "S:V1.B", name: "乗換", nameEn: "Transfer", stationCode: "V2", latitude: 35.69, longitude: 139.70)
        let b2 = Station(id: "S:V2.B", name: "乗換", nameEn: "Transfer", stationCode: "W1", latitude: 35.69, longitude: 139.70)
        let c = Station(id: "S:V2.C", name: "丙", nameEn: "C", stationCode: "W2", latitude: 35.70, longitude: 139.70)

        let line1 = StaticTrainLine(
            id: "Railway:Test.V1", nameJa: "経由前線", nameEn: "Pre Via",
            operatorId: "Operator:Test", colorHex: "#111111",
            stations: [a, b1], hopTimesMinutes: [10],
            timetableRuns: [TimetableRun(.weekday, true, 0, true, .local, [8 * 60, 8 * 60 + 10])],
            directions: [Fixtures.direction(weekday: [], saturdayHoliday: [])],
            delayInfo: Fixtures.delayInfo
        )
        let line2 = StaticTrainLine(
            id: "Railway:Test.V2", nameJa: "経由後線", nameEn: "Post Via",
            operatorId: "Operator:Test", colorHex: "#222222",
            stations: [b2, c], hopTimesMinutes: [10],
            timetableRuns: [
                // Leaves at 08:12 (too soon after 08:10 arrival), arrives 08:26
                TimetableRun(.weekday, true, 0, true, .local, [8 * 60 + 12, 8 * 60 + 26]),
                // Leaves at 08:16 (valid 6-min transfer), arrives 08:26
                TimetableRun(.weekday, true, 0, true, .local, [8 * 60 + 16, 8 * 60 + 26]),
            ],
            directions: [Fixtures.direction(weekday: [], saturdayHoliday: [])],
            delayInfo: Fixtures.delayInfo
        )

        let lines = [line1, line2]
        let net = TransitRouter.Network(lines: lines, calendar: .weekday, links: StationLinks(lines: lines))
        let results = TransitRouter.search(
            in: net,
            through: [.station(a.id), .station(b1.id), .station(c.id)],
            anchor: .departAtOrAfter(8 * 3600),
            preferences: Self.defaultPrefs,
            limit: 4
        )

        #expect(results.count == 1)
        #expect(results[0].legs.count == 2)
        // Second leg MUST board the 08:16 train, never the 08:12 train.
        #expect(results[0].legs[1].departure == 8 * 3600 + 16 * 60)
    }

    @Test func throughServiceMatchesReciprocalDirectionAtIntermediateJunction() {
        // Line 1 runs A -> J (ascending) with through-service onto Line 2 at J.
        // Line 2 has stations P0 -> J -> P2, and reciprocal through-service at J with end: .descending
        // (meaning through trains from Line 1 continue ascending J -> P2, NOT descending J -> P0).
        let a = Station(id: "S:T1.A", name: "甲", nameEn: "A", stationCode: "T1", latitude: 35.68, longitude: 139.68)
        let j1 = Station(id: "S:T1.J", name: "接続", nameEn: "Jct", stationCode: "T2", latitude: 35.68, longitude: 139.70)

        let p0 = Station(id: "S:T2.P0", name: "逆側", nameEn: "Wrong", stationCode: "P0", latitude: 35.67, longitude: 139.70)
        let j2 = Station(id: "S:T2.J", name: "接続", nameEn: "Jct", stationCode: "P1", latitude: 35.68, longitude: 139.70)
        let p2 = Station(id: "S:T2.P2", name: "直通先", nameEn: "Right", stationCode: "P2", latitude: 35.69, longitude: 139.70)

        let line1 = StaticTrainLine(
            id: "Railway:Test.T1", nameJa: "直通元線", nameEn: "Source",
            operatorId: "Operator:Test", colorHex: "#111111",
            stations: [a, j1], hopTimesMinutes: [10],
            timetableRuns: [TimetableRun(.weekday, true, 0, true, .local, [8 * 60, 8 * 60 + 10], terminates: false)],
            directions: [Fixtures.direction(weekday: [], saturdayHoliday: [])],
            delayInfo: Fixtures.delayInfo,
            throughServices: [
                ThroughService(junctionStationId: j1.id, end: .ascending,
                               lineNameJa: "直通先線", lineNameEn: "Partner",
                               towardJa: "直通先", towardEn: "Right",
                               connectingLineId: "Railway:Test.T2")
            ]
        )
        let line2 = StaticTrainLine(
            id: "Railway:Test.T2", nameJa: "直通先線", nameEn: "Partner",
            operatorId: "Operator:Test", colorHex: "#222222",
            stations: [p0, j2, p2], hopTimesMinutes: [10, 10],
            timetableRuns: [
                // Wrong-direction run departing J at 08:10 (wait 0s) toward P0
                TimetableRun(.weekday, false, 1, false, .local, [8 * 60 + 10, 8 * 60 + 20]),
                // Right-direction run departing J at 08:11 (wait 1m) toward P2
                TimetableRun(.weekday, true, 1, false, .local, [8 * 60 + 11, 8 * 60 + 21]),
            ],
            directions: [Fixtures.direction(weekday: [], saturdayHoliday: [])],
            delayInfo: Fixtures.delayInfo,
            throughServices: [
                ThroughService(junctionStationId: j2.id, end: .descending,
                               lineNameJa: "直通元線", lineNameEn: "Source",
                               towardJa: "甲", towardEn: "A",
                               connectingLineId: "Railway:Test.T1")
            ]
        )

        let lines = [line1, line2]
        let net = TransitRouter.Network(lines: lines, calendar: .weekday, links: StationLinks(lines: lines))
        let toRight = TransitRouter.search(
            in: net,
            through: [.station(a.id), .station(p2.id)],
            anchor: .departAtOrAfter(8 * 3600),
            preferences: Self.defaultPrefs,
            limit: 2
        )

        #expect(toRight.count == 1)
        // Must pair as a single 0-transfer through-leg into P2, not stolen by the 08:10 wrong-way run.
        #expect(toRight[0].transfers == 0)
        #expect(toRight[0].arrival == 8 * 3600 + 21 * 60)
    }

    @Test func estimatedRideUsesUpHopTimesInDescendingDirection() {
        let line = StaticTrainLine(
            id: "Railway:Test.Asymmetric",
            nameJa: "非対称線",
            nameEn: "Asymmetric",
            operatorId: "Operator:Test",
            colorHex: "#336699",
            stations: Fixtures.stations,
            hopTimesMinutes: [4, 6],
            upHopTimesMinutes: [7, 9],
            directions: [Fixtures.direction(weekday: [], saturdayHoliday: [])],
            delayInfo: Fixtures.delayInfo
        )

        let outbound = StaticTrainData.estimatedRide(on: line, fromStationId: Fixtures.stations[0].id, toStationId: Fixtures.stations[2].id)
        let inbound = StaticTrainData.estimatedRide(on: line, fromStationId: Fixtures.stations[2].id, toStationId: Fixtures.stations[0].id)

        #expect(outbound?.minutes == 10)
        #expect(inbound?.minutes == 16)
    }

    @Test func distantSameNameStationsStaySeparate() {
        let sagamiIriya = Station(
            id: "Station:JR-East.Sagami.Iriya", name: "入谷", nameEn: "Iriya",
            stationCode: "", latitude: 35.47838, longitude: 139.39187
        )
        let hibiyaIriya = Station(
            id: "Station:TokyoMetro.Hibiya.Iriya", name: "入谷", nameEn: "Iriya",
            stationCode: "H19", latitude: 35.7208, longitude: 139.7847
        )
        let odakyuYamato = Station(
            id: "Station:Odakyu.Enoshima.Yamato", name: "大和", nameEn: "Yamato",
            stationCode: "OE05", latitude: 35.469779, longitude: 139.461482
        )
        let sotetsuYamato = Station(
            id: "Station:Sotetsu.Main.Yamato", name: "大和", nameEn: "Yamato",
            stationCode: "SO14", latitude: 35.4697, longitude: 139.4617
        )
        let mitoYamato = Station(
            id: "Station:JR-East.Mito.Yamato", name: "大和", nameEn: "Yamato",
            stationCode: "", latitude: 36.345608, longitude: 140.073314
        )
        let customIriya = Station(
            id: "Station:Custom.Iriya", name: "入谷", nameEn: "Iriya",
            stationCode: "", latitude: nil, longitude: nil
        )

        #expect(!StationLinks.isSamePlace(sagamiIriya, hibiyaIriya))
        #expect(StationLinks.isSamePlace(odakyuYamato, sotetsuYamato))
        #expect(!StationLinks.isSamePlace(odakyuYamato, mitoYamato))
        #expect(!StationLinks.isSamePlace(sotetsuYamato, mitoYamato))
        #expect(StationLinks.isSamePlace(sagamiIriya, customIriya))

        let lines = [
            StaticTrainLine(
                id: "Railway:JR-East.Sagami", nameJa: "相模線", nameEn: "Sagami Line",
                operatorId: "Operator:JR-East", colorHex: "#009793",
                stations: [sagamiIriya], hopTimesMinutes: [], timetableRuns: [],
                directions: [], delayInfo: Fixtures.delayInfo
            ),
            StaticTrainLine(
                id: "Railway:TokyoMetro.Hibiya", nameJa: "日比谷線", nameEn: "Hibiya Line",
                operatorId: "Operator:TokyoMetro", colorHex: "#B5B5AC",
                stations: [hibiyaIriya], hopTimesMinutes: [], timetableRuns: [],
                directions: [], delayInfo: Fixtures.delayInfo
            ),
            StaticTrainLine(
                id: "Railway:Odakyu.Enoshima", nameJa: "江ノ島線", nameEn: "Enoshima Line",
                operatorId: "Operator:Odakyu", colorHex: "#2288CC",
                stations: [odakyuYamato], hopTimesMinutes: [], timetableRuns: [],
                directions: [], delayInfo: Fixtures.delayInfo
            ),
            StaticTrainLine(
                id: "Railway:Sotetsu.Main", nameJa: "相鉄本線", nameEn: "Sotetsu Main Line",
                operatorId: "Operator:Sotetsu", colorHex: "#003C88",
                stations: [sotetsuYamato], hopTimesMinutes: [], timetableRuns: [],
                directions: [], delayInfo: Fixtures.delayInfo
            ),
            StaticTrainLine(
                id: "Railway:JR-East.Mito", nameJa: "水戸線", nameEn: "Mito Line",
                operatorId: "Operator:JR-East", colorHex: "#333399",
                stations: [mitoYamato], hopTimesMinutes: [], timetableRuns: [],
                directions: [], delayInfo: Fixtures.delayInfo
            ),
        ]

        let links = StationLinks(lines: lines)
        #expect(!links.isSameStation(sagamiIriya.id, hibiyaIriya.id))
        #expect(links.sameStation(as: sagamiIriya.id) == [sagamiIriya.id])
        #expect(links.sameStation(as: hibiyaIriya.id) == [hibiyaIriya.id])
        #expect(links.isSameStation(odakyuYamato.id, sotetsuYamato.id))
        #expect(!links.isSameStation(odakyuYamato.id, mitoYamato.id))
        #expect(Set(links.sameStation(as: odakyuYamato.id)) == [odakyuYamato.id, sotetsuYamato.id])
        #expect(links.sameStation(as: mitoYamato.id) == [mitoYamato.id])
    }
}
