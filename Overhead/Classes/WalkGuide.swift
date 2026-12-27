import Foundation
import Combine
import CoreLocation
import MapKit
import Backbone

// MARK: - Walk Guide

/// Leads the rider on foot to the first station and on from the last one,
/// and works out from their location when to hand over to the train.
@MainActor
final class WalkGuide: NSObject, ObservableObject {

    enum Phase {
        case idle
        case toStation
        case riding
        /// The train is due in, but the rider is still far from the last station.
        case alighting
        case fromStation
        case finished
    }

    struct Route {
        let path: WalkPath
        /// At the rider's pace.
        let seconds: TimeInterval
        /// No directions could be loaded; the path is a straight line.
        let isEstimate: Bool

        var directions: WalkPath? { isEstimate ? nil : path }
    }

    struct Progress: Equatable {
        var along: Double = 0
        var location: WalkPoint?
        /// Degrees clockwise from north.
        var course: Double?
        var timestamp: Date?

        func forDisplay(at date: Date) -> Progress {
            guard let timestamp, date.timeIntervalSince(timestamp) >= BoardingDetector.staleness else { return self }
            return Progress(along: along)
        }
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var toStation: JourneyWalk?
    @Published private(set) var fromStation: JourneyWalk?
    @Published private(set) var toStationRoute: Route?
    @Published private(set) var fromStationRoute: Route?
    @Published private(set) var progress = Progress()

    /// The first train's departure on the rail clock; nil without a timetable.
    var departure: Date?
    var onFinish: (() -> Void)?

    private let locationManager = CLLocationManager()
    /// Standing still can silence the main manager, which would look like losing the signal.
    private let probe = CLLocationManager()
    private var lastProbe = Date.distantPast
    private var detector = BoardingDetector(startedAt: .distantPast)
    private var timer: Timer?
    private var phaseStartedAt = Date.distantPast
    /// Asked for by the rider, so being near the station doesn't end it.
    private var isWalkPinned = false
    private var lastFix: CLLocation?
    private var lastPublished = Date.distantPast
    private var placeSince: Date?
    private var offRouteFixes = 0
    private var lastRequest = Date.distantPast
    private var routeTasks: [JourneyWalk.Kind: Task<Void, Never>] = [:]

    private static let nearStation: Double = 500
    private static let offRoute: Double = 50
    /// Further out than this the rider isn't on this walk yet, so the plan stays as it is.
    private static let rerouteRadius: Double = 1500
    private static let arrivalRadius: Double = 30
    private static let arrivalDwell: TimeInterval = 8
    private static let requestInterval: TimeInterval = 30
    private static let probeInterval: TimeInterval = 15
    /// The walk ends by itself after this many times its estimate.
    private static let overrun = 4.0

    init?(toStation: JourneyWalk?, fromStation: JourneyWalk?) {
        guard toStation != nil || fromStation != nil else { return nil }
        self.toStation = toStation
        self.fromStation = fromStation
        super.init()
        locationManager.delegate = self
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true
        locationManager.pausesLocationUpdatesAutomatically = false
        probe.delegate = self
        probe.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        probe.allowsBackgroundLocationUpdates = true
        if let toStation { loadRoute(for: toStation) }
        if let fromStation { loadRoute(for: fromStation) }
    }

    // MARK: - State

    var isWalking: Bool { phase == .toStation || phase == .fromStation }
    var isEmpty: Bool { toStation == nil && fromStation == nil }

    var currentWalk: JourneyWalk? {
        switch phase {
        case .toStation: return toStation
        case .fromStation: return fromStation
        default: return nil
        }
    }

    func route(for kind: JourneyWalk.Kind) -> Route? {
        kind == .toStation ? toStationRoute : fromStationRoute
    }

    /// The search only guessed from the distance; real directions can take longer.
    func plannedSeconds(_ walk: JourneyWalk) -> Int {
        guard let route = route(for: walk.kind), !route.isEstimate else { return walk.seconds }
        return max(walk.seconds, Int((route.seconds / 60).rounded(.up)) * 60)
    }

    // MARK: - Phases

    /// Location runs for the whole journey: it can't be started again from the background.
    func start() {
        guard phase == .idle else { return }
        enter(toStation == nil ? .riding : .toStation)
        locationManager.startUpdatingLocation()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        locationManager.stopUpdatingLocation()
        probe.stopUpdatingLocation()
        timer?.invalidate()
        timer = nil
        lastFix = nil
        phase = .idle
        progress = Progress()
    }

    /// The rider says they're at the station.
    func showTrain() {
        guard phase == .toStation else { return }
        enter(.riding)
    }

    /// Back to the way to the first station, after boarding was assumed too early.
    func showWalkToStation() {
        guard phase == .riding, toStation != nil else { return }
        enter(.toStation)
        isWalkPinned = true
    }

    /// False when there is nowhere to walk on to.
    func alight(confirmed: Bool = false) -> Bool {
        guard fromStation != nil else { return false }
        switch phase {
        case .toStation, .riding, .alighting:
            enter(confirmed ? .fromStation : .alighting)
            evaluate()
            return true
        case .idle, .fromStation, .finished:
            return phase == .fromStation
        }
    }

    /// Drops the walks a changed journey no longer begins or ends with.
    func retain(toStation keepsStart: Bool, fromStation keepsEnd: Bool) {
        if !keepsEnd {
            fromStation = nil
            fromStationRoute = nil
            routeTasks[.fromStation]?.cancel()
        }
        if !keepsStart {
            toStation = nil
            toStationRoute = nil
            routeTasks[.toStation]?.cancel()
            if phase == .toStation { enter(.riding) }
        }
    }

    private func enter(_ next: Phase) {
        let now = Date()
        phaseStartedAt = now
        placeSince = nil
        offRouteFixes = 0
        isWalkPinned = false
        progress = Progress()
        if next == .toStation { detector = BoardingDetector(startedAt: now) }
        phase = next
        applyAccuracy()
        if let lastFix, now.timeIntervalSince(lastFix.timestamp) < BoardingDetector.staleness {
            follow(lastFix)
        }
    }

    private func applyAccuracy() {
        let isPrecise = isWalking || phase == .alighting
        locationManager.desiredAccuracy = isPrecise ? kCLLocationAccuracyNearestTenMeters : kCLLocationAccuracyThreeKilometers
        locationManager.distanceFilter = isPrecise ? kCLDistanceFilterNone : 1000
        locationManager.activityType = isPrecise ? .fitness : .otherNavigation
    }

    private func evaluate() {
        let now = Date()
        let elapsed = now.timeIntervalSince(phaseStartedAt)
        probeIfQuiet(now)
        switch phase {
        case .toStation:
            guard let toStation else { return }
            let leaves = departure.map(RailClock.real)
            if isWalkPinned, leaves.map({ now < $0 }) ?? true { break }
            if detector.isAtStation(at: now, departure: leaves, walk: TimeInterval(toStation.seconds)) {
                enter(.riding)
            }
        case .alighting:
            guard let fromStation else { return }
            let isStale = lastFix.map { now.timeIntervalSince($0.timestamp) >= BoardingDetector.staleness } ?? true
            if let lastFix, !isStale {
                let point = WalkPoint(lastFix.coordinate)
                let distance = min(point.distance(to: fromStation.stationPoint),
                                   point.distance(to: fromStation.place.point))
                if distance - max(0, lastFix.horizontalAccuracy) <= Self.nearStation { enter(.fromStation) }
            } else if elapsed >= 10 {
                enter(.fromStation)
            }
            if phase == .alighting, elapsed >= 3600 { finish() }
        case .fromStation:
            guard let fromStation else { return }
            let estimate = max(TimeInterval(fromStation.seconds), fromStationRoute?.seconds ?? 0)
            if let placeSince, now.timeIntervalSince(placeSince) >= Self.arrivalDwell {
                finish()
            } else if elapsed >= max(estimate * Self.overrun, 1200) {
                finish()
            }
        case .idle, .riding, .finished:
            break
        }
        retryEstimate(now)
    }

    private func probeIfQuiet(_ now: Date) {
        guard isWalking || phase == .alighting, let lastFix,
              now.timeIntervalSince(lastFix.timestamp) >= Self.probeInterval,
              now.timeIntervalSince(lastProbe) >= Self.probeInterval else { return }
        lastProbe = now
        probe.requestLocation()
    }

    private func finish() {
        stop()
        phase = .finished
        onFinish?()
    }

    // MARK: - Following

    private func receive(_ fix: CLLocation) {
        guard phase != .idle, phase != .finished,
              fix.horizontalAccuracy >= 0, -fix.timestamp.timeIntervalSinceNow < 20 else { return }
        lastFix = fix
        follow(fix)
        evaluate()
    }

    private func follow(_ fix: CLLocation) {
        guard let walk = currentWalk else { return }
        let point = WalkPoint(fix.coordinate)
        let distance = point.distance(to: walk.destination)
        let isUsable = fix.horizontalAccuracy <= 65

        if phase == .toStation {
            detector.add(.init(distance: distance, accuracy: fix.horizontalAccuracy, speed: fix.speed, date: fix.timestamp))
        } else if isUsable {
            if distance <= Self.arrivalRadius {
                if placeSince == nil { placeSince = Date() }
            } else {
                placeSince = nil
            }
        }

        guard isUsable, let route = route(for: walk.kind) else { return }
        let position = route.path.position(of: point, previous: progress.location == nil ? nil : progress.along)
        let isFar = position.offset > Self.rerouteRadius
        if !isFar {
            let next = Progress(along: position.along, location: point,
                                course: fix.course >= 0 && fix.speed > 0.5 ? fix.course : nil, timestamp: fix.timestamp)
            let moved = progress.location?.distance(to: point) ?? .infinity
            if moved >= 3 || Date().timeIntervalSince(lastPublished) >= 5, next != progress {
                lastPublished = Date()
                progress = next
            }
        }

        let isOff = !isFar && position.offset > Self.offRoute + fix.horizontalAccuracy
        offRouteFixes = isOff ? offRouteFixes + 1 : 0
        if offRouteFixes >= 3, Date().timeIntervalSince(lastRequest) >= Self.requestInterval {
            offRouteFixes = 0
            loadRoute(for: walk, from: point)
        }
    }

    // MARK: - Routes

    private func retryEstimate(_ now: Date) {
        guard let walk = currentWalk, route(for: walk.kind)?.isEstimate == true,
              now.timeIntervalSince(lastRequest) >= Self.requestInterval else { return }
        loadRoute(for: walk, from: progress.location)
    }

    private func loadRoute(for walk: JourneyWalk, from start: WalkPoint? = nil) {
        lastRequest = Date()
        routeTasks[walk.kind]?.cancel()
        routeTasks[walk.kind] = Task { [weak self] in
            let route = await Self.directions(for: walk, from: start ?? walk.origin)
            guard !Task.isCancelled, let self, let route else { return }
            // Losing the connection mid-walk shouldn't replace real directions with a guess.
            if route.isEstimate, let current = self.route(for: walk.kind), !current.isEstimate { return }
            if walk.kind == .toStation { self.toStationRoute = route } else { self.fromStationRoute = route }
            guard self.currentWalk?.kind == walk.kind else { return }
            self.progress = Progress(course: self.progress.course)
            if let fix = self.lastFix { self.follow(fix) }
        }
    }

    private static func directions(for walk: JourneyWalk, from start: WalkPoint) async -> Route? {
        let request = MKDirections.Request()
        request.source = MKMapItem(location: CLLocation(start), address: nil)
        request.destination = MKMapItem(location: CLLocation(walk.destination), address: nil)
        request.transportType = .walking
        do {
            if let route = try await MKDirections(request: request).calculate().routes.first,
               let path = WalkPath(steps: route.steps.map { ($0.instructions, $0.polyline.walkPoints) }) {
                return Route(path: path, seconds: route.expectedTravelTime * walk.paceMultiplier, isEstimate: false)
            }
        } catch {
            #if DEBUG
            NSLog("[OverheadWalk] directions failed: %@", error.localizedDescription)
            #endif
        }
        guard let path = WalkPath(steps: [("", [start, walk.destination])]) else { return nil }
        // MapKit assumes roughly the normal pace, 80 m a minute; streets add about a third.
        return Route(path: path, seconds: path.length * 1.3 / 80 * 60 * walk.paceMultiplier, isEstimate: true)
    }
}

// MARK: - CLLocationManagerDelegate

extension WalkGuide: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last else { return }
        MainActor.assumeIsolated { receive(fix) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            guard phase != .idle, phase != .finished else { return }
            locationManager.startUpdatingLocation()
        }
    }

    // Transient failures recover by themselves; the timer covers a lasting one.
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

// MARK: - MapKit Bridging

private extension WalkPoint {
    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}

private extension CLLocation {
    convenience init(_ point: WalkPoint) {
        self.init(latitude: point.latitude, longitude: point.longitude)
    }
}

private extension MKPolyline {
    var walkPoints: [WalkPoint] {
        var coordinates = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&coordinates, range: NSRange(location: 0, length: pointCount))
        return coordinates.map { WalkPoint(latitude: $0.latitude, longitude: $0.longitude) }
    }
}
