import SwiftUI
import Backbone

// MARK: - Walk LCD Content

/// Everything a walking screen can show at one moment, already worded in the LCD's language.
struct WalkLCDContent {
    let kind: JourneyWalk.Kind
    let journey: Journey
    let lineColor: Color
    let language: TrainLCDLanguage
    let now: Date
    let reduceMotion: Bool
    let station: Station
    let place: WalkPlace
    let route: WalkGuide.Route?
    let progress: WalkGuide.Progress
    /// The first train's; nil without a timetable or on the way from the last station.
    let departure: Date?

    /// The page a style's own rotation is on, for one that has its own languages.
    func showing(_ language: TrainLCDLanguage) -> WalkLCDContent {
        WalkLCDContent(kind: kind, journey: journey, lineColor: lineColor, language: language, now: now,
                       reduceMotion: reduceMotion, station: station, place: place, route: route, progress: progress,
                       departure: departure)
    }

    var isLoading: Bool { route == nil }
    var isEstimate: Bool { route?.isEstimate == true }
    var path: WalkPath? { route?.directions }

    var progressFraction: CGFloat? {
        guard let path, progress.location != nil else { return nil }
        return min(1, max(0, progress.along / path.length))
    }

    // MARK: Direction

    /// The turn ahead; nil on the last stretch, without directions or while loading.
    var next: (step: WalkPath.Step, distance: Double)? {
        path?.nextTurn(after: progress.along)
    }

    var symbolName: String { next?.step.turn.symbolName ?? "flag.checkered" }

    /// To the next turn, or to the end of the walk.
    var distanceText: String? {
        isLoading ? nil : WalkDistance.text(next?.distance ?? remainingMeters)
    }

    /// "左折", or what the distance leads to on the last stretch.
    var turnText: String {
        if isLoading { return language.walkLoadingLabel }
        return next.map { language.turnLabel($0.step.turn) }
            ?? (isEstimate ? language.straightLineLabel : language.walkEndLabel)
    }

    var instructionText: String? {
        if isEstimate { return language.noWalkingRouteLabel }
        guard let text = next?.step.instruction, !text.isEmpty else { return nil }
        return text
    }

    // MARK: Destination

    /// "乗車駅まで" or "目的地まで".
    var captionText: String { kind == .toStation ? language.walkToStationLabel : language.walkToPlaceLabel }

    var destinationText: String {
        kind == .toStation ? language.name(station) : place.name ?? language.currentLocationLabel
    }

    var stationColor: Color {
        StaticTrainData.line(containingStationId: station.id)?.trainLine.color ?? lineColor
    }

    /// The boarding station's number; nil on the way to a place.
    @ViewBuilder
    func stationBadge(size: CGFloat) -> some View {
        if kind == .toStation, !station.stationCode.isEmpty {
            StationNumberBadge(code: station.stationCode, color: stationColor,
                               styleOverride: journey.line.badgeStyleId, lineId: journey.line.id)
                .scaled(to: size)
        }
    }

    // MARK: Time

    var remainingMeters: Double {
        guard let route else { return 0 }
        if isEstimate, let end = route.path.points.last {
            return progress.location?.distance(to: end) ?? route.path.length
        }
        return max(0, route.path.length - progress.along)
    }

    var remainingSeconds: TimeInterval {
        route.map { $0.seconds * remainingMeters / $0.path.length } ?? 0
    }
    var remainingMinutes: Int { max(1, Int((remainingSeconds / 60).rounded(.up))) }
    var remainingText: String { WalkDistance.text(remainingMeters) }

    /// "徒歩9分", or just "徒歩" while loading.
    var minutesText: String { isLoading ? language.walkLabel : language.walkMinutes(remainingMinutes) }
    var clockText: String { LCDClock.formatter.string(from: now) }

    /// "23:00発"
    var departureText: String? { departure.map { language.departureLabel(LCDClock.formatter.string(from: $0)) } }

    var departureStatus: String? {
        guard let departure else { return nil }
        if departure <= now { return language.departurePassedLabel }
        return language.departsInLabel(Int(departure.timeIntervalSince(now) / 60))
    }

    /// The rider won't reach the station before the train leaves.
    var isLate: Bool {
        guard let departure else { return false }
        return now >= departure || (!isLoading && now.addingTimeInterval(remainingSeconds) > departure)
    }

    /// "22:57着予定", on the way to a place.
    var arrivalText: String? {
        guard kind == .fromStation, !isLoading else { return nil }
        return language.arrivalLabel(LCDClock.formatter.string(from: now.addingTimeInterval(remainingSeconds)))
    }

    /// The train being caught: "山手線 各駅停車".
    var trainText: String {
        let line = journey.journeyStations.first
            .flatMap { StaticTrainData.line(containingStationId: $0.id)?.trainLine } ?? journey.line
        guard journey.hasSchedule else { return language.lineName(line) }
        let name = language.lineName(line)
        let type = language.typeName((journey.legServices?.first ?? journey.service).trainType)
        return name.localizedCaseInsensitiveContains(type) ? name : name + " " + type
    }
}

// MARK: - Distance

enum WalkDistance {
    static func text(_ meters: Double) -> String {
        guard meters < 995 else { return String(format: "%.1f km", meters / 1000) }
        if meters < 10 { return "\(max(0, Int(meters.rounded(.up)))) m" }
        return "\(Int((meters / 10).rounded()) * 10) m"
    }
}

extension WalkPath.Turn {
    var symbolName: String {
        switch self {
        case .straight: return "arrow.up"
        case .slightLeft: return "arrow.up.left"
        case .left: return "arrow.turn.up.left"
        case .slightRight: return "arrow.up.right"
        case .right: return "arrow.turn.up.right"
        case .uTurn: return "arrow.uturn.down"
        }
    }
}

// MARK: - LCD Wording

extension TrainLCDLanguage {
    func pick(_ ja: String, _ en: String, _ zh: String, _ ko: String) -> String {
        switch self {
        case .ja: return ja
        case .en: return en
        case .zh: return zh
        case .ko: return ko
        }
    }

    var walkLabel: String { pick("徒歩", "Walk", "步行", "도보") }
    func walkMinutes(_ minutes: Int) -> String {
        pick("徒歩\(minutes)分", "\(minutes) min", "步行\(minutes)分", "도보 \(minutes)분")
    }
    var walkToStationLabel: String { pick("乗車駅まで", "Walk to station", "步行至车站", "승차역까지") }
    var walkToPlaceLabel: String { pick("目的地まで", "Walk to destination", "步行至目的地", "목적지까지") }
    var currentLocationLabel: String { pick("現在地", "Current Location", "当前位置", "현재 위치") }
    var walkEndLabel: String { pick("目的地", "Arrive", "到达", "도착") }
    var straightLineLabel: String { pick("直線距離", "Direct distance", "直线距离", "직선거리") }
    var noWalkingRouteLabel: String { pick("徒歩経路を取得できません", "Walking directions unavailable", "无法获取步行路线", "도보 경로를 찾을 수 없습니다") }
    var walkLoadingLabel: String { pick("経路を検索しています", "Finding the way…", "正在查找路线", "경로를 찾는 중") }
    func departureLabel(_ time: String) -> String { pick("\(time)発", "Dep. \(time)", "\(time)发车", "\(time) 출발") }
    func arrivalLabel(_ time: String) -> String { pick("\(time)着予定", "Arrive \(time)", "预计\(time)到达", "\(time) 도착 예정") }
    var departurePassedLabel: String { pick("発車時刻経過", "Past departure", "已过发车时间", "출발 시각 지남") }
    func departsInLabel(_ minutes: Int) -> String {
        if minutes == 0 { return pick("まもなく発車", "in <1 min", "即将发车", "곧 출발") }
        return pick("発車まで\(minutes)分", "in \(minutes) min", "\(minutes)分钟后发车", "\(minutes)분 후 출발")
    }

    func turnLabel(_ turn: WalkPath.Turn) -> String {
        switch turn {
        case .straight: return pick("直進", "Straight on", "直行", "직진")
        case .slightLeft: return pick("斜め左方向", "Bear left", "向左前方", "왼쪽 방향")
        case .left: return pick("左折", "Turn left", "左转", "좌회전")
        case .slightRight: return pick("斜め右方向", "Bear right", "向右前方", "오른쪽 방향")
        case .right: return pick("右折", "Turn right", "右转", "우회전")
        case .uTurn: return pick("折り返す", "Turn back", "掉头", "유턴")
        }
    }
}
