import Foundation
import AppIntents
import Backbone

@available(iOS 27.3, *)
enum SiriIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noJourney
    case trackingStopped
    case noRoute
    case noTrainToday
    case noMoreTrainsOnRoute
    case noTimetable
    case noStatusPage
    case unknownStation
    case unknownFavorite
    case noMoreTrains

    /// A journey whose Live Activity outlived the app was ended at relaunch.
    @MainActor
    static var noJourneyRunning: SiriIntentError {
        LiveActivityManager.endedLeftoversAtLaunch ? .trackingStopped : .noJourney
    }

    init(_ failure: StartFailure) {
        switch failure {
        case .noTimetable: self = .noTimetable
        case .noTrain: self = .noTrainToday
        case .noMoreTrainsToday: self = .noMoreTrainsOnRoute
        case .noRoute: self = .noRoute
        }
    }

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noJourney: "Intent.Error.NoJourney"
        case .trackingStopped: "Intent.Error.TrackingStopped"
        case .noRoute: "Intent.Error.NoRoute"
        case .noTrainToday: "Intent.Error.NoTrainToday"
        case .noMoreTrainsOnRoute: "Intent.Error.NoMoreTrainsOnRoute"
        case .noTimetable: "Intent.Error.NoTimetable"
        case .noStatusPage: "Intent.Error.NoStatusPage"
        case .unknownStation: "Intent.Error.UnknownStation"
        case .unknownFavorite: "Intent.Error.UnknownFavorite"
        case .noMoreTrains: "Intent.Error.NoMoreTrains"
        }
    }
}

// MARK: - Journey status

@available(iOS 27.3, *)
@AppIntent(.tool)
struct GetJourneyStatusIntent {
    static let title: LocalizedStringResource = "Intent.JourneyStatus.Title"
    static let description = IntentDescription(
        "Intent.JourneyStatus.Description",
        searchKeywords: ["Intent.Keyword.Arrive", "Intent.Keyword.Delay", "Intent.Keyword.Platform",
                         "Intent.Keyword.Transfer", "Intent.Keyword.LiveActivity"]
    )
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .background

    @Dependency var viewModel: JourneyViewModel

    @MainActor
    func perform() async throws -> some ReturnsValue<JourneyStatusEntity> {
        guard let session = viewModel.pipSession ?? viewModel.sessions.last(where: \.isStarted) else {
            throw SiriIntentError.noJourneyRunning
        }
        return .result(value: JourneyStatusEntity(session: session))
    }
}

@available(iOS 27.3, *)
extension JourneyStatusEntity {
    @MainActor
    init(session: JourneySession) {
        self.init()
        let journey = session.journey
        let stations = journey.journeyStations
        let times = journey.scheduledStationTimes
        let state = session.positionState
        let delayMinutes = state?.delayMinutes ?? 0
        let delay = TimeInterval(delayMinutes * 60)
        let hasTimes = journey.hasSchedule && times.count == stations.count && !stations.isEmpty
        let lastIndex = max(stations.count - 1, 0)
        let nextIndex = min(state?.segmentTo ?? 0, lastIndex)

        let leg = session.legLines.last { $0.stationIndex < max(nextIndex, 1) }
        line = leg.map { LocalizedText(ja: $0.lineName, en: $0.lineNameEn).localized }
            ?? journey.line.localizedName
        destination = stations.last?.localizedName ?? ""
        arrival = state?.estimatedArrival ?? (hasTimes ? times[lastIndex] : nil)
        self.delayMinutes = delayMinutes
        delayMeasured = session.trackingMode == .gps || session.trackingMode == .blended
        hasArrived = session.hasArrived || state?.status == .arrived
        if stations.indices.contains(nextIndex) {
            nextStation = stations[nextIndex].localizedName
            nextStationArrival = hasTimes ? times[nextIndex].addingTimeInterval(delay) : nil
        }
        if let transfer = session.upcomingTransfer {
            transferStation = transfer.station.localizedName
            transferLine = transfer.line?.localizedName
            transferTime = transfer.time
        }
        boardingPlatform = Self.nextBoardingPlatform(
            stations: stations, times: hasTimes ? times : [],
            transferIds: Set(journey.transferStationIds),
            from: state.map { $0.currentStationIndex ?? $0.segmentFrom } ?? 0
        )
    }

    /// The origin's platform before the train leaves, then each transfer's: the
    /// platform on the line about to be boarded, which follows the arrival entry.
    private static func nextBoardingPlatform(
        stations: [Station], times: [Date], transferIds: Set<String>, from current: Int
    ) -> String? {
        guard stations.count > 1, times.count == stations.count else { return nil }
        let boardingIndices = [0] + stations.indices.dropLast().filter {
            $0 > 0 && transferIds.contains(stations[$0].id)
        }.map { $0 + 1 }
        for index in boardingIndices where index >= current && index + 1 < stations.count {
            let station = stations[index]
            guard let line = StaticTrainData.line(containingStationId: station.id, on: times[index]) else { continue }
            return line.boardingPlatform(atStationId: station.id,
                                         nextStationId: stations[index + 1].id,
                                         departureAt: times[index])
        }
        return nil
    }
}

// MARK: - Service status

@available(iOS 27.3, *)
@AppIntent(.tool)
struct OpenServiceStatusIntent {
    static let title: LocalizedStringResource = "Intent.ServiceStatus.Title"
    static let description = IntentDescription(
        "Intent.ServiceStatus.Description",
        searchKeywords: ["Intent.Keyword.Delay", "Intent.Keyword.Suspended", "Intent.Keyword.ServiceStatus"]
    )
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Intent.ServiceStatus.Line", description: "Intent.ServiceStatus.Line.Description")
    var line: LineEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Intent.ServiceStatus.Summary \(\.$line)")
    }

    @Dependency var viewModel: JourneyViewModel

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        let session = viewModel.pipSession ?? viewModel.sessions.last(where: \.isStarted)
        guard let lineId = line?.id ?? session.map(Self.currentLineId) else { throw SiriIntentError.noJourney }
        guard let info = viewModel.delayCheckInfo(for: lineId) else { throw SiriIntentError.noStatusPage }
        let english = info.statusPageURLEn
        let text = LocalizedText(ja: info.statusPageURL, en: english).localized
        guard let url = URL(string: text.isEmpty ? info.statusPageURL : text) else {
            throw SiriIntentError.noStatusPage
        }
        return .result(opensIntent: OpenURLIntent(url))
    }

    /// Station ids belong to one line each, so the stop ahead names the line being ridden.
    @MainActor
    private static func currentLineId(_ session: JourneySession) -> String {
        let stations = session.journey.journeyStations
        let index = session.positionState.map { $0.currentStationIndex ?? $0.segmentTo } ?? 0
        guard stations.indices.contains(index),
              let line = StaticTrainData.line(containingStationId: stations[index].id)
        else { return session.journey.line.id }
        return line.id
    }
}

// MARK: - Start

@available(iOS 27.3, *)
@AppIntent(.tool)
struct StartJourneyIntent {
    static let title: LocalizedStringResource = "Intent.StartJourney.Title"
    static let description = IntentDescription(
        "Intent.StartJourney.Description",
        searchKeywords: ["Intent.Keyword.Commute", "Intent.Keyword.LiveActivity", "Intent.Keyword.Track"]
    )
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Intent.StartJourney.Origin", description: "Intent.StartJourney.Origin.Description")
    var origin: StationEntity

    @Parameter(title: "Intent.StartJourney.Destination", description: "Intent.StartJourney.Destination.Description")
    var destination: StationEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Intent.StartJourney.Summary \(\.$origin) \(\.$destination)")
    }

    @Dependency var viewModel: JourneyViewModel

    @MainActor
    func perform() async throws -> some ReturnsValue<JourneyStatusEntity> {
        await viewModel.loadLines()
        guard let from = SiriJourneyStarter.station(origin.id, in: viewModel),
              let to = SiriJourneyStarter.station(destination.id, in: viewModel)
        else { throw SiriIntentError.unknownStation }

        let candidate: TrainCandidate?
        if JourneyMode.current.ignoresTimetable {
            candidate = await viewModel.searchRouteOptions(
                stations: [from, to], transferMinutes: StaticTrainData.transferBufferMinutes
            ).first
        } else {
            candidate = await viewModel.searchTrainCandidates(
                stations: [from, to], anchor: .departure(RailClock.now), rollingOverToNextDay: true
            ).first
        }
        guard let candidate else { throw SiriIntentError.noRoute }
        try await SiriJourneyStarter.confirmReplacing(in: viewModel, intent: self)
        let before = Set(viewModel.sessions.map(\.id))
        viewModel.startJourney(candidate: candidate)
        return .result(value: try SiriJourneyStarter.startNewSession(in: viewModel, excluding: before))
    }
}

@available(iOS 27.3, *)
@AppIntent(.tool)
struct StartFavoriteJourneyIntent {
    static let title: LocalizedStringResource = "Intent.StartFavorite.Title"
    static let description = IntentDescription(
        "Intent.StartFavorite.Description",
        searchKeywords: ["Intent.Keyword.Commute", "Intent.Keyword.Home", "Intent.Keyword.Work"]
    )
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Intent.StartFavorite.Favorite", description: "Intent.StartFavorite.Favorite.Description")
    var favorite: FavoriteRouteEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Intent.StartFavorite.Summary \(\.$favorite)")
    }

    @Dependency var viewModel: JourneyViewModel

    @MainActor
    func perform() async throws -> some ReturnsValue<JourneyStatusEntity> {
        await viewModel.loadLines()
        guard let place = SavedPlaceStore.load().first(where: { $0.id == favorite.id }) else {
            throw SiriIntentError.unknownFavorite
        }
        guard let resolved = FavoriteDeparture.resolve(place, lines: viewModel.availableLines) else {
            throw SiriIntentError.noRoute
        }
        let plan: FavoriteDeparture.Plan
        switch await FavoriteDeparture.plan(place, resolved: resolved, viewModel: viewModel) {
        case .success(let planned): plan = planned
        case .failure(let failure): throw SiriIntentError(failure)
        }
        try await SiriJourneyStarter.confirmReplacing(in: viewModel, intent: self)
        let before = Set(viewModel.sessions.map(\.id))
        switch plan {
        case .candidate(let candidate): viewModel.startJourney(candidate: candidate)
        case .session(let session): viewModel.startJourney(prepared: session)
        }
        return .result(value: try SiriJourneyStarter.startNewSession(in: viewModel, excluding: before))
    }
}

@available(iOS 27.3, *)
@MainActor
enum SiriJourneyStarter {

    static func station(_ id: String, in viewModel: JourneyViewModel) -> Station? {
        let members = Set(SiriCatalog.snapshot.station(for: id)?.memberIds ?? [id])
        for line in viewModel.availableLines {
            if let station = line.stations.first(where: { members.contains($0.id) }) { return station }
        }
        return nil
    }

    /// Asked once the route is known, so a failed lookup leaves the current journey running.
    static func confirmReplacing(in viewModel: JourneyViewModel, intent: some AppIntent) async throws {
        guard let focused = viewModel.focusedSession, focused.isStarted else { return }
        try await intent.requestConfirmation(
            actionName: .start,
            dialog: IntentDialog("Intent.StartJourney.ConfirmReplace")
        )
        viewModel.stopJourney(focused)
    }

    /// Starting leaves a preview; Siri was asked to ride, so tracking begins straight away.
    static func startNewSession(in viewModel: JourneyViewModel, excluding before: Set<UUID>) throws -> JourneyStatusEntity {
        if let failure = viewModel.startFailure { throw SiriIntentError(failure) }
        guard let session = viewModel.sessions.last(where: { !before.contains($0.id) }) else {
            throw SiriIntentError.noRoute
        }
        if !session.isStarted { viewModel.start(session) }
        return JourneyStatusEntity(session: session)
    }
}

// MARK: - End

@available(iOS 27.3, *)
@AppIntent(.tool)
struct EndJourneyIntent {
    static let title: LocalizedStringResource = "Intent.EndJourney.Title"
    static let description = IntentDescription(
        "Intent.EndJourney.Description",
        searchKeywords: ["Intent.Keyword.Stop", "Intent.Keyword.LiveActivity"]
    )
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .background

    @Dependency var viewModel: JourneyViewModel

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let started = viewModel.sessions.filter(\.isStarted)
        guard let only = started.first else { throw SiriIntentError.noJourneyRunning }
        let destination = only.journey.journeyStations.last?.localizedName ?? ""
        try await requestConfirmation(dialog: started.count == 1
            ? IntentDialog("Intent.EndJourney.Confirm \(destination)")
            : IntentDialog("Intent.EndJourney.ConfirmAll \(started.count)"))
        viewModel.stopAllJourneys()
        return .result(dialog: "Intent.EndJourney.Done")
    }
}
