import Foundation

// MARK: - Static Train Data Models

// MARK: - Schedule Calendar

public enum ScheduleCalendar: String, Codable, CaseIterable, Sendable {
    case weekday = "Weekday"
    case saturdayHoliday = "SaturdayHoliday"

    public static func current(at date: Date = RailClock.now) -> ScheduleCalendar {
        ServiceDay(containing: date).scheduleCalendar
    }

    // MARK: Japanese National Holidays

    /// Whether operators run the Saturday/holiday timetable on this weekday:
    /// national holidays (国民の祝日) and the New Year period (Dec 30 – Jan 3),
    /// when Tokyo-area operators switch to the holiday schedule.
    static func runsOnHolidaySchedule(year: Int, month: Int, day: Int) -> Bool {
        if (month == 12 && day >= 30) || (month == 1 && day <= 3) { return true }
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let cum = leap
            ? [0, 31, 60, 91, 121, 152, 182, 213, 244, 274, 305, 335]
            : [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
        return nationalHolidays(year: year, monthStarts: cum)
            .contains(cum[month - 1] + day)
    }

    /// National holidays for `year` as day-of-year numbers, under the rules in
    /// force since 2007. Equinox day approximations are valid through 2099.
    private static func nationalHolidays(year: Int, monthStarts cum: [Int]) -> Set<Int> {
        func doy(_ month: Int, _ day: Int) -> Int { cum[month - 1] + day }
        // Sakamoto's algorithm for Jan 1; 0 = Sunday
        let y = year - 1
        let jan1 = (y + y / 4 - y / 100 + y / 400 + 1) % 7
        func weekday(_ dayOfYear: Int) -> Int { (jan1 + dayOfYear - 1) % 7 }
        func nthMonday(_ n: Int, of month: Int) -> Int {
            let first = doy(month, 1)
            return first + (8 - weekday(first)) % 7 + 7 * (n - 1)
        }
        let quads = (year - 1980) / 4
        let vernal = Int(20.8431 + 0.242194 * Double(year - 1980)) - quads
        let autumnal = Int(23.2488 + 0.242194 * Double(year - 1980)) - quads

        var days: Set<Int> = [
            doy(1, 1),                  // 元日
            nthMonday(2, of: 1),        // 成人の日
            doy(2, 11),                 // 建国記念の日
            doy(2, 23),                 // 天皇誕生日
            doy(3, vernal),             // 春分の日
            doy(4, 29),                 // 昭和の日
            doy(5, 3),                  // 憲法記念日
            doy(5, 4),                  // みどりの日
            doy(5, 5),                  // こどもの日
            nthMonday(3, of: 7),        // 海の日
            doy(8, 11),                 // 山の日
            nthMonday(3, of: 9),        // 敬老の日
            doy(9, autumnal),           // 秋分の日
            nthMonday(2, of: 10),       // スポーツの日
            doy(11, 3),                 // 文化の日
            doy(11, 23),                // 勤労感謝の日
        ]
        // 振替休日: a holiday on a Sunday moves to the next non-holiday day
        for d in days.sorted() where weekday(d) == 0 {
            var sub = d + 1
            while days.contains(sub) { sub += 1 }
            days.insert(sub)
        }
        // 国民の休日: a non-Sunday weekday between two holidays is itself a holiday
        for d in days.sorted() where days.contains(d + 2) && !days.contains(d + 1) && weekday(d + 1) != 0 {
            days.insert(d + 1)
        }
        return days
    }
}

// MARK: - Delay Check Info

public struct DelayCheckInfo: Codable, Hashable {
    public let statusPageURLText: LocalizedText
    public let xAccount: String?
    public let checkMethodText: LocalizedText

    enum CodingKeys: String, CodingKey {
        case xAccount
        case statusPageURLText = "statusPageURL"
        case checkMethodText = "checkMethod"
    }

    public var statusPageURL: String { statusPageURLText.ja }
    public var statusPageURLEn: String { statusPageURLText.en }
    public var checkMethodJa: String { checkMethodText.ja }
    public var checkMethodEn: String { checkMethodText.en }

    public var localizedCheckMethod: String {
        let lang = Locale.current.language.languageCode?.identifier ?? "ja"
        return lang == "ja" ? checkMethodJa : checkMethodEn
    }

    public var localizedStatusPageURL: String {
        let lang = Locale.current.language.languageCode?.identifier ?? "ja"
        return lang == "ja" ? statusPageURL : statusPageURLEn
    }
}

// MARK: - Headway Band

public struct HeadwayBand: Codable, Hashable {
    public let from: String          // "HH:mm"
    public let headwayMinutes: Double
}

// MARK: - Exact Run

public struct ExactRun: Codable, Hashable {
    public let departure: String          // "HH:mm" at the run's origin, may exceed 24:00
    public let terminusStationId: String? // nil = runs to the direction's terminus
    public let startsHere: Bool           // 当駅始発 at the run's origin
    public let continuesBeyond: Bool
    public let trainType: TrainService.TrainType?
    public let stopIndices: [Int]?
    // Off-line terminus for through-runs (行き先 as riders see it, e.g. 成田).
    public let throughDest: LocalizedText?

    public init(_ departure: String, terminusStationId: String? = nil,
                startsHere: Bool = true, continuesBeyond: Bool = false,
                trainType: TrainService.TrainType? = nil,
                stopIndices: [Int]? = nil,
                throughDest: LocalizedText? = nil) {
        self.departure = departure
        self.terminusStationId = terminusStationId
        self.startsHere = startsHere
        self.continuesBeyond = continuesBeyond
        self.trainType = trainType
        self.stopIndices = stopIndices
        self.throughDest = throughDest
    }
}

// MARK: - Service Pattern

public struct ServicePattern: Codable, Hashable {
    public let firstDeparture: String  // "HH:mm" at the origin of the direction
    public let lastDeparture: String   // "HH:mm", may exceed 24:00
    public let bands: [HeadwayBand]    // ordered by time
    public let trainType: TrainService.TrainType
    public let exactRuns: [ExactRun]?

    init(first: String, last: String, bands: [HeadwayBand],
         trainType: TrainService.TrainType = .local, exactRuns: [ExactRun]? = nil) {
        self.firstDeparture = first
        self.lastDeparture = last
        self.bands = bands
        self.trainType = trainType
        self.exactRuns = exactRuns
    }
}

// MARK: - Intermediate Origin (当駅始発)

public struct IntermediateOrigin: Codable, Hashable {
    public let stationId: String
    public let weekdayDepartures: [String]
    public let saturdayHolidayDepartures: [String]
    public let weekdayRuns: [ExactRun]?
    public let saturdayHolidayRuns: [ExactRun]?

    public init(stationId: String, weekday: [String], saturdayHoliday: [String]) {
        self.stationId = stationId
        self.weekdayDepartures = weekday
        self.saturdayHolidayDepartures = saturdayHoliday
        self.weekdayRuns = nil
        self.saturdayHolidayRuns = nil
    }

    public init(stationId: String, weekdayRuns: [ExactRun], saturdayHolidayRuns: [ExactRun]) {
        self.stationId = stationId
        self.weekdayDepartures = []
        self.saturdayHolidayDepartures = []
        self.weekdayRuns = weekdayRuns
        self.saturdayHolidayRuns = saturdayHolidayRuns
    }

    public func departures(for calendar: ScheduleCalendar) -> [String] {
        calendar == .weekday ? weekdayDepartures : saturdayHolidayDepartures
    }

    public func runs(for calendar: ScheduleCalendar) -> [ExactRun]? {
        calendar == .weekday ? weekdayRuns : saturdayHolidayRuns
    }
}

// MARK: - Line Direction

public struct StaticLineDirection: Codable, Hashable {
    public let id: String        // e.g. "static.RailDirection:TokyoMetro.Ginza.Asakusa"
    public let name: LocalizedText  // e.g. 「浅草方面」/ "For Asakusa"

    public var nameJa: String { name.ja }
    public var nameEn: String { name.en }
    public let isAscending: Bool // true: trains run through `stations` in array order; false: reversed
    public let weekday: ServicePattern
    public let saturdayHoliday: ServicePattern
    public let intermediateOrigins: [IntermediateOrigin]
    public let expressWeekdayRuns: [ExactRun]
    public let expressSaturdayHolidayRuns: [ExactRun]

    public init(
        id: String, nameJa: String, nameEn: String, isAscending: Bool,
        weekday: ServicePattern, saturdayHoliday: ServicePattern,
        intermediateOrigins: [IntermediateOrigin] = [],
        expressWeekdayRuns: [ExactRun] = [],
        expressSaturdayHolidayRuns: [ExactRun] = []
    ) {
        self.id = id
        self.name = LocalizedText(ja: nameJa, en: nameEn)
        self.isAscending = isAscending
        self.weekday = weekday
        self.saturdayHoliday = saturdayHoliday
        self.intermediateOrigins = intermediateOrigins
        self.expressWeekdayRuns = expressWeekdayRuns
        self.expressSaturdayHolidayRuns = expressSaturdayHolidayRuns
    }

    public func pattern(for calendar: ScheduleCalendar) -> ServicePattern {
        calendar == .weekday ? weekday : saturdayHoliday
    }

    public func expressRuns(for calendar: ScheduleCalendar) -> [ExactRun] {
        calendar == .weekday ? expressWeekdayRuns : expressSaturdayHolidayRuns
    }
}

// MARK: - Through Service

/// A through-running connection (直通運転) past a junction station.
public struct ThroughService: Codable, Hashable {

    public enum LineEnd: String, Codable {
        case ascending  // trains travelling in stations-array order continue on
        case descending // trains travelling in reverse array order continue on
    }

    public let junctionStationId: String
    public let end: LineEnd
    public let lineName: LocalizedText  // e.g. 「東急東横線」
    public let toward: LocalizedText    // e.g. 「元町・中華街方面」

    public var lineNameJa: String { lineName.ja }
    public var lineNameEn: String { lineName.en }
    public var towardJa: String { toward.ja }
    public var towardEn: String { toward.en }
    // Set when the connecting line is bundled in the app; nil for external operators
    public var connectingLineId: String? = nil

    public init(junctionStationId: String, end: LineEnd,
                lineNameJa: String, lineNameEn: String,
                towardJa: String, towardEn: String,
                connectingLineId: String? = nil) {
        self.junctionStationId = junctionStationId
        self.end = end
        self.lineName = LocalizedText(ja: lineNameJa, en: lineNameEn)
        self.toward = LocalizedText(ja: towardJa, en: towardEn)
        self.connectingLineId = connectingLineId
    }

    public var localizedLineName: String { lineName.localized }

    public var localizedToward: String { toward.localized }
}

// MARK: - Timetable Run

public struct TimetableRun: Hashable, Sendable, Codable {
    public let calendar: ScheduleCalendar
    public let ascending: Bool
    public let startIndex: Int
    public let stops: [Int]
    public let startsHere: Bool
    public let type: TrainService.TrainType
    public let terminates: Bool
    // Off-line terminus for through-runs (行き先 as riders see it, e.g. 我孫子).
    public var throughDest: LocalizedText? = nil
    // The line a through train is branded for when it is not the track it runs on.
    public var serviceLineId: String? = nil

    public init(_ calendar: ScheduleCalendar, _ ascending: Bool, _ startIndex: Int,
                _ startsHere: Bool, _ type: TrainService.TrainType, _ stops: [Int],
                terminates: Bool = true, throughDest: LocalizedText? = nil,
                serviceLineId: String? = nil) {
        self.calendar = calendar; self.ascending = ascending; self.startIndex = startIndex
        self.startsHere = startsHere; self.type = type; self.stops = stops
        self.terminates = terminates
        self.throughDest = throughDest
        self.serviceLineId = serviceLineId
    }
}

// MARK: - Schedule Revision (ダイヤ改正)

/// A timetable revision that only takes effect from `validFrom`.
///
/// Operators announce a 改正 weeks ahead of the day it starts running, so the
/// new data has to ship before it is correct to show. A revision carries only
/// the timetable-bearing fields that actually change; every `nil` field keeps
/// whatever the line already had. Revisions with a `validFrom` on or before the
/// service day are applied oldest-first, so a later revision that touches only
/// one field does not undo an earlier one.
///
/// The line's own top-level fields are always the *pre-revision* timetable —
/// the one in force until the first `validFrom` arrives. Don't fold a revision
/// into them; that would make the app show the new timetable early.
public struct ScheduleRevision: Codable, Hashable {
    /// First service day the revision applies to, `yyyy-MM-dd`, JST.
    public let validFrom: String
    /// Rider-facing name of the revision, for provenance in the data files.
    public var name: LocalizedText? = nil

    public var nameJa: String? { name?.ja }
    public var nameEn: String? { name?.en }

    public var directions: [StaticLineDirection]? = nil
    public var hopTimesMinutes: [Double]? = nil
    public var upHopTimesMinutes: [Double]? = nil
    public var exactStationTimes: [String: [Int]]? = nil
    public var timetableRuns: [TimetableRun]? = nil
    public var stopPatterns: [TrainService.TrainType: Set<Int>]? = nil
    /// Platforms move at 改正 and during 工事, so they revise like the timetable.
    public var platforms: [String: String]? = nil
    /// Station ID and track separated by |. @A/@D share a layout by direction, * across the station.
    public var platformGuides: [String: PlatformGuide]? = nil
    public var runPlatforms: [String: [String: String]]? = nil
    /// Same keys as exactStationTimes. One count per run or per interstation segment.
    public var runCarCounts: [String: [Int]]? = nil

    /// `validFrom` as a JST day number (yyyyMMdd), or nil if unparseable.
    public var validFromDayKey: Int? {
        let parts = validFrom.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d) else { return nil }
        return y * 10000 + m * 100 + d
    }
}

// MARK: - Static Train Line

public struct StaticTrainLine: Codable, Hashable {
    public let id: String          // e.g. "Railway:JR-East.Yamanote"
    public let name: LocalizedText
    public let operatorId: String  // e.g. "Operator:JR-East"

    public var nameJa: String { name.ja }
    public var nameEn: String { name.en }
    public let colorHex: String
    public let stations: [Station]
    public var hopTimesMinutes: [Double] // count == stations.count - 1
    public var upHopTimesMinutes: [Double]? = nil
    public var exactStationTimes: [String: [Int]]? = nil
    public var timetableRuns: [TimetableRun]? = nil
    public var isLoop: Bool = false
    public var directions: [StaticLineDirection]
    public let delayInfo: DelayCheckInfo
    public var throughServices: [ThroughService] = [] // 直通運転
    public var stopPatterns: [TrainService.TrainType: Set<Int>] = [:]
    /// Departure platform (番線) keyed `"<stationId>|A"` / `"<stationId>|D"` for
    /// the ascending and descending directions, following `exactStationTimes`.
    ///
    /// A string, not a number: 「5・6」 and letter suffixes both occur. Where a
    /// station's platform depends on the train rather than the direction, this
    /// holds its usual track and `runPlatforms` names the exceptions — or, when
    /// no track is usual, this is absent and `runPlatforms` carries every train.
    /// nil is an ordinary answer, not missing data to be filled in later.
    public var platforms: [String: String]? = nil
    /// Station ID and track separated by |. @A/@D share a layout by direction, * across the station.
    public var platformGuides: [String: PlatformGuide]? = nil
    /// Platforms that depend on the train rather than the direction, keyed like
    /// `exactStationTimes` — `"<calendar>|<A|D>|<stationId>"` — and then by the
    /// train's departure time there. At JK13 the additional |Yokohama suffix
    /// distinguishes through departures sharing a minute with the main line.
    ///
    /// Where the station-direction also has a `platforms` entry that is the
    /// usual track and this lists only the trains leaving from somewhere else;
    /// where it has none — 上野's 快速 split evenly between 11 and 12番線 — every
    /// train is listed, and a train missing from the list has no answer rather
    /// than a coin-flip one.
    public var runPlatforms: [String: [String: String]]? = nil
    /// Same keys as exactStationTimes. One count per run or per interstation segment.
    public var runCarCounts: [String: [Int]]? = nil
    /// Announced 改正 not yet in force; see `ScheduleRevision`. Resolved for the
    /// current service day by `StaticTrainData`, so consumers never see these.
    /// Optional, not a defaulted array: the synthesized decoder ignores property
    /// defaults for non-optionals, and every existing line file omits the key.
    public var scheduleRevisions: [ScheduleRevision]? = nil
    /// An extra section inside the operator, e.g. JR East's どこトレ lines.
    /// Optional for the same reason as `scheduleRevisions`.
    public var segment: String? = nil

    public init(id: String, name: LocalizedText, operatorId: String,
                colorHex: String, stations: [Station], hopTimesMinutes: [Double],
                upHopTimesMinutes: [Double]? = nil,
                exactStationTimes: [String: [Int]]? = nil,
                timetableRuns: [TimetableRun]? = nil,
                isLoop: Bool = false, directions: [StaticLineDirection],
                delayInfo: DelayCheckInfo,
                throughServices: [ThroughService] = [],
                stopPatterns: [TrainService.TrainType: Set<Int>] = [:],
                scheduleRevisions: [ScheduleRevision]? = nil,
                segment: String? = nil) {
        self.id = id
        self.name = name
        self.operatorId = operatorId
        self.colorHex = colorHex
        self.stations = stations
        self.hopTimesMinutes = hopTimesMinutes
        self.upHopTimesMinutes = upHopTimesMinutes
        self.exactStationTimes = exactStationTimes
        self.timetableRuns = timetableRuns
        self.isLoop = isLoop
        self.directions = directions
        self.delayInfo = delayInfo
        self.throughServices = throughServices
        self.stopPatterns = stopPatterns
        self.scheduleRevisions = scheduleRevisions
        self.segment = segment
    }

    public init(id: String, nameJa: String, nameEn: String, operatorId: String,
                colorHex: String, stations: [Station], hopTimesMinutes: [Double],
                upHopTimesMinutes: [Double]? = nil,
                exactStationTimes: [String: [Int]]? = nil,
                timetableRuns: [TimetableRun]? = nil,
                isLoop: Bool = false, directions: [StaticLineDirection],
                delayInfo: DelayCheckInfo,
                throughServices: [ThroughService] = [],
                stopPatterns: [TrainService.TrainType: Set<Int>] = [:],
                scheduleRevisions: [ScheduleRevision]? = nil,
                segment: String? = nil) {
        self.id = id
        self.name = LocalizedText(ja: nameJa, en: nameEn)
        self.operatorId = operatorId
        self.colorHex = colorHex
        self.stations = stations
        self.hopTimesMinutes = hopTimesMinutes
        self.upHopTimesMinutes = upHopTimesMinutes
        self.exactStationTimes = exactStationTimes
        self.timetableRuns = timetableRuns
        self.isLoop = isLoop
        self.directions = directions
        self.delayInfo = delayInfo
        self.throughServices = throughServices
        self.stopPatterns = stopPatterns
        self.scheduleRevisions = scheduleRevisions
        self.segment = segment
    }

    /// This line's timetable as it stands on `dayKey` (yyyyMMdd, JST), with every
    /// revision that has come into force applied in announcement order.
    public func applyingRevisions(onDayKey dayKey: Int) -> StaticTrainLine {
        let due = (scheduleRevisions ?? [])
            .compactMap { rev in rev.validFromDayKey.map { (key: $0, rev: rev) } }
            .filter { $0.key <= dayKey }
            .sorted { $0.key < $1.key }
        guard !due.isEmpty else { return self }

        var line = self
        for (_, rev) in due {
            if let v = rev.directions { line.directions = v }
            if let v = rev.hopTimesMinutes { line.hopTimesMinutes = v }
            if let v = rev.upHopTimesMinutes { line.upHopTimesMinutes = v }
            if let v = rev.exactStationTimes { line.exactStationTimes = v }
            if let v = rev.timetableRuns { line.timetableRuns = v }
            if let v = rev.stopPatterns { line.stopPatterns = v }
            if let v = rev.platforms { line.platforms = v }
            if let v = rev.platformGuides { line.platformGuides = v }
            if rev.timetableRuns != nil || rev.exactStationTimes != nil || rev.directions != nil {
                line.runCarCounts = nil
            }
            if let v = rev.runCarCounts { line.runCarCounts = v }
            if let v = rev.runPlatforms { line.runPlatforms = v }
        }
        return line
    }

    /// The 番線 trains leave this station from, heading the given way, or nil
    /// when the data doesn't say.
    ///
    /// `departure` is the train's own departure time there ("HH:mm", may exceed
    /// 24:00); with it a station whose platform depends on the train can still
    /// answer. Without it only the direction-wide answer is available, which at
    /// such a station is nil.
    public func platform(atStationId stationId: String, ascending: Bool,
                         departure: String? = nil,
                         calendar: ScheduleCalendar? = nil) -> String? {
        let suffix = ascending ? "A" : "D"
        if let departure, let calendar,
           let platform = runPlatform(board: "\(calendar.rawValue)|\(suffix)|\(stationId)", departure: departure) {
            return platform
        }
        return platforms?["\(stationId)|\(suffix)"]
    }

    /// Timetable entries may use clock time for a service-day departure.
    /// Keep the supplied calendar and board, including the Yokohama branch.
    private func runPlatform(board: String, departure: String) -> String? {
        guard let times = runPlatforms?[board] else { return nil }
        if let exact = times[departure] { return exact }
        guard let seconds = TimetableEntry.parseRailTime(departure),
              seconds >= 0, seconds < ServiceDay.rolloverHour * 3600,
              StaticTimetableGenerator.timeString(seconds / 60) == departure else { return nil }
        return times[StaticTimetableGenerator.timeString(seconds / 60 + 1440)]
    }

    /// The platform to board at, for someone riding on toward `nextStationId`.
    /// Takes the direction from the pair rather than a flag, since that is what
    /// every caller has: a journey knows the stop it is heading for next.
    public func boardingPlatform(atStationId stationId: String, nextStationId: String,
                                 departure: String? = nil,
                                 calendar: ScheduleCalendar? = nil) -> String? {
        guard stationId != nextStationId, platforms != nil || runPlatforms != nil,
              let ascending = ascends(from: stationId, to: nextStationId)
        else { return nil }
        return platform(atStationId: stationId, ascending: ascending,
                        departure: departure, calendar: calendar)
    }

    /// The platform to board at, for someone catching a train at `date`.
    ///
    /// A train that leaves just after midnight belongs to the service day it
    /// started in, and the timetable files it as 24:15 rather than 00:15, so
    /// both readings of the clock are tried before the direction's usual track.
    public func boardingPlatform(atStationId stationId: String, nextStationId: String,
                                 departureAt date: Date) -> String? {
        guard stationId != nextStationId, platforms != nil || runPlatforms != nil,
              let ascending = ascends(from: stationId, to: nextStationId)
        else { return nil }
        for (departure, calendar) in Self.railTimes(at: date) {
            let key = "\(calendar.rawValue)|\(ascending ? "A" : "D")|\(stationId)"
            if let platform = runPlatforms?[key]?[departure] { return platform }
        }
        return platform(atStationId: stationId, ascending: ascending)
    }

    /// Whether a service running from one of these stations to the other travels
    /// in `stations` order.
    public func ascends(from stationId: String, to nextStationId: String) -> Bool? {
        guard let from = stations.firstIndex(where: { $0.id == stationId }),
              let to = stations.firstIndex(where: { $0.id == nextStationId })
        else { return nil }
        guard isLoop else { return to > from }
        // Either way round reaches the other station; the shorter arc is the
        // one a service actually takes.
        let forward = (to - from + stations.count) % stations.count
        return forward != 0 && forward <= stations.count / 2
    }

    /// Joined timetables keep the incoming line's ID at a shared junction.
    /// Only translate it when both lines identify the same handoff.
    public func arrivalAscends(from previous: String, to stop: String,
                               incomingLine: @autoclosure () -> StaticTrainLine?) -> Bool? {
        guard previous != stop else { return nil }
        if let direction = ascends(from: previous, to: stop) { return direction }
        guard let incoming = incomingLine(), incoming.id != id,
              incoming.throughServices.contains(where: {
                  $0.junctionStationId == previous && $0.connectingLineId == id
              }),
              let junction = incoming.stations.first(where: { $0.id == previous }),
              let local = throughServices.first(where: { link in
                  link.connectingLineId == incoming.id && stations.contains {
                      $0.id == link.junctionStationId && $0.name == junction.name
                  }
              }), local.junctionStationId != stop else { return nil }
        return ascends(from: local.junctionStationId, to: stop)
    }

    /// The "HH:mm" a departure could be filed under, with the timetable each
    /// reading belongs to — the service day's 24-hour-plus form first, then the plain clock.
    static func railTimes(at date: Date) -> [(String, ScheduleCalendar)] {
        let day = ServiceDay(containing: date)
        let seconds = day.railSeconds(at: date)
        let hour = seconds / 3600, minute = (seconds % 3600) / 60
        var readings = [(String(format: "%02d:%02d", hour, minute), day.scheduleCalendar)]
        if hour >= 24 {
            readings.append((String(format: "%02d:%02d", hour - 24, minute),
                             day.adding(days: 1).scheduleCalendar))
        }
        return readings
    }

    public var trainLine: TrainLine {
        TrainLine(
            id: id,
            name: name.ja,
            nameEn: name.en,
            nameKo: name.ko,
            nameZhHans: name.zhHans,
            nameZhHant: name.zhHant,
            operatorId: operatorId,
            stations: stations,
            colorHex: colorHex,
            segmentId: segment
        )
    }
}

// MARK: - Resolved Run Times

/// One run's per-station times, in travel order from `startIndex`.
/// Unifies the two schedule representations (`timetableRuns` and `exactStationTimes`).
struct RunTimes {
    let startIndex: Int   // direction-ordered index into the line
    let departure: String // "HH:mm" at startIndex
    let times: [Int]      // minutes since midnight; -1 = train passes the station
    let startsHere: Bool
    let type: TrainService.TrainType
    /// Whether the run ends at its last timed stop; nil when the data doesn't say.
    let terminates: Bool?
}

// MARK: - Static Train Data Store

public enum StaticTrainData {

    /// Folders the app can read right now — downloaded, or bundled seed.
    public static var lineFolders: [String] {
        Catalog.current.lines.map(\.folder).filter(LineDataStore.isPresent)
    }

    /// The bundled data exactly as authored — every line's pre-revision timetable.
    /// Everything outside this file wants `allLines`, which resolves 改正 first.
    private static let linesLock = NSLock()
    private static var cachedLines: [StaticTrainLine]?

    private static var linesVersion = 0

    /// Decoded outside the lock, so a reader never waits behind another thread's decode.
    private static var loadedLines: [StaticTrainLine] {
        linesLock.lock()
        if let cachedLines { linesLock.unlock(); return cachedLines }
        let version = linesVersion
        linesLock.unlock()

        let folders = lineFolders
        var perFolder = [[StaticTrainLine]](repeating: [], count: folders.count)
        let writeLock = NSLock()
        DispatchQueue.concurrentPerform(iterations: folders.count) { i in
            let decoded = LineStore.lines(folders[i])
            if !decoded.isEmpty {
                writeLock.lock()
                perFolder[i] = decoded
                writeLock.unlock()
            }
        }
        let built = perFolder.flatMap { $0 }
        linesLock.lock(); defer { linesLock.unlock() }
        if let cachedLines { return cachedLines }
        if version == linesVersion { cachedLines = built }
        return built
    }

    /// Downloaded folders whose Line.json this build cannot decode.
    public static func undecodableFolders() -> Set<String> {
        _ = loadedLines
        return LineStore.failedFolders
    }

    /// Folds freshly installed lines into the cache instead of dropping it, so
    /// installing one line does not re-read and re-decode every other one.
    public static func absorb(_ lines: [StaticTrainLine]) {
        guard !lines.isEmpty else { return }
        linesLock.lock()
        if var cached = cachedLines {
            let incoming = Set(lines.map(\.id))
            cached.removeAll { incoming.contains($0.id) }
            cached.append(contentsOf: lines)
            cachedLines = cached
        }
        linesVersion += 1
        linesLock.unlock()

        // Derived views are cheap to rebuild and hold no file I/O.
        displayLock.lock()
        cachedTrainLines = nil
        cachedLinesByStationName = nil
        cachedLinesByStationId = nil
        displayLock.unlock()
        snapshotLock.lock(); snapshots.removeAll(); generation += 1; snapshotLock.unlock()
        BadgeStyles.invalidate()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    /// Call after installing or removing line data. Clears the decoded lines
    /// and every per-day snapshot built from them.
    public static func invalidate() {
        linesLock.lock(); cachedLines = nil; linesVersion += 1; linesLock.unlock()
        displayLock.lock()
        cachedTrainLines = nil
        cachedLinesByStationName = nil
        cachedLinesByStationId = nil
        displayLock.unlock()
        snapshotLock.lock(); snapshots.removeAll(); generation += 1; snapshotLock.unlock()
        Catalog.reload()
        BadgeStyles.invalidate()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    public static let didChangeNotification = Notification.Name("StaticTrainDataDidChange")

    /// The service day (yyyyMMdd, JST) a date falls on.
    public static func dayKey(for date: Date) -> Int {
        ServiceDay(containing: date).key
    }

    /// Lines resolved for one service day, plus the lookup maps built from them.
    private struct Snapshot {
        let lines: [StaticTrainLine]
        let byId: [String: StaticTrainLine]
        let byStationId: [String: StaticTrainLine]
        let services = ServiceMemo()
        let links: LinksMemo

        init(_ lines: [StaticTrainLine]) {
            self.lines = lines
            self.byId = Dictionary(lines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var stations: [String: StaticTrainLine] = [:]
            for line in lines {
                for station in line.stations where stations[station.id] == nil {
                    stations[station.id] = line
                }
            }
            self.byStationId = stations
            self.links = LinksMemo(lines)
        }
    }

    /// Built on first use: only planning needs it.
    final class LinksMemo: @unchecked Sendable {
        private let lock = NSLock()
        private let lines: [StaticTrainLine]
        private var built: StationLinks?

        init(_ lines: [StaticTrainLine]) { self.lines = lines }

        var value: StationLinks {
            lock.lock()
            if let built { lock.unlock(); return built }
            lock.unlock()
            let links = StationLinks(lines: lines)
            lock.lock(); defer { lock.unlock() }
            if let built { return built }
            built = links
            return links
        }
    }

    private static let snapshotLock = NSLock()
    private static var snapshots: [Int: Snapshot] = [:]
    /// Bumped whenever line data changes, so caches built from it know to rebuild.
    public private(set) static var generation = 0

    /// Where passengers can change trains on `date`.
    public static func stationLinks(on date: Date = RailClock.now) -> StationLinks {
        snapshot(on: date).links.value
    }

    /// Most lines carry no revisions at all, so this is a cheap pass — but it is
    /// cached per day anyway, because the lookup maps are not.
    private static func snapshot(onDayKey key: Int) -> Snapshot {
        snapshotLock.lock()
        if let cached = snapshots[key] { snapshotLock.unlock(); return cached }
        let builtFrom = generation
        snapshotLock.unlock()

        // Built outside the lock: a search building tomorrow's must not hold up today's readers.
        let built = Snapshot(loadedLines.map { $0.applyingRevisions(onDayKey: key) })
        snapshotLock.lock()
        defer { snapshotLock.unlock() }
        if let cached = snapshots[key] { return cached }
        guard builtFrom == generation else { return built }
        // Only today and whatever date the user is planning for stay warm.
        if snapshots.count >= 4 { snapshots.removeAll() }
        snapshots[key] = built
        return built
    }

    private static func snapshot(on date: Date) -> Snapshot {
        snapshot(onDayKey: dayKey(for: date))
    }

    /// Today's catalog line with the memo its generated services live in, so
    /// the memo goes whenever the snapshot does (install, invalidate, new day).
    static func catalogLine(withId id: String) -> (line: StaticTrainLine, memo: ServiceMemo)? {
        let snapshot = snapshot(on: RailClock.now)
        guard let line = snapshot.byId[id] else { return nil }
        return (line, snapshot.services)
    }

    /// Every line, with each announced 改正 applied once its `validFrom` arrives.
    static var allLines: [StaticTrainLine] { snapshot(on: RailClock.now).lines }

    /// The same lines as they will read on `date` — for planning across a 改正.
    public static func lines(on date: Date) -> [StaticTrainLine] {
        snapshot(on: date).lines
    }

    public static func line(withId id: String) -> StaticTrainLine? {
        snapshot(on: RailClock.now).byId[id]
    }

    public static func line(withId id: String, on date: Date) -> StaticTrainLine? {
        snapshot(on: date).byId[id]
    }

    public static func line(containingStationId stationId: String) -> StaticTrainLine? {
        snapshot(on: RailClock.now).byStationId[stationId]
    }

    public static func line(containingStationId stationId: String, on date: Date) -> StaticTrainLine? {
        snapshot(on: date).byStationId[stationId]
    }

    /// Revisions announced for `lineId` but not yet in force on `date`.
    public static func upcomingRevisions(forLineId lineId: String,
                                         on date: Date = RailClock.now) -> [ScheduleRevision] {
        let today = dayKey(for: date)
        return (loadedLines.first { $0.id == lineId }?.scheduleRevisions ?? [])
            .filter { ($0.validFromDayKey ?? .max) > today }
            .sorted { ($0.validFromDayKey ?? 0) < ($1.validFromDayKey ?? 0) }
    }

    public static func delayCheckInfo(forLineId lineId: String) -> DelayCheckInfo? {
        snapshot(on: RailClock.now).byId[lineId]?.delayInfo
    }

    /// The line's own colour, straight from the data (no 改正 resolution needed).
    public static func colorHex(forLineId id: String) -> String? {
        loadedLines.first { $0.id == id }?.colorHex
    }

    /// Its own lock: building the list reaches back through `loadedLines`,
    /// and NSLock is not recursive.
    private static let displayLock = NSLock()
    private static var cachedTrainLines: [TrainLine]?

    /// Sorted display list. Cached: it is read per station row while a
    /// journey is on screen.
    public static func trainLines() -> [TrainLine] {
        displayLock.lock()
        if let cachedTrainLines { displayLock.unlock(); return cachedTrainLines }
        displayLock.unlock()

        let built = buildTrainLines()
        displayLock.lock(); cachedTrainLines = built; displayLock.unlock()
        return built
    }

    private static var cachedLinesByStationName: [String: [TrainLine]]?
    private static var cachedLinesByStationId: [String: [TrainLine]]?

    /// Every line serving the same physical station as `stationId` (matched by
    /// name and coordinate proximity via `StationLinks`), in `trainLines()` order.
    /// Indexed: the journey LCDs look up transfers on every frame.
    public static func trainLines(atStationId stationId: String) -> [TrainLine] {
        displayLock.lock()
        if let cachedLinesByStationId {
            displayLock.unlock()
            return cachedLinesByStationId[stationId] ?? []
        }
        displayLock.unlock()

        let lines = trainLines()
        var lineByStationId: [String: (index: Int, line: TrainLine)] = [:]
        for (index, line) in lines.enumerated() {
            for station in line.stations {
                lineByStationId[station.id] = (index, line)
            }
        }

        let links = stationLinks()
        var map: [String: [TrainLine]] = [:]
        for id in lineByStationId.keys where map[id] == nil {
            let groupIds = links.sameStation(as: id)
            var seenLines = Set<String>()
            let groupLines = groupIds
                .compactMap { lineByStationId[$0] }
                .sorted { $0.index < $1.index }
                .compactMap { entry -> TrainLine? in
                    seenLines.insert(entry.line.id).inserted ? entry.line : nil
                }
            for memberId in groupIds {
                map[memberId] = groupLines
            }
        }

        displayLock.lock(); cachedLinesByStationId = map; displayLock.unlock()
        return map[stationId] ?? []
    }

    /// Every line serving a station of this name, in `trainLines()` order.
    /// Indexed: the journey LCDs look up transfers on every frame.
    public static func trainLines(atStationNamed name: String) -> [TrainLine] {
        displayLock.lock()
        if let cachedLinesByStationName {
            displayLock.unlock()
            return cachedLinesByStationName[name] ?? []
        }
        displayLock.unlock()

        var map: [String: [TrainLine]] = [:]
        for line in trainLines() {
            for stationName in Set(line.stations.map(\.name)) {
                map[stationName, default: []].append(line)
            }
        }
        displayLock.lock(); cachedLinesByStationName = map; displayLock.unlock()
        return map[name] ?? []
    }

    private static func buildTrainLines() -> [TrainLine] {
        allLines
            .map(\.trainLine)
            .sorted {
                if $0.operatorId != $1.operatorId {
                    return $0.operatorId < $1.operatorId
                }
                return $0.nameEn < $1.nameEn
            }
    }

    public static var railDirections: [String: (ja: String, en: String)] {
        var map: [String: (ja: String, en: String)] = [:]
        for line in allLines {
            for direction in line.directions {
                map[direction.id] = (ja: direction.nameJa, en: direction.nameEn)
            }
        }
        return map
    }

    // MARK: Through Services (直通運転)

    /// Stations reachable beyond a junction via a through service onto a bundled line.
    public struct ThroughDestinationGroup {
        public let service: ThroughService
        public let connectingLine: StaticTrainLine
        /// Stations past the junction on the connecting line, in travel order.
        public let stations: [Station]
        /// Whether through trains traverse `connectingLine` in array order.
        public let connectingAscending: Bool
    }

    public static func throughDestinations(
        fromLineId lineId: String,
        boardingStationId: String? = nil
    ) -> [ThroughDestinationGroup] {
        guard let line = line(withId: lineId) else { return [] }
        var groups: [ThroughDestinationGroup] = []
        for service in line.throughServices {
            if let boardingStationId {
                guard let fromIdx = line.stations.firstIndex(where: { $0.id == boardingStationId }),
                      let jIdx = line.stations.firstIndex(where: { $0.id == service.junctionStationId })
                else { continue }
                switch service.end {
                case .ascending: guard fromIdx <= jIdx else { continue }
                case .descending: guard fromIdx >= jIdx else { continue }
                }
            }
            guard let group = destinationGroup(for: service, on: line) else { continue }
            groups.append(group)
            groups.append(contentsOf: chainedGroups(after: group))
        }
        return groups
    }

    private static func chainedGroups(after group: ThroughDestinationGroup) -> [ThroughDestinationGroup] {
        let line2 = group.connectingLine
        var result: [ThroughDestinationGroup] = []
        for onward in line2.throughServices {
            guard (onward.end == .ascending) == group.connectingAscending,
                  group.stations.contains(where: { $0.id == onward.junctionStationId }),
                  let g2 = destinationGroup(for: onward, on: line2)
            else { continue }
            let combined = ThroughService(
                junctionStationId: group.service.junctionStationId,
                end: group.service.end,
                lineNameJa: "\(group.service.lineNameJa)・\(onward.lineNameJa)",
                lineNameEn: "\(group.service.lineNameEn) & \(onward.lineNameEn)",
                towardJa: onward.towardJa,
                towardEn: onward.towardEn,
                connectingLineId: onward.connectingLineId
            )
            result.append(ThroughDestinationGroup(
                service: combined,
                connectingLine: g2.connectingLine,
                stations: g2.stations,
                connectingAscending: g2.connectingAscending
            ))
        }
        return result
    }

    private static func destinationGroup(
        for service: ThroughService,
        on line: StaticTrainLine
    ) -> ThroughDestinationGroup? {
        guard let targetId = service.connectingLineId,
              let target = StaticTrainData.line(withId: targetId),
              let junction = line.stations.first(where: { $0.id == service.junctionStationId }),
              let jIdx = target.stations.firstIndex(where: { $0.name == junction.name })
        else { return nil }

        let ascending: Bool
        if let reciprocal = target.throughServices.first(where: { ts in
            target.stations.first(where: { $0.id == ts.junctionStationId })?.name == junction.name
        }) {
            ascending = reciprocal.end == .descending
        } else if jIdx == 0 {
            ascending = true
        } else if jIdx == target.stations.count - 1 {
            ascending = false
        } else {
            return nil
        }

        let beyond = ascending
            ? Array(target.stations[(jIdx + 1)...])
            : Array(target.stations[..<jIdx].reversed())
        guard !beyond.isEmpty else { return nil }
        return ThroughDestinationGroup(
            service: service, connectingLine: target,
            stations: beyond, connectingAscending: ascending
        )
    }

    // MARK: Direct Route Search

    public struct DirectRouteOption: Identifiable {
        /// Line to generate services from (composite when the route runs through a junction).
        public let staticLine: StaticTrainLine
        /// The line the passenger boards on (used for color, symbol, and display).
        public let boardingLine: StaticTrainLine
        public let fromStation: Station
        public let toStation: Station
        public let isThrough: Bool

        public var id: String { "\(staticLine.id)|\(fromStation.id)|\(toStation.id)" }
    }

    /// Single-train rides, including 直通, between two stations or any
    /// station that is the same place as either.
    public static func directRoutes(
        fromStationId: String,
        toStationId: String,
        avoidingLineIds: Set<String> = []
    ) -> [DirectRouteOption] {
        let links = stationLinks()
        let fromIds = Set(links.sameStation(as: fromStationId))
        let toIds = Set(links.sameStation(as: toStationId))
        guard fromIds.isDisjoint(with: toIds) else { return [] }
        func isAvoided(_ lineId: String) -> Bool {
            guard !avoidingLineIds.isEmpty else { return false }
            return lineId.split(separator: "+").contains { avoidingLineIds.contains(String($0)) }
        }
        var options: [DirectRouteOption] = []
        for line in allLines {
            guard !isAvoided(line.id),
                  let from = line.stations.first(where: { fromIds.contains($0.id) }) else { continue }

            if let to = line.stations.first(where: { toIds.contains($0.id) }) {
                if let resolved = resolveJourneyLine(
                    lineId: line.id, fromStationId: from.id, toStationId: to.id
                ) {
                    options.append(DirectRouteOption(
                        staticLine: resolved.staticLine,
                        boardingLine: line,
                        fromStation: from,
                        toStation: to,
                        isThrough: false
                    ))
                }
                continue
            }

            for group in throughDestinations(fromLineId: line.id, boardingStationId: from.id) {
                guard let to = group.stations.first(where: { toIds.contains($0.id) }),
                      let resolved = resolveJourneyLine(
                          lineId: line.id, fromStationId: from.id, toStationId: to.id
                      ),
                      !isAvoided(resolved.staticLine.id)
                else { continue }
                options.append(DirectRouteOption(
                    staticLine: resolved.staticLine,
                    boardingLine: line,
                    fromStation: from,
                    toStation: to,
                    isThrough: true
                ))
            }
        }
        return options
    }

    // MARK: Transfer Route Planning (乗り換え)

    public struct TransferLeg {
        /// The composite line when the leg runs through a junction (直通).
        public let staticLine: StaticTrainLine
        public let fromStation: Station
        public let toStation: Station
        /// The line boarded; differs from `staticLine` on a 直通 leg.
        public var boardingLine: StaticTrainLine
        public var isThrough: Bool { boardingLine.id != staticLine.id }
        /// Riding time as planned, expresses included; nil when unknown.
        public var minutes: Double?

        init(staticLine: StaticTrainLine, fromStation: Station, toStation: Station,
             boardingLine: StaticTrainLine? = nil, minutes: Double? = nil) {
            self.staticLine = staticLine
            self.fromStation = fromStation
            self.toStation = toStation
            self.boardingLine = boardingLine ?? staticLine
            self.minutes = minutes
        }
    }

    /// Time assumed for walking between platforms when changing trains.
    public static let transferBufferMinutes: Double = 5

    /// What a change of trains costs beyond the clock: stairs, gates, the risk
    /// of missing the connection. Without it the search sells a transfer for any
    /// few-minute saving.
    public static let defaultTransferAversionMinutes: Double = 5

    /// The unlisted hop closing a loop, taken as the line's average hop.
    /// nil when the line is not a usable loop.
    static func loopSeamMinutes(_ line: StaticTrainLine) -> Double? {
        let hops = line.hopTimesMinutes
        guard line.isLoop, hops.count == line.stations.count - 1,
              line.stations.count > 2, !hops.isEmpty
        else { return nil }
        return hops.reduce(0, +) / Double(hops.count)
    }

    public static func estimatedRide(
        on line: StaticTrainLine,
        fromStationId: String,
        toStationId: String
    ) -> (stations: [Station], minutes: Double)? {
        let stations = line.stations
        guard let fromIdx = stations.firstIndex(where: { $0.id == fromStationId }),
              let toIdx = stations.firstIndex(where: { $0.id == toStationId }),
              fromIdx != toIdx
        else { return nil }

        let downHops = line.hopTimesMinutes
        let upHops = line.upHopTimesMinutes ?? downHops
        let range = min(fromIdx, toIdx)..<max(fromIdx, toIdx)
        let directHops = fromIdx < toIdx ? downHops : upHops
        let directMinutes = directHops[range].reduce(0, +)
        let directPath: [Station] = fromIdx < toIdx
            ? Array(stations[fromIdx...toIdx])
            : Array(stations[toIdx...fromIdx].reversed())

        guard let seamHop = loopSeamMinutes(line) else { return (directPath, directMinutes) }

        let wrapHops = fromIdx < toIdx ? upHops : downHops
        let wrapMinutes = wrapHops.reduce(0, +) + seamHop - wrapHops[range].reduce(0, +)
        guard wrapMinutes < directMinutes else { return (directPath, directMinutes) }

        let count = stations.count
        let step = fromIdx < toIdx ? -1 : 1
        var path = [stations[fromIdx]]
        var idx = fromIdx
        while idx != toIdx {
            idx = ((idx + step) % count + count) % count
            path.append(stations[idx])
        }
        return (path, wrapMinutes)
    }

    public static func planTransferRoute(
        throughStationIds ids: [String],
        maxTransfers: Int = 3,
        transferMinutes: Double = transferBufferMinutes,
        walkPace: Double = 1,
        transferAversionMinutes: Double = defaultTransferAversionMinutes,
        avoidingLineIds: Set<String> = [],
        expressHops: TransitRouter.ExpressHops? = nil
    ) -> [TransferLeg]? {
        guard ids.count >= 2 else { return nil }
        var plan: [TransferLeg] = []
        for (from, to) in zip(ids, ids.dropFirst()) {
            guard var segment = planTransferRoute(
                      fromStationId: from,
                      toStationId: to,
                      maxTransfers: maxTransfers,
                      transferMinutes: transferMinutes,
                      walkPace: walkPace,
                      transferAversionMinutes: transferAversionMinutes,
                      avoidingLineIds: avoidingLineIds,
                      expressHops: expressHops
                  )
            else { return nil }

            if let last = plan.last, let first = segment.first,
               !last.isThrough, !first.isThrough,
               last.staticLine.id == first.staticLine.id,
               last.toStation.id == first.fromStation.id,
               continuesSameDirection(last, first) {
                plan.removeLast()
                segment[0] = TransferLeg(
                    staticLine: first.staticLine,
                    fromStation: last.fromStation,
                    toStation: first.toStation,
                    minutes: last.minutes.flatMap { a in first.minutes.map { a + $0 } }
                )
            }
            plan.append(contentsOf: segment)
        }
        return plan.isEmpty ? nil : plan
    }

    private static func continuesSameDirection(_ first: TransferLeg, _ second: TransferLeg) -> Bool {
        let stations = first.staticLine.stations
        guard let aFrom = stations.firstIndex(where: { $0.id == first.fromStation.id }),
              let aTo = stations.firstIndex(where: { $0.id == first.toStation.id }),
              let bFrom = stations.firstIndex(where: { $0.id == second.fromStation.id }),
              let bTo = stations.firstIndex(where: { $0.id == second.toStation.id })
        else { return false }
        return (aTo > aFrom) == (bTo > bFrom)
    }

    /// Fewest-minutes route by hop times alone, for when the timetable is set aside.
    public static func planTransferRoute(
        fromStationId: String,
        toStationId: String,
        maxTransfers: Int = 3,
        transferMinutes: Double = transferBufferMinutes,
        walkPace: Double = 1,
        transferAversionMinutes: Double = defaultTransferAversionMinutes,
        avoidingLineIds: Set<String> = [],
        expressHops: TransitRouter.ExpressHops? = nil
    ) -> [TransferLeg]? {
        let links = stationLinks()
        let goalIds = Set(links.sameStation(as: toStationId))
        let startIds = links.sameStation(as: fromStationId)
        guard !goalIds.contains(fromStationId) else { return nil }
        let lines = avoidingLineIds.isEmpty
            ? allLines
            : allLines.filter { !avoidingLineIds.contains($0.id) }
        // Expected wait plus the standing dislike of changing trains; the walk
        // itself depends on how far apart the platforms are.
        let changeMinutes = 3 + transferAversionMinutes
        func transferWalkMinutes(_ meters: Double) -> Double {
            Double(StationLinks.transferSeconds(meters: meters, transferMinutes: transferMinutes,
                                                walkPace: walkPace)) / 60
        }
        func endpointWalkMinutes(_ meters: Double) -> Double {
            Double(StationLinks.walkSeconds(meters: meters, walkPace: walkPace)) / 60
        }

        // 直通: riding on past a junction onto the partner line is no change.
        let lineIndex = Dictionary(lines.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        var throughEdges: [RouteNode: [(to: RouteNode, minutes: Double, ascending: Bool)]] = [:]
        for (li, line) in lines.enumerated() {
            for service in line.throughServices {
                guard let jIdx = line.stations.firstIndex(where: { $0.id == service.junctionStationId }),
                      let group = destinationGroup(for: service, on: line),
                      let partner = lineIndex[group.connectingLine.id],
                      let beyond = group.stations.first,
                      let bIdx = group.connectingLine.stations.firstIndex(where: { $0.id == beyond.id }),
                      let tIdx = group.connectingLine.stations.firstIndex(where: { $0.name == line.stations[jIdx].name })
                else { continue }
                let target = group.connectingLine
                let hop = bIdx > tIdx
                    ? target.hopTimesMinutes[tIdx]
                    : (target.upHopTimesMinutes ?? target.hopTimesMinutes)[bIdx]
                throughEdges[RouteNode(line: li, idx: jIdx, transfers: 0), default: []].append(
                    (RouteNode(line: partner, idx: bIdx, transfers: 0), hop, service.end == .ascending))
            }
        }

        var nodesById: [String: [RouteNode]] = [:]
        for (li, line) in lines.enumerated() {
            for (si, station) in line.stations.enumerated() {
                nodesById[station.id, default: []].append(RouteNode(line: li, idx: si, transfers: 0))
            }
        }
        // Stations a short walk from the start or end are a street walk, not a change.
        var startCosts: [RouteNode: Double] = [:]
        for id in startIds {
            for node in nodesById[id] ?? [] { startCosts[node] = 0 }
            for link in links.links[id] ?? [] where !startIds.contains(link.stationId) {
                for node in nodesById[link.stationId] ?? [] {
                    startCosts[node] = min(startCosts[node] ?? .infinity, endpointWalkMinutes(link.meters))
                }
            }
        }
        var goalWalkByStation: [String: Double] = [:]
        for id in goalIds {
            goalWalkByStation[id] = 0
            for link in links.links[id] ?? [] where !goalIds.contains(link.stationId) {
                goalWalkByStation[link.stationId] = min(
                    goalWalkByStation[link.stationId] ?? .infinity,
                    endpointWalkMinutes(link.meters)
                )
            }
        }
        guard !startCosts.isEmpty, goalWalkByStation.keys.contains(where: { nodesById[$0] != nil }) else { return nil }

        // Each transfer count is its own layer, so a quick path that has spent
        // its changes can't block a slower one that still has changes left.
        var best: [RouteNode: (cost: Double, parent: RouteNode?)] = [:]
        var frontier = RouteFrontier()
        for (node, cost) in startCosts {
            best[node] = (cost, nil)
            frontier.push(cost: cost, node: node)
        }

        var goal: RouteNode?
        var bestGoalCost = Double.infinity
        while let (cost, node) = frontier.pop() {
            if cost >= bestGoalCost { break }
            guard let entry = best[node], entry.cost == cost else { continue }

            let line = lines[node.line]
            let station = line.stations[node.idx]
            if let walkToGoal = goalWalkByStation[station.id] {
                let total = cost + walkToGoal
                if total < bestGoalCost || (abs(total - bestGoalCost) <= 0.001 && node.transfers < (goal?.transfers ?? .max)) {
                    bestGoalCost = total
                    goal = node
                }
                if walkToGoal == 0 { break }
            }

            func relax(_ next: RouteNode, cost nextCost: Double) {
                if let existing = best[next], existing.cost <= nextCost { return }
                best[next] = (nextCost, node)
                frontier.push(cost: nextCost, node: next)
            }
            func ride(to idx: Int, minutes: Double) {
                relax(RouteNode(line: node.line, idx: idx, transfers: node.transfers),
                      cost: cost + minutes)
            }

            let upHops = line.upHopTimesMinutes ?? line.hopTimesMinutes
            if node.idx > 0 {
                ride(to: node.idx - 1, minutes: upHops[node.idx - 1])
            }
            if node.idx < line.stations.count - 1 {
                ride(to: node.idx + 1, minutes: line.hopTimesMinutes[node.idx])
            }

            // A loop's two ends are one hop apart, not a whole circuit.
            if let seam = loopSeamMinutes(line) {
                let last = line.stations.count - 1
                if node.idx == 0 {
                    ride(to: last, minutes: seam)
                } else if node.idx == last {
                    ride(to: 0, minutes: seam)
                }
            }

            for hop in expressHops?.hops(onLine: line.id, from: node.idx) ?? [] {
                ride(to: hop.to, minutes: hop.minutes)
            }

            if let parent = entry.parent, parent.line == node.line {
                // Only trains heading for the junction's far side run through.
                for edge in throughEdges[RouteNode(line: node.line, idx: node.idx, transfers: 0)] ?? []
                where (parent.idx < node.idx) == edge.ascending {
                    relax(RouteNode(line: edge.to.line, idx: edge.to.idx, transfers: node.transfers),
                          cost: cost + edge.minutes)
                }
            }

            if node.transfers < maxTransfers {
                for link in links.links[station.id] ?? [] {
                    for sibling in nodesById[link.stationId] ?? [] where sibling.line != node.line {
                        relax(RouteNode(line: sibling.line, idx: sibling.idx, transfers: node.transfers + 1),
                              cost: cost + transferWalkMinutes(link.meters) + changeMinutes)
                    }
                }
            }
        }

        guard var cursor = goal else { return nil }

        // Walk parents back to the start, then compress into per-line legs
        var path: [RouteNode] = [cursor]
        while let parent = best[cursor]?.parent {
            path.append(parent)
            cursor = parent
        }
        path.reverse()

        // A change of line within one transfer layer is a 直通 hop, not a change.
        var legs: [TransferLeg] = []
        func plainLeg(_ start: RouteNode, _ end: RouteNode) {
            let line = lines[start.line]
            guard start.idx != end.idx else { return }
            legs.append(TransferLeg(staticLine: line, fromStation: line.stations[start.idx],
                                    toStation: line.stations[end.idx],
                                    minutes: (best[end]?.cost ?? 0) - (best[start]?.cost ?? 0)))
        }
        func closeLeg(_ range: ClosedRange<Int>) {
            let start = path[range.lowerBound]
            let end = path[range.upperBound]
            if start.line == end.line {
                plainLeg(start, end)
                return
            }
            let boarding = lines[start.line]
            let from = boarding.stations[start.idx]
            let to = lines[end.line].stations[end.idx]
            if let composite = resolveJourneyLine(lineId: boarding.id, fromStationId: from.id,
                                                  toStationId: to.id)?.staticLine {
                legs.append(TransferLeg(staticLine: composite, fromStation: from, toStation: to,
                                        boardingLine: boarding,
                                        minutes: (best[end]?.cost ?? 0) - (best[start]?.cost ?? 0)))
                return
            }
            // No composite to ride on: fall back to one leg per line.
            var pieceStart = range.lowerBound
            for i in range.dropFirst() where path[i].line != path[i - 1].line {
                plainLeg(path[pieceStart], path[i - 1])
                pieceStart = i
            }
            plainLeg(path[pieceStart], end)
        }
        var legStart = 0
        for i in 1..<path.count where path[i].transfers != path[i - 1].transfers {
            closeLeg(legStart...(i - 1))
            legStart = i
        }
        closeLeg(legStart...(path.count - 1))
        return legs.isEmpty ? nil : legs
    }

    private struct RouteNode: Hashable {
        let line: Int
        let idx: Int
        let transfers: Int
    }

    /// Binary min-heap on cost; equal costs pop the fewer-transfer node first.
    private struct RouteFrontier {
        private var heap: [(cost: Double, node: RouteNode)] = []

        private func precedes(_ a: Int, _ b: Int) -> Bool {
            let x = heap[a]
            let y = heap[b]
            if abs(x.cost - y.cost) > 0.001 { return x.cost < y.cost }
            return x.node.transfers < y.node.transfers
        }

        mutating func push(cost: Double, node: RouteNode) {
            heap.append((cost, node))
            var child = heap.count - 1
            while child > 0 {
                let parent = (child - 1) / 2
                guard precedes(child, parent) else { break }
                heap.swapAt(child, parent)
                child = parent
            }
        }

        mutating func pop() -> (Double, RouteNode)? {
            guard !heap.isEmpty else { return nil }
            heap.swapAt(0, heap.count - 1)
            let top = heap.removeLast()
            var parent = 0
            while true {
                let left = parent * 2 + 1
                let right = left + 1
                var next = parent
                if left < heap.count, precedes(left, next) { next = left }
                if right < heap.count, precedes(right, next) { next = right }
                guard next != parent else { break }
                heap.swapAt(parent, next)
                parent = next
            }
            return (top.cost, top.node)
        }
    }

    public struct ResolvedJourneyLine {
        public let staticLine: StaticTrainLine
        public let isThrough: Bool
        public let throughService: ThroughService?
    }

    public static func resolveJourneyLine(
        lineId: String,
        fromStationId: String,
        toStationId: String
    ) -> ResolvedJourneyLine? {
        guard let line = line(withId: lineId),
              let fromIdx = line.stations.firstIndex(where: { $0.id == fromStationId })
        else { return nil }

        if line.stations.contains(where: { $0.id == toStationId }) {
            return ResolvedJourneyLine(staticLine: line, isThrough: false, throughService: nil)
        }

        for service in line.throughServices {
            guard let jIdx = line.stations.firstIndex(where: { $0.id == service.junctionStationId })
            else { continue }
            switch service.end {
            case .ascending: guard fromIdx <= jIdx else { continue }
            case .descending: guard fromIdx >= jIdx else { continue }
            }
            guard let group = destinationGroup(for: service, on: line) else { continue }

            if group.stations.contains(where: { $0.id == toStationId }) {
                guard let composite = compositeLine(origin: line, group: group) else { continue }
                return ResolvedJourneyLine(staticLine: composite, isThrough: true, throughService: service)
            }

            // Two-junction chain onto a third line
            let line2 = group.connectingLine
            for onward in line2.throughServices {
                guard (onward.end == .ascending) == group.connectingAscending,
                      group.stations.contains(where: { $0.id == onward.junctionStationId }),
                      let g2 = destinationGroup(for: onward, on: line2),
                      g2.stations.contains(where: { $0.id == toStationId }),
                      let first = compositeLine(origin: line, group: group)
                else { continue }

                let onwardForComposite = ThroughService(
                    junctionStationId: onward.junctionStationId,
                    end: .ascending,
                    lineNameJa: onward.lineNameJa,
                    lineNameEn: onward.lineNameEn,
                    towardJa: onward.towardJa,
                    towardEn: onward.towardEn,
                    connectingLineId: onward.connectingLineId
                )
                let secondGroup = ThroughDestinationGroup(
                    service: onwardForComposite,
                    connectingLine: g2.connectingLine,
                    stations: g2.stations,
                    connectingAscending: g2.connectingAscending
                )
                guard let composite = compositeLine(origin: first, group: secondGroup) else { continue }
                return ResolvedJourneyLine(staticLine: composite, isThrough: true, throughService: service)
            }
        }
        return nil
    }

    private static func compositeLine(
        origin: StaticTrainLine,
        group: ThroughDestinationGroup
    ) -> StaticTrainLine? {
        let service = group.service
        guard let jIdx = origin.stations.firstIndex(where: { $0.id == service.junctionStationId })
        else { return nil }
        let originAscending = service.end == .ascending

        let originStations: [Station]
        let originHops: [Double]
        if originAscending {
            originStations = Array(origin.stations[...jIdx])
            originHops = Array(origin.hopTimesMinutes[..<jIdx])
        } else {
            let hops = origin.upHopTimesMinutes ?? origin.hopTimesMinutes
            originStations = Array(origin.stations[jIdx...].reversed())
            originHops = Array(hops[jIdx...].reversed())
        }

        let target = group.connectingLine
        guard let junctionName = originStations.last?.name,
              let tIdx = target.stations.firstIndex(where: { $0.name == junctionName }),
              let firstBeyond = group.stations.first,
              let bIdx = target.stations.firstIndex(where: { $0.id == firstBeyond.id })
        else { return nil }

        let targetHops: [Double] = bIdx > tIdx
            ? Array(target.hopTimesMinutes[tIdx...])
            : Array((target.upHopTimesMinutes ?? target.hopTimesMinutes)[..<tIdx].reversed())

        let stations = originStations + group.stations
        let hops = originHops + targetHops
        guard hops.count == stations.count - 1 else { return nil }

        let basis = origin.directions.first(where: { $0.isAscending == originAscending })
            ?? origin.directions[0]

        let junctionOffset = originHops.reduce(0, +)
        let junctionTargetId = target.stations[tIdx].id
        let connectingDirection = target.directions.first {
            $0.isAscending == group.connectingAscending
        }
        let connectingOriginatesAtJunction = group.connectingAscending
            ? tIdx == 0
            : tIdx == target.stations.count - 1
        let junctionIsOriginTerminus = originAscending
            ? jIdx == origin.stations.count - 1
            : jIdx == 0

        func rebasedRuns(_ runs: [ExactRun]) -> [ExactRun] {
            runs.compactMap { run in
                guard run.continuesBeyond, run.terminusStationId == service.junctionStationId
                else { return nil }
                return ExactRun(run.departure, terminusStationId: nil, startsHere: run.startsHere)
            }
        }
        func rebasedPattern(_ pattern: ServicePattern) -> ServicePattern {
            guard !junctionIsOriginTerminus, let runs = pattern.exactRuns else { return pattern }
            return ServicePattern(
                first: pattern.firstDeparture, last: pattern.lastDeparture,
                bands: [], trainType: pattern.trainType, exactRuns: rebasedRuns(runs)
            )
        }
        func rebasedOrigin(_ io: IntermediateOrigin) -> IntermediateOrigin {
            guard !junctionIsOriginTerminus,
                  io.weekdayRuns != nil || io.saturdayHolidayRuns != nil
            else { return io }
            return IntermediateOrigin(
                stationId: io.stationId,
                weekdayRuns: rebasedRuns(io.weekdayRuns ?? []),
                saturdayHolidayRuns: rebasedRuns(io.saturdayHolidayRuns ?? [])
            )
        }

        let weekday: ServicePattern
        let saturdayHoliday: ServicePattern
        let intermediateOrigins: [IntermediateOrigin]
        var exactStationTimes: [String: [Int]]? = nil

        // Preferred: carry each side's real timetable across the junction, so neither
        // half of a through journey falls back to averaged hop times.
        let stitchedWeekday = stitchedRuns(
            origin: origin, originAscending: originAscending,
            junctionIndex: originStations.count - 1,
            target: target, targetAscending: group.connectingAscending, targetJunctionIndex: tIdx,
            compositeHops: hops, calendar: .weekday
        )
        let stitchedHoliday = stitchedRuns(
            origin: origin, originAscending: originAscending,
            junctionIndex: originStations.count - 1,
            target: target, targetAscending: group.connectingAscending, targetJunctionIndex: tIdx,
            compositeHops: hops, calendar: .saturdayHoliday
        )

        if !stitchedWeekday.isEmpty, !stitchedHoliday.isEmpty {
            var times: [String: [Int]] = [:]
            var fullRuns: [ScheduleCalendar: [ExactRun]] = [:]
            var originRuns: [String: (weekday: [ExactRun], holiday: [ExactRun])] = [:]
            var originOrder: [String] = []

            for (calendar, runs) in [(ScheduleCalendar.weekday, stitchedWeekday),
                                     (.saturdayHoliday, stitchedHoliday)] {
                for run in runs {
                    guard run.startIndex < stations.count - 1 else { continue }
                    let station = stations[run.startIndex]
                    times["\(calendar.rawValue)|A|\(station.id)|\(run.departure)"] = run.times
                    let exact = ExactRun(
                        run.departure, startsHere: run.startsHere, trainType: run.type
                    )
                    if run.startIndex == 0 {
                        fullRuns[calendar, default: []].append(exact)
                    } else {
                        if originRuns[station.id] == nil { originOrder.append(station.id) }
                        if calendar == .weekday {
                            originRuns[station.id, default: ([], [])].weekday.append(exact)
                        } else {
                            originRuns[station.id, default: ([], [])].holiday.append(exact)
                        }
                    }
                }
            }

            func pattern(_ calendar: ScheduleCalendar) -> ServicePattern {
                let runs = (fullRuns[calendar] ?? []).sorted { $0.departure < $1.departure }
                return ServicePattern(
                    first: runs.first?.departure ?? "", last: runs.last?.departure ?? "",
                    bands: [], trainType: basis.pattern(for: calendar).trainType, exactRuns: runs
                )
            }
            weekday = pattern(.weekday)
            saturdayHoliday = pattern(.saturdayHoliday)
            intermediateOrigins = originOrder.compactMap { id in
                guard let entry = originRuns[id] else { return nil }
                return IntermediateOrigin(
                    stationId: id,
                    weekdayRuns: entry.weekday.sorted { $0.departure < $1.departure },
                    saturdayHolidayRuns: entry.holiday.sorted { $0.departure < $1.departure }
                )
            }
            exactStationTimes = times
        } else if let connecting = connectingDirection, connectingOriginatesAtJunction,
           let throughWeekday = junctionRunPattern(
               runs: connecting.weekday.exactRuns,
               trainType: connecting.weekday.trainType, minusMinutes: junctionOffset),
           let throughHoliday = junctionRunPattern(
               runs: connecting.saturdayHoliday.exactRuns,
               trainType: connecting.saturdayHoliday.trainType, minusMinutes: junctionOffset) {
            weekday = throughWeekday
            saturdayHoliday = throughHoliday
            intermediateOrigins = connecting.intermediateOrigins
        } else if let connecting = connectingDirection,
                  let junctionIO = connecting.intermediateOrigins.first(where: { $0.stationId == junctionTargetId }),
                  let throughWeekday = junctionRunPattern(
                      runs: junctionIO.weekdayRuns,
                      trainType: connecting.weekday.trainType, minusMinutes: junctionOffset),
                  let throughHoliday = junctionRunPattern(
                      runs: junctionIO.saturdayHolidayRuns,
                      trainType: connecting.saturdayHoliday.trainType, minusMinutes: junctionOffset) {
            weekday = throughWeekday
            saturdayHoliday = throughHoliday
            intermediateOrigins = connecting.intermediateOrigins.filter { $0.stationId != junctionTargetId }
        } else {
            weekday = rebasedPattern(basis.weekday)
            saturdayHoliday = rebasedPattern(basis.saturdayHoliday)
            intermediateOrigins = basis.intermediateOrigins.map(rebasedOrigin)
        }

        let direction = StaticLineDirection(
            id: "static.RailDirection:Composite.\(origin.id).\(target.id)",
            nameJa: service.towardJa,
            nameEn: service.towardEn,
            isAscending: true,
            weekday: weekday,
            saturdayHoliday: saturdayHoliday,
            intermediateOrigins: intermediateOrigins
        )

        var composite = StaticTrainLine(
            id: "\(origin.id)+\(target.id)",
            name: LocalizedText.joined(origin.name, target.name,
                                       separator: "〜", englishSeparator: " – "),
            operatorId: origin.operatorId,
            colorHex: origin.colorHex,
            stations: stations,
            hopTimesMinutes: hops,
            directions: [direction],
            delayInfo: origin.delayInfo
        )
        composite.exactStationTimes = exactStationTimes
        return composite
    }

    /// Joins each origin-side run to the target-side run it becomes at the junction,
    /// producing composite-indexed times. Empty when neither side has exact runs.
    private static func stitchedRuns(
        origin: StaticTrainLine,
        originAscending: Bool,
        junctionIndex: Int,
        target: StaticTrainLine,
        targetAscending: Bool,
        targetJunctionIndex: Int,
        compositeHops: [Double],
        calendar: ScheduleCalendar
    ) -> [RunTimes] {
        let originRuns = StaticTimetableGenerator.directionRuns(
            line: origin, ascending: originAscending, calendar: calendar
        )
        guard !originRuns.isEmpty else { return [] }

        let targetJunction = targetAscending
            ? targetJunctionIndex
            : target.stations.count - 1 - targetJunctionIndex
        // Target runs that call at the junction and continue past it, keyed by junction minute.
        var continuations: [Int: [Int]] = [:]
        let targetRuns = StaticTimetableGenerator.directionRuns(
            line: target, ascending: targetAscending, calendar: calendar
        )
        for (i, run) in targetRuns.enumerated() {
            let offset = targetJunction - run.startIndex
            guard offset >= 0, offset < run.times.count - 1, run.times[offset] >= 0 else { continue }
            continuations[run.times[offset], default: []].append(i)
        }

        var cumulative: [Double] = [0]
        for hop in compositeHops { cumulative.append((cumulative.last ?? 0) + hop) }

        return originRuns.compactMap { run in
            let offset = junctionIndex - run.startIndex
            guard offset > 0 else { return nil }             // boards at or past the junction
            guard offset < run.times.count else { return run } // terminates before the junction
            var times = Array(run.times[...offset])
            guard let junctionMinute = times.last, junctionMinute >= 0 else { return run }

            // Only trains whose last stop is the junction, and that aren't booked to
            // terminate there, run through. Others stay truncated at the junction.
            guard offset == run.times.count - 1, run.terminates != true else {
                return RunTimes(
                    startIndex: run.startIndex, departure: run.departure,
                    times: times, startsHere: run.startsHere, type: run.type,
                    terminates: true
                )
            }

            // Through trains are timed to the minute at the junction, but a run whose
            // arrival and departure straddle a minute boundary can be off by one.
            let match = [0, 1, -1].lazy
                .compactMap { continuations[junctionMinute + $0] }
                .first
            if let match {
                let pick = match.first { !targetRuns[$0].startsHere } ?? match[0]
                let onward = targetRuns[pick]
                times += onward.times[(targetJunction - onward.startIndex + 1)...]
            } else {
                // No through run at this minute: extrapolate with hop times, as before.
                let base = cumulative[junctionIndex]
                times += ((junctionIndex + 1)..<cumulative.count).map {
                    junctionMinute + Int((cumulative[$0] - base).rounded())
                }
            }
            return RunTimes(
                startIndex: run.startIndex, departure: run.departure,
                times: times, startsHere: run.startsHere, type: run.type,
                terminates: run.terminates
            )
        }
    }

    private static func junctionRunPattern(
        runs: [ExactRun]?,
        trainType: TrainService.TrainType,
        minusMinutes offset: Double
    ) -> ServicePattern? {
        guard let runs else { return nil }
        let shift = Int(offset.rounded())
        let shifted: [ExactRun] = runs.compactMap { run in
            guard !run.startsHere,
                  let depSec = TimetableEntry.parseRailTime(run.departure)
            else { return nil }
            let minutes = max(0, depSec / 60 - shift)
            return ExactRun(
                String(format: "%02d:%02d", minutes / 60, minutes % 60),
                terminusStationId: run.terminusStationId,
                startsHere: false,
                continuesBeyond: run.continuesBeyond,
                throughDest: run.throughDest
            )
        }
        return ServicePattern(
            first: shifted.first?.departure ?? "",
            last: shifted.last?.departure ?? "",
            bands: [],
            trainType: trainType,
            exactRuns: shifted
        )
    }
}

// MARK: - Static Timetable Generator

/// Generating a busy line's services takes tens of milliseconds, and boards,
/// pickers and the widget keep asking for the same few lines.
final class ServiceMemo: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String: [TrainService]] = [:]
    private var order: [String] = []
    // A busy line's services run to several MB.
    private let limit = 12

    func value(_ key: String, _ build: () -> [TrainService]) -> [TrainService] {
        lock.lock()
        if let hit = entries[key] {
            order.removeAll { $0 == key }
            order.append(key)
            lock.unlock()
            return hit
        }
        lock.unlock()

        let built = build()
        lock.lock(); defer { lock.unlock() }
        if entries[key] == nil {
            entries[key] = built
            order.append(key)
            if order.count > limit { entries[order.removeFirst()] = nil }
        }
        return built
    }
}

public enum StaticTimetableGenerator {

    // MARK: Train Services

    public static func services(for line: StaticTrainLine, calendar: ScheduleCalendar) -> [TrainService] {
        if let runs = line.timetableRuns {
            return timetableServices(line: line, runs: runs.filter { $0.calendar == calendar })
        }
        return line.directions.flatMap { services(for: line, direction: $0, calendar: calendar) }
    }

    /// Today's services for a catalog line, memoized; nil for ids outside the
    /// catalog (composites). Lines read for another date go through `services(for:)`.
    public static func services(forLineId id: String, calendar: ScheduleCalendar) -> [TrainService]? {
        guard let (line, memo) = StaticTrainData.catalogLine(withId: id) else { return nil }
        if line.timetableRuns != nil {
            return memo.value("\(id)|\(calendar.rawValue)") { services(for: line, calendar: calendar) }
        }
        return line.directions.indices.flatMap { index in
            memo.value("\(id)|\(calendar.rawValue)|\(index)") {
                services(for: line, direction: line.directions[index], calendar: calendar)
            }
        }
    }

    private static func cars(_ counts: [Int]?, offset: Int, segments: Int) -> Int? {
        guard let counts, offset < segments, counts.count == 1 || counts.count == segments else { return nil }
        let count = counts[counts.count == 1 ? 0 : offset]
        return (1...32).contains(count) ? count : nil
    }

    private static func timetableServices(line: StaticTrainLine, runs: [TimetableRun]) -> [TrainService] {
        let n = line.stations.count
        func absIndex(_ start: Int, _ k: Int, ascending: Bool) -> Int? {
            let raw = start + (ascending ? k : -k)
            if line.isLoop { return ((raw % n) + n) % n }
            return (raw >= 0 && raw < n) ? raw : nil
        }
        return runs.compactMap { run in
            guard let first = run.stops.first, line.stations.indices.contains(run.startIndex) else { return nil }
            let lastIdx = run.stops.count - 1
            guard let destAbs = absIndex(run.startIndex, lastIdx, ascending: run.ascending) else { return nil }
            let serviceId = "\(line.id).\(run.ascending ? "A" : "D").tt.\(run.startIndex).\(timeString(first))"
            let counts = line.runCarCounts?["\(run.calendar.rawValue)|\(run.ascending ? "A" : "D")|\(line.stations[run.startIndex].id)|\(timeString(first))"]
            let entries = run.stops.indices.compactMap { k -> TimetableEntry? in
                let m = run.stops[k]
                guard m >= 0 else { return nil }   // train passes this station
                guard let abs = absIndex(run.startIndex, k, ascending: run.ascending) else { return nil }
                let time = timeString(m)
                return TimetableEntry(
                    id: "\(serviceId)_\(k)",
                    stationId: line.stations[abs].id,
                    arrivalTime: k == 0 ? nil : time,
                    departureTime: (k == lastIdx && run.terminates) ? nil : time,
                    departureCarCount: cars(counts, offset: k, segments: lastIdx)
                )
            }
            guard entries.count >= 2 else { return nil }
            return TrainService(
                id: serviceId,
                lineId: line.id,
                trainType: run.type,
                direction: run.ascending ? .outbound : .inbound,
                timetable: entries,
                destinationStationId: line.stations[destAbs].id,
                originatesAtStart: run.startsHere,
                throughDestination: run.throughDest,
                serviceLineId: run.serviceLineId
            )
        }
    }

    private static func services(
        for line: StaticTrainLine,
        direction: StaticLineDirection,
        calendar: ScheduleCalendar
    ) -> [TrainService] {
        let stations = orderedStations(line: line, direction: direction)
        let hopTimes = (direction.isAscending ? nil : line.upHopTimesMinutes) ?? line.hopTimesMinutes
        let offsets = cumulativeMinutes(hopTimes: hopTimes, ascending: direction.isAscending)
        guard stations.count == offsets.count, let destination = stations.last else { return [] }

        let pattern = direction.pattern(for: calendar)
        var result: [TrainService]
        if let exact = pattern.exactRuns {
            result = exactRunServices(
                line: line, direction: direction,
                stations: stations, offsets: offsets,
                startIndex: 0, runs: exact,
                trainType: pattern.trainType, tag: "full", calendar: calendar
            )
        } else {
            result = runServices(
                line: line, direction: direction,
                stations: stations, offsets: offsets, destination: destination,
                startIndex: 0, originMinutes: departureMinutes(for: pattern),
                trainType: pattern.trainType, tag: "full"
            )
        }
        for (n, io) in direction.intermediateOrigins.enumerated() {
            guard let startIdx = stations.firstIndex(where: { $0.id == io.stationId }),
                  startIdx > 0, startIdx < stations.count - 1 else { continue }
            if let ioRuns = io.runs(for: calendar) {
                result += exactRunServices(
                    line: line, direction: direction,
                    stations: stations, offsets: offsets,
                    startIndex: startIdx, runs: ioRuns,
                    trainType: pattern.trainType, tag: "org\(n)", calendar: calendar
                )
            } else {
                let originMinutes = io.departures(for: calendar)
                    .compactMap { parseMinutes($0) }
                    .sorted()
                result += runServices(
                    line: line, direction: direction,
                    stations: stations, offsets: offsets, destination: destination,
                    startIndex: startIdx, originMinutes: originMinutes,
                    trainType: pattern.trainType, tag: "org\(n)"
                )
            }
        }
        let expressRuns = direction.expressRuns(for: calendar)
        if !expressRuns.isEmpty {
            result += exactRunServices(
                line: line, direction: direction,
                stations: stations, offsets: offsets,
                startIndex: 0, runs: expressRuns,
                trainType: pattern.trainType, tag: "exp", calendar: calendar
            )
        }
        return result
    }

    private static func exactRunServices(
        line: StaticTrainLine,
        direction: StaticLineDirection,
        stations: [Station],
        offsets: [Double],
        startIndex: Int,
        runs: [ExactRun],
        trainType: TrainService.TrainType,
        tag: String,
        calendar: ScheduleCalendar
    ) -> [TrainService] {
        let baseOffset = offsets[startIndex]
        return runs.compactMap { run in
            guard let origin = parseMinutes(run.departure) else { return nil }
            let exactKey = "\(calendar.rawValue)|\(direction.isAscending ? "A" : "D")|\(stations[startIndex].id)|\(run.departure)"
            let exactTimes = line.exactStationTimes?[exactKey]
            let counts = line.runCarCounts?[exactKey]
            let endIndex: Int
            if let exactTimes {
                endIndex = min(startIndex + exactTimes.count - 1, stations.count - 1)
            } else if let terminusId = run.terminusStationId {
                guard let idx = stations.firstIndex(where: { $0.id == terminusId }),
                      idx > startIndex else { return nil }
                endIndex = idx
            } else {
                endIndex = stations.count - 1
            }
            // stopIndices / stopPatterns are ABSOLUTE indices into line.stations;
            // stations/i here are direction-ordered, so map to absolute before testing.
            let effectiveType = run.trainType ?? trainType
            let stopSet = run.stopIndices.map(Set.init) ?? line.stopPatterns[effectiveType]
            let n = stations.count
            let serviceId = "\(line.id).\(direction.id).\(tag).\(timeString(origin))"
            let entries = (startIndex...endIndex).compactMap { i -> TimetableEntry? in
                let absI = direction.isAscending ? i : (n - 1 - i)
                if let exactTimes {
                    let m = exactTimes[i - startIndex]
                    guard m >= 0 else { return nil }
                    let time = timeString(m)
                    return TimetableEntry(
                        id: "\(serviceId)_\(i)",
                        stationId: stations[i].id,
                        arrivalTime: i == startIndex ? nil : time,
                        departureTime: i == endIndex ? nil : time,
                        departureCarCount: cars(counts, offset: i - startIndex, segments: endIndex - startIndex)
                    )
                }
                if let stopSet, i != startIndex, i != endIndex, !stopSet.contains(absI) {
                    return nil  // express passes through this station
                }
                let time = timeString(origin + Int((offsets[i] - baseOffset).rounded()))
                return TimetableEntry(
                    id: "\(serviceId)_\(i)",
                    stationId: stations[i].id,
                    arrivalTime: i == startIndex ? nil : time,
                    departureTime: i == endIndex ? nil : time
                )
            }
            return TrainService(
                id: serviceId,
                lineId: line.id,
                trainType: effectiveType,
                direction: direction.isAscending ? .outbound : .inbound,
                timetable: entries,
                destinationStationId: stations[endIndex].id,
                originatesAtStart: run.startsHere,
                throughDestination: run.throughDest
            )
        }
    }

    private static func runServices(
        line: StaticTrainLine,
        direction: StaticLineDirection,
        stations: [Station],
        offsets: [Double],
        destination: Station,
        startIndex: Int,
        originMinutes: [Int],
        trainType: TrainService.TrainType,
        tag: String
    ) -> [TrainService] {
        let baseOffset = offsets[startIndex]
        return originMinutes.map { origin in
            let serviceId = "\(line.id).\(direction.id).\(tag).\(timeString(origin))"
            let entries = (startIndex..<stations.count).map { i -> TimetableEntry in
                let time = timeString(origin + Int((offsets[i] - baseOffset).rounded()))
                return TimetableEntry(
                    id: "\(serviceId)_\(i)",
                    stationId: stations[i].id,
                    arrivalTime: i == startIndex ? nil : time,
                    departureTime: i == stations.count - 1 ? nil : time
                )
            }
            return TrainService(
                id: serviceId,
                lineId: line.id,
                trainType: trainType,
                direction: direction.isAscending ? .outbound : .inbound,
                timetable: entries,
                destinationStationId: destination.id
            )
        }
    }

    // MARK: Station Timetables

    public static func stationTimetables(
        for line: StaticTrainLine,
        stationId: String,
        calendar: ScheduleCalendar
    ) -> [StationTimetableData] {
        // Run-based lines generate both directions in one pass; build it once.
        var runServices: [TrainService]?
        return stationTimetables(for: line, stationId: stationId) { index in
            guard line.timetableRuns != nil else {
                return services(for: line, direction: line.directions[index], calendar: calendar)
            }
            if runServices == nil { runServices = services(for: line, calendar: calendar) }
            return runServices ?? []
        }
    }

    /// Today's station timetables for a catalog line, off the memoized services.
    public static func stationTimetables(
        forLineId id: String,
        stationId: String,
        calendar: ScheduleCalendar
    ) -> [StationTimetableData] {
        guard let (line, memo) = StaticTrainData.catalogLine(withId: id) else { return [] }
        return stationTimetables(for: line, stationId: stationId) { index in
            guard line.timetableRuns != nil else {
                return memo.value("\(id)|\(calendar.rawValue)|\(index)") {
                    services(for: line, direction: line.directions[index], calendar: calendar)
                }
            }
            return memo.value("\(id)|\(calendar.rawValue)") { services(for: line, calendar: calendar) }
        }
    }

    /// `servicesFor` returns the services for the direction at an index;
    /// run-based lines may hand back both directions, filtered here.
    private static func stationTimetables(
        for line: StaticTrainLine,
        stationId: String,
        servicesFor: (Int) -> [TrainService]
    ) -> [StationTimetableData] {
        line.directions.indices.compactMap { index in
            let direction = line.directions[index]
            let stations = orderedStations(line: line, direction: direction)
            guard stations.contains(where: { $0.id == stationId }),
                  stations.last?.id != stationId,  // no departures toward a direction from its terminus
                  let destination = stations.last
            else { return nil }

            struct Row { let time: String; let type: TrainService.TrainType; let originatesHere: Bool; let destJa: String; let destEn: String }
            let stationsById = Dictionary(uniqueKeysWithValues: stations.map { ($0.id, $0) })
            let directionServices = line.timetableRuns != nil
                ? servicesFor(index).filter { ($0.direction == .outbound) == direction.isAscending }
                : servicesFor(index)
            var byMinute: [Int: Row] = [:]
            for service in directionServices {
                guard let idx = service.timetable.firstIndex(where: { $0.stationId == stationId }),
                      let time = service.timetable[idx].departureTime,
                      let secs = TimetableEntry.parseRailTime(time)
                else { continue }
                let minute = secs / 60
                let originatesHere = idx == 0 && service.originatesAtStart
                if let existing = byMinute[minute], existing.originatesHere || !originatesHere { continue }
                let dest = stationsById[service.destinationStationId] ?? destination
                byMinute[minute] = Row(
                    time: time, type: service.trainType, originatesHere: originatesHere,
                    destJa: service.throughDestinationName ?? dest.name,
                    destEn: service.throughDestinationNameEn ?? dest.nameEn
                )
            }
            // Rail order, so post-midnight departures sort after the evening ones.
            let orderedMinutes = byMinute.keys.sorted {
                TimetableEntry.railMinutes(fromMinutes: $0) < TimetableEntry.railMinutes(fromMinutes: $1)
            }
            guard let lastMinute = orderedMinutes.last else { return nil }

            let departures = orderedMinutes.enumerated().map { (i, minute) -> StationDeparture in
                let row = byMinute[minute]!
                return StationDeparture(
                    id: "\(line.id).\(direction.id).\(stationId)_\(i)",
                    departureTime: row.time,
                    trainType: row.type,
                    destinationName: row.destJa,
                    destinationNameEn: row.destEn,
                    trainNumber: "",
                    isFirst: row.originatesHere,  // 当駅始発
                    isLast: minute == lastMinute
                )
            }

            return StationTimetableData(
                stationId: stationId,
                railDirection: direction.id,
                railDirectionName: direction.nameJa,
                railDirectionNameEn: direction.nameEn,
                departures: departures
            )
        }
    }

    // MARK: Helpers

    static func orderedStations(line: StaticTrainLine, direction: StaticLineDirection) -> [Station] {
        direction.isAscending ? line.stations : Array(line.stations.reversed())
    }

    static func cumulativeMinutes(hopTimes: [Double], ascending: Bool) -> [Double] {
        let hops = ascending ? hopTimes : Array(hopTimes.reversed())
        var result: [Double] = [0]
        result.reserveCapacity(hops.count + 1)
        for hop in hops {
            result.append((result.last ?? 0) + hop)
        }
        return result
    }

    private static func departureMinutes(for pattern: ServicePattern) -> [Int] {
        guard let first = parseMinutes(pattern.firstDeparture),
              let last = parseMinutes(pattern.lastDeparture),
              first <= last, !pattern.bands.isEmpty
        else { return [] }

        var times: [Int] = []
        var t = Double(first)
        while Int(t.rounded()) < last {
            let rounded = Int(t.rounded())
            if times.last != rounded {
                times.append(rounded)
            }
            t += headway(at: t, in: pattern.bands)
        }
        if times.last != last {
            times.append(last)
        }
        return times
    }

    private static func headway(at minutes: Double, in bands: [HeadwayBand]) -> Double {
        var current = bands[0].headwayMinutes
        for band in bands {
            guard let from = parseMinutes(band.from) else { continue }
            if Double(from) <= minutes {
                current = band.headwayMinutes
            } else {
                break
            }
        }
        return max(current, 0.5)
    }

    /// Parses "HH:mm" (hours may exceed 24) into minutes since midnight.
    static func parseMinutes(_ time: String) -> Int? {
        guard let seconds = TimetableEntry.parseRailTime(time) else { return nil }
        return seconds / 60
    }

    private static let timeStrings: [String] = (0..<2400).map {
        let h = $0 / 60, m = $0 % 60
        let digits: [UInt8] = [
            UInt8(48 + h / 10), UInt8(48 + h % 10),
            58,
            UInt8(48 + m / 10), UInt8(48 + m % 10),
        ]
        return String(decoding: digits, as: UTF8.self)
    }

    /// Formats minutes since midnight as "HH:mm" (Japanese rail convention, may exceed 24:00).
    static func timeString(_ minutes: Int) -> String {
        if minutes >= 0 && minutes < timeStrings.count {
            return timeStrings[minutes]
        }
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    // MARK: Unified Run Times

    /// Every run travelling `ascending` on `line`, with per-station times in travel order.
    /// Reads whichever schedule representation the line carries; falls back to hop times.
    static func directionRuns(
        line: StaticTrainLine,
        ascending: Bool,
        calendar: ScheduleCalendar
    ) -> [RunTimes] {
        if let runs = line.timetableRuns {
            let n = line.stations.count
            return runs.compactMap { run in
                guard run.calendar == calendar, run.ascending == ascending,
                      let first = run.stops.first, first >= 0
                else { return nil }
                return RunTimes(
                    startIndex: ascending ? run.startIndex : n - 1 - run.startIndex,
                    departure: timeString(first),
                    times: run.stops,
                    startsHere: run.startsHere,
                    type: run.type,
                    terminates: run.terminates
                )
            }
        }

        guard let direction = line.directions.first(where: { $0.isAscending == ascending })
        else { return [] }
        let stations = orderedStations(line: line, direction: direction)
        let hopTimes = (ascending ? nil : line.upHopTimesMinutes) ?? line.hopTimesMinutes
        let offsets = cumulativeMinutes(hopTimes: hopTimes, ascending: ascending)
        guard offsets.count == stations.count else { return [] }
        let pattern = direction.pattern(for: calendar)

        var result: [RunTimes] = []
        func collect(_ runs: [ExactRun], from startIndex: Int) {
            for run in runs {
                guard let origin = parseMinutes(run.departure) else { continue }
                let type = run.trainType ?? pattern.trainType
                let key = "\(calendar.rawValue)|\(ascending ? "A" : "D")"
                    + "|\(stations[startIndex].id)|\(run.departure)"
                let times: [Int]
                if let exact = line.exactStationTimes?[key] {
                    times = Array(exact.prefix(stations.count - startIndex))
                } else {
                    let endIndex: Int
                    if let terminusId = run.terminusStationId,
                       let idx = stations.firstIndex(where: { $0.id == terminusId }), idx > startIndex {
                        endIndex = idx
                    } else {
                        endIndex = stations.count - 1
                    }
                    let stopSet = run.stopIndices.map(Set.init) ?? line.stopPatterns[type]
                    times = (startIndex...endIndex).map { i in
                        let absI = ascending ? i : (stations.count - 1 - i)
                        if let stopSet, i != startIndex, i != endIndex, !stopSet.contains(absI) {
                            return -1
                        }
                        return origin + Int((offsets[i] - offsets[startIndex]).rounded())
                    }
                }
                guard times.count > 1 else { continue }
                result.append(RunTimes(
                    startIndex: startIndex, departure: run.departure, times: times,
                    startsHere: run.startsHere, type: type, terminates: nil
                ))
            }
        }

        collect(pattern.exactRuns ?? [], from: 0)
        collect(direction.expressRuns(for: calendar), from: 0)
        for io in direction.intermediateOrigins {
            guard let idx = stations.firstIndex(where: { $0.id == io.stationId }),
                  idx > 0, idx < stations.count - 1,
                  let runs = io.runs(for: calendar)
            else { continue }
            collect(runs, from: idx)
        }
        return result
    }
}

/// Access points are measured in car lengths from the car 1 end, independent of screen orientation.
public struct PlatformGuide: Codable, Hashable {
    public enum Facility: String, Codable { case stairs, elevator, escalator, stairsAndEscalator }
    public struct Access: Codable, Hashable {
        public fileprivate(set) var position: Double
        public let facility: Facility
        /// Posted door number, only where confirmed for this access and formation.
        public var door: Int? = nil
        public var tenCarDoor: Int? = nil
        /// When the same car can have two or four doors, match the published departure.
        public var doorsByDeparture: [String: Int]? = nil
        /// Schematic center on Yamanote, Ginza, renewed Jōban, Keihin–Tōhoku and TX-3000 displays, in car lengths.
        /// Keep the physical position for door guidance and older diagrams.
        public var onboardPosition: Double? = nil
        public var onboardCenter: Double {
            guard let onboardPosition, onboardPosition >= 0,
                  abs(onboardPosition - position) <= 0.5 else { return position }
            return onboardPosition
        }
        /// Keihin–Tōhoku draws end stairs in the margins beside the train.
        public func keihinCenter(cars: Int) -> Double {
            guard let onboardPosition, abs(onboardPosition - position) <= 0.5,
                  facility == .stairs || (0..<Double(cars)).contains(onboardPosition) else { return position }
            return onboardPosition
        }
        /// Single gate or multiple gates served by the same physical facility.
        public var gateIndex: Int? = nil
        /// Leads to a gate via a connecting platform.
        public var toConnectingGate: Bool? = nil
        public var sharedGateIndices: [Int]? = nil
        /// Physical slope along the train, independent of escalator operation.
        public enum LowerEnd: String, Codable { case firstCar, lastCar }
        public var lowerEnd: LowerEnd? = nil
        public enum EscalatorDirection: String, Codable { case up, down }
        public var escalatorDirection: EscalatorDirection? = nil

        public func slopesDownToRight(reversed: Bool) -> Bool {
            guard facility != .elevator else { return false }
            return (lowerEnd == .lastCar) != reversed
        }
    }
    public struct Gate: Codable, Hashable {
        public let ja: String
        public let en: String
        public let exits: String?
        /// Optional bilingual caption for narrow platform banners.
        public struct Caption: Codable, Hashable {
            public let ja: String
            public let en: String
        }
        public var compact: Caption? = nil
        /// Direct access from the platform, measured from the car 1 end.
        public let position: Double?
    }
    public private(set) var cars: Int
    public private(set) var access: [Access]
    /// Same facilities in car order, measured against the shorter Yokohama train.
    public var eightCarPositions: [Double]? = nil

    /// Same facilities at a different stop mark for a shorter train.
    public var tenCarPositions: [Double]? = nil

    func forFormation(cars requested: Int, departure: String? = nil, calendar: ScheduleCalendar? = nil) -> PlatformGuide? {
        if cars == requested {
            guard let departure, let calendar else { return self }
            var result = self
            for i in access.indices {
                if let doors = access[i].doorsByDeparture {
                    result.access[i].door = doors["\(calendar.rawValue)|\(departure)"]
                }
            }
            return result
        }
        let alternate: [Double]?
        switch (cars, requested) {
        case (10, 8): alternate = eightCarPositions
        case (15, 10): alternate = tenCarPositions
        default: return nil
        }
        guard let positions = alternate,
              positions.count == access.count, positions == positions.sorted(),
              positions.allSatisfy({ (0..<Double(requested)).contains($0) }),
              gates.allSatisfy({ $0.position == nil }),
              rampPositions?.isEmpty != false, restroomPositions?.isEmpty != false else { return nil }
        var result = self
        result.cars = requested
        for i in access.indices {
            result.access[i].door = requested == 10 ? access[i].tenCarDoor : nil
            result.access[i].doorsByDeparture = nil
            result.access[i].position = positions[i]
            result.access[i].onboardPosition = nil
        }
        return result
    }

    public let gates: [Gate]
    /// Applies only between two same-direction calls, never at a turnback.
    public enum IntermediateDirection: String, Codable { case ascending = "A", descending = "D" }
    public var intermediateDirection: IntermediateDirection? = nil
    /// Odakyu types with a verified platform on a Chiyoda through service.
    public var chiyodaThroughTypesA: [String]? = nil
    public var chiyodaThroughTypesD: [String]? = nil
    public var connectingGate: Gate? = nil

    public var connectingAccess: [Int] {
        guard connectingGate != nil else { return [] }
        return access.indices.filter {
            let point = access[$0]
            return point.toConnectingGate == true && point.gateIndex == nil && point.sharedGateIndices == nil
        }
    }

    /// Platform-level toilets measured from the car 1 end, like access points.
    public var restroomPositions: [Double]? = nil
    /// Step-free ramps, in car lengths from car 1. Older clients can ignore these.
    public var rampPositions: [Double]? = nil

    /// Use the older ungrouped layout for incomplete or invalid associations.
    public var hasGateGroups: Bool {
        // The Yamanote connector layout requires disjoint access groups.
        guard access.allSatisfy({ $0.sharedGateIndices == nil }) else { return false }
        let indices = access.compactMap(\.gateIndex)
        return !indices.isEmpty && indices == indices.sorted() && Set(indices) == Set(gates.indices)
    }
    /// Midpoints of the access groups, in car units. Direct gates can be
    /// interspersed with stairs or lifts, or be the only exits on a platform.
    public var gateCenters: [Double]? {
        guard !gates.isEmpty else { return nil }
        var groups = gates.map { $0.position.map { [$0] } ?? [] }
        for point in access {
            if let shared = point.sharedGateIndices {
                guard point.gateIndex == nil, shared.count >= 2,
                      shared == Set(shared).sorted() else { return nil }
                for index in shared {
                    guard groups.indices.contains(index) else { return nil }
                    groups[index].append(point.position)
                }
            } else if let index = point.gateIndex {
                guard groups.indices.contains(index) else { return nil }
                groups[index].append(point.position)
            }
        }
        var centers: [Double] = []
        for group in groups {
            guard let first = group.min(), let last = group.max(),
                  first >= 0, last < Double(cars) else { return nil }
            let center = (first + last) / 2
            guard center >= (centers.last ?? 0) else { return nil }
            centers.append(center)
        }
        return centers
    }

    public let source: String
    public let checked: String
    public enum DoorSide: String, Codable { case left, right }
    /// Relative to forward travel. The opposite direction is independent.
    public var doorSideA: DoorSide? = nil
    public var doorSideD: DoorSide? = nil
}

extension StaticTrainLine {
    /// Departure tracks can describe an intermediate call, never a terminating arrival.
    public func doorSide(for stop: TimetableEntry, ascending: Bool, calendar: ScheduleCalendar,
                         service: TrainService? = nil) -> PlatformGuide.DoorSide? {
        if let side = stop.arrivalDoorSide { return side }
        guard stop.departureTime != nil || (ascending && stop.stationId == "Station:JR-East.KeihinTohoku.HigashiKanagawa"
            && service?.isYokohamaThroughService == true && service?.timetable.last?.id == stop.id) else { return nil }
        let guide = resolvedGuide(atStationId: stop.stationId, ascending: ascending,
                                  departure: stop.departureTime, calendar: calendar, service: service)
        return ascending ? guide?.doorSideA : guide?.doorSideD
    }

    private func resolvedGuide(atStationId stationId: String, ascending: Bool,
                               departure: String?, calendar: ScheduleCalendar,
                               service: TrainService? = nil, incomingLine: StaticTrainLine? = nil) -> PlatformGuide? {
        guard let platformGuides else { return nil }
        // The last local call stores the junction minute as arrival only.
        // The JR Yokohama board has its own tracks, including simultaneous
        // departures with the Keihin-Tohoku board. Never fall back to track 4.
        if ascending, stationId == "Station:JR-East.KeihinTohoku.HigashiKanagawa",
           let service, service.isYokohamaThroughService, service.timetable.last?.stationId == stationId {
            guard let time = departure ?? service.timetable.last?.arrivalTime,
                  let track = runPlatform(board: "\(calendar.rawValue)|A|\(stationId)|Yokohama", departure: time),
                  track == "3" || track == "4" else { return nil }
            return platformGuides[stationId + "|" + track]
        }
        let track = platform(atStationId: stationId, ascending: ascending, departure: departure, calendar: calendar)
        if let track, let exact = platformGuides[stationId + "|" + track] { return exact }
        // At a turnback station the regular arrival diagram is usable only
        // for a train that continues past the station on the same line.
        if track == nil, let departure, let calls = service?.timetable,
           let index = calls.firstIndex(where: { $0.stationId == stationId && $0.departureTime == departure }),
           index > 0, index + 1 < calls.count,
           calls[index - 1].stationId != stationId, calls[index + 1].stationId != stationId,
           // A Chiba train retains its own KS26 ID before Shin-Tsudanuma.
           arrivalAscends(from: calls[index - 1].stationId, to: stationId, incomingLine: incomingLine) == ascending,
           ascends(from: stationId, to: calls[index + 1].stationId) == ascending {
            let direction: PlatformGuide.IntermediateDirection = ascending ? .ascending : .descending
            let matches = platformGuides.filter { key, guide in
                guide.intermediateDirection == direction && key.hasPrefix(stationId + "|")
            }
            if matches.count == 1 { return matches.first?.value }
        }
        // At Shimokitazawa two trains can depart in the same minute from
        // different levels. A through-service rule needs an actual call
        // and the type on the Odakyu side of the junction.
        if track == nil, stationId == "Station:Odakyu.Odawara.ShimoKitazawa",
           let service, service.isOdakyuChiyodaCommuter,
           let index = service.timetable.firstIndex(where: { $0.stationId == stationId }),
           let junction = service.timetable.firstIndex(where: {
               $0.stationId == "Station:Odakyu.Odawara.YoyogiUehara" ||
               $0.stationId == "Station:TokyoMetro.Chiyoda.YoyogiUehara"
           }), (junction < index) == ascending {
            let change = service.typeChanges?.keys.filter { $0 <= index }.max()
            let type = change.flatMap { service.typeChanges?[$0] } ?? service.trainType
            let matches = platformGuides.filter { key, guide in
                let types = ascending ? guide.chiyodaThroughTypesA : guide.chiyodaThroughTypesD
                return key.hasPrefix(stationId + "|") && types?.contains(type.rawValue) == true
            }
            if matches.count == 1 { return matches.first?.value }
        }
        // A directional guide describes features common to every possible track
        // in that direction. Never choose one track from a list such as 1・2.
        let directional = platformGuides[stationId + (ascending ? "|@A" : "|@D")]
        return directional ?? platformGuides[stationId + "|*"]
    }

    public func platformGuide(atStationId stationId: String, ascending: Bool, cars: Int,
                              departure: String?, calendar: ScheduleCalendar,
                              service: TrainService? = nil, incomingLine: StaticTrainLine? = nil) -> PlatformGuide? {
        guard let guide = resolvedGuide(atStationId: stationId, ascending: ascending,
                                        departure: departure, calendar: calendar, service: service,
                                        incomingLine: incomingLine)?.forFormation(cars: cars, departure: departure, calendar: calendar),
              cars > 0,
              !guide.access.isEmpty || guide.rampPositions?.isEmpty == false || guide.gates.contains(where: { $0.position != nil }),
              (guide.rampPositions ?? []).allSatisfy({ $0 >= 0 && $0 < Double(cars) }),
              guide.gates.compactMap(\.position).allSatisfy({ $0 >= 0 && $0 < Double(cars) }),
              guide.access.allSatisfy({ $0.position >= 0 && $0.position < Double(cars) })
        else { return nil }
        return guide
    }
}
