import SwiftUI
import Backbone

// MARK: - Journey View (In-App, Vertical/Portrait)

struct JourneyView: View {
    @ObservedObject var viewModel: JourneyViewModel
    @ObservedObject var session: JourneySession
    @AppStorage(TrainLCDStyle.storageKey) private var lcdStyleRaw = TrainLCDStyle.joban.rawValue
    @AppStorage(TrainLCDOrientation.storageKey) private var lcdOrientationRaw = TrainLCDOrientation.left.rawValue
    @AppStorage(JourneyMode.storageKey) private var journeyMode = JourneyMode.hybrid
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.lcdClockPaused) private var parentClockPaused
    @Environment(\.openURL) private var openURL

    /// Carried with the presentation; `isPresented` would read a stale index.
    @State private var replanTarget: ReplanTarget?
    /// The tapped stop, held while the rider says what they want to do there.
    @State private var replanChoice: ReplanChoice?
    @State private var showingLocationNotice = false

    @State private var lcdVisible = true

    private var serviceNetwork: MetroServiceReport.Network? {
        guard scenePhase == .active, !parentClockPaused, session.isUnderWay else { return nil }
        switch TrainLCDStyle(stored: lcdStyleRaw) {
        case .tokyoMetro where session.journey.line.id == "Railway:TokyoMetro.Ginza": return .tokyoMetro
        case .rinkai, .rinkaiClassic, .keihinTohoku, .keihinTohokuNumbered: return .rinkai
        default: return nil
        }
    }

    private struct StatusRequest: Equatable {
        let lineID: String
        let network: MetroServiceReport.Network?
    }

    private var statusRequest: StatusRequest? {
        guard scenePhase == .active, !parentClockPaused, session.isUnderWay,
              let state = session.positionState, !session.journey.line.isCustom else { return nil }
        let leg = session.journey.displayLeg(at: state)?.journey ?? session.journey
        return StatusRequest(lineID: leg.line.id, network: serviceNetwork)
    }

    private struct ReplanTarget: Identifiable {
        let stationIndex: Int
        let mode: ReplanSheet.Mode
        var id: Int { stationIndex }
    }

    private struct ReplanChoice: Identifiable {
        let stationIndex: Int
        let stationName: String
        var id: Int { stationIndex }
    }

    private var lineColor: Color {
        session.currentLineColor
    }

    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()

            if let state = session.positionState {
                let journey = session.journey

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            walkSection(.toStation, state: state)
                                .padding(.top, 12)

                            VerticalLCDLine(
                                journey: journey,
                                state: state,
                                lineColor: lineColor,
                                selectedCar: session.lcdCarNumber,
                                operatorReports: session.operatorReports,
                                delayCause: session.currentDelay?.cause,
                                locationNotice: activeLocationNotice,
                                onSelectLocationNotice: { showingLocationNotice = true },
                                selectableIndices: Set(session.replanAnchors.map(\.stationIndex)),
                                onSelectStation: { index in
                                    let stations = journey.journeyStations
                                    guard stations.indices.contains(index) else { return }
                                    replanChoice = ReplanChoice(
                                        stationIndex: index,
                                        stationName: stations[index].localizedName
                                    )
                                },
                                lcdVisible: lcdVisible
                            )
                            .padding(.horizontal, 24)
                            .padding(.top, session.walkGuide?.toStation == nil ? 12 : 0)

                            walkSection(.fromStation, state: state)

                            Spacer(minLength: 40)
                        }
                    }
                    .safeAreaInset(edge: .top) {
                        lcd(journey: journey, state: state)
                        .onGeometryChange(for: Bool.self) { geometry in
                            geometry.size.height > 0 && geometry.size.width > 0
                        } action: { lcdVisible = $0 }
                        .environment(\.metroReports, session.metroReports)
                        .environment(\.rinkaiReports, session.rinkaiReports)
                        .task(id: statusRequest) {
                            session.operatorReports = []
                            if let request = statusRequest {
                                await session.watchOperatorStatus(lineID: request.lineID, network: request.network)
                            }
                        }
                        .environment(\.lcdClockPaused, parentClockPaused || scenePhase != .active)
                        .background {
                            if let guide = session.walkGuide {
                                Color.clear.modifier(WalkMapPreloader(guide: guide, style: TrainLCDStyle(stored: lcdStyleRaw),
                                                                      journey: journey, lineColor: lineColor))
                            }
                        }
                        // PiP docks here so restoring animates into the LCD.
                        .overlay {
                            if viewModel.pipSession?.id == session.id {
                                LCDPiPLayerHost()
                                    .frame(width: 1, height: 1)
                                    .allowsHitTesting(false)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                    }
                    .safeAreaInset(edge: .bottom) {
                        if session.trackingMode == .manual {
                            manualStationControl(journey: journey, state: state)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                        }
                    }
                    .onAppear {
                        if let idx = state.currentStationIndex {
                            withAnimation {
                                let path = journey.journeyStations
                                guard path.indices.contains(idx) else { return }
                                let changes = Set(journey.transferStationIds)
                                let start = path.indices.last { $0 <= idx && changes.contains(path[$0].id) } ?? 0
                                let target = idx == start || idx == path.count - 1 ? "station_\(idx)" : "leg_\(start)"
                                proxy.scrollTo(target, anchor: .center)
                            }
                        }
                    }
                }
            } else {
                emptyState
            }
        }
        .alert(
            Text(verbatim: replanChoice?.stationName ?? ""),
            isPresented: Binding(
                get: { replanChoice != nil },
                set: { if !$0 { replanChoice = nil } }
            ),
            presenting: replanChoice
        ) { choice in
            Button("Replan.Mode.Train") {
                replanTarget = ReplanTarget(stationIndex: choice.stationIndex, mode: .train)
            }
            Button("Replan.Mode.Destination") {
                replanTarget = ReplanTarget(stationIndex: choice.stationIndex, mode: .destination)
            }
            Button("Button.Cancel", role: .cancel) {}
        } message: { _ in
            Text("Replan.Choice.Message")
        }
        .alert(
            activeLocationNotice?.title ?? "",
            isPresented: $showingLocationNotice,
            presenting: activeLocationNotice
        ) { notice in
            switch notice {
            case .denied:
                Button("Button.OpenSettings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
            case .reduced:
                Button("Journey.Location.Reduced.Button") {
                    session.requestFullAccuracy()
                }
            }
            Button(role: .cancel) {}
        } message: { notice in
            Text(notice.message)
        }
        .sheet(item: $replanTarget) { target in
            ReplanSheet(
                viewModel: viewModel,
                session: session,
                initialAnchorIndex: target.stationIndex,
                mode: target.mode
            )
        }
    }

    // MARK: - LCD

    @ViewBuilder
    private func lcd(journey: Journey, state: TrainPositionState) -> some View {
        let style = TrainLCDStyle(stored: lcdStyleRaw)
        let orientation = TrainLCDOrientation(rawValue: lcdOrientationRaw) ?? .left
        if session.isWalking, let guide = session.walkGuide {
            WalkLCDView(guide: guide, style: style, journey: journey, lineColor: lineColor, orientation: orientation)
        } else {
            StyledTrainLCDView(
                style: style,
                journey: journey,
                state: state,
                lineColor: lineColor,
                orientation: orientation,
                selectedCar: session.lcdCarNumber
            )
        }
    }

    // MARK: - Walks

    @ViewBuilder
    private func walkSection(_ kind: JourneyWalk.Kind, state: TrainPositionState) -> some View {
        if let guide = session.walkGuide, (kind == .toStation ? guide.toStation : guide.fromStation) != nil {
            JourneyWalkSection(
                guide: guide,
                kind: kind,
                journey: session.journey,
                canSwitch: canSwitchWalk(kind, state: state),
                onShowWalk: { session.showWalk(kind) },
                onShowTrain: { session.showTrain() }
            )
            .padding(.horizontal, 24)
        }
    }

    private func canSwitchWalk(_ kind: JourneyWalk.Kind, state: TrainPositionState) -> Bool {
        guard session.isUnderWay else { return false }
        switch (kind, session.walkPhase) {
        case (.toStation, .toStation): return true
        case (.toStation, .riding): return state.status == .notStarted || state.currentStationIndex == 0
        case (.fromStation, .alighting): return true
        case (.fromStation, .riding): return state.segmentTo == session.journey.journeyStations.count - 1
        default: return false
        }
    }

    // MARK: - Location Notice

    private var activeLocationNotice: VerticalLCDLine.LocationNotice? {
        guard session.isUnderWay else { return nil }
        let usesGPS = journeyMode == .gps || journeyMode == .hybrid
        switch session.locationAccess {
        case .denied: return .denied
        case .reduced where usesGPS: return .reduced
        default: return nil
        }
    }

    // MARK: - Manual Station Flipper (schedule-less journeys)

    private func manualStationControl(journey: Journey, state: TrainPositionState) -> some View {
        let stations = journey.journeyStations
        let index = min(max(state.currentStationIndex ?? state.segmentFrom, 0),
                        max(stations.count - 1, 0))

        return HStack(spacing: 14) {
            Button {
                session.stepManualStation(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
            }
            .disabled(index <= 0)
            .accessibilityLabel("Journey.PreviousStation")

            VStack(spacing: 1) {
                Text("TrackingMode.Manual")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondary)
                Text(stations.isEmpty ? "" : stations[index].localizedName)
                    .font(.system(size: 14, weight: .bold))
                    .lineLimit(1)
            }
            .frame(minWidth: 100)

            Button {
                session.stepManualStation(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
            }
            .disabled(index >= stations.count - 1)
            .accessibilityLabel("Journey.NextStation")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassEffect(.regular.interactive())
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "train.side.front.car")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
            Text("Status.NoJourneySelected")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.secondary)
            Text("Status.NoActiveJourney")
                .font(.system(size: 13))
                .foregroundStyle(.tertiary)
        }
    }
}
