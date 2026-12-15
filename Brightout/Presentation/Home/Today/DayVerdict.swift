import Foundation

/// The single answer at the top of the page: go now, wait for a better window, or give today a miss.
/// It is derived from the same hourly scores the day ribbon draws, so the words and the picture never disagree.
struct DayVerdict: Equatable {
    enum Kind: Equatable {
        /// Conditions are good now and stay good until `until`.
        case goNow(until: Date)
        /// Not great now, but a good window opens later.
        case waitFor(start: Date, end: Date)
        /// No good window in the coming hours. `bestHour` is the least bad one, if any.
        case skip(bestHour: Date?)
    }

    /// What's wrong with right now. The answer to "wait for what?".
    enum Reason: Equatable {
        case alert, rain, heat(String), cold(String), dark, harshSun, general
    }

    let kind: Kind
    /// Score of the hour the verdict points at (now, the window start, or the least bad hour).
    let score: Int
    var reason: Reason = .general

    static let goodThreshold = 65
    /// Windows that open further away than this are not worth waiting for today.
    static let horizon: TimeInterval = 16 * 3600

    /// - Parameter currentTemperatureText: the temperature shown as "now" on the page. The reason line
    ///   quotes it, so it can't say "-18°" under a big "-15°" (the hour's forecast vs. the current reading).
    static func make(
        hours: [HourlyScoreItem],
        now: Date,
        hasSevereAlert: Bool,
        currentTemperatureText: String? = nil
    ) -> DayVerdict {
        let sorted = hours.sorted { $0.date < $1.date }
        guard let first = sorted.first else {
            return DayVerdict(kind: .skip(bestHour: nil), score: 0)
        }

        if hasSevereAlert {
            return DayVerdict(kind: .skip(bestHour: nil), score: min(first.score, 30), reason: .alert)
        }
        let reason = Self.reason(for: first, temperatureText: currentTemperatureText)

        let windows = goodWindows(in: sorted)

        if let current = windows.first, current.start <= now.addingTimeInterval(30 * 60) {
            return DayVerdict(kind: .goNow(until: current.end), score: first.score)
        }

        if let next = windows.first(where: { $0.start.timeIntervalSince(now) <= horizon }) {
            let startScore = sorted.first { $0.date == next.start }?.score ?? goodThreshold
            return DayVerdict(kind: .waitFor(start: next.start, end: next.end), score: startScore, reason: reason)
        }

        let horizonHours = sorted.filter { $0.date.timeIntervalSince(now) <= horizon }
        let best = horizonHours.max { $0.score < $1.score }
        return DayVerdict(kind: .skip(bestHour: best?.date), score: best?.score ?? first.score, reason: reason)
    }

    /// The biggest thing holding this hour back, most serious first.
    static func reason(for hour: HourlyScoreItem, temperatureText: String? = nil) -> Reason {
        let temperature = temperatureText ?? hour.temperatureText
        if hour.precipitationChance >= 0.4 { return .rain }
        if hour.temperatureCelsius >= 32 { return .heat(temperature) }
        if hour.temperatureCelsius <= 3 { return .cold(temperature) }
        if !hour.isDaylight { return .dark }
        if (hour.uvIndex ?? 0) >= 8 { return .harshSun }
        return .general
    }

    /// Contiguous runs of hours at or above the threshold. Each run ends at the end of its last hour.
    static func goodWindows(in hours: [HourlyScoreItem]) -> [(start: Date, end: Date)] {
        var result: [(start: Date, end: Date)] = []
        var runStart: Date?
        var runEnd: Date?

        for hour in hours {
            if hour.score >= goodThreshold {
                if runStart == nil { runStart = hour.date }
                runEnd = hour.date.addingTimeInterval(3600)
            } else if let start = runStart, let end = runEnd {
                result.append((start, end))
                runStart = nil
                runEnd = nil
            }
        }
        if let start = runStart, let end = runEnd {
            result.append((start, end))
        }
        return result
    }
}

extension DayVerdict {
    /// The big serif word(s) at the top of the page.
    /// The action, with a time when there is one: "Go now.", "Go at 07:00.", "Stay in today."
    func headline(formatter: DateFormatter) -> String {
        switch kind {
        case .goNow: L10n.text("verdict_go_now")
        case .waitFor(let start, _):
            L10n.formatted("verdict_go_at", Self.atTime(formatter.string(from: start)))
        case .skip: L10n.text("verdict_skip")
        }
    }

    /// The line under it: why, and for how long.
    func detail(formatter: DateFormatter) -> String {
        switch kind {
        case .goNow(let until):
            return L10n.formatted("verdict_go_now_detail", formatter.string(from: until))
        case .waitFor(_, let end):
            return L10n.formatted("verdict_wait_detail", reasonClause, formatter.string(from: end))
        case .skip(let best):
            if reason == .alert { return L10n.text("verdict_skip_alert") }
            let why = Self.sentence(reasonClause)
            guard let best else { return why + " " + L10n.text("verdict_skip_detail") }
            return why + " " + L10n.formatted("verdict_skip_detail_best", formatter.string(from: best))
        }
    }

    private var reasonClause: String {
        switch reason {
        case .alert: L10n.text("verdict_reason_alert")
        case .rain: L10n.text("verdict_reason_rain")
        case .heat(let temp): L10n.formatted("verdict_reason_heat", temp)
        case .cold(let temp): L10n.formatted("verdict_reason_cold", temp)
        case .dark: L10n.text("verdict_reason_dark")
        case .harshSun: L10n.text("verdict_reason_sun")
        case .general: L10n.text("verdict_reason_general")
        }
    }

    private static func sentence(_ clause: String) -> String {
        clause.prefix(1).uppercased(with: L10n.locale) + clause.dropFirst() + "."
    }

    /// "07:00" → "07:00'de" in Turkish. The suffix follows how the time is read aloud
    /// (yedi → 'de, on → 'da, üç → 'te). Other languages get the time as is.
    static func atTime(_ time: String, languageCode: String = L10n.currentLanguageCode) -> String {
        guard languageCode == "tr" else { return time }
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard let hour = parts.first else { return time }
        let minute = parts.count > 1 ? parts[1] : 0
        let spoken = minute == 0 ? hour : minute
        let suffix: String
        switch spoken % 10 {
        case 1, 2, 7, 8: suffix = "de"
        case 3, 4, 5: suffix = "te"
        case 6, 9: suffix = "da"
        default:
            switch spoken {
            case 0, 10, 30: suffix = "da"
            case 40: suffix = "ta"
            default: suffix = "de" // yirmi, elli
            }
        }
        return time + "'" + suffix
    }

    var highlightedWindow: (start: Date, end: Date)? {
        switch kind {
        case .goNow(let until): (Date.distantPast, until)
        case .waitFor(let start, let end): (start, end)
        case .skip: nil
        }
    }
}
