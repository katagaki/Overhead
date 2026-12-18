import Foundation
import ActivityKit
import SwiftUI
import Backbone

// MARK: - Live Activity Attributes

struct TrainJourneyAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var progress: Double
        var currentStationIndex: Int?
        // Segment target; valid between stations, nil once arrived.
        var nextStationIndex: Int?
        var nextStationName: String
        var nextStationNameEn: String
        var delayMinutes: Int
        var estimatedArrivalTimestamp: Double
        var statusRaw: String
        var trackingModeRaw: String          // "GPS", "Timetable", "Blended"
        var lastRefreshTimestamp: Double
        // Delay-adjusted; drives timer-based views while the app is suspended.
        var departureTimestamp: Double
        var segmentStartTimestamp: Double
        var nextStationArrivalTimestamp: Double
        var platformHint: String? = nil

        var status: TrainPositionState.Status {
            TrainPositionState.Status(rawValue: statusRaw) ?? .onTime
        }

        var isDelayed: Bool { delayMinutes > 0 }

        var isTimetableMode: Bool { trackingModeRaw == "Timetable" }

        var estimatedArrival: Date {
            Date(timeIntervalSince1970: estimatedArrivalTimestamp)
        }

        var departure: Date {
            Date(timeIntervalSince1970: departureTimestamp)
        }

        /// Timer interval covering the scheduled ride, clamped to stay valid.
        var journeyInterval: ClosedRange<Date> {
            let start = departure
            let end = max(estimatedArrival, start.addingTimeInterval(60))
            return start...end
        }

        /// Timer interval of the current segment (to the next station).
        var segmentInterval: ClosedRange<Date> {
            let start = Date(timeIntervalSince1970: segmentStartTimestamp)
            let end = max(Date(timeIntervalSince1970: nextStationArrivalTimestamp),
                          start.addingTimeInterval(1))
            return start...end
        }

        var lastRefresh: Date {
            Date(timeIntervalSince1970: lastRefreshTimestamp)
        }
    }

    struct LegLine: Codable, Hashable {
        let stationIndex: Int
        let lineSymbol: String
        let lineColorHex: String
        let lineName: String
        let lineNameEn: String
    }

    let lineName: String
    let lineNameEn: String
    let lineColorHex: String
    let lineSymbol: String
    let originName: String
    let originNameEn: String
    let destinationName: String
    let destinationNameEn: String
    let trainType: String
    let stationNames: [String]
    let stationNamesEn: [String]
    let stationCount: Int
    let stationStops: [Bool]  // false = express skip
    // Epoch seconds, no delay; skipped stations carry the previous stop's time.
    let stationTimes: [Double]
    let stationCodes: [String]  // empty where a station has no code
    let stationColors: [String]  // through-service stops keep their own line's color
    let legLines: [LegLine]

    var destinationCode: String { stationCodes.last ?? "" }

    func stationColorHex(at index: Int?) -> String {
        guard let idx = index, stationColors.indices.contains(idx) else {
            return lineColorHex
        }
        return stationColors[idx]
    }

    var destinationColorHex: String { stationColors.last ?? lineColorHex }

    func currentLeg(nextIndex: Int?) -> LegLine? {
        guard !legLines.isEmpty else { return nil }
        let next = max(nextIndex ?? stationCount, 1)
        return legLines.last { $0.stationIndex < next } ?? legLines.first
    }

    func upcomingTransfer(nextIndex: Int?) -> LegLine? {
        guard let next = nextIndex else { return nil }
        return legLines.first { $0.stationIndex > 0 && $0.stationIndex >= max(next, 1) }
    }
}

// MARK: - Live Activity Manager

/// One per journey session; several activities can run at once.
final class LiveActivityManager {

    private(set) var currentActivity: Activity<TrainJourneyAttributes>?
    private var lastDelayFetchTime = Date()
    // Scheduled departure/arrival (pre-delay); drives the self-updating timer interval.
    private var scheduledDeparture: Date?
    private var scheduledArrival: Date?
    // Scheduled time per station (aligned with stationNames); drives the per-segment countdown.
    private var stationTimes: [Date] = []
    private var stationCount = 0
    private var activeJourney: Journey?
    // Last pushed state with progress snapped to stations; the bar itself is timer-driven.
    private var lastSentKey: TrainJourneyAttributes.ContentState?

    var hasActiveActivity: Bool { currentActivity != nil }

    /// Lets Siri say tracking stopped with the app, rather than that none was started.
    static var endedLeftoversAtLaunch = false

    // Journeys do not survive a relaunch, so activities from a killed run have nothing behind them.
    static func endLeftoverActivities() {
        let leftovers = Activity<TrainJourneyAttributes>.activities
        endedLeftoversAtLaunch = !leftovers.isEmpty
        #if DEBUG
        NSLog("[OverheadLA] ending %d leftover activities", leftovers.count)
        #endif
        for activity in leftovers {
            Task {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    func startActivity(
        journey: Journey,
        positionState: TrainPositionState,
        lineColorHex: String,
        legLines: [TrainJourneyAttributes.LegLine] = []
    ) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // Self-advancing views are schedule-driven; need journey times.
        guard journey.hasSchedule else { return }

        let stations = journey.journeyStations
        let timetableIds = Set(journey.journeyTimetable.map(\.stationId))
        let stationStops = stations.map { timetableIds.contains($0.id) }

        // Each station keeps its own line's color (matches the in-app LCD views).
        let stationColors = stations.map {
            StaticTrainData.line(containingStationId: $0.id)?.trainLine.colorHex ?? lineColorHex
        }

        // A one-seat ride stays on the journey line the whole way.
        let resolvedLegLines = legLines.isEmpty
            ? [TrainJourneyAttributes.LegLine(
                stationIndex: 0,
                lineSymbol: journey.line.lineSymbol,
                lineColorHex: lineColorHex,
                lineName: journey.line.name,
                lineNameEn: journey.line.nameEn
            )]
            : legLines

        lastDelayFetchTime = Date()
        (scheduledDeparture, scheduledArrival) = journey.scheduledTimes
        stationTimes = journey.scheduledStationTimes
        activeJourney = journey
        stationCount = stations.count

        let attributes = TrainJourneyAttributes(
            lineName: journey.line.name,
            lineNameEn: journey.line.nameEn,
            lineColorHex: lineColorHex,
            lineSymbol: journey.line.lineSymbol,
            originName: stations.first?.name ?? "",
            originNameEn: stations.first?.nameEn ?? "",
            destinationName: stations.last?.name ?? "",
            destinationNameEn: stations.last?.nameEn ?? "",
            trainType: journey.service.trainType.localizedDisplayName,
            stationNames: stations.map(\.name),
            stationNamesEn: stations.map(\.nameEn),
            stationCount: stations.count,
            stationStops: stationStops,
            stationTimes: stationTimes.map(Self.timestamp),
            stationCodes: stations.map(\.stationCode),
            stationColors: stationColors,
            legLines: resolvedLegLines
        )

        let state = contentState(from: positionState)
        lastSentKey = dedupeKey(for: state)

        do {
            let content = ActivityContent(state: state, staleDate: staleDate(for: state))
            currentActivity = try Activity.request(
                attributes: attributes,
                content: content,
                pushType: nil  // No server — all updates are local
            )
        } catch {
            print("Failed to start Live Activity: \(error)")
        }
    }

    func updateActivity(positionState: TrainPositionState) {
        guard let activity = currentActivity else { return }
        let state = contentState(from: positionState)
        let key = dedupeKey(for: state)
        guard key != lastSentKey else { return }
        lastSentKey = key
        let content = ActivityContent(state: state, staleDate: staleDate(for: state))

        Task {
            await activity.update(content)
        }
    }

    /// Views only read progress to mark passed stops, so sub-station changes
    /// are not worth waking the widget extension for.
    private func dedupeKey(for state: TrainJourneyAttributes.ContentState) -> TrainJourneyAttributes.ContentState {
        var key = state
        let segments = Double(max(stationCount - 1, 1))
        key.progress = ((state.progress + 0.01) * segments).rounded(.down)
        return key
    }

    // Timer-driven views self-advance, so it only goes stale well past arrival.
    private func staleDate(for state: TrainJourneyAttributes.ContentState) -> Date {
        max(state.estimatedArrival.addingTimeInterval(600), Date().addingTimeInterval(600))
    }

    func markDelayRefreshed() {
        lastDelayFetchTime = Date()
    }

    /// The returned task finishes once the system has taken the end.
    @discardableResult
    func endActivity() -> Task<Void, Never>? {
        guard let activity = currentActivity else { return nil }
        let finalState = TrainJourneyAttributes.ContentState(
            progress: 1.0,
            currentStationIndex: nil,
            nextStationIndex: nil,
            nextStationName: "",
            nextStationNameEn: "",
            delayMinutes: 0,
            estimatedArrivalTimestamp: Date().timeIntervalSince1970,
            statusRaw: TrainPositionState.Status.arrived.rawValue,
            trackingModeRaw: "Timetable",
            lastRefreshTimestamp: Date().timeIntervalSince1970,
            departureTimestamp: scheduledDeparture.map(Self.timestamp) ?? Date().timeIntervalSince1970,
            segmentStartTimestamp: Date().timeIntervalSince1970,
            nextStationArrivalTimestamp: Date().timeIntervalSince1970
        )
        let content = ActivityContent(state: finalState, staleDate: nil)
        let ending = Task {
            // Remove immediately rather than leaving the arrived state on the lock screen.
            await activity.end(content, dismissalPolicy: .immediate)
        }
        currentActivity = nil
        scheduledDeparture = nil
        scheduledArrival = nil
        activeJourney = nil
        stationTimes = []
        stationCount = 0
        lastSentKey = nil
        return ending
    }

    /// The widget runs on the system clock, not the rail clock.
    private static func timestamp(_ date: Date) -> TimeInterval {
        RailClock.real(date).timeIntervalSince1970
    }

    private func platformHint(_ state: TrainPositionState) -> String? {
        guard let journey = activeJourney, state.status != .arrived else { return nil }
        let path = journey.journeyStations
        let index = state.segmentTo
        guard path.indices.contains(index), path[index].name == state.nextStationName else { return nil }
        let id = path[index].id
        let leg = journey.displayLegIndex(at: state)
        if index == 0 {
            return journey.boardingTrack(leg: leg).map { String(localized: "Journey.Platform \($0)") }
        }
        return journey.platformArrival(at: id, leg: leg)?.arrivalLabel
    }

    private func contentState(from state: TrainPositionState) -> TrainJourneyAttributes.ContentState {
        let delaySeconds = TimeInterval(state.delayMinutes * 60)
        let departure = (scheduledDeparture ?? RailClock.now).addingTimeInterval(delaySeconds)

        // Delay-adjusted segment window; the next-station countdown runs off these fixed dates.
        var segmentStart = departure
        var nextArrival = (scheduledArrival ?? RailClock.now).addingTimeInterval(delaySeconds)
        if stationTimes.indices.contains(state.segmentFrom),
           stationTimes.indices.contains(state.segmentTo) {
            segmentStart = stationTimes[state.segmentFrom].addingTimeInterval(delaySeconds)
            nextArrival = stationTimes[state.segmentTo].addingTimeInterval(delaySeconds)
        }

        return .init(
            progress: state.progress,
            currentStationIndex: state.currentStationIndex,
            nextStationIndex: state.status == .arrived ? nil : state.segmentTo,
            nextStationName: state.nextStationName,
            nextStationNameEn: state.nextStationNameEn,
            delayMinutes: state.delayMinutes,
            estimatedArrivalTimestamp: Self.timestamp(state.estimatedArrival),
            statusRaw: state.status.rawValue,
            trackingModeRaw: state.trackingModeRaw,
            lastRefreshTimestamp: lastDelayFetchTime.timeIntervalSince1970,
            departureTimestamp: Self.timestamp(departure),
            segmentStartTimestamp: Self.timestamp(segmentStart),
            nextStationArrivalTimestamp: Self.timestamp(nextArrival),
            platformHint: platformHint(state)
        )
    }

}
