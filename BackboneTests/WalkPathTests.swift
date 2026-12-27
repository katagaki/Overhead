import Foundation
import Testing
@testable import Backbone

@Suite("Walking directions")
struct WalkPathTests {
    /// Meters east and north of a corner in Tokyo.
    private func point(_ east: Double, _ north: Double) -> WalkPoint {
        let latitude = 35.68
        return WalkPoint(latitude: latitude + north / 111_194.93,
                         longitude: 139.76 + east / (111_194.93 * cos(latitude * .pi / 180)))
    }

    /// 100 m north, 200 m east, then 50 m south, with MapKit's zero-length first step.
    private var path: WalkPath {
        WalkPath(steps: [
            ("", [point(0, 0)]),
            ("Turn right", [point(0, 0), point(0, 100)]),
            ("Turn right again", [point(0, 100), point(200, 100)]),
            ("Arrive", [point(200, 100), point(200, 50)]),
        ])!
    }

    @Test func stepsMeasureTheGroundTheyCover() {
        #expect(path.steps.map(\.instruction) == ["Turn right", "Turn right again", "Arrive"])
        #expect(path.steps.map { Int($0.length.rounded()) } == [100, 200, 50])
        #expect(Int(path.length.rounded()) == 350)
    }

    @Test func turnsComeFromTheShapeOfThePath() {
        #expect(path.steps.map(\.turn) == [.right, .right, .straight])
        let left = WalkPath(steps: [("", [point(0, 0), point(0, 50)]), ("", [point(0, 50), point(-50, 50)])])
        #expect(left?.steps.first?.turn == .left)
        #expect(WalkPath.Turn(degrees: 350) == .straight)
        #expect(WalkPath.Turn(degrees: -40) == .slightLeft)
        #expect(WalkPath.Turn(degrees: 180) == .uTurn)
    }

    @Test(arguments: [6.0, 11.0, 12.0, 13.0, 20.0])
    func adjacentTurnsStayDistinct(separation: Double) throws {
        for side in [-1.0, 1.0] {
            let offset = side * separation
            let a = point(0, 0), b = point(0, 100), c = point(offset, 100), d = point(offset, 200)
            let route = try #require(WalkPath(steps: [
                ("First", [a, b]),
                ("Second", [b, point(offset / 2, 100), c]),
                ("Arrive", [c, d])
            ]))
            let first = try #require(route.nextTurn(after: 30))
            #expect(first.step.turn == (side < 0 ? .left : .right))
            #expect(abs(first.distance - 70) < 0.1)
            let second = try #require(route.nextTurn(after: 100))
            #expect(second.step.turn == (side < 0 ? .right : .left))
            #expect(abs(second.distance - separation) < 0.1)
            #expect(route.nextTurn(after: 100 + separation) == nil)
        }
    }

    @Test func roundedCornerUsesNearbyHeadings() throws {
        let route = try #require(WalkPath(steps: [
            ("Right", [point(0, 0), point(0, 98), point(1, 99)]),
            ("Arrive", [point(1, 99), point(2, 100), point(100, 100)])
        ]))
        #expect(route.steps.first?.turn == .right)
    }

    @Test func shortBendWithinOneStepDoesNotCancelTheTurn() throws {
        for side in [-1.0, 1.0] {
            let corner = point(22.5, side * 4)
            let route = try #require(WalkPath(steps: [
                ("Turn", [point(0, 0), point(20, 0), point(22, side * 3), corner]),
                ("Arrive", [corner, point(90, side * 4)])
            ]))
            #expect(route.steps.first?.turn == (side > 0 ? .right : .left))
        }
    }

    @Test func tinyJogDoesNotCreateATurn() throws {
        let route = try #require(WalkPath(steps: [
            ("Straight", [point(0, 0), point(0, 50)]),
            ("Arrive", [point(0, 50), point(3, 50), point(3, 100)])
        ]))
        #expect(route.steps.first?.turn == .straight)
    }

    @Test func positionFollowsTheWalker() {
        let position = path.position(of: point(60, 110))
        #expect(abs(position.along - 160) < 1)
        #expect(abs(position.offset - 10) < 1)
        let next = path.nextTurn(after: position.along)
        #expect(next?.step.instruction == "Turn right again")
        #expect(abs((next?.distance ?? 0) - 140) < 1)
        #expect(path.nextTurn(after: 320) == nil)
    }

    @Test func aPathThatDoublesBackKeepsTheWalkerOnTheirStretch() {
        let there = WalkPath(steps: [("", [point(0, 0), point(0, 200), point(10, 200), point(10, 0)])])!
        #expect(there.position(of: point(6, 50), previous: 40).along < 60)
        #expect(there.position(of: point(4, 50), previous: 350).along > 340)
    }

    @Test func pathsWithoutLengthAreRejected() {
        #expect(WalkPath(steps: []) == nil)
        #expect(WalkPath(steps: [("", [point(0, 0), point(0, 0)])]) == nil)
    }
}

@Suite("Reaching the first station")
struct BoardingDetectorTests {
    private let start = Fixtures.jst(2026, 11, 21, 10, 0)

    private func fix(_ distance: Double, after seconds: TimeInterval,
                     speed: Double = 1.3, accuracy: Double = 10) -> BoardingDetector.Fix {
        .init(distance: distance, accuracy: accuracy, speed: speed, date: start.addingTimeInterval(seconds))
    }

    private func isAtStation(_ fixes: [BoardingDetector.Fix], after seconds: TimeInterval,
                             departure: TimeInterval? = 600) -> Bool {
        var detector = BoardingDetector(startedAt: start)
        fixes.forEach { detector.add($0) }
        return detector.isAtStation(at: start.addingTimeInterval(seconds),
                                    departure: departure.map { start.addingTimeInterval($0) }, walk: 480)
    }

    @Test func stayingNearTheStationCounts() {
        #expect(!isAtStation([fix(600, after: 0), fix(80, after: 300)], after: 302))
        #expect(isAtStation([fix(600, after: 0), fix(80, after: 300)], after: 309))
    }

    @Test func oneStrayFixDoesNot() {
        #expect(!isAtStation([fix(600, after: 0), fix(50, after: 10), fix(590, after: 12)], after: 20))
        #expect(!isAtStation([fix(600, after: 0), fix(50, after: 10, accuracy: 400)], after: 20))
    }

    @Test func losingTheSignalNearTheStationMeansUnderground() {
        #expect(!isAtStation([fix(250, after: 200)], after: 220))
        #expect(isAtStation([fix(250, after: 200)], after: 250))
        #expect(!isAtStation([fix(600, after: 200)], after: 250))
    }

    @Test func aMissedTrainKeepsTheDirections() {
        #expect(!isAtStation([fix(700, after: 0), fix(400, after: 610)], after: 612))
    }

    @Test func leavingByTrainEndsTheWalk() {
        #expect(isAtStation([fix(700, after: 0), fix(500, after: 610, speed: 18)], after: 612))
        #expect(isAtStation([fix(700, after: 0), fix(1100, after: 700)], after: 702))
    }

    @Test func hoppingStraightOnATrainEndsTheWalk() {
        #expect(isAtStation([fix(700, after: 0), fix(60, after: 300), fix(400, after: 303, speed: 15)], after: 304))
        #expect(!isAtStation([fix(700, after: 0), fix(400, after: 303, speed: 15)], after: 304))
    }

    @Test func withoutLocationTheTimetableDecides() {
        #expect(!isAtStation([], after: 590))
        #expect(isAtStation([], after: 600))
        #expect(!isAtStation([], after: 470, departure: nil))
        #expect(isAtStation([], after: 480, departure: nil))
    }
}
