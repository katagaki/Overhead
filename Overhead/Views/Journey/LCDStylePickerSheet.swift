import SwiftUI
import Backbone

// MARK: - Style Picker

/// Grid of LCD style previews, three columns, scrolling vertically.
/// Every cell shows the same fixed sample line so the previews stay cheap.
struct LCDStylePickerSheet: View {
    @State private var detent: PresentationDetent = .large
    @Binding var styleRaw: String
    let session: JourneySession
    @AppStorage(TrainLCDOrientation.storageKey)
    private var orientationRaw = TrainLCDOrientation.left.rawValue
    @AppStorage(LCDLanguageRotation.storageKey)
    private var languagesRaw = LCDLanguageRotation.default.map(\.rawValue).joined(separator: ",")
    @Environment(\.dismiss) private var dismiss

    private var selectedStyle: TrainLCDStyle { TrainLCDStyle(stored: styleRaw) }

    private var orientation: TrainLCDOrientation {
        TrainLCDOrientation(rawValue: orientationRaw) ?? .left
    }

    private var languages: [TrainLCDLanguage] {
        LCDLanguageRotation.selected(raw: languagesRaw)
    }

    /// Toggling off the last language would leave the LCDs with nothing to show.
    private func toggle(_ language: TrainLCDLanguage) {
        var next = languages
        if let index = next.firstIndex(of: language) {
            guard next.count > 1 else { return }
            next.remove(at: index)
        } else {
            next.append(language)
        }
        languagesRaw = TrainLCDLanguage.allCases
            .filter { next.contains($0) }
            .map(\.rawValue)
            .joined(separator: ",")
    }

    fileprivate static let spacing: CGFloat = 8
    fileprivate static let horizontalPadding: CGFloat = 16
    private static let cellPadding: CGFloat = 7
    private static let cornerRadius: CGFloat = 16
    private static let titleAllowance: CGFloat = 56

    /// A 4:3 window, so styles of that shape use the full card width.
    private static func previewHeight(cellWidth: CGFloat) -> CGFloat {
        (cellWidth - Self.cellPadding * 2) * 3 / 4
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let available = geo.size.width - 2 * (Self.horizontalPadding + Self.spacing)
                let cellWidth = max(2 * Self.cellPadding, available / 3)
                let columns = Array(repeating: GridItem(.fixed(cellWidth), spacing: Self.spacing), count: 3)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        LCDCarPickerSection(session: session, selectedStyle: selectedStyle)
                        ForEach(TrainLCDStyleCategory.allCases) { category in
                            Section {
                                LazyVGrid(columns: columns, spacing: Self.spacing) {
                                    ForEach(category.styles) { style in
                                        cell(style: style, width: cellWidth)
                                    }
                                }
                                .padding(.horizontal, Self.horizontalPadding)
                            } header: {
                                Text(verbatim: category.label)
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, Self.horizontalPadding)
                                    .padding(.top, 14)
                            }
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
            .navigationTitle("Button.LCDStyle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Section {
                            ForEach(TrainLCDLanguage.allCases) { language in
                                Button {
                                    toggle(language)
                                } label: {
                                    Label {
                                        Text(verbatim: language.label)
                                    } icon: {
                                        if languages.contains(language) {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } header: {
                            if selectedStyle == .ledMatrix || selectedStyle == .shinkansen {
                                Text("LCD.Languages.Ticker")
                            }
                        }
                    } label: {
                        Label("Button.LCDLanguages", systemImage: "character.bubble")
                    }
                    .menuOrder(.fixed)
                    // Multi-select: the menu stays up while languages are ticked.
                    .menuActionDismissBehavior(.disabled)
                }

                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        orientationRaw = (orientation == .left
                            ? TrainLCDOrientation.right
                            : TrainLCDOrientation.left).rawValue
                    } label: {
                        Label("Button.LCDOrientation", systemImage: "arrow.left.arrow.right")
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationContentInteraction(.scrolls)
        .interactiveDismissDisabled()
    }

    @ViewBuilder
    private func cell(style: TrainLCDStyle, width: CGFloat) -> some View {
        let isSelected = styleRaw == style.rawValue
        let previewHeight = Self.previewHeight(cellWidth: width)
        Button {
            styleRaw = style.rawValue
        } label: {
            VStack(spacing: 6) {
                LCDStylePreview(style: style,
                                orientation: orientation,
                                languagesRaw: style.followsLanguageSelection ? languagesRaw : "",
                                width: width - Self.cellPadding * 2,
                                height: previewHeight)
                    .equatable()
                    .frame(maxHeight: .infinity)
                    .allowsHitTesting(false)

                VStack(spacing: 2) {
                    Text(verbatim: style.displayName.model)
                        .font(.footnote.weight(.semibold))
                    if let line = style.displayName.line {
                        Text(verbatim: line)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, minHeight: 36)
            }
            .padding(Self.cellPadding)
            .frame(width: width,
                   height: previewHeight + Self.titleAllowance,
                   alignment: .bottom)
            .background {
                RoundedRectangle(cornerRadius: Self.cornerRadius)
                    .fill(isSelected
                          ? AnyShapeStyle(Color.accentColor.opacity(0.28))
                          : AnyShapeStyle(Color(.secondarySystemBackground)))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: style.label))
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }
}

// MARK: - Car Picker

/// Observes `session` in isolation so position ticks never re-diff the style grid.
private struct LCDCarPickerSection: View {
    @ObservedObject var session: JourneySession
    let selectedStyle: TrainLCDStyle

    private var formation: (count: Int, car: LCDCar)? {
        guard let state = session.positionState else { return nil }
        let journey = session.journey
        let passenger = journey.passengerPosition(state)
        let leg = journey.displayLeg(at: passenger)
        let ride = leg?.journey ?? journey
        guard let count = selectedStyle.carCount(journey: ride, state: leg?.state ?? passenger), count > 0 else { return nil }
        return (count, LCDCar.resolve(ride: ride, count: count, selected: session.lcdCarNumber))
    }

    var body: some View {
        if let formation {
            let selection = Binding<Int?>(
                get: { formation.car.simulated ? nil : formation.car.number },
                set: { session.lcdCarNumber = $0 }
            )
            Menu {
                Picker("LCD.Car.Number", selection: selection) {
                    Text("LCD.Car.Simulated").tag(nil as Int?)
                    ForEach(1...formation.count, id: \.self) { number in
                        Text(verbatim: String(number)).tag(Optional(number))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "tram.fill")
                        .font(.title3)
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Text("LCD.Car.Number")
                                .font(.subheadline.weight(.semibold))
                            Spacer(minLength: 0)
                            if formation.car.simulated {
                                Text("LCD.Car.Simulated")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(verbatim: "\(formation.car.number) / \(formation.count)")
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                                .fixedSize()
                        }
                        HStack(spacing: 3) {
                            ForEach(1...formation.count, id: \.self) { number in
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(number == formation.car.number ? Color.accentColor : Color.secondary.opacity(0.24))
                            }
                        }
                        .frame(height: 7)
                        .accessibilityHidden(true)
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, LCDStylePickerSheet.horizontalPadding)
        }
    }
}

// MARK: - Preview Cell

/// Renders each fixed sample LCD once into a cached thumbnail so scrolling and
/// selection never run 23 live `TimelineView`s or Liquid Glass bezels.
@MainActor
private enum LCDStyleThumbnailCache {
    struct Key: Hashable {
        let style: TrainLCDStyle
        let orientation: TrainLCDOrientation
        let languagesRaw: String
        let colorScheme: ColorScheme
    }

    private static let designWidth: CGFloat = 360
    private static var cache: [Key: UIImage] = [:]

    static func cached(for key: Key) -> UIImage? {
        cache[key]
    }

    // Sample the scrolling strips after the text has entered the display.
    private static func sampleDate(for style: TrainLCDStyle, journey: Journey) -> Date {
        switch style {
        case .ledMatrix: Date(timeIntervalSinceReferenceDate: 3.05)
        case .shinkansen: journey.startedAt.addingTimeInterval(2.21)
        case .tube: Date(timeIntervalSinceReferenceDate: 4.27)
        default: Date(timeIntervalSinceReferenceDate: 0)
        }
    }

    static func render(for key: Key) -> UIImage? {
        if let hit = cache[key] { return hit }
        guard let journey = LCDStyleSample.journey else { return nil }
        let content = StyledTrainLCDView(
            style: key.style,
            journey: journey,
            state: LCDStyleSample.state,
            lineColor: LCDStyleSample.lineColor,
            orientation: key.orientation
        )
        .environment(\.lcdClockPaused, true)
        .environment(\.lcdFixedDate, sampleDate(for: key.style, journey: journey))
        .environment(\.lcdBezelHidden, true)
        .environment(\.colorScheme, key.colorScheme)
        .frame(width: designWidth)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 1.5
        guard let image = renderer.uiImage else { return nil }
        if cache.count >= 96 { cache.removeAll(keepingCapacity: true) }
        cache[key] = image
        return image
    }
}

/// One style rendered from its cached thumbnail inside a lightweight bezel.
private struct LCDStylePreview: View, Equatable {
    let style: TrainLCDStyle
    let orientation: TrainLCDOrientation
    let languagesRaw: String
    let width: CGFloat
    let height: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @State private var rendered: UIImage?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.style == rhs.style
            && lhs.orientation == rhs.orientation
            && lhs.languagesRaw == rhs.languagesRaw
            && lhs.width == rhs.width
            && lhs.height == rhs.height
    }

    private var cacheKey: LCDStyleThumbnailCache.Key {
        LCDStyleThumbnailCache.Key(
            style: style,
            orientation: orientation,
            languagesRaw: languagesRaw,
            colorScheme: colorScheme
        )
    }

    var body: some View {
        let key = cacheKey
        let image = LCDStyleThumbnailCache.cached(for: key) ?? rendered
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .padding(3)
                    .background(
                        Color(red: 0.2, green: 0.26, blue: 0.33).opacity(0.28),
                        in: RoundedRectangle(cornerRadius: 7)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                    )
            } else {
                Color.clear
            }
        }
        .frame(width: width, height: height)
        .task(id: key) {
            rendered = LCDStyleThumbnailCache.render(for: key)
        }
    }
}

// MARK: - Fixed Sample Line

/// A made-up line the previews ride, so no style has to touch the real journey.
enum LCDStyleSample {
    static let lineColor = Color(red: 0.0, green: 0.40, blue: 0.75)

    private static let line = CustomLine(
        id: "Custom:Line.LCDStyleSample",
        name: "ミレニアム線",
        nameEn: "Millennium Line",
        symbol: "M",
        colorHex: "#0067C0",
        badgeStyleId: "metro",
        isLoop: false,
        stations: [
            CustomStation(id: "Custom:Station.ML01", name: "ミレニアム中央", nameEn: "Millennium Central"),
            CustomStation(id: "Custom:Station.ML02", name: "ゲーム開発部", nameEn: "Game Dev Club"),
            CustomStation(id: "Custom:Station.ML03", name: "ヴェリタス", nameEn: "Veritas"),
            CustomStation(id: "Custom:Station.ML04", name: "エンジニア部", nameEn: "Engineering Dept."),
            CustomStation(id: "Custom:Station.ML05", name: "セミナー前", nameEn: "Seminar"),
            CustomStation(id: "Custom:Station.ML06", name: "トレーニング部", nameEn: "Training Club"),
            CustomStation(id: "Custom:Station.ML07", name: "モノレール連絡", nameEn: "Monorail Junction"),
            CustomStation(id: "Custom:Station.ML08", name: "ミレニアムポート", nameEn: "Millennium Port"),
        ],
        hopMinutes: [2, 3, 2, 2, 3, 2, 3]
    )

    static let journey: Journey? = {
        let stations = line.stations
        guard let service = CustomJourneyBuilder.untimedService(
            line: line, fromId: stations[0].id, toId: stations[stations.count - 1].id
        ) else { return nil }
        return Journey(
            id: UUID(), service: service, line: line.trainLine,
            boardingStationId: stations[0].id, alightingStationId: stations[stations.count - 1].id,
            startedAt: Date(), serviceDay: .today, hasSchedule: false
        )
    }()

    static let state = TrainPositionState(
        progress: 0.14, segmentFrom: 0, segmentTo: 1, segmentProgress: 0.5,
        currentStationIndex: nil,
        nextStationName: line.stations[1].name, nextStationNameEn: line.stations[1].nameEn,
        delayMinutes: 0, estimatedArrival: Date().addingTimeInterval(1020),
        status: .onTime, trackingModeRaw: "GPS"
    )
}
