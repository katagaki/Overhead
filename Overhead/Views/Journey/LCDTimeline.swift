import SwiftUI
import Backbone

private struct LCDClockPausedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Freezes LCD animation; the app stays alive in the background on a journey.
    var lcdClockPaused: Bool {
        get { self[LCDClockPausedKey.self] }
        set { self[LCDClockPausedKey.self] = newValue }
    }

    /// Pins LCDTimeline to a deterministic timestamp (e.g. picker thumbnails).
    @Entry var lcdFixedDate: Date? = nil
}

struct LCDTimelineContext {
    let date: Date
    let reduceMotion: Bool

    var language: TrainLCDLanguage {
        LCDLanguageRotation.current(at: date, reduceMotion: reduceMotion)
    }

    /// Alternates every `period` seconds; held steady under Reduce Motion.
    func isLit(period: TimeInterval) -> Bool {
        reduceMotion || Int(date.timeIntervalSinceReferenceDate / period) % 2 == 0
    }
}

/// The clock every LCD style animates from; stops ticking while paused.
struct LCDTimeline<Content: View>: View {
    private let interval: TimeInterval
    private let animated: Bool
    private let content: (LCDTimelineContext) -> Content

    @Environment(\.lcdClockPaused) private var paused
    @Environment(\.lcdFixedDate) private var fixedDate
    @Environment(\.motionReduced) private var reduceMotion

    /// Wall-clock steps, for flips and blinks.
    init(every interval: TimeInterval,
         @ViewBuilder content: @escaping (LCDTimelineContext) -> Content) {
        self.interval = interval
        self.animated = false
        self.content = content
    }

    /// Display-linked, for scrolling.
    init(animationInterval interval: TimeInterval,
         @ViewBuilder content: @escaping (LCDTimelineContext) -> Content) {
        self.interval = interval
        self.animated = true
        self.content = content
    }

    var body: some View {
        if let fixedDate {
            content(LCDTimelineContext(date: fixedDate, reduceMotion: reduceMotion))
        } else if animated && !reduceMotion {
            TimelineView(.animation(minimumInterval: interval, paused: paused)) { context in
                content(LCDTimelineContext(date: RailClock.adjusted(context.date), reduceMotion: false))
            }
        } else {
            // Under Reduce Motion, scrolling styles step through static pages instead.
            let step = animated ? Self.reducedMotionStep : interval
            TimelineView(PausablePeriodicSchedule(interval: step, paused: paused)) { context in
                content(LCDTimelineContext(date: RailClock.adjusted(context.date), reduceMotion: reduceMotion))
            }
        }
    }

    private static var reducedMotionStep: TimeInterval { 0.5 }
}

private struct PausablePeriodicSchedule: TimelineSchedule {
    let interval: TimeInterval
    let paused: Bool

    func entries(from startDate: Date, mode _: TimelineScheduleMode) -> AnyIterator<Date> {
        var next: Date? = startDate
        return AnyIterator {
            defer { next = paused ? nil : next?.addingTimeInterval(interval) }
            return next
        }
    }
}

/// Static windows for Reduce Motion over a dot raster too wide to show at once,
/// preferring measured text boundaries and then gaps between glyphs.
enum LCDRasterPaging {
    static func windows(width: Int, visible: Int, breaks: Set<Int>, preferred: Set<Int>,
                        isBlank: (Int) -> Bool) -> [Range<Int>] {
        var windows: [Range<Int>] = []
        var start = 0
        while start < width {
            while start < width && isBlank(start) { start += 1 }
            guard start < width else { break }
            var end = min(start + visible, width)
            if end < width {
                // Balance the last pair so a seven-character name does
                // not leave its final character alone on a six-cell panel.
                let target = width - start < visible * 2 ? (width + start + 1) / 2 : end
                let candidates = (start + 1...end).reversed()
                func penalty(_ boundary: Int) -> Int {
                    abs(boundary - target) + (preferred.contains(boundary) ? 0 : visible / 4)
                }
                if let cut = candidates.filter({ breaks.contains($0) }).min(by: { penalty($0) < penalty($1) }) {
                    end = cut
                } else if let gap = candidates.first(where: isBlank) {
                    end = gap
                }
            }
            while end > start && isBlank(end - 1) { end -= 1 }
            windows.append(start..<end)
            start = end
        }
        return windows.isEmpty ? [0..<min(width, visible)] : windows
    }
}

/// Static pages for Reduce Motion over a styled ticker message, broken between
/// words or CJK characters so each page fits the window.
enum LCDTextPaging {
    struct Run {
        let text: String
        let style: Int
    }

    static let pageSeconds = 3.5

    // Use the same cell classification for ticker layout and page breaks.
    // A macron is part of a word, including in names such as Ōsaki.
    static func isLatin(_ letter: Character) -> Bool {
        letter.isASCII || "ĀĒĪŌŪāēīōū".contains(letter)
    }

    private static let closingBracket: [Character: Character] = [
        "(": ")", "[": "]", "（": "）", "［": "］", "【": "】",
        "「": "」", "『": "』", "〈": "〉", "《": "》", "“": "”", "‘": "’"
    ]
    private static let opening = Set(closingBracket.keys)
    private static let clinging = Set(closingBracket.values).union("、。，．・！？：；.,:;!?")

    static func pages(_ runs: [Run], width: CGFloat, measure: (Run) -> CGFloat) -> [[Run]] {
        var tokens: [Run] = []
        for run in runs {
            var word = ""
            var brackets: [(end: Character, start: Int)] = []
            func flush() {
                if !word.isEmpty { tokens.append(Run(text: word, style: run.style)) }
                word = ""
            }
            for character in run.text {
                if character == " " || character == "　" {
                    flush()
                    tokens.append(Run(text: String(character), style: run.style))
                } else if let end = closingBracket[character] {
                    if let last = word.last, !opening.contains(last) { flush() }
                    brackets.append((end, tokens.count))
                    word.append(character)
                } else if clinging.contains(character) {
                    if !word.isEmpty {
                        word.append(character)
                    } else if let last = tokens.last, last.style == run.style {
                        tokens[tokens.count - 1] = Run(text: last.text + String(character), style: run.style)
                    } else {
                        word.append(character)
                    }
                    // Keep a short station name or service label together. If
                    // the whole phrase is too wide, retain its inner breaks.
                    if let bracket = brackets.last, character == bracket.end {
                        brackets.removeLast()
                        let start = bracket.start
                        flush()
                        let label = Run(text: tokens[start...].map(\.text).joined(), style: run.style)
                        if measure(label) <= width {
                            tokens.replaceSubrange(start..., with: [label])
                        }
                    }
                } else if isLatin(character) {
                    word.append(character)
                } else {
                    // Keep an opening bracket with the first enclosed character.
                    if let last = word.last, !opening.contains(last) { flush() }
                    word.append(character)
                    flush()
                }
            }
            flush()
        }

        var pages: [[Run]] = []
        var page: [Run] = []
        var used: CGFloat = 0
        var spaces: [Run] = []
        func append(_ token: Run) {
            if let last = page.last, last.style == token.style {
                page[page.count - 1] = Run(text: last.text + token.text, style: token.style)
            } else {
                page.append(token)
            }
        }
        for token in tokens {
            // Only count separators between words on the same page. Trailing
            // spaces shift centered text and can push a fitting word off it.
            if token.text == " " || token.text == "　" {
                if !page.isEmpty { spaces.append(token) }
                continue
            }
            let gap = spaces.reduce(CGFloat.zero) { $0 + measure($1) }
            let tokenWidth = measure(token)
            if !page.isEmpty && used + gap + tokenWidth > width {
                pages.append(page)
                page = []
                used = 0
            } else {
                spaces.forEach(append)
                used += gap
            }
            spaces.removeAll(keepingCapacity: true)
            append(token)
            used += tokenWidth
        }
        if !page.isEmpty { pages.append(page) }
        return pages
    }
}
