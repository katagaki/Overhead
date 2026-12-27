import Foundation
import SwiftUI
import Combine
import Backbone

// MARK: - Journey Session

/// One journey, with its own tracking, Live Activity and alerts, so several
/// can run side by side. It opens as a preview; nothing runs until `start()`.
@MainActor
final class JourneySession: ObservableObject, Identifiable {

    let id = UUID()

    @Published private(set) var journey: Journey
    @Published private(set) var line: TrainLine
    @Published private(set) var positionState: TrainPositionState?
    /// A rider changes cars independently on each train. Keep this local to
    /// the session, including when multiple journeys are open side by side.
    @Published private var lcdCars: [Int: Int] = [:]

    private var lcdLeg: Int {
        positionState.map { journey.displayLegIndex(at: $0) } ?? 0
    }

    var lcdCarNumber: Int? {
        get { lcdCars[lcdLeg] }
        set {
            lcdCars[lcdLeg] = newValue
            LCDPiPManager.shared.refreshArmedFrameIfNeeded()
        }
    }

    @Published var operatorReports: [MetroServiceReport] = []
    @Published var rinkaiReports: [MetroServiceReport] = []
    @Published var metroReports: [MetroServiceReport] = []
    @Published private(set) var currentDelay: DelayInfo?
    @Published private(set) var trackingMode: TrackingMode = .timetable
    /// Tracking, Live Activity and PiP wind down once the destination is reached.
    @Published private(set) var hasArrived = false
    /// A previewed journey only follows the timetable on screen.
    @Published private(set) var isStarted = false
    @Published private(set) var locationAccess: LocationAccess = .undetermined
    /// Leads the way when the trip starts or ends somewhere other than a station.
    @Published private(set) var walkGuide: WalkGuide?
    @Published private(set) var walkPhase: WalkGuide.Phase = .idle

    var isUnderWay: Bool { isStarted && !hasArrived }

    /// Walking directions take the LCD's place while the rider is on foot.
    var isWalking: Bool { walkPhase == .toStation || walkPhase == .fromStation }

    private let liveActivity = LiveActivityManager()
    private lazy var locationTracker = LocationTracker(liveActivity: liveActivity)
    private var cancellables = Set<AnyCancellable>()
    private var walkObservation: AnyCancellable?
    private var pendingActivityStart: (() -> Void)?
    private var isTracking = false
    private var previewTimer: Timer?

    /// Transfer station ID → the line boarded there; kept so alerts can be rescheduled.
    private(set) var transferLines: [String: TrainLine] = [:]

    /// Live Activity leg markers, kept so a mid-journey change can reuse them.
    private(set) var legLines: [TrainJourneyAttributes.LegLine] = []

    /// LCD colour per leg, `lcdOverrides` already applied.
    private(set) var legColors: [LegColor] = []

    struct LegColor {
        let stationIndex: Int
        let color: Color
    }

    typealias UpcomingTransfer = (station: Station, time: Date, line: TrainLine?)
    typealias ReplanAnchor = JourneyViewModel.ReplanAnchor

    init(
        journey: Journey,
        line: TrainLine,
        legLines: [TrainJourneyAttributes.LegLine] = [],
        legColors: [LegColor] = [],
        transferLines: [String: TrainLine] = [:],
        walkGuide: WalkGuide? = nil
    ) {
        self.journey = journey
        self.line = line
        self.walkGuide = walkGuide
        bindLocationTracker()
        bindWalkGuide()
        install(journey: journey, line: line, legLines: legLines,
                legColors: legColors, transferLines: transferLines)
    }

    convenience init(candidate: TrainCandidate) {
        let parts = Self.parts(of: candidate)
        self.init(journey: parts.journey, line: candidate.journeyLine, legLines: parts.legLines,
                  legColors: parts.legColors, transferLines: parts.transferLines,
                  walkGuide: WalkGuide(toStation: candidate.walkToStation, fromStation: candidate.walkFromStation))
    }

    /// Screenshot harness and previews: a fixed state, nothing tracked.
    init(journey: Journey, line: TrainLine, fixedState: TrainPositionState, delay: DelayInfo? = nil) {
        self.journey = journey
        self.line = line
        positionState = fixedState
        currentDelay = delay
        isStarted = true
    }

    private func bindLocationTracker() {
        // Every observer re-renders on a publish; the 10s tick often repeats itself.
        locationTracker.$positionState
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self, let state else { return }
                self.positionState = state
                LCDPiPManager.shared.refreshArmedFrameIfNeeded()
                // Manual stepping can overshoot and step back, so it never auto-finishes.
                if state.status == .arrived, state.trackingModeRaw != TrackingMode.manual.rawValue {
                    self.finishOnArrival()
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, !self.isStarted else { return }
                self.stopPreview()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, !self.isStarted else { return }
                self.startPreview()
            }
            .store(in: &cancellables)

        locationTracker.$locationAccess
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] access in self?.locationAccess = access }
            .store(in: &cancellables)

        locationTracker.$trackingMode
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] mode in self?.trackingMode = mode }
            .store(in: &cancellables)

        // Granting location mid-prompt releases a held-back Live Activity
        locationTracker.$isLocationAuthorized
            .receive(on: DispatchQueue.main)
            .sink { [weak self] authorized in
                guard let self, authorized else { return }
                self.pendingActivityStart?()
                self.pendingActivityStart = nil
            }
            .store(in: &cancellables)
    }

    private func bindWalkGuide() {
        guard let walkGuide else { return }
        walkGuide.onFinish = { [weak self] in self?.finishOnFoot() }
        walkObservation = walkGuide.$phase
            .removeDuplicates()
            .sink { [weak self] phase in
                guard let self else { return }
                self.walkPhase = phase
                self.locationTracker.holdsAtOrigin = phase == .toStation
                // The published phase is only readable once this returns.
                Task { @MainActor in LCDPiPManager.shared.refreshArmedFrameIfNeeded() }
            }
    }

    /// A changed journey keeps the walks whose stations it still uses.
    private func updateWalks() {
        guard let walkGuide else { return }
        let links = StaticTrainData.stationLinks()
        func keeps(_ walk: JourneyWalk?, at station: Station?) -> Bool {
            guard let walk, let station else { return false }
            return links.isSameStation(walk.station.id, station.id) || StationLinks.isSamePlace(walk.station, station)
        }
        let stations = journey.journeyStations
        walkGuide.retain(toStation: keeps(walkGuide.toStation, at: stations.first),
                         fromStation: keeps(walkGuide.fromStation, at: stations.last))
        walkGuide.departure = journey.hasSchedule ? journey.scheduledTimes.departure : nil
        guard walkGuide.isEmpty else { return }
        walkGuide.stop()
        walkObservation = nil
        self.walkGuide = nil
        walkPhase = .idle
    }

    // MARK: - Install

    /// Replaces the journey; the Live Activity restarts rather than updates.
    func install(
        journey: Journey,
        line: TrainLine,
        legLines: [TrainJourneyAttributes.LegLine],
        legColors: [LegColor],
        transferLines: [String: TrainLine]
    ) {
        liveActivity.endActivity()
        pendingActivityStart = nil
        hasArrived = false
        lcdCars.removeAll()

        self.journey = journey
        self.line = line
        self.transferLines = transferLines
        self.legLines = legLines
        self.legColors = legColors
        updateWalks()

        if isStarted {
            beginTracking()
        } else {
            startPreview()
        }
    }

    func install(candidate: TrainCandidate) {
        let parts = Self.parts(of: candidate)
        install(journey: parts.journey, line: candidate.journeyLine, legLines: parts.legLines,
                legColors: parts.legColors, transferLines: parts.transferLines)
    }

    private static func parts(of candidate: TrainCandidate) -> (
        journey: Journey,
        legLines: [TrainJourneyAttributes.LegLine],
        legColors: [LegColor],
        transferLines: [String: TrainLine]
    ) {
        let keepTrains = candidate.hasSchedule && candidate.legs.count > 1
        var routes: [Int: TrainLine] = [:]
        if keepTrains {
            for (index, leg) in candidate.legs.enumerated() {
                routes[index] = leg.throughLine
            }
        }
        var journey = Journey(
            id: UUID(),
            service: candidate.journeyService,
            line: candidate.journeyLine,
            boardingStationId: candidate.fromStation.id,
            alightingStationId: candidate.toStation.id,
            startedAt: RailClock.now,
            serviceDay: candidate.serviceDay,
            transferStationIds: candidate.transferStationIds,
            transferDepartures: candidate.legs.dropFirst().map {
                $0.originalDeparture ?? Journey.TransferDeparture(station: $0.fromStation, lineId: $0.line.id, trainType: $0.service.trainType)
            },
            legServices: keepTrains
                ? candidate.legs.map { $0.originalService ?? $0.service } : nil,
            throughRoutes: routes.isEmpty ? nil : routes,
            hasSchedule: candidate.hasSchedule
        )

        let journeyStations = journey.journeyStations
        var legLines: [TrainJourneyAttributes.LegLine] = []
        var legColors: [LegColor] = []
        var transferLines: [String: TrainLine] = [:]
        var serviceLineIds: [String: String] = [:]
        for (index, leg) in candidate.legs.enumerated() {
            let stationIndex = index == 0
                ? 0
                : journeyStations.firstIndex { $0.id == candidate.legs[index - 1].toStation.id }
            guard let stationIndex else { continue }
            // Keyed by the previous leg's arrival station ID, per operator.
            if index > 0 { transferLines[candidate.legs[index - 1].toStation.id] = leg.line }
            let serviceLine = JourneyViewModel.serviceLine(leg)
            legLines.append(.init(
                stationIndex: stationIndex,
                lineSymbol: leg.line.lineSymbol,
                lineColorHex: serviceLine.colorHex,
                lineName: leg.line.localizedName,
                lineNameEn: leg.line.nameEn,
                trainType: leg.service.trainType.localizedDisplayName
            ))
            legColors.append(LegColor(stationIndex: stationIndex, color: JourneyViewModel.lcdColor(serviceLine)))
            if let id = leg.service.serviceLineId {
                // The transfer stop keeps the arriving leg's ID, so it belongs to that leg.
                let end = journeyStations.firstIndex { $0.id == leg.toStation.id } ?? journeyStations.count - 1
                let start = index == 0 ? 0 : stationIndex + 1
                if start <= end {
                    for station in journeyStations[start...end] { serviceLineIds[station.id] = id }
                }
            }
        }
        if !serviceLineIds.isEmpty { journey.serviceLineIds = serviceLineIds }
        return (journey, legLines, legColors, transferLines)
    }

    func requestFullAccuracy() {
        locationTracker.requestFullAccuracy()
    }

    // MARK: - Start

    /// Begins tracking, the Live Activity and alerts for a previewed journey.
    func start() {
        guard !isStarted else { return }
        isStarted = true
        beginTracking()
    }

    private func beginTracking() {
        stopPreview()
        isTracking = true
        walkGuide?.start()
        locationTracker.startTracking(journey: journey, delay: nil)
        positionState = journey.hasSchedule
            ? TrainPositionEngine.computePosition(journey: journey, delay: nil)
            : locationTracker.positionState

        if let state = positionState {
            startLiveActivity(state: state)
        }
        scheduleNotifications()
    }

    /// The timetable alone moves the preview, paused while backgrounded.
    private func startPreview() {
        refreshPreview()
        guard previewTimer == nil, journey.hasSchedule,
              UIApplication.shared.applicationState != .background
        else { return }
        // Scheduled on the main run loop, so the tick is already on the main actor.
        previewTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPreview() }
        }
        previewTimer?.tolerance = 3
    }

    private func refreshPreview() {
        let state = TrainPositionEngine.computePosition(journey: journey, delay: nil)
        if state != positionState { positionState = state }
    }

    private func stopPreview() {
        previewTimer?.invalidate()
        previewTimer = nil
    }

    private func startLiveActivity(state: TrainPositionState) {
        let journey = journey
        let lineColorHex = line.colorHex
        let legLines = legLines
        guard locationTracker.isLocationAuthorized else {
            pendingActivityStart = { [weak self] in
                guard let self, self.journey.id == journey.id else { return }
                self.liveActivity.startActivity(
                    journey: journey,
                    positionState: self.positionState ?? state,
                    lineColorHex: lineColorHex,
                    legLines: legLines
                )
            }
            return
        }
        liveActivity.startActivity(
            journey: journey,
            positionState: state,
            lineColorHex: lineColorHex,
            legLines: legLines
        )
    }

    // MARK: - Stop

    func stop() {
        stopPreview()
        if isTracking { locationTracker.stopTracking() }
        isTracking = false
        walkGuide?.stop()
        liveActivity.endActivity()
        JourneyNotificationManager.shared.cancel(id: id)
        pendingActivityStart = nil
    }

    /// Back to a preview, so the journey can be started again.
    func end() {
        guard isStarted else { return }
        stop()
        isStarted = false
        hasArrived = false
        startPreview()
    }

    private func finishOnArrival() {
        guard isTracking else { return }
        if walkGuide?.alight() == true {
            leaveTrain()
            return
        }
        finish(at: journey.journeyStations.last?.localizedName)
    }

    private func finishOnFoot() {
        guard isUnderWay else { return }
        finish(at: walkGuide?.fromStation?.place.name ?? journey.journeyStations.last?.localizedName)
    }

    /// The train part is over, but the journey goes on on foot.
    private func leaveTrain() {
        locationTracker.stopTracking()
        isTracking = false
        liveActivity.endActivity()
        pendingActivityStart = nil
    }

    private func finish(at destination: String?) {
        // Location was keeping a backgrounded app alive; hold on until the
        // Live Activity has ended and the alert has been posted.
        let app = UIApplication.shared
        var backgroundTask = UIBackgroundTaskIdentifier.invalid
        backgroundTask = app.beginBackgroundTask { app.endBackgroundTask(backgroundTask) }

        locationTracker.stopTracking()
        isTracking = false
        walkGuide?.stop()
        let ending = liveActivity.endActivity()
        pendingActivityStart = nil
        hasArrived = true
        Task {
            await ending?.value
            if let destination {
                await JourneyNotificationManager.shared.notifyArrival(id: id, destination: destination)
            }
            app.endBackgroundTask(backgroundTask)
        }
    }

    // MARK: - Controls

    func showTrain() {
        walkGuide?.showTrain()
    }

    func showWalk(_ kind: JourneyWalk.Kind) {
        switch kind {
        case .toStation:
            walkGuide?.showWalkToStation()
        case .fromStation:
            guard isTracking, walkGuide?.alight(confirmed: true) == true else { return }
            leaveTrain()
        }
    }

    func stepManualStation(_ delta: Int) {
        walkGuide?.showTrain()
        locationTracker.stepManualStation(delta)
    }

    /// Re-applies the alert settings to this journey.
    func rescheduleNotifications() {
        guard isStarted else { return }
        scheduleNotifications()
    }

    private func scheduleNotifications() {
        JourneyNotificationManager.shared.schedule(
            id: id, journey: journey, transferLines: transferLines,
            walkToStation: TimeInterval(walkGuide.flatMap { guide in guide.toStation.map(guide.plannedSeconds) } ?? 0)
        )
    }

    // MARK: - Transfers

    /// Every 乗り換え still ahead of the train, in order, delay-adjusted.
    var upcomingTransfers: [UpcomingTransfer] {
        guard journey.hasSchedule,
              let state = positionState, state.status != .arrived,
              !journey.transferStationIds.isEmpty
        else { return [] }

        let stations = journey.journeyStations
        let times = journey.scheduledStationTimes
        guard stations.count == times.count else { return [] }

        let current = min(state.currentStationIndex ?? state.segmentTo, max(0, stations.count - 1))
        let transferIds = Set(journey.transferStationIds)
        let delay = TimeInterval(state.delayMinutes * 60)

        return stations.indices[current...]
            .filter { transferIds.contains(stations[$0].id) }
            .map { (stations[$0], times[$0].addingTimeInterval(delay), transferLines[stations[$0].id]) }
    }

    /// The next 乗り換え ahead of the train, with its delay-adjusted time.
    var upcomingTransfer: UpcomingTransfer? { upcomingTransfers.first }

    // MARK: - Mid-Journey Replanning

    /// Stops ahead of the train, destination excluded; past stops of the current
    /// leg included so a rider who overshot can double back.
    var replanAnchors: [ReplanAnchor] {
        guard journey.hasSchedule,
              let state = positionState, state.status != .arrived
        else { return [] }

        let stations = journey.journeyStations
        let times = journey.scheduledStationTimes
        guard stations.count > 1, stations.count == times.count else { return [] }

        let current = min(state.currentStationIndex ?? state.segmentTo, stations.count - 1)
        let delay = TimeInterval(state.delayMinutes * 60)
        let transferIds = Set(journey.transferStationIds)

        // Walk back to the 乗り換え this leg was boarded at, or the boarding stop.
        var legStart = current
        while legStart > 0, !transferIds.contains(stations[legStart].id) {
            legStart -= 1
        }

        var anchors: [ReplanAnchor] = []
        for index in legStart..<(stations.count - 1) {
            anchors.append(ReplanAnchor(
                stationIndex: index,
                station: stations[index],
                time: times[index].addingTimeInterval(delay),
                isPast: index < current
            ))
        }
        return anchors
    }

    /// Stops past `anchor` the train has yet to reach.
    func onwardStops(from anchor: ReplanAnchor) -> [ReplanAnchor] {
        replanAnchors.filter { $0.stationIndex > anchor.stationIndex && !$0.isPast }
    }

    /// Same train, shorter trip — boarding station and start time carry over.
    func changeDestination(to anchor: ReplanAnchor) {
        guard let revised = journey.shortened(to: anchor.stationIndex) else { return }
        let kept = Set(revised.transferStationIds)
        install(
            journey: revised,
            line: journey.line,
            legLines: legLines.filter { $0.stationIndex < anchor.stationIndex },
            legColors: legColors.filter { $0.stationIndex < anchor.stationIndex },
            transferLines: transferLines.filter { kept.contains($0.key) }
        )
    }

    /// Boarding station → `anchor`, split back into one leg per train so an
    /// anchor beyond a 乗り換え keeps it; nil at the boarding station.
    func rideInProgressLegs(upTo anchor: ReplanAnchor) -> [CandidateLeg]? {
        guard anchor.stationIndex > 0 else { return nil }
        let stations = journey.journeyStations
        let timetable = journey.journeyTimetable
        let transferIds = Set(journey.transferStationIds)

        var splits = [0]
        for index in 1..<anchor.stationIndex where transferIds.contains(stations[index].id) {
            splits.append(index)
        }
        splits.append(anchor.stationIndex)

        // A composite journey joins its leg line IDs with "+".
        let lineIds = journey.line.id.components(separatedBy: "+")

        var legs: [CandidateLeg] = []
        for legIndex in 0..<(splits.count - 1) {
            let boundary = stations[splits[legIndex]]
            let toStation = stations[splits[legIndex + 1]]

            var line = journey.line
            if legIndex > 0, let boarded = transferLines[boundary.id] {
                line = boarded
            } else if lineIds.indices.contains(legIndex),
                      let resolved = StaticTrainData.line(withId: lineIds[legIndex])?.trainLine {
                line = resolved
            }
            // The journey keeps the arriving leg's station at a transfer; the
            // boarding side lives on the next line under its own ID.
            let departure = legIndex > 0 ? journey.transferDepartures?.dropFirst(legIndex - 1).first : nil
            let fromStation = departure?.station ?? (legIndex == 0
                ? boundary
                : (line.stations.first(where: { $0.name == boundary.name }) ?? boundary))

            guard let depEntry = timetable.first(where: { $0.stationId == boundary.id }),
                  let arrEntry = timetable.first(where: { $0.stationId == toStation.id }),
                  let dep = depEntry.departureSeconds() ?? depEntry.arrivalSeconds(),
                  let arr = arrEntry.arrivalSeconds() ?? arrEntry.departureSeconds()
            else { return nil }

            // On a single through train the journey itself holds the full
            // route. Keep it when replanning adds the first transfer.
            let singleThrough = journey.legServices == nil && journey.transferStationIds.isEmpty
                && journey.hasSchedule && lineIds.count > 1
            legs.append(CandidateLeg(
                service: journey.service,
                line: line,
                fromStation: fromStation,
                toStation: toStation,
                departureSeconds: dep,
                arrivalSeconds: arr,
                throughLine: singleThrough ? journey.line : journey.throughRoutes?[legIndex],
                originalDeparture: departure,
                originalService: journey.legServices?.dropFirst(legIndex).first
            ))
        }
        return legs.isEmpty ? nil : legs
    }

    // MARK: - LCD Colour

    /// The colour every LCD shows now; a new leg takes over once its train departs.
    var currentLineColor: Color {
        let fallback = JourneyViewModel.lcdColor(line)
        guard !legColors.isEmpty else { return fallback }
        let next = max(positionState?.status == .arrived ? Int.max : positionState?.segmentTo ?? Int.max, 1)
        let leg = legColors.last { $0.stationIndex < next } ?? legColors.first
        return leg?.color ?? fallback
    }

    /// Badge colour for the line ridden into a journey station.
    func badgeLineColor(arrivingAt stationId: String) -> Color {
        // Through-lines and untimed rides carry no legs.
        if let owner = StaticTrainData.line(containingStationId: stationId) {
            return owner.trainLine.color
        }
        let fallback = journey.line.color
        guard !legLines.isEmpty,
              let index = journey.journeyStations.firstIndex(where: { $0.id == stationId }),
              let leg = legLines.last(where: { $0.stationIndex < max(index, 1) })
                ?? legLines.first
        else { return fallback }
        return Color(hex: leg.lineColorHex)
    }
}
