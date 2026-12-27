import Foundation

// MARK: - Walk Path

public struct WalkPoint: Equatable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    private static let metersPerDegree = 111_194.92664455873

    /// East and north meters from `self`; accurate enough over walking distances.
    public func offset(to other: WalkPoint) -> (east: Double, north: Double) {
        let scale = cos((latitude + other.latitude) * 0.5 * .pi / 180)
        return ((other.longitude - longitude) * Self.metersPerDegree * scale,
                (other.latitude - latitude) * Self.metersPerDegree)
    }

    public func distance(to other: WalkPoint) -> Double {
        let (east, north) = offset(to: other)
        return (east * east + north * north).squareRoot()
    }
}

/// A walking route as one line on the ground, split into the steps between turns.
public struct WalkPath: Equatable, Sendable {

    @frozen public enum Turn: String, Sendable {
        case straight, slightLeft, left, slightRight, right, uTurn

        /// Degrees clockwise from the way you were heading.
        public init(degrees: Double) {
            var angle = degrees.truncatingRemainder(dividingBy: 360)
            if angle > 180 { angle -= 360 }
            if angle < -180 { angle += 360 }
            switch abs(angle) {
            case ..<25: self = .straight
            case ..<55: self = angle < 0 ? .slightLeft : .slightRight
            case ..<160: self = angle < 0 ? .left : .right
            default: self = .uTurn
            }
        }
    }

    public struct Step: Equatable, Sendable {
        /// What to do at the end of this step, which is where MapKit's wording applies.
        public let instruction: String
        /// The turn made where this step ends; straight on the last one.
        public let turn: Turn
        /// Meters along the path.
        public let start: Double
        public let end: Double
        public var length: Double { end - start }
    }

    public struct Position: Equatable, Sendable {
        /// Meters along the path to the nearest point on it, and how far off that point is.
        public let along: Double
        public let offset: Double
    }

    public let points: [WalkPoint]
    public let steps: [Step]
    public let length: Double
    private let distances: [Double]

    /// Nil when the steps cover no ground.
    public init?(steps source: [(instruction: String, points: [WalkPoint])]) {
        var points: [WalkPoint] = []
        var distances: [Double] = []
        var starts: [(instruction: String, index: Int)] = []
        for step in source {
            let before = points.count
            for point in step.points {
                guard let last = points.last else {
                    points.append(point)
                    distances.append(0)
                    continue
                }
                let hop = last.distance(to: point)
                guard hop > 0.5 else { continue }
                points.append(point)
                distances.append(distances[distances.count - 1] + hop)
            }
            // A step with no length is only the "start" or "arrive" marker.
            if points.count > max(before, 1) {
                starts.append((step.instruction, max(before - 1, 0)))
            }
        }
        guard points.count > 1, let length = distances.last else { return nil }
        self.points = points
        self.distances = distances
        self.length = length
        steps = starts.enumerated().map { position, start in
            let isLast = position + 1 == starts.count
            let end = isLast ? points.count - 1 : starts[position + 1].index
            let nextEnd = position + 2 < starts.count ? starts[position + 2].index : points.count - 1
            return Step(
                instruction: start.instruction,
                turn: isLast ? .straight : Self.turn(at: end, within: start.index...nextEnd,
                                                    points: points, distances: distances),
                start: distances[start.index],
                end: distances[end]
            )
        }
    }

    private static func turn(at index: Int, within bounds: ClosedRange<Int>,
                             points: [WalkPoint], distances: [Double]) -> Turn {
        let corner = distances[index]
        func turn(over reach: Double, minimumSpan: Double = 0) -> Turn {
            let before = point(at: corner - reach, within: bounds.lowerBound...index, points: points, distances: distances)
            let after = point(at: corner + reach, within: index...bounds.upperBound, points: points, distances: distances)
            guard before.distance(to: points[index]) >= minimumSpan,
                  after.distance(to: points[index]) >= minimumSpan else { return .straight }
            return Turn(degrees: heading(points[index], after) - heading(before, points[index]))
        }
        // Recover a sharp turn hidden by a bend, but only when both short headings span enough ground.
        let smoothed = turn(over: 12)
        guard smoothed == .straight else { return smoothed }
        let close = turn(over: 5, minimumSpan: 4)
        return close == .left || close == .right ? close : smoothed
    }

    private static func heading(_ from: WalkPoint, _ to: WalkPoint) -> Double {
        let (east, north) = from.offset(to: to)
        return atan2(east, north) * 180 / .pi
    }

    /// The nearest point on the path. Where the path passes close to itself, the
    /// stretch nearest `previous` wins, so a walker does not jump ahead.
    public func position(of point: WalkPoint, previous: Double? = nil) -> Position {
        var best = Position(along: 0, offset: .infinity)
        var bestCost = Double.infinity
        for index in 1..<points.count {
            let a = points[index - 1]
            let segment = a.offset(to: points[index])
            let target = a.offset(to: point)
            let square = segment.east * segment.east + segment.north * segment.north
            let t = square == 0 ? 0 : max(0, min(1, (target.east * segment.east + target.north * segment.north) / square))
            let east = target.east - t * segment.east
            let north = target.north - t * segment.north
            let offset = (east * east + north * north).squareRoot()
            let along = distances[index - 1] + t * (distances[index] - distances[index - 1])
            let cost = offset + (previous.map { abs(along - $0) * 0.1 } ?? 0)
            if cost < bestCost {
                bestCost = cost
                best = Position(along: along, offset: offset)
            }
        }
        return best
    }

    public func stepIndex(at along: Double) -> Int {
        steps.lastIndex { $0.start <= along + 0.5 } ?? 0
    }

    /// The step ending at the next corner and the meters left to it; nil on the last step.
    public func nextTurn(after along: Double) -> (step: Step, distance: Double)? {
        let index = stepIndex(at: along)
        guard index < steps.count - 1 else { return nil }
        return (steps[index], max(0, steps[index].end - along))
    }

    public func point(at along: Double) -> WalkPoint {
        Self.point(at: along, within: 0...(points.count - 1), points: points, distances: distances)
    }

    private static func point(at along: Double, within bounds: ClosedRange<Int>,
                              points: [WalkPoint], distances: [Double]) -> WalkPoint {
        guard along > distances[bounds.lowerBound] else { return points[bounds.lowerBound] }
        guard let index = bounds.first(where: { distances[$0] >= along }) else { return points[bounds.upperBound] }
        let t = (along - distances[index - 1]) / (distances[index] - distances[index - 1])
        let a = points[index - 1], b = points[index]
        return WalkPoint(latitude: a.latitude + t * (b.latitude - a.latitude),
                         longitude: a.longitude + t * (b.longitude - a.longitude))
    }
}

// MARK: - Boarding Detector

/// Decides from location fixes when someone walking to a station has got there,
/// or has already left it by train.
public struct BoardingDetector: Sendable {
    public struct Fix: Sendable {
        public let distance: Double
        public let accuracy: Double
        public let speed: Double
        public let date: Date

        public init(distance: Double, accuracy: Double, speed: Double, date: Date) {
            self.distance = distance
            self.accuracy = accuracy
            self.speed = speed
            self.date = date
        }
    }

    public static let stationRadius: Double = 100
    /// Losing the signal this close usually means having gone underground.
    public static let undergroundRadius: Double = 350
    public static let staleness: TimeInterval = 45
    private static let dwell: TimeInterval = 8
    private static let usableAccuracy: Double = 100
    /// Meters per second; faster than anyone walks.
    private static let ridingSpeed: Double = 6

    private let startedAt: Date
    private var firstDistance: Double?
    private var lastFix: Fix?
    private var atStationSince: Date?
    private var hasReachedStation = false

    public init(startedAt: Date) {
        self.startedAt = startedAt
    }

    public mutating func add(_ fix: Fix) {
        guard fix.accuracy >= 0, fix.accuracy <= Self.usableAccuracy else { return }
        if firstDistance == nil { firstDistance = fix.distance }
        lastFix = fix
        if fix.distance <= Self.stationRadius {
            if atStationSince == nil { atStationSince = fix.date }
            hasReachedStation = true
        } else {
            atStationSince = nil
        }
    }

    /// `departure` is the first train's, nil without a timetable; `walk` is how long the walk should take.
    public func isAtStation(at now: Date, departure: Date?, walk: TimeInterval) -> Bool {
        if let atStationSince, now.timeIntervalSince(atStationSince) >= Self.dwell { return true }
        // Straight onto a waiting train.
        if hasReachedStation, let lastFix, lastFix.speed >= Self.ridingSpeed { return true }

        let isStale = now.timeIntervalSince(lastFix?.date ?? startedAt) >= Self.staleness
        if isStale, let lastFix, lastFix.distance <= Self.undergroundRadius { return true }

        let isDue = departure.map { now >= $0 } ?? (now.timeIntervalSince(startedAt) >= walk)
        guard isDue else { return false }
        guard let lastFix, !isStale else { return isStale }
        guard departure != nil else { return false }
        return lastFix.speed >= Self.ridingSpeed || lastFix.distance >= (firstDistance ?? 0) + 300
    }
}
