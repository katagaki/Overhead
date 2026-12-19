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

    /// Carried with the presentation; `isPresented` would read a stale index.
    @State private var replanTarget: ReplanTarget?
    /// The tapped stop, held while the rider says what they want to do there.
    @State private var replanChoice: ReplanChoice?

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
                            if !session.operatorReports.isEmpty {
                                TimelineView(.periodic(from: .now, by: 15)) { clock in
                                    ForEach(MetroServiceReport.active(session.operatorReports, at: clock.date), id: \.lineID) { report in
                                        if let name = report.lineName, let status = report.disruption,
                                           let page = StaticTrainData.delayCheckInfo(forLineId: report.lineID),
                                           let url = URL(string: page.localizedStatusPageURL) {
                                            let rule = Catalog.line(id: report.lineID).flatMap {
                                                Catalog.operatorInfo(id: $0.operatorId)?.serviceRule(for: report.lineID)
                                            }
                                            let attribution = rule?.sourceName.map { " · " + $0 } ?? ""
                                            let source = rule?.sourceName == nil ? nil : rule?.source(statusPage: page.statusPageURL, lineID: report.lineID)
                                            Link(destination: source ?? url) {
                                                Label(name.localized + " · " + status.localized + attribution,
                                                      systemImage: "exclamationmark.triangle.fill")
                                                    .font(.subheadline.bold())
                                            }
                                            .padding(.top, 12)
                                        }
                                    }
                                }
                            }
                            if state.delayMinutes > 0 {
                                journeyHeader(state: state)
                                    .padding(.top, 12)
                                    .padding(.bottom, 20)
                            }

                            if session.isUnderWay {
                                locationNotice
                                    .padding(.horizontal)
                                    .padding(.top, 12)
                            }

                            VerticalLCDLine(
                                journey: journey,
                                state: state,
                                lineColor: lineColor,
                                selectedCar: session.lcdCarNumber,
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
                            .padding(.top, 12)

                            Spacer(minLength: 40)
                        }
                    }
                    .safeAreaInset(edge: .top) {
                        StyledTrainLCDView(
                            style: TrainLCDStyle(stored: lcdStyleRaw),
                            journey: journey,
                            state: state,
                            lineColor: lineColor,
                            orientation: TrainLCDOrientation(rawValue: lcdOrientationRaw) ?? .left,
                            selectedCar: session.lcdCarNumber
                        )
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
        .sheet(item: $replanTarget) { target in
            ReplanSheet(
                viewModel: viewModel,
                session: session,
                initialAnchorIndex: target.stationIndex,
                initialMode: target.mode
            )
        }
    }

    // MARK: - Header

    @ViewBuilder
    private func journeyHeader(state: TrainPositionState) -> some View {
        VStack(spacing: 10) {
            if state.delayMinutes > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                    Text("Journey.Delay.Banner \(state.delayMinutes)")
                        .font(.system(size: 14, weight: .bold))
                    if let cause = session.currentDelay?.cause {
                        Text("(\(cause))")
                            .font(.system(size: 12))
                    }
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Color.red.opacity(0.9))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 24)
            }
        }
    }

    // MARK: - Location Notice

    @ViewBuilder
    private var locationNotice: some View {
        let usesGPS = journeyMode == .gps || journeyMode == .hybrid
        switch session.locationAccess {
        case .denied:
            noticeCard(
                icon: "location.slash",
                title: "Journey.Location.Denied.Title",
                message: "Journey.Location.Denied.Message"
            ) {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("Button.OpenSettings", destination: url)
                }
            }
        case .reduced where usesGPS:
            noticeCard(
                icon: "location.circle",
                title: "Journey.Location.Reduced.Title",
                message: "Journey.Location.Reduced.Message"
            ) {
                Button("Journey.Location.Reduced.Button") {
                    session.requestFullAccuracy()
                }
            }
        default:
            EmptyView()
        }
    }

    private func noticeCard(
        icon: String,
        title: LocalizedStringKey,
        message: LocalizedStringKey,
        @ViewBuilder action: () -> some View
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                action()
                    .font(.footnote.weight(.semibold))
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Manual Station Flipper (schedule-less journeys)

    /// Manual station flipper for journeys with no schedule and no usable GPS.
    @ViewBuilder
    private func manualStationControl(journey: Journey, state: TrainPositionState) -> some View {
        let stations = journey.journeyStations
        let index = min(max(state.currentStationIndex ?? state.segmentFrom, 0),
                        max(stations.count - 1, 0))

        let content = HStack(spacing: 14) {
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
        
        content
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
