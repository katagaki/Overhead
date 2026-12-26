import Foundation
import CoreLocation
import UIKit
import Combine
import Backbone

// MARK: - Tracking Mode

enum TrackingMode: String, Codable {
    case gps = "GPS"                     // GPS is good — using snapped location
    case timetable = "Timetable"         // GPS unreliable — using schedule + delay
    case blended = "Blended"             // Mixing both signals with confidence weights
    case manual = "Manual"               // No schedule and no usable GPS — user flips stations
}

enum LocationAccess {
    case undetermined
    case denied
    case reduced
    case full
}

// MARK: - Location-Based Train Tracker

final class LocationTracker: NSObject, ObservableObject, CLLocationManagerDelegate {

    // MARK: - Published State

    @Published var currentLocation: CLLocation?
    @Published var positionState: TrainPositionState?
    @Published var trackingMode: TrackingMode = .timetable
    @Published var isTracking = false
    @Published private(set) var locationAccess: LocationAccess = .undetermined
    // Live Activity updates depend on location keeping the app alive in the
    // background, so activity starts are gated on this.
    @Published var isLocationAuthorized = false

    // MARK: - Config

    // User preference: manual, automatic, GPS only, or timetable only.
    // Read live so switching modes mid-journey takes effect on the next tick.
    private var journeyMode: JourneyMode { .current }
    private var gpsStarted = false

    private let locationManager = CLLocationManager()
    private var journey: Journey?
    private var delay: DelayInfo?
    private var stationCoordinates: [(station: Station, coordinate: CLLocationCoordinate2D)] = []

    // Adaptive distance filters (meters moved before recalculating):
    // tighter near stations/destination for crisp dwell & arrival detection,
    // wider mid-segment to cut GPS wakeups and CPU work.
    private let nearStationDistanceFilter: CLLocationDistance = 40
    private let midSegmentDistanceFilter: CLLocationDistance = 100
    private let foregroundAccuracy = kCLLocationAccuracyNearestTenMeters

    // Timetable mode / degraded background: coarse keep-alive only, not a position source.
    private let keepAliveAccuracy = kCLLocationAccuracyThreeKilometers
    private let keepAliveDistanceFilter: CLLocationDistance = 1000

    // Backgrounded without PiP (or underground/pre-departure probe): Wi-Fi/cell-grade
    // fixes instead of continuous GNSS satellite hunting.
    private let stationGradeAccuracy = kCLLocationAccuracyHundredMeters
    private let stationGradeDistanceFilter: CLLocationDistance = 150
    private let probeDistanceFilter: CLLocationDistance = 100
    private var isBackgrounded = false
    private var isNearStation = true
    private var appliedAccuracy: CLLocationAccuracy?
    private var appliedDistanceFilter: CLLocationDistance?
    private var cancellables = Set<AnyCancellable>()

    // GPS accuracy thresholds (meters)
    private let excellentAccuracy: Double = 30      // Full GPS trust
    private let acceptableAccuracy: Double = 100    // Blend GPS + timetable
    private let poorAccuracy: Double = 250          // Timetable wins

    // Snap distance thresholds (meters from rail line)
    private let closeSnapDistance: Double = 150      // Clearly on the line
    private let farSnapDistance: Double = 500         // Probably underground or drifting
    // Dwelling radius: generous because a long train can put the user ~200m
    // from the station's point coordinate while stopped at the platform.
    private let dwellDistance: Double = 200
    // Accurate fix far from the line means off-route, not noise — timetable takes over.
    private let offRouteDistance: Double = 500

    // How long since last good GPS fix before falling back (seconds)
    private let gpsStalenessThreshold: TimeInterval = 45

    // Timetable tick timer — drives updates even when GPS is silent
    private var timetableTimer: Timer?

    private var lastGoodGPSTime: Date?

    // One stray fix near the destination must not end the journey.
    private let arrivalFixesRequired = 2
    private var arrivalFixCount = 0
    private var lastArrivalFixTime: Date?

    // Station the user last confirmed (or GPS last established) on a
    // schedule-less journey; the prev/next buttons move it.
    private var manualStationIndex = 0

    private var recentAccuracies: [Double] = []
    private let accuracyWindowSize = 5

    private let liveActivity: LiveActivityManager

    init(liveActivity: LiveActivityManager) {
        self.liveActivity = liveActivity
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = foregroundAccuracy
        locationManager.distanceFilter = nearStationDistanceFilter
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.activityType = .otherNavigation

        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.setBackgrounded(true) }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in self?.setBackgrounded(false) }
            .store(in: &cancellables)
        LCDPiPManager.shared.$isActive
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.gpsStarted else { return }
                self.applyAccuracyProfile()
                self.scheduleNextTimetableTick()
            }
            .store(in: &cancellables)
    }

    private func setBackgrounded(_ backgrounded: Bool) {
        isBackgrounded = backgrounded
        guard isTracking else { return }
        if gpsStarted { applyAccuracyProfile() }
        scheduleNextTimetableTick()
    }

    // MARK: - Start / Stop

    func startTracking(journey: Journey, delay: DelayInfo?) {
        self.journey = journey
        self.delay = delay
        self.recentAccuracies = []
        self.lastGoodGPSTime = nil
        self.manualStationIndex = 0
        self.isNearStation = true
        // A restart that recomputes the same arrived state must still publish it.
        self.positionState = nil
        self.appliedAccuracy = nil
        self.appliedDistanceFilter = nil
        resetArrivalConfirmation()

        stationCoordinates = buildStationCoordinates(for: journey)

        if journeyMode == .timetable {
            trackingMode = .timetable
        }
        // Location runs in every mode: as the position source for GPS and
        // hybrid, and as a low-power keep-alive in timetable mode.
        requestGPSIfAuthorized()

        isTracking = true

        tickTimetable()
    }

    func stopTracking() {
        locationManager.stopUpdatingLocation()
        gpsStarted = false
        appliedAccuracy = nil
        appliedDistanceFilter = nil
        currentLocation = nil
        timetableTimer?.invalidate()
        timetableTimer = nil
        isTracking = false
        journey = nil
        stationCoordinates = []
        recentAccuracies = []
        lastGoodGPSTime = nil
        resetArrivalConfirmation()
    }

    private func requestGPSIfAuthorized() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            beginGPSUpdates()
        default:
            trackingMode = .timetable
        }
    }

    private static let fullAccuracyPurposeKey = "JourneyTracking"
    private static var didRequestFullAccuracy = false

    func requestFullAccuracy() {
        locationManager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: Self.fullAccuracyPurposeKey)
    }

    /// Syncs the location session to the journey mode; never stops in timetable mode, only drops to the keep-alive profile.
    private func syncGPSToJourneyMode() {
        guard gpsStarted else {
            requestGPSIfAuthorized()
            return
        }
        applyAccuracyProfile()
        if journeyMode == .timetable, currentLocation != nil {
            // Drop the stale fix so a later switch back to GPS re-locks fresh
            currentLocation = nil
            lastGoodGPSTime = nil
        }
    }

    func updateDelay(_ delay: DelayInfo?) {
        self.delay = delay
        // Immediately recompute — delay changes affect both modes
        recalculate()
    }

    // Called from the Live Activity refresh button
    func forceRefresh() {
        tickTimetable()
    }

    // MARK: - Timetable Tick

    /// Schedules the next timetable tick adaptively:
    /// - Background without PiP: wakes at the next station transition (10–60s)
    ///   since the Live Activity progress bar is timer-driven.
    /// - Active GPS in foreground: wakes only when GPS would go stale, avoiding
    ///   redundant timetable recomputations while GPS drives.
    /// - Foreground timetable / PiP: wakes every 15s (or sooner for an imminent
    ///   station transition).
    private func scheduleNextTimetableTick() {
        timetableTimer?.invalidate()
        timetableTimer = nil
        guard isTracking, let journey else { return }

        let interval = nextTickInterval(for: journey)
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            self?.tickTimetable()
        }
        timer.tolerance = min(max(interval * 0.2, 1), 10)
        timetableTimer = timer
    }

    private func nextTickInterval(for journey: Journey) -> TimeInterval {
        let gpsActivelyDriving = journeyMode != .timetable
            && trackingMode != .timetable
            && trackingMode != .manual
            && isGPSFresh()

        if gpsActivelyDriving, let lastGood = lastGoodGPSTime {
            let remaining = gpsStalenessThreshold - Date().timeIntervalSince(lastGood)
            return max(15, remaining + 1)
        }

        let nextEvent = nextTimetableEventSeconds(for: journey)
        if isBackgrounded && !LCDPiPManager.shared.isActive {
            // Live Activity self-advances its progress bar; wake for station transitions.
            if let nextEvent {
                return min(max(nextEvent, 10), 60)
            }
            return 60
        }

        // Foreground timetable / PiP: 15s cadence, or earlier for a station boundary.
        if let nextEvent {
            return min(max(nextEvent, 5), 15)
        }
        return 15
    }

    /// Seconds until the next scheduled station arrival, dwell-end (+30s), or departure.
    private func nextTimetableEventSeconds(for journey: Journey) -> TimeInterval? {
        guard journey.hasSchedule else { return nil }
        let timetable = journey.journeyTimetable
        guard !timetable.isEmpty else { return nil }
        let delaySec = (delay?.delayMinutes ?? 0) * 60
        let nowSec = journey.railSeconds(at: RailClock.now)

        var best: Int?
        for entry in timetable {
            guard let base = entry.arrivalSeconds() ?? entry.departureSeconds() else { continue }
            let event = base + delaySec
            for candidate in [event, event + 30] where candidate > nowSec {
                best = best.map { min($0, candidate) } ?? candidate
            }
        }
        return best.map { TimeInterval($0 - nowSec) }
    }

    private func tickTimetable() {
        guard let journey else { return }

        guard journey.hasSchedule else {
            syncGPSToJourneyMode()
            tickScheduleless(journey)
            scheduleNextTimetableTick()
            return
        }

        switch journeyMode {
        case .timetable:
            let timetableState = TrainPositionEngine.computePosition(
                journey: journey, delay: delay
            )
            if trackingMode != .timetable {
                trackingMode = .timetable
            }
            positionState = timetableState
            syncGPSToJourneyMode()
            updateLiveActivity()

        case .gps, .hybrid, .manual:
            // Fresh GPS (or a blend of it) drives via the location delegate path
            let gpsFresh = isGPSFresh()
            if !gpsFresh || trackingMode == .timetable {
                let timetableState = TrainPositionEngine.computePosition(
                    journey: journey, delay: delay
                )
                if !gpsFresh, trackingMode != .timetable {
                    trackingMode = .timetable
                    resetArrivalConfirmation()
                    trackingLog("tick: GPS stale, timetable takes over")
                }
                positionState = timetableState
                syncGPSToJourneyMode()
                updateLiveActivity()
            } else {
                syncGPSToJourneyMode()
                trackingLog("tick: GPS fresh, keeping \(trackingMode.rawValue)")
            }
        }

        scheduleNextTimetableTick()
    }

    // MARK: - Schedule-less Journeys (時刻表無視)

    private func tickScheduleless(_ journey: Journey) {
        switch journeyMode {
        case .timetable:
            trackingMode = .manual
            positionState = manualPositionState(journey: journey)
        case .gps, .hybrid, .manual:
            if !isGPSFresh() {
                trackingMode = .manual
                positionState = manualPositionState(journey: journey)
            }
            // Fresh GPS keeps driving via the location delegate path
        }
        updateLiveActivity()
    }

    func stepManualStation(_ delta: Int) {
        guard let journey else { return }
        let count = journey.journeyStations.count
        manualStationIndex = min(max(manualStationIndex + delta, 0), max(count - 1, 0))
        trackingMode = .manual
        positionState = manualPositionState(journey: journey)
        updateLiveActivity()
    }

    private func manualPositionState(journey: Journey) -> TrainPositionState {
        let stations = journey.journeyStations
        let last = max(stations.count - 1, 0)
        let idx = min(max(manualStationIndex, 0), last)
        let nextIdx = min(idx + 1, last)
        let next = stations.isEmpty
            ? Station(id: "", name: "", nameEn: "", stationCode: "", latitude: nil, longitude: nil)
            : stations[nextIdx]
        return TrainPositionState(
            progress: last > 0 ? Double(idx) / Double(last) : 1,
            segmentFrom: idx,
            segmentTo: nextIdx,
            segmentProgress: 0,
            currentStationIndex: idx,
            nextStationName: next.name,
            nextStationNameEn: next.nameEn,
            delayMinutes: 0,
            estimatedArrival: RailClock.now,
            status: idx >= last ? .arrived : .onTime,
            trackingModeRaw: TrackingMode.manual.rawValue
        )
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            isLocationAuthorized = true
            locationAccess = manager.accuracyAuthorization == .reducedAccuracy ? .reduced : .full
            if journey != nil, !gpsStarted { beginGPSUpdates() }
        case .denied, .restricted:
            isLocationAuthorized = false
            locationAccess = .denied
            trackingMode = .timetable
        default:
            isLocationAuthorized = false
            locationAccess = .undetermined
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last, journey != nil else { return }
        let location = debugAdjusted(fix)

        // Timetable mode's coarse fixes are keep-alive only, never a position
        guard journeyMode != .timetable else { return }

        let age = -location.timestamp.timeIntervalSinceNow
        guard age < 20 else { return }

        currentLocation = location
        recordAccuracy(location.horizontalAccuracy)
        recalculate()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if let clError = error as? CLError, clError.code == .denied {
            trackingMode = .timetable
        }
    }

    // MARK: - Core Calculation

    private func recalculate() {
        guard journeyMode != .timetable else { return }
        guard let journey, let location = currentLocation else { return }

        let stations = journey.journeyStations
        guard stations.count >= 2 else {
            tickTimetable()
            return
        }

        let timetableState = TrainPositionEngine.computePosition(
            journey: journey, delay: delay
        )

        guard stationCoordinates.count >= 2 else {
            trackingMode = journey.hasSchedule ? .timetable : .manual
            positionState = journey.hasSchedule
                ? timetableState
                : manualPositionState(journey: journey)
            updateLiveActivity()
            return
        }

        let snapResult = snapToLine(location: location.coordinate)
        let nearestStationDist = nearestStationDistance(location: location.coordinate, stations: stationCoordinates)
        isNearStation = nearestStationDist <= 300 || snapResult.segmentTo >= stations.count - 1

        // Schedule-less journey: GPS drives when trustworthy, manual otherwise
        if !journey.hasSchedule {
            let confidence = computeGPSConfidence(
                accuracy: location.horizontalAccuracy,
                snapDistance: snapResult.distance,
                age: -location.timestamp.timeIntervalSinceNow
            )
            if confidence >= 0.5, snapResult.distance <= offRouteDistance {
                trackingMode = .gps
                lastGoodGPSTime = Date()
                let gpsState = confirmArrival(buildGPSState(
                    snapResult: snapResult,
                    location: location.coordinate,
                    journey: journey,
                    stations: stations
                ), fix: location)
                // Keep the manual index in sync so flipping resumes from the
                // last known station when the signal drops.
                manualStationIndex = gpsState.currentStationIndex ?? snapResult.segmentFrom
                positionState = gpsState
            } else {
                trackingMode = .manual
                lastGoodGPSTime = nil
                resetArrivalConfirmation()
                positionState = manualPositionState(journey: journey)
            }
            applyAccuracyProfile()
            scheduleNextTimetableTick()
            updateLiveActivity()
            return
        }

        // GPS-only mode doesn't blend, but an unusable fix still yields to the timetable
        if journeyMode == .gps {
            if location.horizontalAccuracy < 0
                || location.horizontalAccuracy > poorAccuracy
                || snapResult.distance > offRouteDistance {
                trackingLog(String(format: "fix unusable (acc %.0f m, %.0f m off line), timetable takes over",
                                   location.horizontalAccuracy, snapResult.distance))
                fallBackToTimetable(timetableState)
                return
            }
            trackingMode = .gps
            lastGoodGPSTime = Date()
            positionState = confirmArrival(buildGPSState(
                snapResult: snapResult,
                location: location.coordinate,
                journey: journey,
                stations: stations
            ), fix: location)
            trackingLog(String(format: "fix used (acc %.0f m, %.0f m off line), mode GPS",
                               location.horizontalAccuracy, snapResult.distance))
            applyAccuracyProfile()
            scheduleNextTimetableTick()
            updateLiveActivity()
            return
        }

        // Off-route: accurate fix far from the line — fall back to timetable instead of blending.
        if location.horizontalAccuracy <= acceptableAccuracy,
           snapResult.distance > offRouteDistance {
            trackingLog(String(format: "fix off route (%.0f m off line), timetable takes over", snapResult.distance))
            fallBackToTimetable(timetableState)
            return
        }

        let gpsConfidence = computeGPSConfidence(
            accuracy: location.horizontalAccuracy,
            snapDistance: snapResult.distance,
            age: -location.timestamp.timeIntervalSinceNow
        )

        trackingLog(String(format: "fix acc %.0f m, %.0f m off line, confidence %.2f",
                           location.horizontalAccuracy, snapResult.distance, gpsConfidence))

        if gpsConfidence >= 0.7 {
            trackingMode = .gps
            lastGoodGPSTime = Date()

            let gpsState = confirmArrival(buildGPSState(
                snapResult: snapResult,
                location: location.coordinate,
                journey: journey,
                stations: stations
            ), fix: location)
            positionState = gpsState
            applyAccuracyProfile()
            scheduleNextTimetableTick()
            updateLiveActivity()

        } else if gpsConfidence >= 0.3 {
            trackingMode = .blended
            lastGoodGPSTime = Date()
            resetArrivalConfirmation()

            let gpsState = buildGPSState(
                snapResult: snapResult,
                location: location.coordinate,
                journey: journey,
                stations: stations
            )

            let blendedProgress = gpsState.progress * gpsConfidence
                                + timetableState.progress * (1.0 - gpsConfidence)

            // Use whichever source has more precise station detection
            let currentIdx = gpsState.currentStationIndex ?? timetableState.currentStationIndex
            let nextName = gpsConfidence > 0.5 ? gpsState.nextStationName : timetableState.nextStationName
            let nextNameEn = gpsConfidence > 0.5 ? gpsState.nextStationNameEn : timetableState.nextStationNameEn

            // ETA always comes from timetable (more reliable than GPS extrapolation)
            positionState = TrainPositionState(
                progress: blendedProgress,
                segmentFrom: gpsState.segmentFrom,
                segmentTo: gpsState.segmentTo,
                segmentProgress: gpsState.segmentProgress,
                currentStationIndex: currentIdx,
                nextStationName: nextName,
                nextStationNameEn: nextNameEn,
                delayMinutes: timetableState.delayMinutes,
                estimatedArrival: timetableState.estimatedArrival,
                status: timetableState.status,
                trackingModeRaw: TrackingMode.blended.rawValue
            )
            applyAccuracyProfile()
            scheduleNextTimetableTick()
            updateLiveActivity()

        } else {
            fallBackToTimetable(timetableState)
        }
    }

    private func fallBackToTimetable(_ timetableState: TrainPositionState) {
        trackingMode = .timetable
        lastGoodGPSTime = nil
        resetArrivalConfirmation()
        positionState = timetableState
        applyAccuracyProfile()
        scheduleNextTimetableTick()
        updateLiveActivity()
    }

    // MARK: - Arrival Confirmation

    private func confirmArrival(_ state: TrainPositionState, fix: CLLocation) -> TrainPositionState {
        guard state.status == .arrived else {
            resetArrivalConfirmation()
            return state
        }
        if lastArrivalFixTime != fix.timestamp {
            lastArrivalFixTime = fix.timestamp
            arrivalFixCount += 1
        }
        trackingLog("arrival fix \(arrivalFixCount)/\(arrivalFixesRequired)")
        guard arrivalFixCount < arrivalFixesRequired else { return state }
        return TrainPositionState(
            progress: min(state.progress, 0.99),
            segmentFrom: state.segmentFrom,
            segmentTo: state.segmentTo,
            segmentProgress: state.segmentProgress,
            currentStationIndex: state.currentStationIndex,
            nextStationName: state.nextStationName,
            nextStationNameEn: state.nextStationNameEn,
            delayMinutes: state.delayMinutes,
            estimatedArrival: state.estimatedArrival,
            status: state.delayMinutes > 0 ? .delayed : .onTime,
            trackingModeRaw: state.trackingModeRaw
        )
    }

    private func resetArrivalConfirmation() {
        arrivalFixCount = 0
        lastArrivalFixTime = nil
    }

    // `-debugFixAccuracy <m>` stands in for real-world fix quality on the simulator.
    private func debugAdjusted(_ fix: CLLocation) -> CLLocation {
        #if DEBUG
        let accuracy = UserDefaults.standard.double(forKey: "debugFixAccuracy")
        if accuracy > 0 {
            return CLLocation(coordinate: fix.coordinate, altitude: fix.altitude,
                              horizontalAccuracy: accuracy, verticalAccuracy: fix.verticalAccuracy,
                              timestamp: fix.timestamp)
        }
        #endif
        return fix
    }

    private func trackingLog(_ message: @autoclosure () -> String) {
        #if DEBUG
        NSLog("[OverheadTracking] %@", message())
        #endif
    }

    // MARK: - GPS Confidence Scoring

    // 0.0 = useless, 1.0 = perfect
    private func computeGPSConfidence(
        accuracy: Double,
        snapDistance: Double,
        age: TimeInterval
    ) -> Double {
        let accuracyScore: Double
        if accuracy <= excellentAccuracy {
            accuracyScore = 1.0
        } else if accuracy <= acceptableAccuracy {
            accuracyScore = 1.0 - (accuracy - excellentAccuracy) / (acceptableAccuracy - excellentAccuracy) * 0.5
        } else if accuracy <= poorAccuracy {
            accuracyScore = 0.5 - (accuracy - acceptableAccuracy) / (poorAccuracy - acceptableAccuracy) * 0.4
        } else {
            accuracyScore = 0.1
        }

        let snapScore: Double
        if snapDistance <= closeSnapDistance {
            snapScore = 1.0
        } else if snapDistance <= farSnapDistance {
            snapScore = 1.0 - (snapDistance - closeSnapDistance) / (farSnapDistance - closeSnapDistance) * 0.7
        } else {
            snapScore = 0.1
        }

        let freshScore: Double
        if age < 5 { freshScore = 1.0 }
        else if age < 15 { freshScore = 0.8 }
        else if age < 30 { freshScore = 0.5 }
        else { freshScore = 0.2 }

        let trendScore: Double
        if recentAccuracies.count >= 3 {
            let avg = recentAccuracies.reduce(0, +) / Double(recentAccuracies.count)
            trendScore = avg <= acceptableAccuracy ? 1.0 : max(0.2, 1.0 - avg / 500)
        } else {
            trendScore = 0.5  // Not enough data yet
        }

        let confidence = accuracyScore * 0.3
                       + snapScore * 0.35
                       + freshScore * 0.15
                       + trendScore * 0.2

        return min(1.0, max(0.0, confidence))
    }

    private func recordAccuracy(_ accuracy: Double) {
        recentAccuracies.append(accuracy)
        if recentAccuracies.count > accuracyWindowSize {
            recentAccuracies.removeFirst()
        }
    }

    private func isGPSFresh() -> Bool {
        guard let lastGood = lastGoodGPSTime else { return false }
        return Date().timeIntervalSince(lastGood) < gpsStalenessThreshold
    }

    // MARK: - Build GPS-derived State

    private func buildGPSState(
        snapResult: SnapResult,
        location: CLLocationCoordinate2D,
        journey: Journey,
        stations: [Station]
    ) -> TrainPositionState {
        let currentStationIdx = detectDwelling(
            location: location,
            stations: stationCoordinates,
            threshold: dwellDistance
        )

        let nextIdx: Int
        if let current = currentStationIdx {
            nextIdx = min(current + 1, stations.count - 1)
        } else {
            nextIdx = snapResult.segmentTo
        }

        let eta = estimateArrival(
            journey: journey,
            currentProgress: snapResult.progress,
            delay: delay
        )

        let delayMins = delay?.delayMinutes ?? 0
        let status: TrainPositionState.Status
        // A long train can stop short of the station's point, so being at it counts too.
        if snapResult.progress >= 0.99 || currentStationIdx == stations.count - 1 {
            status = .arrived
        } else if delayMins > 0 {
            status = .delayed
        } else {
            status = .onTime
        }

        return TrainPositionState(
            progress: snapResult.progress,
            segmentFrom: snapResult.segmentFrom,
            segmentTo: snapResult.segmentTo,
            segmentProgress: snapResult.segmentProgress,
            currentStationIndex: currentStationIdx,
            nextStationName: stations[nextIdx].name,
            nextStationNameEn: stations[nextIdx].nameEn,
            delayMinutes: delayMins,
            estimatedArrival: eta,
            status: status,
            trackingModeRaw: TrackingMode.gps.rawValue
        )
    }

    // MARK: - Line Snapping

    private struct SnapResult {
        let progress: Double
        let segmentFrom: Int
        let segmentTo: Int
        let segmentProgress: Double
        let distance: Double
    }

    private func snapToLine(location: CLLocationCoordinate2D) -> SnapResult {
        let coords = stationCoordinates
        guard coords.count >= 2 else {
            return SnapResult(progress: 0, segmentFrom: 0, segmentTo: 0,
                              segmentProgress: 0, distance: .infinity)
        }

        var bestDistance = Double.infinity
        var bestSegment = 0
        var bestT: Double = 0

        for i in 0..<(coords.count - 1) {
            let a = coords[i].coordinate
            let b = coords[i + 1].coordinate
            let (dist, t) = perpendicularDistance(
                point: location, lineStart: a, lineEnd: b
            )
            if dist < bestDistance {
                bestDistance = dist
                bestSegment = i
                bestT = t
            }
        }

        let totalSegments = Double(coords.count - 1)
        let progress = (Double(bestSegment) + bestT) / totalSegments

        return SnapResult(
            progress: min(1, max(0, progress)),
            segmentFrom: bestSegment,
            segmentTo: min(bestSegment + 1, coords.count - 1),
            segmentProgress: bestT,
            distance: bestDistance
        )
    }

    /// Equirectangular projection in meters, scaling longitude by cos(lat) so
    /// diagonal segments project accurately without allocating CLLocation objects.
    private func perpendicularDistance(
        point: CLLocationCoordinate2D,
        lineStart: CLLocationCoordinate2D,
        lineEnd: CLLocationCoordinate2D
    ) -> (distance: Double, t: Double) {
        let metersPerDegLat = 111_194.92664455873
        let cosLat = cos((lineStart.latitude + lineEnd.latitude) * 0.5 * .pi / 180)
        let metersPerDegLon = metersPerDegLat * cosLat

        let dx = (lineEnd.longitude - lineStart.longitude) * metersPerDegLon
        let dy = (lineEnd.latitude - lineStart.latitude) * metersPerDegLat
        let px = (point.longitude - lineStart.longitude) * metersPerDegLon
        let py = (point.latitude - lineStart.latitude) * metersPerDegLat

        let lenSq = dx * dx + dy * dy
        if lenSq < 1.0 {
            return ((px * px + py * py).squareRoot(), 0)
        }

        let t = max(0, min(1, (px * dx + py * dy) / lenSq))
        let rx = px - t * dx
        let ry = py - t * dy
        return ((rx * rx + ry * ry).squareRoot(), t)
    }

    private func fastDistanceMeters(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let metersPerDegLat = 111_194.92664455873
        let cosLat = cos((a.latitude + b.latitude) * 0.5 * .pi / 180)
        let dx = (b.longitude - a.longitude) * metersPerDegLat * cosLat
        let dy = (b.latitude - a.latitude) * metersPerDegLat
        return (dx * dx + dy * dy).squareRoot()
    }

    private func nearestStationDistance(
        location: CLLocationCoordinate2D,
        stations: [(station: Station, coordinate: CLLocationCoordinate2D)]
    ) -> Double {
        var best = Double.infinity
        for entry in stations {
            let d = fastDistanceMeters(location, entry.coordinate)
            if d < best { best = d }
        }
        return best
    }

    // MARK: - Station Dwelling Detection

    private func detectDwelling(
        location: CLLocationCoordinate2D,
        stations: [(station: Station, coordinate: CLLocationCoordinate2D)],
        threshold: Double
    ) -> Int? {
        var best: (index: Int, distance: Double)?
        for (i, entry) in stations.enumerated() {
            let distance = fastDistanceMeters(location, entry.coordinate)
            if distance < threshold, distance < (best?.distance ?? .infinity) {
                best = (i, distance)
            }
        }
        return best?.index
    }

    // MARK: - ETA Estimation

    private func estimateArrival(
        journey: Journey,
        currentProgress: Double,
        delay: DelayInfo?
    ) -> Date {
        let timetable = journey.journeyTimetable
        let delaySeconds = (delay?.delayMinutes ?? 0) * 60

        if let lastEntry = timetable.last,
           let arrSec = lastEntry.arrivalSeconds() ?? lastEntry.departureSeconds() {
            return journey.railDate(arrSec + delaySeconds)
        }

        if let firstDep = timetable.first?.departureSeconds(),
           let lastArr = timetable.last?.arrivalSeconds() {
            let totalDuration = Double(lastArr - firstDep)
            let remaining = totalDuration * (1.0 - currentProgress)
            return RailClock.now.addingTimeInterval(remaining + Double(delaySeconds))
        }

        return RailClock.now.addingTimeInterval(600)
    }

    // MARK: - Station Coordinates Builder

    private func buildStationCoordinates(
        for journey: Journey
    ) -> [(station: Station, coordinate: CLLocationCoordinate2D)] {
        let stations = journey.journeyStations

        var coords: [(station: Station, coordinate: CLLocationCoordinate2D?)] =
            stations.map { station in
                if let lat = station.latitude, let lon = station.longitude {
                    return (station, CLLocationCoordinate2D(latitude: lat, longitude: lon))
                }
                return (station, nil)
            }

        for i in 0..<coords.count where coords[i].coordinate == nil {
            var beforeIdx: Int?
            var afterIdx: Int?
            for j in stride(from: i - 1, through: 0, by: -1) {
                if coords[j].coordinate != nil { beforeIdx = j; break }
            }
            for j in (i + 1)..<coords.count {
                if coords[j].coordinate != nil { afterIdx = j; break }
            }

            if let b = beforeIdx, let a = afterIdx,
               let bCoord = coords[b].coordinate,
               let aCoord = coords[a].coordinate {
                let t = Double(i - b) / Double(a - b)
                coords[i].coordinate = CLLocationCoordinate2D(
                    latitude: bCoord.latitude + t * (aCoord.latitude - bCoord.latitude),
                    longitude: bCoord.longitude + t * (aCoord.longitude - bCoord.longitude)
                )
            } else if let b = beforeIdx, let bCoord = coords[b].coordinate {
                coords[i].coordinate = bCoord
            } else if let a = afterIdx, let aCoord = coords[a].coordinate {
                coords[i].coordinate = aCoord
            }
        }

        return coords.compactMap { entry in
            guard let coord = entry.coordinate else { return nil }
            return (entry.station, coord)
        }
    }

    // MARK: - Helpers

    private func beginGPSUpdates() {
        applyAccuracyProfile()
        locationManager.startUpdatingLocation()
        gpsStarted = true
        if locationManager.accuracyAuthorization == .reducedAccuracy,
           journeyMode == .gps || journeyMode == .hybrid,
           !Self.didRequestFullAccuracy {
            Self.didRequestFullAccuracy = true
            requestFullAccuracy()
        }
    }

    /// Adaptive CoreLocation power profile:
    /// - Timetable mode: coarse 3km keep-alive only.
    /// - Background without PiP: 100m/150m station-grade (or 3km keep-alive when underground/stale).
    /// - Pre-departure (>2 min before train leaves) or underground/GPS-degraded: 100m probe
    ///   so GNSS doesn't burn power hunting satellites in tunnels or while waiting.
    /// - Active surface GPS: 10m accuracy with 40m filter near stations, 100m mid-segment.
    private func applyAccuracyProfile() {
        let targetAccuracy: CLLocationAccuracy
        let targetFilter: CLLocationDistance

        let isPreDeparture: Bool = {
            guard let journey, journey.hasSchedule,
                  positionState?.status == .notStarted,
                  let dep = journey.scheduledTimes.departure
            else { return false }
            let delaySec = TimeInterval((delay?.delayMinutes ?? 0) * 60)
            return dep.addingTimeInterval(delaySec).timeIntervalSince(RailClock.now) > 120
        }()

        let isGPSDegraded = journeyMode != .timetable
            && trackingMode == .timetable
            && !isGPSFresh()
            && !recentAccuracies.isEmpty

        if journeyMode == .timetable {
            targetAccuracy = keepAliveAccuracy
            targetFilter = keepAliveDistanceFilter
        } else if isBackgrounded, !LCDPiPManager.shared.isActive {
            if isGPSDegraded || isPreDeparture {
                targetAccuracy = keepAliveAccuracy
                targetFilter = keepAliveDistanceFilter
            } else {
                targetAccuracy = stationGradeAccuracy
                targetFilter = stationGradeDistanceFilter
            }
        } else if isPreDeparture || isGPSDegraded {
            targetAccuracy = stationGradeAccuracy
            targetFilter = probeDistanceFilter
        } else {
            targetAccuracy = foregroundAccuracy
            targetFilter = isNearStation ? nearStationDistanceFilter : midSegmentDistanceFilter
        }

        if appliedAccuracy != targetAccuracy {
            locationManager.desiredAccuracy = targetAccuracy
            appliedAccuracy = targetAccuracy
        }
        if appliedDistanceFilter != targetFilter {
            locationManager.distanceFilter = targetFilter
            appliedDistanceFilter = targetFilter
        }
    }

    private func updateLiveActivity() {
        guard let state = positionState else { return }
        liveActivity.updateActivity(positionState: state)
    }
}
