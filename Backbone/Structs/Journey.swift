import Foundation

public struct Journey: Identifiable, Codable {
    public let id: UUID
    public let service: TrainService
    public let line: TrainLine
    public let boardingStationId: String
    public let alightingStationId: String
    public let startedAt: Date
    /// Transfer (乗り換え) stations on a multi-leg itinerary.
    public let transferStationIds: [String]
    /// The merged path keeps the arriving station ID. The train boarded
    /// after a change may use another name, station number and service type.
    public struct TransferDeparture: Codable {
        public let station: Station
        public let lineId: String
        public let trainType: TrainService.TrainType

        public init(station: Station, lineId: String, trainType: TrainService.TrainType) {
            self.station = station
            self.lineId = lineId
            self.trainType = trainType
        }
    }

    /// In transferStationIds order. Older saved journeys have no departure metadata.
    public let transferDepartures: [TransferDeparture]?
    /// Full trains for scheduled multi-train trips. The merged timetable
    /// covers only the passenger's ride and drops calls past each change.
    public let legServices: [TrainService]?
    /// Only through trains need a route snapshot. A line ID lookup cannot
    /// recover the exact branches the router chose across several operators.
    public let throughRoutes: [Int: TrainLine]?

    /// Alighting at a former interchange ends the ride on the arriving train.
    /// Retain its full service so the LCD can still show the train's terminus.
    public func shortened(to index: Int) -> Journey? {
        let path = journeyStations
        guard index > 0, path.indices.contains(index) else { return nil }
        let before = Set(path.prefix(index).map(\.id))
        let changes = transferStationIds.filter { before.contains($0) }
        let departures = transferDepartures.map { values in
            zip(transferStationIds, values).compactMap { before.contains($0.0) ? $0.1 : nil }
        }
        var shortened = Journey(id: UUID(), service: service, line: line, boardingStationId: boardingStationId,
                                alightingStationId: path[index].id, startedAt: startedAt, serviceDay: serviceDay,
                                transferStationIds: changes, transferDepartures: departures,
                                legServices: legServices.map { Array($0.prefix(changes.count + 1)) },
                                throughRoutes: throughRoutes?.filter { $0.key <= changes.count },
                                hasSchedule: hasSchedule)
        shortened.serviceLineIds = serviceLineIds
        return shortened
    }

    public func activeTransfer(at state: TrainPositionState) -> TransferDeparture? {
        guard let departures = transferDepartures, !departures.isEmpty else { return nil }
        let path = journeyStations
        let index = state.currentStationIndex ?? state.segmentFrom
        guard path.indices.contains(index),
              let boundary = path[...index].last(where: { transferStationIds.contains($0.id) }),
              let leg = transferStationIds.firstIndex(of: boundary.id),
              departures.indices.contains(leg) else { return nil }
        return departures[leg]
    }

    /// The LCD switches trains on reaching a transfer, never on approach.
    public func displayLegIndex(at state: TrainPositionState) -> Int {
        guard !transferStationIds.isEmpty else { return 0 }
        let position = passengerPosition(state)
        let index = position.currentStationIndex ?? position.segmentFrom
        let path = journeyStations
        guard path.indices.contains(index) else { return 0 }
        let changes = Set(transferStationIds)
        return path[...index].filter { changes.contains($0.id) }.count
    }

    /// The combined itinerary keeps the arriving ID at a change. Give the
    /// onboard display the current train's station numbers and timetable,
    /// without changing the route used for GPS or journey persistence.
    public func displayLeg(at state: TrainPositionState) -> (journey: Journey, state: TrainPositionState)? {
        displayLeg(at: state) { StaticTrainData.line(withId: $0, on: serviceDay.midday)?.trainLine }
    }

    func displayLeg(at state: TrainPositionState, lineLookup: (String) -> TrainLine?) -> (journey: Journey, state: TrainPositionState)? {
        guard !line.isCustom, !transferStationIds.isEmpty || legServices?.isEmpty == false else { return nil }
        let path = journeyStations
        let index = state.currentStationIndex ?? state.segmentFrom
        guard path.indices.contains(index) else { return nil }
        let changes = Set(transferStationIds)
        let start = path.indices.prefix(index + 1).last { changes.contains(path[$0].id) } ?? 0
        let end = path.indices.dropFirst(index + 1).first { changes.contains(path[$0].id) } ?? path.count - 1
        guard start < end else { return nil }

        let departure = activeTransfer(at: state)
        let lines = line.id.components(separatedBy: "+")
        let lineID: String
        if let departure {
            lineID = departure.lineId
        } else {
            // A shortened trip retains the original composite line for tracking.
            guard start == 0, lines.count == transferStationIds.count + 1 || legServices?.isEmpty == false else { return nil }
            lineID = lines[0]
        }
        let template = lineLookup(lineID)
        var stops = Array(path[start...end])
        if let departure { stops[0] = departure.station }
        func local(_ i: Int) -> Int { min(end, max(start, i)) - start }
        let position = TrainPositionState(progress: state.progress, segmentFrom: local(state.segmentFrom),
                                          segmentTo: local(state.segmentTo), segmentProgress: state.segmentProgress,
                                          currentStationIndex: state.currentStationIndex.map(local),
                                          nextStationName: state.nextStationName, nextStationNameEn: state.nextStationNameEn,
                                          delayMinutes: state.delayMinutes, estimatedArrival: state.estimatedArrival,
                                          status: state.status, trackingModeRaw: state.trackingModeRaw)

        // Use the original service for the destination, stopping pattern,
        // turnback door and calls after the passenger leaves this train.
        let number = path.prefix(start + 1).filter { changes.contains($0.id) }.count
        if hasSchedule, let legServices, legServices.indices.contains(number) {
            let run = legServices[number]
            let route: TrainLine?
            if let saved = throughRoutes?[number], saved.id == run.lineId {
                route = saved
            } else if run.lineId == lineID {
                route = template
            } else {
                route = StaticTrainData.resolveJourneyLine(
                    lineId: lineID, fromStationId: stops[0].id, toStationId: path[end].id
                )?.staticLine.trainLine
            }
            if let route, route.id == run.lineId,
               let board = run.timetable.firstIndex(where: { $0.stationId == stops[0].id }),
               run.timetable.dropFirst(board + 1).contains(where: { $0.stationId == path[end].id }) {
                var ride = Journey(id: id, service: run, line: route, boardingStationId: stops[0].id,
                                   alightingStationId: path[end].id, startedAt: startedAt, serviceDay: serviceDay)
                ride.displayPath = stops
                ride.serviceLineIds = serviceLineIds
                return (ride, position)
            }
        }

        let ride = TrainLine(id: lineID, name: template?.name ?? line.name,
                             nameEn: template?.nameEn ?? line.nameEn, nameKo: template?.nameKo ?? line.nameKo,
                             nameZhHans: template?.nameZhHans ?? line.nameZhHans,
                             nameZhHant: template?.nameZhHant ?? line.nameZhHant,
                             operatorId: template?.operatorId ?? line.operatorId, stations: stops,
                             colorHex: template?.colorHex ?? line.colorHex, badgeStyleId: template?.badgeStyleId,
                             segmentId: template?.segmentId)
        let entries = service.timetable
        var calls: [TimetableEntry] = []
        if let first = entries.firstIndex(where: { $0.stationId == path[start].id }),
           let last = entries[(first + 1)...].firstIndex(where: { $0.stationId == path[end].id }) {
            calls = Array(entries[first...last])
            if departure != nil {
                // Arrival and its door side belonged to the other train.
                calls[0] = TimetableEntry(id: entries[first].id, stationId: stops[0].id,
                                          arrivalTime: nil, departureTime: entries[first].departureTime,
                                          departureCarCount: entries[first].departureCarCount)
            }
        } else if hasSchedule {
            return nil
        }
        let changing = end < path.count - 1
        if changing, let arrival = calls.last {
            calls[calls.count - 1] = TimetableEntry(id: arrival.id, stationId: arrival.stationId,
                                                    arrivalTime: arrival.arrivalTime ?? arrival.departureTime, departureTime: nil,
                                                    arrivalDoorSide: arrival.arrivalDoorSide)
        }
        let train = TrainService(id: service.id, lineId: lineID, trainType: departure?.trainType ?? service.trainType,
                                 direction: service.direction, timetable: calls, destinationStationId: path[end].id,
                                 originatesAtStart: service.originatesAtStart && start == 0,
                                 throughDestination: changing ? nil : service.throughDestination)
        var leg = Journey(id: id, service: train, line: ride, boardingStationId: stops[0].id,
                          alightingStationId: path[end].id, startedAt: startedAt, serviceDay: serviceDay,
                          transferStationIds: changing ? [path[end].id] : [], hasSchedule: hasSchedule)
        leg.displayPath = stops
        leg.serviceLineIds = serviceLineIds
        return (leg, position)
    }

    /// False when the timetable was ignored — position comes from GPS/manual flipping.
    public let hasSchedule: Bool
    /// The day the timetable's rail seconds count from.
    public let serviceDay: ServiceDay
    /// Journey stations ridden on a train branded for another line, by station ID.
    public var serviceLineIds: [String: String]? = nil

    public init(id: UUID, service: TrainService, line: TrainLine, boardingStationId: String, alightingStationId: String, startedAt: Date, serviceDay: ServiceDay, transferStationIds: [String] = [], transferDepartures: [TransferDeparture]? = nil, legServices: [TrainService]? = nil, throughRoutes: [Int: TrainLine]? = nil, hasSchedule: Bool = true) {
        self.id = id
        self.service = service
        self.line = line
        self.boardingStationId = boardingStationId
        self.alightingStationId = alightingStationId
        self.startedAt = startedAt
        self.transferStationIds = transferStationIds
        self.transferDepartures = transferDepartures
        self.legServices = legServices
        self.throughRoutes = throughRoutes
        self.hasSchedule = hasSchedule
        self.serviceDay = serviceDay
    }

    /// A local timetable can end at a through junction. A display leg
    /// reconstructed without its original train can also end at a change.
    /// Neither boundary establishes that the train terminates there.
    public func isServiceTerminus(stationId: String?) -> Bool {
        guard let stationId, stationId == service.destinationStationId else { return false }
        return service.throughDestination == nil && !transferStationIds.contains(stationId)
    }

    /// 行き先 as riders see it — an off-line through destination wins over the
    /// on-line terminus — in every language the data carries.
    public var destinationNames: LocalizedText {
        service.throughDestination ?? destinationStation?.names ?? LocalizedText(ja: "")
    }

    public var destinationNameJa: String { destinationNames.ja }

    public var destinationNameEn: String {
        let names = destinationNames
        return names.en.isEmpty ? names.ja : names.en
    }

    public var destinationStation: Station? {
        line.stations.first { $0.id == service.destinationStationId } ?? journeyStations.last
    }

    // A sliced leg already contains the physical route in travel order.
    // Inferring loop direction from its first two calls can discard every
    // intermediate station on a non-stop express.
    private var displayPath: [Station]?

    public var journeyStations: [Station] {
        physicalStations(isLoop: Catalog.line(id: line.id)?.isLoop)
    }

    // Resolve the catalog only when the first hop could wrap around the line.
    func physicalStations(isLoop: @autoclosure () -> Bool?) -> [Station] {
        if let displayPath { return displayPath }

        guard let startIdx = line.stations.firstIndex(where: { $0.id == boardingStationId }),
              let endIdx = line.stations.firstIndex(where: { $0.id == alightingStationId }) else {
            return []
        }

        // Composite candidates concatenate the physical station slices in
        // travel order. An express can skip more than half of this short
        // itinerary before the first transfer, even on a non-loop line.
        if legServices != nil, startIdx == 0, endIdx > startIdx {
            return Array(line.stations[...endIdx])
        }

        let stops = service.timetable
        if let svcFrom = stops.firstIndex(where: { $0.stationId == boardingStationId }),
           svcFrom + 1 < stops.count,
           let nextIdx = line.stations.firstIndex(where: { $0.id == stops[svcFrom + 1].stationId }),
           nextIdx != startIdx {
            let count = line.stations.count
            // Aoto to Oshiage skips four stations. The shorter path across
            // the ends of the station array exists only on a loop. Retain
            // timetable inference for older lines missing from the catalog.
            let ascending: Bool
            if abs(nextIdx - startIdx) * 2 >= count, isLoop() == false {
                ascending = nextIdx > startIdx
            } else {
                ascending = (nextIdx - startIdx + count) % count
                    <= (startIdx - nextIdx + count) % count
            }
            let step = ascending ? 1 : -1
            var path = [line.stations[startIdx]]
            var idx = startIdx
            for _ in 0..<count {
                idx = ((idx + step) % count + count) % count
                path.append(line.stations[idx])
                if idx == endIdx { return path }
            }
        }

        if startIdx <= endIdx {
            return Array(line.stations[startIdx...endIdx])
        } else {
            return Array(line.stations[endIdx...startIdx].reversed())
        }
    }

    /// Untimed rides may have placeholder entries or no entries at all.
    /// Keep the route order, including repeat visits on a loop.
    public var serviceCallIDs: [String] {
        guard hasSchedule, !service.timetable.isEmpty else { return journeyStations.map(\.id) }
        return service.timetable.map(\.stationId)
    }

    /// GPS can report a dwell or an intermediate track segment at a station
    /// the service skips. Keep the position for maps and announce the next call.
    public func scheduledCall(from index: Int) -> Station? {
        let path = journeyStations
        guard path.indices.contains(index) else { return nil }
        guard hasSchedule, !service.timetable.isEmpty else { return path[index] }
        let served = Set(serviceCallIDs)
        return path[index...].first { served.contains($0.id) }
    }

    /// A loop can visit a station before boarding and again on this ride.
    /// Once underway, even the boarding station means its next occurrence.
    public func upcomingTimetable(from state: TrainPositionState) -> ArraySlice<TimetableEntry> {
        let index = state.currentStationIndex ?? state.segmentTo
        let timetable = service.timetable
        guard let station = scheduledCall(from: index) else { return [] }
        let boarding = timetable.firstIndex { $0.stationId == boardingStationId }
        let lower = boarding.map { index > 0 ? $0 + 1 : $0 } ?? 0
        guard let start = timetable[lower...].firstIndex(where: { $0.stationId == station.id }) else { return [] }
        return timetable[start...]
    }

    /// Use the departing formation at a dwell and the arriving formation in motion.
    public func scheduledCarCount(at state: TrainPositionState) -> Int? {
        guard hasSchedule, !line.isCustom else { return nil }
        let calls = upcomingTimetable(from: state)
        guard let next = calls.first else { return nil }
        if state.currentStationIndex != nil, next.stationId != alightingStationId {
            return next.departureCarCount
        }
        guard calls.startIndex > 0 else { return next.departureCarCount }
        return service.timetable[calls.startIndex - 1].departureCarCount
    }

    /// The Main Line feed also carries Skyliners. Their next call after
    /// Nippori or Aoto is Terminal 2, whereas Morning/Evening Liners
    /// serve Funabashi and Narita on the Main Line.
    public var isKeiseiSkyliner: Bool {
        guard hasSchedule, service.trainType == .liner, !line.isCustom,
              transferStationIds.isEmpty else { return false }
        if line.id == "Railway:Keisei.NaritaSkyAccess" { return true }
        guard line.id == "Railway:Keisei.Main" else { return false }
        let calls = service.timetable
        let terminal = "Station:Keisei.Main.AirportTerminal2"
        let city = ["Station:Keisei.Main.Nippori", "Station:Keisei.Main.Aoto"]
        return zip(calls, calls.dropFirst()).contains { a, b in
            (a.stationId == terminal && city.contains(b.stationId)) ||
            (b.stationId == terminal && city.contains(a.stationId))
        }
    }

    /// The two feeds overlap at both airport terminals. Only a unique
    /// match on the service day can add HS08 to the Main Line display.
    public func skylinerCall() -> (station: Station, before: String, seconds: Int)? {
        guard line.id == "Railway:Keisei.Main", isKeiseiSkyliner,
              let sky = StaticTrainData.line(withId: "Railway:Keisei.NaritaSkyAccess", on: serviceDay.midday),
              let runs = sky.timetableRuns else { return nil }
        return skylinerCall(stations: sky.stations, runs: runs)
    }

    func skylinerCall(stations: [Station], runs: [TimetableRun]) -> (station: Station, before: String, seconds: Int)? {
        let calls = service.timetable
        let outbound = service.direction == .outbound
        func time(_ index: Int) -> Int? {
            guard calls.indices.contains(index) else { return nil }
            return calls[index].arrivalSeconds() ?? calls[index].departureSeconds()
        }
        guard let second = calls.firstIndex(where: { $0.stationId == "Station:Keisei.Main.AirportTerminal2" }),
              let first = calls.firstIndex(where: { $0.stationId == "Station:Keisei.Main.NaritaAirport" }),
              first == second + (outbound ? 1 : -1),
              let t1 = time(first), let t2 = time(second),
              let hs = stations.firstIndex(where: { $0.stationCode == "HS08" }),
              let ks41 = stations.firstIndex(where: { $0.stationCode == "KS41" }),
              let ks42 = stations.firstIndex(where: { $0.stationCode == "KS42" }) else { return nil }
        let insertion = outbound ? second : second + 1
        guard let lower = time(insertion - 1), let upper = time(insertion) else { return nil }
        let calendar = serviceDay.scheduleCalendar
        var match: Int?
        for run in runs where run.type == .liner && run.calendar == calendar && run.ascending == outbound {
            func seconds(_ index: Int) -> Int? {
                let offset = outbound ? index - run.startIndex : run.startIndex - index
                guard run.stops.indices.contains(offset), run.stops[offset] >= 0 else { return nil }
                return TimetableEntry.railMinutes(fromMinutes: run.stops[offset]) * 60
            }
            guard seconds(ks41) == t2, seconds(ks42) == t1 else { continue }
            guard match == nil, let stop = seconds(hs), lower < stop, stop < upper else { return nil }
            match = stop
        }
        guard let match else { return nil }
        return (stations[hs], calls[insertion].stationId, match)
    }

    /// The Hokuso timetable ends at HS14 even for airport trains that
    /// already run as Sky Access on the shared section.
    public var usesHokusoSkyAccess: Bool {
        guard transferStationIds.isEmpty else { return false }
        let junction = "Station:Hokuso.Hokuso.HS14"
        if service.destinationStationId == junction {
            return service.throughDestinationName == "成田空港"
        }
        // Inbound trains from the airport enter at HS14. Hokuso's own
        // morning limited expresses originate there and keep their red plate.
        return service.timetable.first?.stationId == junction && !service.originatesAtStart &&
            service.timetable.contains { $0.stationId == "Station:Hokuso.Hokuso.KS10" }
    }

    /// A joined run keeps the incoming operator's station ID at a junction.
    /// The following call identifies the operator after the handoff, even
    /// when the train type code is unchanged on both sides.
    public func airportServiceLine(at state: TrainPositionState) -> String {
        if let transfer = activeTransfer(at: state) { return transfer.lineId }
        if !transferStationIds.isEmpty { return String(line.id.prefix { $0 != "+" }) }
        // Main Line airport trains via Funabashi continue past Takasago
        // in the timetable. A handoff there with an airport headsign goes
        // via Sky Access, even when only the Main Line section was saved.
        let viaTakasago = service.destinationStationId == "Station:Keisei.Main.KeiseiTakasago" &&
            service.throughDestinationName == "成田空港"
        let route = viaTakasago || usesHokusoSkyAccess ? "Railway:Keisei.NaritaSkyAccess" : line.id
        guard line.id.contains("+"), line.id.contains("Railway:Toei.Asakusa") ||
              line.id.contains("Railway:Keikyu.") else { return route }
        let calls = upcomingTimetable(from: state)
        let next = state.currentStationIndex == nil ? calls.first : (calls.dropFirst().first ?? calls.first)
        if let id = next?.stationId {
            if id.hasPrefix("Station:Toei.Asakusa.") { return "Railway:Toei.Asakusa" }
            // Keisei and Hokuso share the Access Express designation across
            // their sections. Other trains use the operator of the next call.
            if id.hasPrefix("Station:Keisei.") || id.hasPrefix("Station:Hokuso.") {
                if route.split(separator: "+").contains("Railway:Keisei.NaritaSkyAccess") {
                    return "Railway:Keisei.NaritaSkyAccess"
                }
            } else if !id.hasPrefix("Station:Keikyu.") {
                return route
            }
            if let dot = id.lastIndex(of: ".") {
                return "Railway:" + id[id.index(id.startIndex, offsetBy: "Station:".count)..<dot]
            }
        }
        return route
    }

    /// A through service changes type at the junction, not on approach.
    /// Use call indices because a loop can visit the same station twice.
    public func displayTrainType(at state: TrainPositionState) -> TrainService.TrainType {
        guard let changes = service.typeChanges else { return service.trainType }
        let calls = upcomingTimetable(from: state)
        guard !calls.isEmpty else { return service.trainType }
        let index = calls.startIndex - (state.currentStationIndex == nil ? 1 : 0)
        guard let latest = changes.keys.filter({ $0 <= index }).max() else { return service.trainType }
        return changes[latest] ?? service.trainType
    }

    /// Calls on the current train. An early alighting choice does not shorten
    /// the onboard map. Only itinerary maps opt into calls on connecting trains.
    public func remainingServiceCalls(from state: TrainPositionState, includingTransfers: Bool = false) -> [Station] {
        let index = state.currentStationIndex ?? state.segmentTo
        let path = journeyStations
        guard path.indices.contains(index) else { return [] }
        let changes = Set(transferStationIds)
        let pivot = index + (state.currentStationIndex == nil ? 0 : 1)
        let change = includingTransfers || changes.isEmpty ? nil : path[pivot...].firstIndex { changes.contains($0.id) }
        guard hasSchedule, !service.timetable.isEmpty else {
            let end = change ?? path.count - 1
            return Array(path[index...end])
        }
        let rest = upcomingTimetable(from: state)
        guard let first = rest.first else { return [] }
        let calls: ArraySlice<TimetableEntry>
        if let change {
            guard let end = rest.firstIndex(where: { $0.stationId == path[change].id }) else {
                return line.stations.first { $0.id == first.stationId }.map { [$0] } ?? []
            }
            calls = rest[...end]
        } else {
            calls = rest
        }
        let stations = Dictionary(line.stations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return calls.compactMap { stations[$0.stationId] }
    }

    /// Keep the physical segment for the map while ignoring GPS proximity
    /// to platforms where this service does not stop.
    public func passengerPosition(_ state: TrainPositionState, showOriginBeforeDeparture: Bool = false) -> TrainPositionState {
        // Timetable tracking points at the first segment while waiting and
        // reports a dwell for 30 seconds after the train starts moving.
        // A departure display should follow the actual first departure.
        if showOriginBeforeDeparture, hasSchedule, state.isTimetableMode,
           service.originatesAtStart, service.timetable.first?.stationId == boardingStationId,
           state.segmentFrom == 0, state.status != .suspended, state.status != .arrived {
            var display = state
            if state.currentStationIndex == nil, state.progress == 0, state.segmentProgress == 0,
               state.status == .notStarted || state.status == .delayed {
                display.currentStationIndex = 0
                return display
            }
            if state.currentStationIndex == 0, state.segmentProgress > 0 {
                display.currentStationIndex = nil
                return display
            }
        }
        guard hasSchedule, let index = state.currentStationIndex,
              !service.timetable.isEmpty else { return state }
        let path = journeyStations
        guard path.indices.contains(index),
              !service.timetable.contains(where: { $0.stationId == path[index].id }) else { return state }
        var moving = state
        moving.currentStationIndex = nil
        return moving
    }

    public var journeyTimetable: [TimetableEntry] {
        let stationIds = Set(journeyStations.map(\.id))
        if let from = service.timetable.firstIndex(where: { $0.stationId == boardingStationId }),
           let to = service.timetable[(boardingStationId == alightingStationId ? from + 1 : from)...].firstIndex(where: { $0.stationId == alightingStationId }) {
            return Array(service.timetable[from...to].filter { stationIds.contains($0.stationId) })
        }
        return service.timetable.filter { stationIds.contains($0.stationId) }
    }
}
