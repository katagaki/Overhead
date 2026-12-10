import Foundation
import SwiftUI
import Combine
import Backbone

// MARK: - Journey View Model (Location-Driven)

enum StartFailure: Error, Equatable {
    case noTimetable
    case noTrain
    case noMoreTrainsToday
    case noRoute

    var title: LocalizedStringKey {
        switch self {
        case .noTimetable: "Journey.StartFailed.NoTimetable.Title"
        case .noTrain: "Journey.StartFailed.NoTrain.Title"
        case .noMoreTrainsToday: "Journey.StartFailed.NoMoreTrains.Title"
        case .noRoute: "Journey.StartFailed.NoRoute.Title"
        }
    }

    var message: LocalizedStringKey {
        switch self {
        case .noTimetable: "Journey.StartFailed.NoTimetable.Message"
        case .noTrain: "Journey.StartFailed.NoTrain.Message"
        case .noMoreTrainsToday: "Journey.StartFailed.NoMoreTrains.Message"
        case .noRoute: "Journey.StartFailed.NoRoute.Message"
        }
    }
}

@MainActor
final class JourneyViewModel: ObservableObject {

    @Published var availableLines: [TrainLine] = []
    /// Every journey in progress, oldest first; each belongs to one tab.
    @Published private(set) var sessions: [JourneySession] = []
    /// The selected tab's journey: a new start there replaces it, and PiP follows it.
    @Published var focusedSessionID: UUID? {
        didSet { if focusedSessionID != oldValue { updatePiP() } }
    }
    @Published var isLoading = false
    @Published var isStartingJourney = false
    @Published var showOverwriteConfirmation = false
    @Published var startFailure: StartFailure?
    @Published var railDirections: [String: (ja: String, en: String)] = [:]
    @Published var plannerFromRequest: StationSearchHit?
    @Published var plannerToRequest: StationSearchHit?

    private var cancellables = Set<AnyCancellable>()
    private var pipStatusObservation: AnyCancellable?
    private let timetableCache = TimetableCache()
    @Published private(set) var linesLoaded = false

    private var pendingStart: (() -> Void)?

    init(previewMode: Bool = false) {
        bindLineData()
        // Journeys do not outlive the app, so neither do their alerts.
        JourneyNotificationManager.shared.cancelAll()
        LiveActivityManager.endLeftoverActivities()
        if previewMode {
            loadPreviewData()
        }
    }

    /// Line data arrives after launch on a fresh install, and again whenever an
    /// update patches a line. Debounced: a download absorbs a batch at a time.
    private func bindLineData() {
        NotificationCenter.default.publisher(for: StaticTrainData.didChangeNotification)
            .debounce(for: .seconds(0.75), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.timetableCache.clear()
                    await self?.forceRefreshLines()
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Sessions

    var focusedSession: JourneySession? {
        focusedSessionID.flatMap(session(id:))
    }

    func session(id: UUID) -> JourneySession? {
        sessions.first { $0.id == id }
    }

    /// Adds a journey as a preview; one opened where another was focused takes its place.
    private func begin(_ session: JourneySession) {
        if let replaced = focusedSession { stopJourney(replaced) }
        sessions.append(session)
        startFailure = nil
        updatePiP()
    }

    /// Starts tracking a previewed journey.
    func start(_ session: JourneySession) {
        // Menus asking whether anything is under way read this, not the session.
        objectWillChange.send()
        LiveActivityManager.endedLeftoversAtLaunch = false
        session.start()
        updatePiP()
    }

    /// Ends every started journey, whichever tab it belongs to.
    func stopAllJourneys() {
        sessions.filter(\.isStarted).forEach(endJourney)
    }

    /// Ends tracking but keeps the journey's page, back as a preview.
    func endJourney(_ session: JourneySession) {
        session.end()
        updatePiP()
    }

    func stopJourney(_ session: JourneySession) {
        session.stop()
        sessions.removeAll { $0.id == session.id }
        updatePiP()
    }

    // MARK: - Picture in Picture

    /// One PiP window: the focused journey's, or the newest one's, while still under way.
    var pipSession: JourneySession? {
        if let focused = focusedSession, focused.isUnderWay { return focused }
        return sessions.last(where: \.isUnderWay)
    }

    private func updatePiP() {
        guard let session = pipSession else {
            pipStatusObservation = nil
            LCDPiPManager.shared.teardown()
            return
        }
        LCDPiPManager.shared.prepare { [weak self] in
            self?.pipSession?.renderLCDImage(scale: 2, padded: false)
        }
        pipStatusObservation = session.$hasArrived
            .filter { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updatePiP() }
    }

    // MARK: - Load Lines

    func loadLines() async {
        guard !linesLoaded else { return }

        availableLines = StaticTrainData.trainLines()
        linesLoaded = true
        loadRailDirections()
    }

    func forceRefreshLines() async {
        linesLoaded = false
        await loadLines()
    }

    // MARK: - Start Journey

    func startJourney(
        line: TrainLine,
        from boardingStation: Station,
        to alightingStation: Station
    ) async {
        if focusedSession?.isStarted == true {
            pendingStart = { [weak self] in
                Task { await self?.performStartJourney(line: line, from: boardingStation, to: alightingStation) }
            }
            showOverwriteConfirmation = true
            return
        }
        await performStartJourney(line: line, from: boardingStation, to: alightingStation)
    }

    private func performStartJourney(
        line: TrainLine,
        from boardingStation: Station,
        to alightingStation: Station
    ) async {
        isStartingJourney = true
        switch prepareJourney(line: line, from: boardingStation, to: alightingStation) {
        case .success(let session): begin(session)
        case .failure(let failure): startFailure = failure
        }
        isStartingJourney = false
    }

    /// The next train from one station to the other on `line`, as an unstarted session.
    func prepareJourney(
        line: TrainLine,
        from boardingStation: Station,
        to alightingStation: Station
    ) -> Result<JourneySession, StartFailure> {
        guard let resolved = StaticTrainData.resolveJourneyLine(
            lineId: line.id,
            fromStationId: boardingStation.id,
            toStationId: alightingStation.id
        ) else {
            return .failure(.noTimetable)
        }

        let journeyStaticLine = resolved.staticLine
        let journeyLine = journeyStaticLine.trainLine
        let now = RailClock.now
        let day = ServiceDay(containing: now)

        let services = self.services(on: journeyStaticLine, day: day)

        let service = findBestService(
            services: services,
            from: boardingStation.id,
            to: alightingStation.id,
            at: now,
            on: day
        )

        guard let service else {
            let runsToday = !Self.services(services, from: boardingStation.id, to: alightingStation.id).isEmpty
            return .failure(runsToday ? .noMoreTrainsToday : .noTrain)
        }

        let journey = Journey(
            id: UUID(),
            service: service,
            line: journeyLine,
            boardingStationId: boardingStation.id,
            alightingStationId: alightingStation.id,
            startedAt: now,
            serviceDay: day
        )
        return .success(JourneySession(journey: journey, line: journeyLine))
    }

    /// Opens a prepared session, asking first if it would replace a journey under way.
    func startJourney(prepared session: JourneySession) {
        if focusedSession?.isStarted == true {
            pendingStart = { [weak self] in self?.begin(session) }
            showOverwriteConfirmation = true
            return
        }
        begin(session)
    }

    // MARK: - Departure Search (乗換案内-style)

    /// Which end of the itinerary the user pinned to a clock time.
    nonisolated enum TimeAnchor {
        case departure(Date)
        case arrival(Date)

        var date: Date {
            switch self {
            case .departure(let date), .arrival(let date): return date
            }
        }

        var isArrival: Bool {
            if case .arrival = self { return true }
            return false
        }
    }

    /// A ride constraint in rail seconds, in whichever direction the search runs.
    nonisolated fileprivate enum RideAnchor {
        case departAtOrAfter(Int)
        case arriveAtOrBefore(Int)

        var isArrival: Bool {
            if case .arriveAtOrBefore = self { return true }
            return false
        }
    }

    /// A trip end for search: a station, or a place with the stations you could walk to.
    nonisolated enum SearchEndpoint {
        case station(Station)
        case walk([PlaceAccess])

        var station: Station? {
            if case .station(let station) = self { return station }
            return nil
        }

        var routerEndpoint: TransitRouter.Endpoint {
            switch self {
            case .station(let station):
                return .station(station.id)
            case .walk(let access):
                return .walk(access.map { TransitRouter.Access(stationId: $0.station.id, seconds: $0.seconds) })
            }
        }

        /// The walk to or from `stationId`; 0 for a station end.
        func walkSeconds(at stationId: String, links: StationLinks) -> Int {
            guard case .walk(let access) = self else { return 0 }
            return access.first { links.isSameStation($0.station.id, stationId) }?.seconds ?? 0
        }

        /// Stands in for a place where only a station will do.
        var nearestStation: Station? {
            switch self {
            case .station(let station): return station
            case .walk(let access): return access.first?.station
            }
        }
    }

    func searchTrainCandidates(
        stations: [Station],
        anchor: TimeAnchor,
        transferMinutes: Double = StaticTrainData.transferBufferMinutes,
        walkPace: Double = 1,
        priority: RoutePriority = .balanced,
        avoidingLineIds: Set<String> = [],
        notDepartingBefore earliest: Date? = nil,
        preferringOriginating: Bool = false,
        rollingOverToNextDay: Bool = false,
        limit: Int = 12
    ) async -> [TrainCandidate] {
        await searchTrainCandidates(
            endpoints: stations.map(SearchEndpoint.station), anchor: anchor,
            transferMinutes: transferMinutes, walkPace: walkPace, priority: priority,
            avoidingLineIds: avoidingLineIds, notDepartingBefore: earliest,
            preferringOriginating: preferringOriginating,
            rollingOverToNextDay: rollingOverToNextDay, limit: limit
        )
    }

    /// For a place end, the anchor is when you leave or reach the place.
    /// `rollingOverToNextDay`: a departure search past the day's last train returns
    /// the next service day's first trains instead, carrying that day.
    func searchTrainCandidates(
        endpoints: [SearchEndpoint],
        anchor: TimeAnchor,
        transferMinutes: Double = StaticTrainData.transferBufferMinutes,
        walkPace: Double = 1,
        priority: RoutePriority = .balanced,
        avoidingLineIds: Set<String> = [],
        notDepartingBefore earliest: Date? = nil,
        preferringOriginating: Bool = false,
        rollingOverToNextDay: Bool = false,
        limit: Int = 12
    ) async -> [TrainCandidate] {
        let search = Task.detached(priority: .userInitiated) { [self] in
            #if DEBUG
            let started = Date()
            defer {
                NSLog("[OverheadSearch] candidate search took %.0f ms%@",
                      Date().timeIntervalSince(started) * 1000, Thread.isMainThread ? " on main" : " off main")
            }
            #endif
            let found = self.findCandidates(
                endpoints: endpoints, anchor: anchor,
                transferMinutes: transferMinutes, walkPace: walkPace, priority: priority,
                avoidingLineIds: avoidingLineIds, notDepartingBefore: earliest,
                preferringOriginating: preferringOriginating, limit: limit
            )
            guard found.isEmpty, rollingOverToNextDay, !anchor.isArrival, !Task.isCancelled else { return found }
            let anchorDay = ServiceDay(containing: anchor.date)
            let nextDay = anchorDay.adding(days: 1)
            let firstTrains = self.findCandidates(
                endpoints: endpoints,
                anchor: .departure(nextDay.date(atRailSeconds: ServiceDay.rolloverHour * 3600)),
                transferMinutes: transferMinutes, walkPace: walkPace, priority: priority,
                avoidingLineIds: avoidingLineIds, notDepartingBefore: nil,
                preferringOriginating: preferringOriginating, limit: limit
            )
            #if DEBUG
            NSLog("[OverheadSearch] no trains left on %d; %d first trains on %d", anchorDay.key,
                  firstTrains.count, nextDay.key)
            #endif
            return firstTrains
        }
        return await withTaskCancellationHandler {
            await search.value
        } onCancel: {
            search.cancel()
        }
    }

    nonisolated private func findCandidates(
        endpoints: [SearchEndpoint],
        anchor: TimeAnchor,
        transferMinutes: Double,
        walkPace: Double,
        priority: RoutePriority,
        avoidingLineIds: Set<String>,
        notDepartingBefore earliest: Date?,
        preferringOriginating: Bool,
        limit: Int
    ) -> [TrainCandidate] {
        guard endpoints.count >= 2 else { return [] }

        let day = ServiceDay(containing: anchor.date)
        let targetSec = Self.minuteSeconds(day.railSeconds(at: anchor.date))
        let rideAnchor: RideAnchor = anchor.isArrival
            ? .arriveAtOrBefore(targetSec)
            : .departAtOrAfter(targetSec)

        // Trains that have already left — or that you couldn't walk to in time.
        var floorSec: Int?
        if let earliest {
            let earliestDay = ServiceDay(containing: earliest)
            if earliestDay > day { return [] }
            if earliestDay == day { floorSec = Self.minuteSeconds(day.railSeconds(at: earliest)) }
        }

        // Every single-train ride, so slower trains and 始発 stay on the list.
        var direct: [TrainCandidate] = []
        if endpoints.count == 2, let from = endpoints[0].station, let to = endpoints[1].station {
            direct = directCandidates(
                from: from, to: to,
                anchor: rideAnchor, floorSec: floorSec, day: day,
                avoidingLineIds: avoidingLineIds,
                preferringOriginating: preferringOriginating, limit: limit
            )
        }

        let routerEndpoints = endpoints.map(\.routerEndpoint)
        let routerAnchor: TransitRouter.Anchor = anchor.isArrival
            ? .arriveAtOrBefore(targetSec)
            : .departAtOrAfter(targetSec)
        let preferences = TransitRouter.Preferences(
            transferMinutes: transferMinutes,
            walkPace: walkPace,
            transferAversionMinutes: priority.transferAversionMinutes,
            avoidingLineIds: avoidingLineIds
        )
        guard !Task.isCancelled else { return [] }
        let itineraries = TransitRouter.search(through: routerEndpoints, anchor: routerAnchor, on: anchor.date,
                                               preferences: preferences, notDepartingBefore: floorSec, limit: limit)
        guard !Task.isCancelled else { return [] }
        let links = StaticTrainData.stationLinks()
        let routed = itineraries.compactMap { itinerary -> TrainCandidate? in
            guard var candidate = candidate(for: itinerary, day: day) else { return nil }
            candidate.accessSeconds = endpoints[0].walkSeconds(at: candidate.fromStation.id, links: links)
            candidate.egressSeconds = endpoints[endpoints.count - 1].walkSeconds(at: candidate.toStation.id, links: links)
            return candidate
        }

        // Drop changes that don't earn their keep against a simpler option
        // leaving no earlier and arriving no later, give or take the aversion.
        let aversion = Int(priority.transferAversionMinutes * 60)
        var merged: [TrainCandidate] = []
        var seen = Set<String>()
        for candidate in direct + routed {
            // One train leaving one platform at one minute is the same ride,
            // even when a 直通 composite times its arrival a minute apart.
            // Multi-leg itineraries include their line sequence so distinct
            // transfer paths with identical times stay available.
            let key = candidate.transferCount == 0
                ? "\(candidate.departureSeconds)|\(candidate.legs[0].line.id)|\(candidate.fromStation.id)"
                : "\(candidate.departureSeconds)|\(candidate.arrivalSeconds)|\(candidate.legs.map(\.line.id).joined(separator: "+"))"
            if seen.insert(key).inserted { merged.append(candidate) }
        }
        let kept = merged.filter { candidate in
            !merged.contains { other in
                guard other.transferCount < candidate.transferCount else { return false }
                let slack = aversion * (candidate.transferCount - other.transferCount)
                return anchor.isArrival
                    ? other.reachSeconds <= candidate.reachSeconds
                        && other.leaveSeconds + slack >= candidate.leaveSeconds
                    : other.leaveSeconds >= candidate.leaveSeconds
                        && other.reachSeconds <= candidate.reachSeconds + slack
            }
        }

        let mixesRoutes = kept.contains { $0.transferCount > 0 || $0.walksToPlace }
        return sorted(kept, anchor: rideAnchor,
                      preferringOriginating: preferringOriginating,
                      soonestArrival: mixesRoutes).prefix(limit).map { candidate in
            var candidate = candidate
            candidate.serviceDay = day
            return candidate
        }
    }

    /// Rail seconds floored to the minute, the resolution timetables are kept in.
    nonisolated private static func minuteSeconds(_ seconds: Int) -> Int {
        Int((Double(seconds) / 60).rounded(.down)) * 60
    }

    func routeExists(through stations: [Station], avoidingLineIds: Set<String> = []) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            Self.routeExists(through: stations, avoidingLineIds: avoidingLineIds)
        }.value
    }

    /// True when every hop is rideable: one train, 直通, or via transfers.
    nonisolated static func routeExists(through stations: [Station], avoidingLineIds: Set<String> = []) -> Bool {
        guard stations.count >= 2 else { return false }
        let links = StaticTrainData.stationLinks()
        return zip(stations, stations.dropFirst()).allSatisfy { from, to in
            !links.isSameStation(from.id, to.id)
                && (!StaticTrainData.directRoutes(fromStationId: from.id, toStationId: to.id,
                                                  avoidingLineIds: avoidingLineIds).isEmpty
                    || StaticTrainData.planTransferRoute(fromStationId: from.id, toStationId: to.id,
                                                         avoidingLineIds: avoidingLineIds) != nil)
        }
    }

    nonisolated private func directCandidates(
        from origin: Station,
        to destination: Station,
        anchor: RideAnchor,
        floorSec: Int?,
        day: ServiceDay,
        avoidingLineIds: Set<String>,
        preferringOriginating: Bool,
        limit: Int
    ) -> [TrainCandidate] {
        let routes = StaticTrainData.directRoutes(
            fromStationId: origin.id,
            toStationId: destination.id,
            avoidingLineIds: avoidingLineIds
        )

        var candidates: [TrainCandidate] = []
        for route in routes {
            // A 改正 can take effect on the searched day; composites are built from today's lines.
            let timedLine = route.isThrough
                ? route.staticLine
                : StaticTrainData.line(withId: route.staticLine.id, on: day.midday) ?? route.staticLine
            for ride in rides(on: timedLine,
                              fromId: route.fromStation.id, toId: route.toStation.id,
                              anchor: anchor, notDepartingBefore: floorSec, day: day,
                              limit: limit) {
                let line = route.staticLine.trainLine
                let leg = CandidateLeg(
                    service: ride.service,
                    line: route.boardingLine.trainLine,
                    fromStation: route.fromStation,
                    toStation: route.toStation,
                    departureSeconds: ride.departure,
                    arrivalSeconds: ride.arrival
                )
                candidates.append(TrainCandidate(
                    id: "\(ride.service.id)|\(route.id)",
                    legs: [leg],
                    isThrough: route.isThrough,
                    journeyLine: line,
                    journeyService: ride.service,
                    fromStation: route.fromStation,
                    toStation: route.toStation
                ))
            }
        }

        return Array(sorted(candidates, anchor: anchor,
                            preferringOriginating: preferringOriginating).prefix(limit))
    }

    /// 到着時刻 searches lead with the latest itinerary that still makes it.
    /// 始発優先 outranks the clock: a seat is worth waiting for.
    nonisolated private func sorted(
        _ candidates: [TrainCandidate],
        anchor: RideAnchor,
        preferringOriginating: Bool = false,
        soonestArrival: Bool = false
    ) -> [TrainCandidate] {
        let byTime: (TrainCandidate, TrainCandidate) -> Bool
        switch anchor {
        case .departAtOrAfter where soonestArrival:
            byTime = {
                if $0.reachSeconds != $1.reachSeconds { return $0.reachSeconds < $1.reachSeconds }
                if $0.leaveSeconds != $1.leaveSeconds { return $0.leaveSeconds > $1.leaveSeconds }
                return $0.transferCount < $1.transferCount
            }
        case .departAtOrAfter:
            byTime = {
                if $0.leaveSeconds != $1.leaveSeconds { return $0.leaveSeconds < $1.leaveSeconds }
                if $0.reachSeconds != $1.reachSeconds { return $0.reachSeconds < $1.reachSeconds }
                return $0.transferCount < $1.transferCount
            }
        case .arriveAtOrBefore:
            byTime = {
                if $0.reachSeconds != $1.reachSeconds { return $0.reachSeconds > $1.reachSeconds }
                if $0.leaveSeconds != $1.leaveSeconds { return $0.leaveSeconds > $1.leaveSeconds }
                return $0.transferCount < $1.transferCount
            }
        }
        guard preferringOriginating else { return candidates.sorted(by: byTime) }
        return candidates.sorted {
            $0.startsAtBoarding == $1.startsAtBoarding
                ? byTime($0, $1)
                : $0.startsAtBoarding
        }
    }

    // MARK: - Timetable-less Route Search (時刻表無視)

    func searchRouteOptions(
        stations: [Station],
        transferMinutes: Double,
        walkPace: Double = 1,
        priority: RoutePriority = .balanced,
        avoidingLineIds: Set<String> = []
    ) async -> [TrainCandidate] {
        let allLineIds = Set(availableLines.map(\.id))
        let search = Task.detached(priority: .userInitiated) { [self] in
            self.findRouteOptions(stations: stations, transferMinutes: transferMinutes, walkPace: walkPace,
                                  priority: priority, avoidingLineIds: avoidingLineIds, allLineIds: allLineIds)
        }
        return await withTaskCancellationHandler {
            await search.value
        } onCancel: {
            search.cancel()
        }
    }

    nonisolated private func findRouteOptions(
        stations: [Station],
        transferMinutes: Double,
        walkPace: Double,
        priority: RoutePriority,
        avoidingLineIds: Set<String>,
        allLineIds: Set<String>
    ) -> [TrainCandidate] {
        guard stations.count >= 2, let from = stations.first, let to = stations.last else { return [] }
        // Expresses come from today's timetable.
        let expressHops = TransitRouter.expressHops(on: RailClock.now)
        guard !Task.isCancelled else { return [] }

        var results: [TrainCandidate] = []
        var seen = Set<String>()
        func add(_ candidate: TrainCandidate?) {
            guard let candidate else { return }
            let key = candidate.legs
                .map { "\($0.line.id)|\($0.fromStation.id)|\($0.toStation.id)" }
                .joined(separator: "+")
            if seen.insert(key).inserted { results.append(candidate) }
        }

        if stations.count == 2 {
            for route in StaticTrainData.directRoutes(
                fromStationId: from.id, toStationId: to.id,
                avoidingLineIds: avoidingLineIds
            ) {
                add(untimedCandidate(for: route, expressHops: expressHops, allLineIds: allLineIds))
            }
        }

        // Re-plan with each found plan's lines excluded to surface variety.
        var avoid = avoidingLineIds
        for _ in 0..<3 {
            guard let plan = StaticTrainData.planTransferRoute(
                throughStationIds: stations.map(\.id),
                transferMinutes: transferMinutes,
                walkPace: walkPace,
                transferAversionMinutes: priority.transferAversionMinutes,
                avoidingLineIds: avoid,
                expressHops: expressHops
            ) else { break }
            add(untimedCandidate(forPlan: plan, transferMinutes: transferMinutes))
            // A 直通 leg's composite ID joins its lines with "+".
            let planLines = Set(plan.flatMap { $0.staticLine.id.split(separator: "+").map(String.init) })
            if planLines.isSubset(of: avoid) { break }
            avoid.formUnion(planLines)
        }

        guard priority == .efficiency else {
            return results.sorted { $0.durationMinutes < $1.durationMinutes }
        }
        return results.sorted {
            $0.legs.count == $1.legs.count
                ? $0.durationMinutes < $1.durationMinutes
                : $0.legs.count < $1.legs.count
        }
    }

    nonisolated private func untimedRide(
        on staticLine: StaticTrainLine,
        from: Station,
        to: Station
    ) -> (service: TrainService, stations: [Station], minutes: Int)? {
        guard let ride = StaticTrainData.estimatedRide(
            on: staticLine, fromStationId: from.id, toStationId: to.id
        ) else { return nil }

        let entries = ride.stations.enumerated().map { i, station in
            TimetableEntry(
                id: "untimed_\(staticLine.id)_\(i)",
                stationId: station.id,
                arrivalTime: nil,
                departureTime: nil
            )
        }
        let service = TrainService(
            id: "untimed.\(staticLine.id).\(from.id).\(to.id)",
            lineId: staticLine.id,
            trainType: .local,
            direction: .outbound,
            timetable: entries,
            destinationStationId: to.id
        )
        return (service, ride.stations, Int(ride.minutes.rounded(.up)))
    }

    nonisolated private func untimedCandidate(
        for route: StaticTrainData.DirectRouteOption,
        expressHops: TransitRouter.ExpressHops,
        allLineIds: Set<String>
    ) -> TrainCandidate? {
        guard let ride = untimedRide(
            on: route.staticLine, from: route.fromStation, to: route.toStation
        ) else { return nil }
        // Timed on the route's own lines alone, so its expresses count.
        let ownLines = Set(route.staticLine.id.split(separator: "+").map(String.init))
        let planned = StaticTrainData.planTransferRoute(
            fromStationId: route.fromStation.id,
            toStationId: route.toStation.id,
            maxTransfers: 0,
            avoidingLineIds: allLineIds.subtracting(ownLines),
            expressHops: expressHops
        )
        let minutes = planned?.count == 1
            ? planned?[0].minutes.map { Int($0.rounded(.up)) } ?? ride.minutes
            : ride.minutes
        let leg = CandidateLeg(
            service: ride.service,
            line: route.boardingLine.trainLine,
            fromStation: route.fromStation,
            toStation: route.toStation,
            departureSeconds: 0,
            arrivalSeconds: minutes * 60
        )
        return TrainCandidate(
            id: "untimed|\(route.id)",
            legs: [leg],
            isThrough: route.isThrough,
            journeyLine: route.staticLine.trainLine,
            journeyService: ride.service,
            fromStation: route.fromStation,
            toStation: route.toStation,
            hasSchedule: false
        )
    }

    nonisolated private func untimedCandidate(
        forPlan plan: [StaticTrainData.TransferLeg],
        transferMinutes: Double
    ) -> TrainCandidate? {
        guard let firstLeg = plan.first, let lastLeg = plan.last else { return nil }

        // Planned minutes know about expresses; hop sums assume every stop.
        func minutes(_ planLeg: StaticTrainData.TransferLeg, _ fallback: Int) -> Int {
            planLeg.minutes.map { Int($0.rounded(.up)) } ?? fallback
        }

        if plan.count == 1 {
            guard let ride = untimedRide(
                on: firstLeg.staticLine, from: firstLeg.fromStation, to: firstLeg.toStation
            ) else { return nil }
            let leg = CandidateLeg(
                service: ride.service,
                line: firstLeg.boardingLine.trainLine,
                fromStation: firstLeg.fromStation,
                toStation: firstLeg.toStation,
                departureSeconds: 0,
                arrivalSeconds: minutes(firstLeg, ride.minutes) * 60
            )
            return TrainCandidate(
                id: "untimed|\(firstLeg.staticLine.id)|\(firstLeg.fromStation.id)|\(firstLeg.toStation.id)",
                legs: [leg],
                isThrough: firstLeg.isThrough,
                journeyLine: firstLeg.staticLine.trainLine,
                journeyService: ride.service,
                fromStation: firstLeg.fromStation,
                toStation: firstLeg.toStation,
                hasSchedule: false
            )
        }

        var legs: [CandidateLeg] = []
        var stations: [Station] = []
        var cursor = 0
        for (index, planLeg) in plan.enumerated() {
            guard let ride = untimedRide(
                on: planLeg.staticLine, from: planLeg.fromStation, to: planLeg.toStation
            ) else { return nil }
            let rideMinutes = minutes(planLeg, ride.minutes)
            legs.append(CandidateLeg(
                service: ride.service,
                line: planLeg.boardingLine.trainLine,
                fromStation: planLeg.fromStation,
                toStation: planLeg.toStation,
                departureSeconds: cursor,
                arrivalSeconds: cursor + rideMinutes * 60
            ))
            cursor += rideMinutes * 60 + Int(transferMinutes * 60)
            // The transfer station keeps the arriving leg's station ID.
            stations.append(contentsOf: index == 0 ? ride.stations : Array(ride.stations.dropFirst()))
        }

        let compositeId = plan.map(\.boardingLine.id).joined(separator: "+")
        let entries = stations.enumerated().map { i, station in
            TimetableEntry(
                id: "untimed_\(compositeId)_\(i)",
                stationId: station.id,
                arrivalTime: nil,
                departureTime: nil
            )
        }
        guard let destination = stations.last else { return nil }

        let first = legs[0]
        let journeyLine = TrainLine(
            id: compositeId,
            name: plan.map(\.boardingLine.trainLine.name).joined(separator: "〜"),
            nameEn: plan.map(\.boardingLine.trainLine.nameEn).joined(separator: " – "),
            operatorId: first.line.operatorId,
            stations: stations,
            colorHex: first.line.colorHex
        )
        let journeyService = TrainService(
            id: "untimed.composite.\(compositeId)",
            lineId: compositeId,
            trainType: .local,
            direction: .outbound,
            timetable: entries,
            destinationStationId: destination.id
        )
        return TrainCandidate(
            id: "untimed|\(compositeId)|\(first.fromStation.id)|\(lastLeg.toStation.id)",
            legs: legs,
            isThrough: false,
            journeyLine: journeyLine,
            journeyService: journeyService,
            fromStation: first.fromStation,
            toStation: lastLeg.toStation,
            hasSchedule: false
        )
    }

    // MARK: - Routed Itineraries

    /// A router itinerary as a candidate, with each leg's real service behind it.
    nonisolated private func candidate(for itinerary: TransitRouter.Itinerary, day: ServiceDay) -> TrainCandidate? {
        var legs: [CandidateLeg] = []
        var through: StaticTrainData.ResolvedJourneyLine?
        for routed in itinerary.legs {
            guard let first = routed.rides.first,
                  let boardingLine = StaticTrainData.line(withId: first.lineId),
                  let fromStation = boardingLine.stations.first(where: { $0.id == routed.fromStationId })
            else { return nil }

            var runs: [TrainService] = []
            for ride in routed.rides {
                // The router's services come from the searched day's network.
                guard let line = StaticTrainData.line(withId: ride.lineId, on: day.midday),
                      let run = services(on: line, day: day).first(where: { $0.id == ride.serviceId })
                else { return nil }
                runs.append(run)
            }

            let service: TrainService
            let toStation: Station
            if routed.rides.allSatisfy({ $0.lineId == first.lineId }) {
                guard let station = boardingLine.stations.first(where: { $0.id == routed.toStationId })
                else { return nil }
                toStation = station
                service = runs.count == 1
                    ? runs[0]
                    : Self.joinedService(runs, lineId: boardingLine.id, direction: runs[0].direction)
            } else {
                // 直通: the journey runs on the composite line the rides make up.
                guard let resolved = StaticTrainData.resolveJourneyLine(
                          lineId: first.lineId, fromStationId: routed.fromStationId, toStationId: routed.toStationId),
                      resolved.isThrough,
                      let station = resolved.staticLine.stations.first(where: { $0.id == routed.toStationId })
                else { return nil }
                toStation = station
                service = Self.joinedService(runs, lineId: resolved.staticLine.id, direction: .outbound)
                if itinerary.legs.count == 1 { through = resolved }
            }

            legs.append(CandidateLeg(
                service: service,
                line: boardingLine.trainLine,
                fromStation: fromStation,
                toStation: toStation,
                departureSeconds: routed.departure,
                arrivalSeconds: routed.arrival
            ))
        }

        guard let only = legs.first, legs.count == 1 else { return compositeCandidate(legs: legs) }
        let journeyLine = through?.staticLine.trainLine ?? only.line
        return TrainCandidate(
            id: "\(only.service.id)|\(journeyLine.id)|\(only.fromStation.id)|\(only.toStation.id)",
            legs: legs,
            isThrough: through != nil,
            journeyLine: journeyLine,
            journeyService: only.service,
            fromStation: only.fromStation,
            toStation: only.toStation
        )
    }

    /// One train across consecutive runs: a loop's next circuit, or the
    /// partner line's run it carries on as. The joining stop keeps the
    /// first run's station ID, as composite lines do.
    nonisolated private static func joinedService(_ services: [TrainService], lineId: String,
                                      direction: TrainService.Direction) -> TrainService {
        var entries: [TimetableEntry] = []
        for service in services {
            var timetable = service.timetable[...]
            if let last = entries.last, let joining = timetable.first {
                entries[entries.count - 1] = TimetableEntry(
                    id: last.id,
                    stationId: last.stationId,
                    arrivalTime: last.arrivalTime ?? last.departureTime,
                    departureTime: joining.departureTime ?? joining.arrivalTime
                )
                timetable = timetable.dropFirst()
            }
            entries.append(contentsOf: timetable)
        }
        let first = services[0]
        let last = services[services.count - 1]
        return TrainService(
            id: services.map(\.id).joined(separator: "+"),
            lineId: lineId,
            trainType: first.trainType,
            direction: direction,
            timetable: entries,
            destinationStationId: entries.last?.stationId ?? last.destinationStationId,
            originatesAtStart: first.originatesAtStart,
            throughDestination: last.throughDestination
        )
    }

    nonisolated private func services(on staticLine: StaticTrainLine, day: ServiceDay) -> [TrainService] {
        timetableCache.services(on: staticLine, day: day)
    }

    /// Concrete services on a line between two of its stations.
    nonisolated private func rides(
        on staticLine: StaticTrainLine,
        fromId: String,
        toId: String,
        anchor: RideAnchor,
        notDepartingBefore floorSec: Int? = nil,
        day: ServiceDay,
        limit: Int
    ) -> [(service: TrainService, departure: Int, arrival: Int)] {
        var result: [(TrainService, Int, Int)] = []
        for service in services(on: staticLine, day: day) {
            let stationIds = service.timetable.map(\.stationId)
            guard let fromIdx = stationIds.firstIndex(of: fromId),
                  let toIdx = stationIds.firstIndex(of: toId),
                  fromIdx < toIdx,
                  let depSec = service.timetable[fromIdx].departureSeconds()
                      ?? service.timetable[fromIdx].arrivalSeconds(),
                  let arrSec = service.timetable[toIdx].arrivalSeconds()
                      ?? service.timetable[toIdx].departureSeconds()
            else { continue }
            switch anchor {
            case .departAtOrAfter(let targetSec):
                guard depSec >= targetSec else { continue }
            case .arriveAtOrBefore(let targetSec):
                guard arrSec <= targetSec else { continue }
            }
            if let floorSec, depSec < floorSec { continue }
            result.append((service, depSec, arrSec))
        }
        // Nearest to the anchor first, so the limit keeps the relevant rides.
        return anchor.isArrival
            ? Array(result.sorted { $0.2 > $1.2 }.prefix(limit))
            : Array(result.sorted { $0.1 < $1.1 }.prefix(limit))
    }

    /// A loop leg's stations in the direction its train actually runs.
    nonisolated private static func loopSlice(on line: StaticTrainLine, leg: CandidateLeg) -> [Station]? {
        let stations = line.stations
        let count = stations.count
        let timetable = leg.service.timetable
        guard line.isLoop,
              let fromIdx = stations.firstIndex(where: { $0.id == leg.fromStation.id }),
              let toIdx = stations.firstIndex(where: { $0.id == leg.toStation.id }),
              fromIdx != toIdx,
              let entry = timetable.firstIndex(where: { $0.stationId == leg.fromStation.id }),
              entry + 1 < timetable.count,
              let nextIdx = stations.firstIndex(where: { $0.id == timetable[entry + 1].stationId })
        else { return nil }
        let step = (nextIdx - fromIdx + count) % count <= count / 2 ? 1 : -1
        var path = [stations[fromIdx]]
        var idx = fromIdx
        while idx != toIdx {
            idx = ((idx + step) % count + count) % count
            path.append(stations[idx])
        }
        return path
    }

    nonisolated private func compositeCandidate(legs: [CandidateLeg]) -> TrainCandidate? {
        guard let first = legs.first, let last = legs.last else { return nil }

        var stations: [Station] = []
        var entries: [TimetableEntry] = []
        let compositeId = legs.map(\.line.id).joined(separator: "+")

        for (legIndex, leg) in legs.enumerated() {
            // estimatedRide takes a loop's short way round; index order alone
            // would send a 有楽町→東京 leg the wrong way about the 山手線.
            // A train staying aboard past a loop's seam may take the long way.
            let staticLine = StaticTrainData.line(withId: leg.line.id)
            let slice: [Station]
            if let staticLine, let path = Self.loopSlice(on: staticLine, leg: leg) {
                slice = path
            } else if let staticLine,
               let ride = StaticTrainData.estimatedRide(
                   on: staticLine, fromStationId: leg.fromStation.id, toStationId: leg.toStation.id
               ) {
                slice = ride.stations
            } else if let fromIdx = leg.line.stations.firstIndex(where: { $0.id == leg.fromStation.id }),
                      let toIdx = leg.line.stations.firstIndex(where: { $0.id == leg.toStation.id }) {
                slice = fromIdx <= toIdx
                    ? Array(leg.line.stations[fromIdx...toIdx])
                    : Array(leg.line.stations[toIdx...fromIdx].reversed())
            } else if let composite = StaticTrainData.resolveJourneyLine(
                          lineId: leg.line.id, fromStationId: leg.fromStation.id, toStationId: leg.toStation.id
                      )?.staticLine,
                      let fromIdx = composite.stations.firstIndex(where: { $0.id == leg.fromStation.id }),
                      let toIdx = composite.stations.firstIndex(where: { $0.id == leg.toStation.id }),
                      fromIdx < toIdx {
                // A 直通 leg boards one line and leaves another.
                slice = Array(composite.stations[fromIdx...toIdx])
            } else {
                return nil
            }

            let entryByStationId = Dictionary(
                leg.service.timetable.map { ($0.stationId, $0) },
                uniquingKeysWith: { first, _ in first }
            )

            for (i, station) in slice.enumerated() {
                let isTransferIn = legIndex > 0 && i == 0
                if isTransferIn {
                    guard let prev = entries.popLast() else { return nil }
                    // Falls back to the merged entry a replan's head legs carry:
                    // their shared timetable keys the boundary by the arriving ID.
                    let depTime = entryByStationId[station.id]?.departureTime
                        ?? entryByStationId[station.id]?.arrivalTime
                        ?? prev.departureTime
                    entries.append(TimetableEntry(
                        id: prev.id,
                        stationId: prev.stationId,
                        arrivalTime: prev.arrivalTime ?? prev.departureTime,
                        departureTime: depTime
                    ))
                    continue
                }
                stations.append(station)
                // An express contributes no entry at the stops it skips.
                guard let entry = entryByStationId[station.id] else { continue }
                entries.append(TimetableEntry(
                    id: "composite_\(compositeId)_\(entries.count)",
                    stationId: station.id,
                    arrivalTime: entry.arrivalTime,
                    departureTime: entry.departureTime
                ))
            }
        }

        guard stations.count >= 2, let destination = stations.last else { return nil }

        let nameJa = legs.map(\.line.name).joined(separator: "〜")
        let nameEn = legs.map(\.line.nameEn).joined(separator: " – ")
        let journeyLine = TrainLine(
            id: compositeId,
            name: nameJa,
            nameEn: nameEn,
            operatorId: first.line.operatorId,
            stations: stations,
            colorHex: first.line.colorHex
        )
        let journeyService = TrainService(
            id: "composite.\(compositeId).\(first.departureTime)",
            lineId: compositeId,
            trainType: first.service.trainType,
            direction: .outbound,
            timetable: entries,
            destinationStationId: destination.id
        )

        return TrainCandidate(
            id: journeyService.id + "|" + legs.map { $0.service.id }.joined(separator: "|"),
            legs: legs,
            isThrough: false,
            journeyLine: journeyLine,
            journeyService: journeyService,
            fromStation: first.fromStation,
            toStation: last.toStation
        )
    }

    /// Starts a journey on a specific itinerary chosen from the departure search.
    func startJourney(candidate: TrainCandidate) {
        if focusedSession?.isStarted == true {
            pendingStart = { [weak self] in self?.begin(JourneySession(candidate: candidate)) }
            showOverwriteConfirmation = true
            return
        }
        begin(JourneySession(candidate: candidate))
    }

    // MARK: - Mid-Journey Replanning

    /// A stop the replan can start from, with its delay-adjusted time.
    struct ReplanAnchor: Identifiable, Equatable {
        let stationIndex: Int
        let station: Station
        let time: Date
        /// Already behind the train; the rider is doubling back or off-schedule.
        var isPast: Bool = false

        var id: Int { stationIndex }
    }

    /// Less slack than a planned transfer — no concourse walk.
    static let sameStationBufferMinutes: Double = 1

    /// Alternative itineraries from `anchor` onward, soonest first.
    func replanCandidates(
        from anchor: ReplanAnchor,
        to destination: Station,
        transferMinutes: Double = StaticTrainData.transferBufferMinutes,
        walkPace: Double = 1,
        priority: RoutePriority = .balanced,
        avoidingLineIds: Set<String> = [],
        limit: Int = 8
    ) async -> [TrainCandidate] {
        guard !StaticTrainData.stationLinks().isSameStation(anchor.station.id, destination.id) else { return [] }
        // Past stops have a departure time behind us; search from now.
        let from = max(anchor.time, RailClock.now)
        return await searchTrainCandidates(
            stations: [anchor.station, destination],
            anchor: .departure(from.addingTimeInterval(Self.sameStationBufferMinutes * 60)),
            transferMinutes: transferMinutes,
            walkPace: walkPace,
            priority: priority,
            avoidingLineIds: avoidingLineIds,
            limit: limit
        )
    }

    /// Swaps the rest of the session's itinerary for `onward`, boarded at `anchor`.
    func replan(_ session: JourneySession, from anchor: ReplanAnchor, to onward: TrainCandidate) {
        session.install(candidate: stitched(session, from: anchor, to: onward) ?? onward)
    }

    /// `onward` with the ride in progress prepended; nil if they can't join.
    func stitched(_ session: JourneySession, from anchor: ReplanAnchor, to onward: TrainCandidate) -> TrainCandidate? {
        guard let head = session.rideInProgressLegs(upTo: anchor),
              var candidate = compositeCandidate(legs: head + onward.legs)
        else { return nil }
        candidate.serviceDay = session.journey.serviceDay
        return candidate
    }

    // MARK: - Custom (DIY) Line Journeys

    func startCustomJourney(line: CustomLine, fromId: String, toId: String) {
        if focusedSession?.isStarted == true {
            pendingStart = { [weak self] in self?.performStartCustomJourney(line: line, fromId: fromId, toId: toId) }
            showOverwriteConfirmation = true
            return
        }
        performStartCustomJourney(line: line, fromId: fromId, toId: toId)
    }

    private func performStartCustomJourney(line: CustomLine, fromId: String, toId: String) {
        var scheduled: TrainService?
        switch CustomJourneyBuilder.scheduledService(line: line, fromId: fromId, toId: toId) {
        case .service(let service): scheduled = service
        case .noMoreTrainsToday:
            startFailure = .noMoreTrainsToday
            return
        case .unscheduled: scheduled = nil
        }
        guard let service = scheduled
            ?? CustomJourneyBuilder.untimedService(line: line, fromId: fromId, toId: toId)
        else {
            startFailure = .noTrain
            return
        }
        let journeyLine = line.trainLine

        let journey = Journey(
            id: UUID(),
            service: service,
            line: journeyLine,
            boardingStationId: fromId,
            alightingStationId: toId,
            startedAt: RailClock.now,
            serviceDay: .today,
            hasSchedule: scheduled != nil
        )

        begin(JourneySession(journey: journey, line: journeyLine))
    }

#if DEBUG
    /// Screenshot harness: starts a journey as if boarded minutes ago.
    func debugStartJourney(lineId: String, fromId: String, toId: String, minutesAgo: Double) async {
        guard let resolved = StaticTrainData.resolveJourneyLine(
            lineId: lineId, fromStationId: fromId, toStationId: toId
        ) else { return }
        let staticLine = resolved.staticLine
        let services = self.services(on: staticLine, day: .today)
        // Keep the ride whose progress lands closest to mid-journey.
        var best: (journey: Journey, state: TrainPositionState, score: Double)?
        for offset in stride(from: minutesAgo, through: 5, by: -2.5) {
            let boarded = RailClock.now.addingTimeInterval(-offset * 60)
            let day = ServiceDay(containing: boarded)
            guard let service = findBestService(services: services, from: fromId, to: toId, at: boarded, on: day)
            else { continue }
            let journey = Journey(
                id: UUID(),
                service: service,
                line: staticLine.trainLine,
                boardingStationId: fromId,
                alightingStationId: toId,
                startedAt: boarded,
                serviceDay: day
            )
            let state = TrainPositionEngine.computePosition(journey: journey, delay: nil)
            let score = abs(state.progress - 0.55)
            if state.status != .arrived, score < (best?.score ?? .infinity) {
                best = (journey, state, score)
            }
        }
        guard let best else { return }
        begin(JourneySession(journey: best.journey, line: staticLine.trainLine, fixedState: best.state))
    }

    /// Staging: the planner's search for `at`, opening the result leaving at `departure` (or the first).
    func debugOpenRide(fromId: String, toId: String, at: Date?, arrive: Bool, departure: String?) async {
        let date = at ?? RailClock.now
        guard let from = StaticTrainData.line(containingStationId: fromId, on: date)?
                .trainLine.stations.first(where: { $0.id == fromId }),
              let to = StaticTrainData.line(containingStationId: toId, on: date)?
                .trainLine.stations.first(where: { $0.id == toId })
        else { return }
        let candidates = await searchTrainCandidates(
            stations: [from, to],
            anchor: arrive ? .arrival(date) : .departure(date),
            rollingOverToNextDay: !arrive
        )
        guard let candidate = departure.flatMap({ time in candidates.first { $0.departureTime == time } })
                ?? candidates.first
        else {
            startFailure = .noTrain
            return
        }
        NSLog("[OverheadSearch] staged ride %@ on service day %d", candidate.departureTime, candidate.serviceDay.key)
        startJourney(candidate: candidate)
    }

#endif

    // MARK: - Overwrite Confirmation

    /// Proceeds with a journey that was held back because another was active.
    func confirmOverwrite() {
        let start = pendingStart
        pendingStart = nil
        start?()
    }

    /// Discards the held-back journey, keeping the one in progress.
    func cancelOverwrite() {
        pendingStart = nil
    }

    // MARK: - Journey Notifications

    /// Re-applies the alert settings to every journey in progress.
    func rescheduleNotifications() {
        sessions.forEach { $0.rescheduleNotifications() }
    }

    // MARK: - LCD Colour

    /// LCD-only line colour; a through-service takes its first component's.
    static func lcdColor(_ line: TrainLine) -> Color {
        let baseId = line.id.split(separator: "+").first.map(String.init) ?? line.id
        guard let hex = LineColors.lcdOverrides[baseId] else { return line.color }
        return Color(hex: hex)
    }

    // MARK: - Force Refresh (from Live Activity button)

    func forceRefresh() {
        sessions.forEach { $0.forceRefresh() }
    }

    // MARK: - Station Timetable

    func stationTimetables(stationId: String) async -> [StationTimetableData] {
        await Task.detached(priority: .userInitiated) {
            #if DEBUG
            NSLog("[OverheadTimetable] station timetables for %@%@", stationId, Thread.isMainThread ? " on main" : " off main")
            #endif
            guard let staticLine = StaticTrainData.line(containingStationId: stationId) else { return [] }
            return StaticTimetableGenerator.stationTimetables(
                forLineId: staticLine.id,
                stationId: stationId,
                calendar: .current()
            )
        }.value
    }

    // MARK: - Rail Directions

    func loadRailDirections() {
        guard railDirections.isEmpty else { return }
        railDirections = StaticTrainData.railDirections
    }

    // MARK: - Delay Check Sources

    func delayCheckInfo(for lineId: String) -> DelayCheckInfo? {
        if let info = StaticTrainData.delayCheckInfo(forLineId: lineId) {
            return info
        }
        guard let originId = lineId.split(separator: "+").first else { return nil }
        return StaticTrainData.delayCheckInfo(forLineId: String(originId))
    }

    func directionName(for directionId: String) -> String {
        guard let names = railDirections[directionId] else {
            return directionId
        }
        let lang = Locale.current.language.languageCode?.identifier ?? "ja"
        switch lang {
        case "en": return names.en.isEmpty ? names.ja : names.en
        default: return names.ja
        }
    }

    // MARK: - Train Matching

    nonisolated private static func services(_ services: [TrainService], from: String, to: String) -> [TrainService] {
        services.filter { svc in
            let stationIds = svc.timetable.map(\.stationId)
            guard let fromIdx = stationIds.firstIndex(of: from),
                  let toIdx = stationIds.firstIndex(of: to) else { return false }
            return fromIdx < toIdx
        }
    }

    /// The next train from `from` to `to` on `day`; nil once the day's last one has gone.
    private func findBestService(
        services: [TrainService],
        from: String, to: String,
        at date: Date,
        on day: ServiceDay
    ) -> TrainService? {
        let nowSec = Self.minuteSeconds(day.railSeconds(at: date))

        return Self.services(services, from: from, to: to).compactMap { svc -> (TrainService, Int)? in
            guard let entry = svc.timetable.first(where: { $0.stationId == from }),
                  let dep = entry.departureSeconds() else { return nil }
            return (svc, dep)
        }
        .filter { $0.1 >= nowSec }
        .min { $0.1 < $1.1 }?.0
    }

    // MARK: - Preview Data

    private func loadPreviewData() {
        let stations = [
            Station(id: "s1", name: "新宿", nameEn: "Shinjuku", stationCode: "JC05",
                    latitude: 35.6896, longitude: 139.7006),
            Station(id: "s2", name: "中野", nameEn: "Nakano", stationCode: "JC06",
                    latitude: 35.7056, longitude: 139.6659),
            Station(id: "s3", name: "高円寺", nameEn: "Koenji", stationCode: "JC07",
                    latitude: 35.7053, longitude: 139.6496),
            Station(id: "s4", name: "阿佐ヶ谷", nameEn: "Asagaya", stationCode: "JC08",
                    latitude: 35.7043, longitude: 139.6358),
            Station(id: "s5", name: "荻窪", nameEn: "Ogikubo", stationCode: "JC09",
                    latitude: 35.7041, longitude: 139.6200),
            Station(id: "s6", name: "西荻窪", nameEn: "Nishi-Ogikubo", stationCode: "JC10",
                    latitude: 35.7032, longitude: 139.5993),
            Station(id: "s7", name: "吉祥寺", nameEn: "Kichijoji", stationCode: "JC11",
                    latitude: 35.7030, longitude: 139.5796),
            Station(id: "s8", name: "三鷹", nameEn: "Mitaka", stationCode: "JC12",
                    latitude: 35.7027, longitude: 139.5607),
        ]

        let line = TrainLine(
            id: "Railway:JR-East.ChuoRapid",
            name: "中央線快速", nameEn: "Chuo Rapid Line",
            operatorId: "Operator:JR-East",
            stations: stations,
            colorHex: LineColors.chuoRapid
        )

        let timetable = [
            TimetableEntry(id: "t1", stationId: "s1", arrivalTime: nil, departureTime: "08:00"),
            TimetableEntry(id: "t2", stationId: "s2", arrivalTime: "08:04", departureTime: "08:05"),
            TimetableEntry(id: "t3", stationId: "s3", arrivalTime: "08:07", departureTime: "08:08"),
            TimetableEntry(id: "t4", stationId: "s4", arrivalTime: "08:10", departureTime: "08:11"),
            TimetableEntry(id: "t5", stationId: "s5", arrivalTime: "08:13", departureTime: "08:14"),
            TimetableEntry(id: "t6", stationId: "s6", arrivalTime: "08:16", departureTime: "08:17"),
            TimetableEntry(id: "t7", stationId: "s7", arrivalTime: "08:19", departureTime: "08:20"),
            TimetableEntry(id: "t8", stationId: "s8", arrivalTime: "08:23", departureTime: nil),
        ]

        let service = TrainService(
            id: "preview_001", lineId: line.id,
            trainType: .rapid, direction: .outbound,
            timetable: timetable, destinationStationId: "s8"
        )

        let journey = Journey(
            id: UUID(), service: service, line: line,
            boardingStationId: "s1", alightingStationId: "s8", startedAt: Date(),
            serviceDay: .today
        )
        let state = TrainPositionState(
            progress: 0.35, segmentFrom: 2, segmentTo: 3,
            segmentProgress: 0.6, currentStationIndex: nil,
            nextStationName: "阿佐ヶ谷", nextStationNameEn: "Asagaya",
            delayMinutes: 3, estimatedArrival: Date().addingTimeInterval(1200),
            status: .delayed,
            trackingModeRaw: "Timetable"
        )
        sessions = [JourneySession(
            journey: journey, line: line, fixedState: state,
            delay: DelayInfo(lineId: line.id, delayMinutes: 3, cause: "混雑のため", updatedAt: Date())
        )]
    }
}

/// Generated services keyed by line, calendar, service day and data generation; searches read it off the main actor.
nonisolated private final class TimetableCache: @unchecked Sendable {
    private struct Key: Hashable {
        let lineId: String
        let calendar: ScheduleCalendar
        let dayKey: Int
        let generation: Int
    }

    private static let limit = 16
    private let lock = NSLock()
    private var entries: [Key: [TrainService]] = [:]
    private var order: [Key] = []

    func services(on staticLine: StaticTrainLine, day: ServiceDay) -> [TrainService] {
        let key = Key(lineId: staticLine.id, calendar: day.scheduleCalendar,
                      dayKey: day.key, generation: StaticTrainData.generation)
        lock.lock()
        if let cached = entries[key] {
            if order.last != key {
                order.removeAll { $0 == key }
                order.append(key)
            }
            lock.unlock()
            return cached
        }
        lock.unlock()

        // Built outside the lock so a reader never waits behind another line's build.
        let built = StaticTimetableGenerator.services(for: staticLine, calendar: key.calendar)
        #if DEBUG
        NSLog("[OverheadTimetable] built %@ %@ day %d gen %d (%d services)%@",
              key.lineId, key.calendar.rawValue, key.dayKey, key.generation, built.count,
              Thread.isMainThread ? " on main" : "")
        #endif

        lock.lock()
        defer { lock.unlock() }
        if let raced = entries[key] { return raced }
        if order.contains(where: { $0.generation != key.generation }) {
            entries.removeAll()
            order.removeAll()
        }
        entries[key] = built
        order.append(key)
        while order.count > Self.limit {
            entries[order.removeFirst()] = nil
        }
        return built
    }

    func clear() {
        lock.lock()
        entries.removeAll()
        order.removeAll()
        lock.unlock()
    }
}
