import Foundation

struct DefaultWeatherDecisionEngine: WeatherDecisionEngine {
    private let activityWindowScoringEngine: ActivityWindowScoringEngine
    private let outfitDecisionEngine: OutfitDecisionEngine
    private let riskClassifier: DefaultWeatherRiskClassifier

    init(
        activityWindowScoringEngine: ActivityWindowScoringEngine = DefaultActivityWindowScoringEngine(),
        outfitDecisionEngine: OutfitDecisionEngine = DefaultOutfitDecisionEngine()
    ) {
        self.activityWindowScoringEngine = activityWindowScoringEngine
        self.outfitDecisionEngine = outfitDecisionEngine
        self.riskClassifier = DefaultWeatherRiskClassifier(
            activityWindowScoringEngine: activityWindowScoringEngine
        )
    }

    /// One best window per activity the user follows, best first. Falls back to the general
    /// "going outside" window when none of their activities has a usable slot.
    private func favoriteActivityWindows(
        hourly: [HourlyWeatherPoint],
        profile: UserComfortProfile,
        now: Date,
        avoidWindows: [AvoidWindowRecommendation],
        calendar: Calendar,
        fallback: ActivityRecommendation?
    ) -> [ActivityRecommendation] {
        let windows = profile.favoriteActivities.compactMap { activity in
            activityWindowScoringEngine.bestWindow(
                for: activity,
                hourly: hourly,
                profile: profile,
                now: now,
                calendar: calendar,
                avoidWindows: avoidWindows
            )
        }
        .sorted { $0.score.rawValue > $1.score.rawValue }

        if windows.isEmpty, let fallback { return [fallback] }
        return windows
    }

    func makeDailyRecommendation(
        snapshot: WeatherSnapshot,
        profile: UserComfortProfile,
        now: Date,
        calendar: Calendar = .current
    ) -> DailyRecommendation {
        let plan = dayPlan(from: snapshot.hourly, profile: profile, now: now, calendar: calendar)
        let isTomorrow = plan.isTomorrow
        // Risks and avoid windows only look at hours you'd plausibly be out in. A cold 23:00 or a warm
        // 02:00 is not a reason to call the whole day dangerous.
        let outdoorHours = plan.hours.filter {
            isActiveHour(calendar.component(.hour, from: $0.date), profile: profile)
        }
        let currentCounts = !isTomorrow && isActiveHour(calendar.component(.hour, from: now), profile: profile)
        let forecastRisks = riskClassifier.uniqueRisks(
            from: outdoorHours,
            current: currentCounts ? snapshot.current : nil,
            calendar: calendar
        )
        let risks = uniqueRisks(forecastRisks + weatherAlertRisks(from: snapshot.alerts)
            + (isTomorrow ? [] : minuteForecastRisks(from: snapshot.minute, now: now)))

        let avoidWindows = (
            riskClassifier.makeAvoidWindows(from: outdoorHours, profile: profile, calendar: calendar)
            + (isTomorrow ? [] : minuteAvoidWindows(from: snapshot.minute, now: now, calendar: calendar))
        ).sorted { $0.window.start < $1.window.start }

        let outdoorScore = makeOutdoorScore(from: outdoorHours, profile: profile, risks: risks, calendar: calendar)
        let outdoorDecision = OutdoorDecision(score: outdoorScore)

        let bestOutdoorWindow: TimeWindow? = calculateBestWindow(
            from: outdoorHours,
            profile: profile,
            now: now,
            outdoorDecision: outdoorDecision,
            risks: risks,
            avoidWindows: avoidWindows,
            calendar: calendar
        )

        let goingOutRecommendation = bestOutdoorWindow.map {
            ActivityRecommendation(activityType: .goingOutside, bestWindow: $0, score: outdoorScore, reason: "")
        }

        let outfit = outfitDecisionEngine.recommendOutfit(input: OutfitRecommendationInput(
            current: snapshot.current,
            hourly: plan.hours,
            profile: profile,
            risks: risks,
            avoidWindows: avoidWindows,
            calendar: calendar
        ))

        return DailyRecommendation(
            generatedAt: now,
            outdoorDecision: outdoorDecision,
            outdoorScore: outdoorScore,
            bestOutdoorWindow: bestOutdoorWindow,
            bestActivityWindows: favoriteActivityWindows(
                hourly: snapshot.hourly,
                profile: profile,
                now: now,
                avoidWindows: avoidWindows,
                calendar: calendar,
                fallback: goingOutRecommendation
            ),
            avoidWindows: avoidWindows,
            outfit: outfit,
            risks: risks,
            summaryText: summaryText(decision: outdoorDecision, bestWindow: bestOutdoorWindow, risks: risks),
            explanation: explanation(score: outdoorScore, risks: risks, avoidWindows: avoidWindows),
            isTomorrowsRecommendation: isTomorrow
        )
    }

    /// The day the advice is about: the rest of today while it still has outdoor hours, otherwise
    /// tomorrow. Before, from 20:00 on there were no hours left to score and every evening read
    /// "limited data, 40".
    private func dayPlan(
        from hourly: [HourlyWeatherPoint],
        profile: UserComfortProfile,
        now: Date,
        calendar: Calendar
    ) -> (hours: [HourlyWeatherPoint], isTomorrow: Bool) {
        // The hour you're in counts: at 14:40 the 14:00 forecast is "now".
        let upcoming = hourly
            .filter { $0.date.addingTimeInterval(3600) > now }
            .sorted { $0.date < $1.date }
        let today = upcoming.filter { calendar.isDate($0.date, inSameDayAs: now) }
        // Today still counts while a whole outdoor hour is ahead; at 20:30 the day is done.
        let todayHasOutdoorHours = today.contains {
            $0.date >= now && isActiveHour(calendar.component(.hour, from: $0.date), profile: profile)
        }
        if todayHasOutdoorHours {
            return (today, false)
        }
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else {
            return (Array(upcoming.prefix(24)), false)
        }
        let tomorrowHours = upcoming.filter { calendar.isDate($0.date, inSameDayAs: tomorrow) }
        if tomorrowHours.isEmpty {
            return (Array(upcoming.prefix(24)), false)
        }
        return (tomorrowHours, true)
    }

    private func calculateBestWindow(
        from dayHours: [HourlyWeatherPoint],
        profile: UserComfortProfile,
        now: Date,
        outdoorDecision: OutdoorDecision,
        risks: [WeatherRisk],
        avoidWindows: [AvoidWindowRecommendation],
        calendar: Calendar
    ) -> TimeWindow? {
        guard outdoorDecision != .avoid else { return nil }
        guard risks.contains(where: { $0.severity == .extreme }) == false else { return nil }
        guard !dayHours.isEmpty else { return nil }

        // Only windows that are still ahead. Searching from 07:00 found the morning window after
        // it had passed and then showed nothing at all for the rest of a good day.
        return activityWindowScoringEngine.bestWindow(
            for: .goingOutside,
            hourly: dayHours,
            profile: profile,
            now: now,
            calendar: calendar,
            avoidWindows: avoidWindows
        )?.bestWindow
    }

    private func makeOutdoorScore(
        from hourly: [HourlyWeatherPoint],
        profile: UserComfortProfile,
        risks: [WeatherRisk],
        calendar: Calendar
    ) -> WeatherScore {
        let activeHours = hourly.filter { isActiveHour(calendar.component(.hour, from: $0.date), profile: profile) }
        // Score the outdoor hours; when the forecast has none (a short forecast late in the day),
        // score what it does have rather than report "limited data" with a made-up 40.
        let activeScores = (activeHours.isEmpty ? hourly : activeHours)
            .map {
                activityWindowScoringEngine.score(
                    hour: $0,
                    activity: .goingOutside,
                    profile: profile,
                    calendar: calendar
                ).rawValue
            }

        guard activeScores.isEmpty == false else {
            return WeatherScore(rawValue: 40, label: L10n.text("weather_limited_data"))
        }

        let average = Double(activeScores.reduce(0, +)) / Double(activeScores.count)
        var score = Int(average.rounded())

        if risks.contains(where: { $0.severity == .extreme }) {
            score = min(score, 34)
        } else if risks.contains(where: { $0.severity == .high }) {
            score = min(score, 58)
        } else if risks.contains(where: { $0.severity == .medium }) {
            score = min(score, 74)
        }

        return WeatherScore(rawValue: score)
    }

    private func isActiveHour(_ hourOfDay: Int, profile: UserComfortProfile) -> Bool {
        let startHour = 7

        // Quiet hours are a clock time the user set ("from 22:00"), so read them on their own clock.
        let endHour = profile.quietHours.map { quiet in
            var clock = Calendar(identifier: .gregorian)
            clock.timeZone = quiet.timeZone
            return clock.component(.hour, from: quiet.start)
        } ?? 21

        if endHour > startHour {
            return hourOfDay >= startHour && hourOfDay < endHour
        } else {
            return hourOfDay >= startHour || hourOfDay < endHour
        }
    }

    private func summaryText(
        decision: OutdoorDecision,
        bestWindow: TimeWindow?,
        risks: [WeatherRisk]
    ) -> String {
        if let risk = risks.first(where: { $0.severity >= .high }) {
            return String(format: L10n.text("summary_risk_format"), risk.title, L10n.text("decision_risk_high_message"))
        }

        if let bestWindow {
            return String(format: L10n.text("summary_best_time_format"), bestWindow.shortDisplayText, L10n.text("decision_best_window_message"))
        }

        switch decision {
        case .good: return L10n.text("decision_good_message")
        case .moderate: return L10n.text("decision_moderate_message")
        case .risky: return L10n.text("decision_risky_message")
        case .avoid: return L10n.text("decision_avoid_message")
        }
    }

    private func explanation(
        score: WeatherScore,
        risks: [WeatherRisk],
        avoidWindows: [AvoidWindowRecommendation]
    ) -> String {
        let riskText = risks.isEmpty
            ? L10n.text("decision_no_risk")
            : risks.map { $0.title.lowercased() }.joined(separator: ", ")
        let avoidText = avoidWindows.isEmpty
            ? L10n.text("decision_no_avoid")
            : avoidWindows.map(\.window.shortDisplayText).joined(separator: ", ")

        return String(format: L10n.text("explanation_format"), String(score.displayValue), riskText, avoidText)
    }
}

// MARK: - Helpers

extension DefaultWeatherDecisionEngine {
    private func uniqueRisks(_ risks: [WeatherRisk]) -> [WeatherRisk] {
        var bestByType: [WeatherRiskType: WeatherRisk] = [:]
        for risk in risks {
            if let existing = bestByType[risk.type], risk.severity <= existing.severity {
                continue
            }
            bestByType[risk.type] = risk
        }
        return bestByType.values.sorted {
            if $0.severity == $1.severity {
                return $0.type.rawValue < $1.type.rawValue
            }
            return $0.severity > $1.severity
        }
    }

    private func weatherAlertRisks(from alerts: [WeatherAlertInfo]?) -> [WeatherRisk] {
        (alerts ?? []).map { alert in
            WeatherRisk(
                type: Self.riskType(for: alert.summary),
                severity: alert.severity,
                title: alert.summary,
                message: alert.region.map { "\($0) - \(alert.source)" } ?? alert.source
            )
        }
    }

    private func minuteForecastRisks(from minute: [MinuteWeatherPoint]?, now: Date) -> [WeatherRisk] {
        guard let peak = peakMinuteRain(from: minute, now: now) else { return [] }

        let severity: RiskLevel
        if peak.precipitationChance >= 0.75 || peak.precipitationIntensityMmPerHour >= 2 {
            severity = .high
        } else if peak.precipitationChance >= 0.45 || peak.precipitationIntensityMmPerHour >= 0.3 {
            severity = .medium
        } else {
            severity = .low
        }

        guard severity >= .medium else { return [] }

        let start = firstWetMinute(from: minute, now: now) ?? peak
        let minutes = max(1, Int((start.date.timeIntervalSince(now) / 60).rounded()))
        let chance = Int((peak.precipitationChance * 100).rounded())
        return [
            WeatherRisk(
                type: .rain,
                severity: severity,
                title: L10n.text("risk_nearby_rain"),
                message: String(format: L10n.text("risk_nearby_rain_message"), minutes, chance)
            )
        ]
    }

    private func minuteAvoidWindows(
        from minute: [MinuteWeatherPoint]?,
        now: Date,
        calendar: Calendar
    ) -> [AvoidWindowRecommendation] {
        guard let risk = minuteForecastRisks(from: minute, now: now).first,
              risk.severity >= .medium else { return [] }

        let end = calendar.date(byAdding: .minute, value: 90, to: now) ?? now.addingTimeInterval(90 * 60)
        let window = TimeWindow(start: now, end: end, timeZone: calendar.timeZone)
        return [
            AvoidWindowRecommendation(
                window: window,
                risk: risk,
                reason: risk.message,
                severity: risk.severity
            )
        ]
    }

    private func firstWetMinute(from minute: [MinuteWeatherPoint]?, now: Date) -> MinuteWeatherPoint? {
        minute?
            .filter { $0.date >= now && $0.date <= now.addingTimeInterval(3600) }
            .sorted { $0.date < $1.date }
            .first { $0.precipitationChance >= 0.45 || $0.precipitationIntensityMmPerHour >= 0.3 }
    }

    private func peakMinuteRain(from minute: [MinuteWeatherPoint]?, now: Date) -> MinuteWeatherPoint? {
        let nextHour = now.addingTimeInterval(60 * 60)
        return minute?
            .filter { $0.date >= now && $0.date <= nextHour }
            .filter { $0.precipitationType.lowercased() != "none" || $0.precipitationChance >= 0.2 }
            .max {
                let lhs = ($0.precipitationChance * 100) + ($0.precipitationIntensityMmPerHour * 12)
                let rhs = ($1.precipitationChance * 100) + ($1.precipitationIntensityMmPerHour * 12)
                return lhs < rhs
            }
    }

    /// Reads an official alert's headline by whole words, so "Notice" is not ice and "Wind Chill" is cold.
    static func riskType(for alertSummary: String) -> WeatherRiskType {
        let words = Set(
            alertSummary
                .lowercased(with: Locale(identifier: "tr_TR"))
                .components(separatedBy: CharacterSet.letters.inverted)
                .filter { !$0.isEmpty }
        )
        let text = alertSummary.lowercased()
        func any(_ list: [String]) -> Bool { list.contains { words.contains($0) } }
        func prefix(_ list: [String]) -> Bool { words.contains { word in list.contains { word.hasPrefix($0) } } }

        let coldWords = ["snow", "ice", "icy", "frost", "freeze", "blizzard", "sleet"]
            + ["kar", "buz", "don", "tipi", "ayaz"]
        let stormWords = ["thunderstorm", "tornado", "hurricane", "storm", "hail"]
            + ["fırtına", "dolu", "kasırga", "hortum"]
        if text.contains("wind chill") || text.contains("rüzgar soğuğu") || any(coldWords)
            || prefix(["freezing", "buzlan", "kırağı"]) {
            return .cold
        }
        if any(stormWords) || prefix(["fırtına", "gök"]) {
            return .storm
        }
        if any(["rain", "flood", "flooding", "sel", "sağanak"]) || prefix(["yağmur", "yağış", "flood", "taşkın"]) {
            return .rain
        }
        if any(["wind", "gale", "gust", "gusts"]) || prefix(["rüzgar", "rüzgâr", "fırtınamsı"]) {
            return .wind
        }
        if any(["heat", "sıcak", "sıcaklık"]) || prefix(["sıcak"]) {
            return .heat
        }
        if any(["uv", "ultraviolet"]) {
            return .uv
        }
        if any(["air", "smoke", "dust", "toz", "duman"]) {
            return .airQuality
        }
        return .storm
    }
}
