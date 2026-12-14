import Foundation

/// The next hour of rain, read from WeatherKit's minute forecast.
///
/// Only says something when there is something to say: rain about to start, or rain about to stop.
/// A dry hour, or a minute forecast that isn't available where you are, gives nil.
enum Nowcast: Equatable, Sendable {
    /// Dry now; rain or snow starts in `minutes`. `lasts` is nil when it's still falling at the end of the hour.
    case starts(minutes: Int, lasts: Int?, isSnow: Bool)
    /// Falling now; stops in `minutes`.
    case stops(minutes: Int, isSnow: Bool)
    /// Falling now and through the whole hour.
    case continues(isSnow: Bool)

    /// A minute counts as wet when it's likely (50%+) and measurable (0.1 mm/h+).
    static func make(minutes points: [MinuteWeatherPoint], now: Date) -> Nowcast? {
        let upcoming = points
            .filter { $0.date >= now.addingTimeInterval(-60) && $0.date <= now.addingTimeInterval(3600) }
            .sorted { $0.date < $1.date }
        guard upcoming.count >= 10 else { return nil }

        func isWet(_ point: MinuteWeatherPoint) -> Bool {
            point.precipitationChance >= 0.5 && point.precipitationIntensityMmPerHour >= 0.1
        }
        func offset(_ point: MinuteWeatherPoint) -> Int {
            max(1, Int((point.date.timeIntervalSince(now) / 60).rounded()))
        }
        let isSnow = upcoming.contains { isWet($0) && $0.precipitationType.lowercased().contains("snow") }

        if isWet(upcoming[0]) {
            guard let dry = upcoming.firstIndex(where: { !isWet($0) }) else { return .continues(isSnow: isSnow) }
            // A two-minute gap isn't the rain stopping.
            let staysDry = upcoming[dry...].prefix(10).allSatisfy { !isWet($0) }
            return staysDry ? .stops(minutes: offset(upcoming[dry]), isSnow: isSnow) : .continues(isSnow: isSnow)
        }

        guard let start = upcoming.firstIndex(where: isWet) else { return nil }
        let end = upcoming[start...].firstIndex { !isWet($0) }
        let lasts = end.map { offset(upcoming[$0]) - offset(upcoming[start]) }
        // A single damp minute isn't worth a warning.
        if let lasts, lasts < 3 { return nil }
        return .starts(minutes: offset(upcoming[start]), lasts: lasts, isSnow: isSnow)
    }

    var text: String {
        switch self {
        case .starts(let minutes, let lasts, let isSnow):
            let key = isSnow ? "nowcast_snow_starts" : "nowcast_rain_starts"
            let first = L10n.formatted(key, minutes)
            guard let lasts else { return first }
            return first + " " + L10n.formatted("nowcast_lasts", lasts)
        case .stops(let minutes, let isSnow):
            return L10n.formatted(isSnow ? "nowcast_snow_stops" : "nowcast_rain_stops", minutes)
        case .continues(let isSnow):
            return L10n.text(isSnow ? "nowcast_snow_continues" : "nowcast_rain_continues")
        }
    }

    var symbolName: String {
        switch self {
        case .starts(_, _, let isSnow), .continues(let isSnow): isSnow ? "cloud.snow.fill" : "cloud.rain.fill"
        case .stops: "cloud.sun.fill"
        }
    }
}

/// "4° cooler than yesterday". Remembers each day's high for a week, on this device only.
struct YesterdayComparison {
    private let defaults: UserDefaults
    private let key = "forewiz.dailyHighs.v1"
    private let calendar: Calendar

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
    }

    private func dayKey(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Stores today's forecast high and returns the difference from yesterday's, rounded.
    /// nil until there's a yesterday to compare against.
    /// Keyed by day and a ~10 km grid cell, so switching cities never compares Istanbul with Ankara.
    func record(todayHigh: Double, latitude: Double, longitude: Double, now: Date) -> Int? {
        let place = String(format: "|%.1f,%.1f", latitude, longitude)
        var highs = defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        highs[dayKey(now) + place] = todayHigh
        if let cutoff = calendar.date(byAdding: .day, value: -7, to: now) {
            let oldest = dayKey(cutoff)
            highs = highs.filter { $0.key >= oldest }
        }
        defaults.set(highs, forKey: key)

        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
              let previous = highs[dayKey(yesterday) + place] else { return nil }
        return Int((todayHigh - previous).rounded())
    }

    /// Only differences you'd notice (3°+) are worth a line.
    static func text(for difference: Int?) -> String? {
        guard let difference, abs(difference) >= 3 else { return nil }
        let degrees = UnitSystem.current == .imperial ? Int((Double(abs(difference)) * 1.8).rounded()) : abs(difference)
        return L10n.formatted(difference > 0 ? "yesterday_warmer" : "yesterday_cooler", degrees)
    }
}
