import Foundation

@MainActor
final class HomeViewStateFactory {
    private let dateProvider: DateProvider
    let activityWindowScoringEngine: ActivityWindowScoringEngine
    private let mapper: WeatherPresentationMapper

    init(
        dateProvider: DateProvider = SystemDateProvider(),
        activityWindowScoringEngine: ActivityWindowScoringEngine = DefaultActivityWindowScoringEngine(),
        mapper: WeatherPresentationMapper = WeatherPresentationMapper()
    ) {
        self.dateProvider = dateProvider
        self.activityWindowScoringEngine = activityWindowScoringEngine
        self.mapper = mapper
    }

    func makeViewState(
        from result: HomeRecommendationResult,
        profile: UserComfortProfile,
        unitSystem: UnitSystem = .current
    ) -> HomeViewState {
        let calendar = result.calendar
        return HomeViewState(
            recommendation: result.recommendation,
            assistant: makeAssistantState(from: result),
            currentWeather: makeCurrentWeatherState(
                from: result.currentWeather,
                dailyPoints: result.dailyPoints,
                unitSystem: unitSystem,
                calendar: calendar
            ),
            dailyForecasts: makeDailyForecasts(from: result.dailyPoints, unitSystem: unitSystem, calendar: calendar),
            hourlyScores: makeHourlyScores(
                from: result.hourlyPoints,
                profile: profile,
                unitSystem: unitSystem,
                calendar: calendar
            ),
            lastUpdatedText: lastUpdatedText(for: result.weatherFetchedAt),
            isUsingCachedWeather: result.isUsingCachedWeather,
            warningMessage: result.warningMessage,
            attribution: result.attribution,
            atmosphere: makeAtmosphere(
                from: result.currentWeather,
                today: today(in: result.dailyPoints, calendar: calendar),
                unitSystem: unitSystem
            ),
            nowcast: Nowcast.make(minutes: result.minutePoints, now: dateProvider.now),
            yesterdayText: yesterdayText(for: result, calendar: calendar),
            location: result.usedLocation,
            timeZone: result.timeZone
        )
    }
}

private extension HomeViewStateFactory {
    /// The forecast day that is "today" where the place is. WeatherKit's first day can still be
    /// yesterday's for a few minutes after local midnight.
    func today(in dailyPoints: [DailyWeatherPoint], calendar: Calendar) -> DailyWeatherPoint? {
        dailyPoints.first { calendar.isDate($0.date, inSameDayAs: dateProvider.now) } ?? dailyPoints.first
    }

    func yesterdayText(for result: HomeRecommendationResult, calendar: Calendar) -> String? {
        guard let today = today(
            in: result.dailyPoints,
            calendar: calendar
        ), let place = result.usedLocation else { return nil }
        let difference = YesterdayComparison(calendar: calendar).record(
            todayHigh: today.highTemperatureCelsius,
            latitude: place.latitude,
            longitude: place.longitude,
            now: dateProvider.now
        )
        return YesterdayComparison.text(for: difference)
    }

    func makeAssistantState(from result: HomeRecommendationResult) -> HomeAssistantViewState {
        let recommendation = result.recommendation
        let topAlert = result.alerts.sorted { lhs, rhs in
            if lhs.severity == rhs.severity {
                return lhs.summary < rhs.summary
            }
            return lhs.severity > rhs.severity
        }.first

        let criticalAlert: HomeAssistantSignal? = topAlert.flatMap { alert in
            guard alert.severity >= .high else { return nil }
            return HomeAssistantSignal(
                id: "official-alert",
                icon: "exclamationmark.triangle.fill",
                title: L10n.text("official_alert"),
                subtitle: alert.summary,
                hint: alert.region.map { "\($0) - \(alert.source)" } ?? alert.source,
                tone: .danger
            )
        }

        let (headline, symbolName, tone) = resolveAssistantPresentation(
            recommendation: recommendation,
            criticalAlert: criticalAlert,
            topRisk: recommendation.risks.first { $0.severity >= .high }
        )

        return HomeAssistantViewState(
            headline: headline,
            summary: makeAssistantSummary(for: recommendation),
            primaryActionTitle: primaryActionTitle(for: recommendation),
            primaryActionDetail: primaryActionDetail(for: recommendation),
            symbolName: symbolName,
            tone: tone,
            criticalAlert: criticalAlert
        )
    }

    func resolveAssistantPresentation(
        recommendation: DailyRecommendation,
        criticalAlert: HomeAssistantSignal?,
        topRisk: WeatherRisk?
    ) -> (headline: String, symbolName: String, tone: HomeAssistantTone) {
        let isTomorrow = recommendation.isTomorrowsRecommendation
        let prefix = isTomorrow ? L10n.text("tomorrow_prefix") + " " : ""

        if criticalAlert != nil {
            let localizedText = L10n.text("official_weather_alert")
            let adjustedText = isTomorrow ? localizedText.lowercasedFirst : localizedText
            return (
                prefix + adjustedText,
                "exclamationmark.triangle.fill",
                .danger
            )
        }

        if let risk = topRisk {
            let localizedText = L10n.text("adjust_the_plan_for_safety")
            let adjustedText = isTomorrow ? localizedText.lowercasedFirst : localizedText
            return (
                prefix + adjustedText,
                iconName(for: risk.type),
                .danger
            )
        }

        let (headline, symbol, tone) = decisionPresentation(for: recommendation.outdoorDecision, isTomorrow: isTomorrow)
        return (headline, symbol, tone)
    }

    func decisionPresentation(for decision: OutdoorDecision, isTomorrow: Bool) -> (String, String, HomeAssistantTone) {
        let prefix = isTomorrow ? L10n.text("tomorrow_prefix") + " " : ""

        let rawHeadline: String
        switch decision {
        case .good:
            rawHeadline = L10n.text("clear_outdoor_day")
        case .moderate:
            rawHeadline = L10n.text("good_to_go_with_light")
        case .risky:
            rawHeadline = L10n.text("plan_carefully")
        case .avoid:
            rawHeadline = L10n.text("better_to_postpone_outdoor_plans")
        }

        let headline = isTomorrow ? rawHeadline.lowercasedFirst : rawHeadline

        switch decision {
        case .good:
            return (prefix + headline, "checkmark.seal.fill", .good)
        case .moderate:
            return (prefix + headline, "sparkles", .info)
        case .risky:
            return (prefix + headline, "exclamationmark.triangle.fill", .caution)
        case .avoid:
            return (prefix + headline, "xmark.octagon.fill", .danger)
        }
    }

    func makeAssistantSummary(for recommendation: DailyRecommendation) -> String {
        if let risk = recommendation.risks.first(where: { $0.severity >= .high }) {
            return String(format: L10n.text("home_assistant_summary_risk_format"), risk.title, actionText(for: risk))
        }

        if let bestWindow = recommendation.bestOutdoorWindow {
            return makeSummaryWithWindow(recommendation.outdoorDecision, bestWindow: bestWindow)
        }

        return makeSummaryWithoutWindow(recommendation.outdoorDecision)
    }

    func makeSummaryWithWindow(_ decision: OutdoorDecision, bestWindow: TimeWindow) -> String {
        switch decision {
        case .good:
            return String(format: L10n.text("home_assistant_summary_good_format"), bestWindow.shortDisplayText)
        case .moderate:
            return String(format: L10n.text("home_assistant_summary_moderate_format"), bestWindow.shortDisplayText)
        case .risky:
            return String(format: L10n.text("home_assistant_summary_risky_format"), bestWindow.shortDisplayText)
        case .avoid:
            return L10n.text("home_assistant_summary_avoid")
        }
    }

    func makeSummaryWithoutWindow(_ decision: OutdoorDecision) -> String {
        switch decision {
        case .good:
            return L10n.text("home_assistant_summary_good_no_window")
        case .moderate:
            return L10n.text("home_assistant_summary_moderate_no_window")
        case .risky:
            return L10n.text("home_assistant_summary_risky_no_window")
        case .avoid:
            return L10n.text("home_assistant_summary_avoid")
        }
    }

    func primaryActionTitle(for recommendation: DailyRecommendation) -> String {
        switch recommendation.outdoorDecision {
        case .avoid:
            return L10n.text("home_assistant_action_indoor_title")
        default:
            return recommendation.bestOutdoorWindow != nil
                ? L10n.text("home_assistant_action_window_title")
                : L10n.text("home_assistant_action_flexible_title")
        }
    }

    func primaryActionDetail(for recommendation: DailyRecommendation) -> String {
        if recommendation.outdoorDecision == .avoid {
            return L10n.text("home_assistant_action_indoor_detail")
        }

        return recommendation.bestOutdoorWindow?.shortDisplayText
            ?? L10n.text("home_assistant_action_flexible_detail")
    }

    func actionText(for risk: WeatherRisk) -> String {
        switch risk.type {
        case .heat: return L10n.text("stick_to_shade_water_and")
        case .uv: return L10n.text("use_sunscreen_a_hat_and")
        case .rain: return L10n.text("bring_an_umbrella_or_move")
        case .wind, .storm: return L10n.text("avoid_long_exposed_outdoor_time")
        case .humidity: return L10n.text("slow_the_pace_and_keep")
        case .cold: return L10n.text("dress_in_layers_and_avoid")
        case .poorComfort: return L10n.text("keeping_outdoor_time_short_is")
        case .airQuality: return L10n.text("action_air_quality_advice")
        }
    }

    func iconName(for riskType: WeatherRiskType) -> String {
        switch riskType {
        case .heat: return "thermometer.sun.fill"
        case .uv: return "sun.max.fill"
        case .rain: return "cloud.rain.fill"
        case .wind: return "wind"
        case .humidity: return "humidity.fill"
        case .cold: return "snowflake"
        case .storm: return "cloud.bolt.rain.fill"
        case .poorComfort: return "exclamationmark.circle.fill"
        case .airQuality: return "lungs.fill"
        }
    }
}

private extension HomeViewStateFactory {
    func makeCurrentWeatherState(
        from current: CurrentWeatherPoint,
        dailyPoints: [DailyWeatherPoint],
        unitSystem: UnitSystem,
        calendar: Calendar
    ) -> HomeCurrentWeatherViewState {
        let humidityText = current.humidity.map { String(format: "%.0f%%", $0 * 100) } ?? "–"

        let windText: String
        if let wind = current.windSpeedKph {
            switch unitSystem {
            case .metric: windText = L10n.formatted("unit_kmh", String(format: "%.0f", wind))
            case .imperial: windText = String(format: "%.0f mph", wind / 1.60934)
            }
        } else {
            windText = "–"
        }

        let uvText = current.uvIndex.map { String($0) } ?? "–"

        let today = today(in: dailyPoints, calendar: calendar)
        let highText = today.map { mapper.temperatureText($0.highTemperatureCelsius, unitSystem: unitSystem) } ?? "–"
        let lowText = today.map { mapper.temperatureText($0.lowTemperatureCelsius, unitSystem: unitSystem) } ?? "–"

        let sunriseSunset = makeSunriseSunsetText(from: today, calendar: calendar)

        return HomeCurrentWeatherViewState(
            temperatureText: mapper.temperatureText(current.temperatureCelsius, unitSystem: unitSystem),
            feelsLikeText: L10n.text("weather_feels_like") + " " + mapper.temperatureText(current.apparentTemperatureCelsius, unitSystem: unitSystem),
            conditionText: mapper.conditionText(for: current.conditionCode),
            symbolName: current.symbolName ?? mapper.symbolName(for: current.conditionCode, isDaylight: current.isDaylight),
            humidityText: humidityText,
            windText: windText,
            uvIndexText: uvText,
            highTempText: highText,
            lowTempText: lowText,
            sunriseText: sunriseSunset?.0,
            sunsetText: sunriseSunset?.1
        )
    }

    func makeSunriseSunsetText(from today: DailyWeatherPoint?, calendar: Calendar) -> (String, String)? {
        guard let today,
              let sunrise = today.sunrise,
              let sunset = today.sunset else { return nil }

        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "HH:mm"
        return (formatter.string(from: sunrise), formatter.string(from: sunset))
    }

}

private extension HomeViewStateFactory {
    func makeDailyForecasts(
        from dailyPoints: [DailyWeatherPoint],
        unitSystem: UnitSystem,
        calendar: Calendar
    ) -> [DailyForecastItem] {
        let todayStart = calendar.startOfDay(for: dateProvider.now)

        return dailyPoints.map { point in
            let dayStart = calendar.startOfDay(for: point.date)
            let isToday = dayStart == todayStart

            let dayName: String
            if isToday {
                dayName = L10n.text("today_label")
            } else {

                let weekdayIndex = calendar.component(.weekday, from: point.date) - 1
                let weekdays = [
                    L10n.text("sunday"),
                    L10n.text("monday"),
                    L10n.text("tuesday"),
                    L10n.text("wednesday"),
                    L10n.text("thursday"),
                    L10n.text("friday"),
                    L10n.text("saturday")
                ]
                dayName = weekdays[weekdayIndex]
            }

            let score = mapper.dailyScore(highCelsius: point.highTemperatureCelsius, lowCelsius: point.lowTemperatureCelsius, precipitationChance: point.precipitationChance)
            let decision = OutdoorDecision(score: WeatherScore(rawValue: score))

            return DailyForecastItem(
                dayName: dayName,
                date: point.date,
                highTemp: mapper.temperatureValue(point.highTemperatureCelsius, unitSystem: unitSystem),
                lowTemp: mapper.temperatureValue(point.lowTemperatureCelsius, unitSystem: unitSystem),
                conditionSymbol: point.symbolName ?? mapper.symbolName(for: point.conditionCode, isDaylight: true),
                outdoorScore: score,
                outdoorDecision: decision,
                isToday: isToday,
                precipitationChance: point.precipitationChance ?? 0
            )
        }
    }

    func makeHourlyScores(
        from hourlyPoints: [HourlyWeatherPoint],
        profile: UserComfortProfile,
        unitSystem: UnitSystem,
        calendar: Calendar
    ) -> [HourlyScoreItem] {
        let now = dateProvider.now
        // Starts with the hour you're in, whatever the minute: at 14:40 the 14:00 forecast is "now".
        return hourlyPoints
            .filter { $0.date.addingTimeInterval(3600) > now }
            .sorted { $0.date < $1.date }
            .prefix(24)
            .map { point in
                let score = activityWindowScoringEngine.score(
                    hour: point,
                    activity: .goingOutside,
                    profile: profile,
                    calendar: calendar
                )

                return HourlyScoreItem(
                    date: point.date,
                    hour: calendar.component(.hour, from: point.date),
                    score: score.rawValue,
                    symbolName: point.symbolName ?? mapper.symbolName(for: point.conditionCode, isDaylight: point.isDaylight),
                    temperatureText: mapper.temperatureText(point.temperatureCelsius, unitSystem: unitSystem),
                    precipitationChance: point.precipitationChance ?? 0,
                    temperatureCelsius: point.temperatureCelsius,
                    feelsLikeText: mapper.temperatureText(point.apparentTemperatureCelsius, unitSystem: unitSystem),
                    windText: windText(point.windSpeedKph, unitSystem: unitSystem),
                    uvIndex: point.uvIndex,
                    isDaylight: point.isDaylight ?? true
                )
            }
    }

}

extension HomeViewStateFactory {
    func makeAtmosphere(from current: CurrentWeatherPoint, today: DailyWeatherPoint?, unitSystem: UnitSystem) -> AtmosphereViewState? {
        var air = AtmosphereViewState()

        if let dew = current.dewPointCelsius {
            air.dewPointText = mapper.temperatureText(dew, unitSystem: unitSystem)
            air.dewLevel = .init(dewPointCelsius: dew)
        }
        if let hpa = current.pressureHectopascals {
            air.pressureText = switch unitSystem {
            case .metric: String(format: "%.0f hPa", hpa)
            case .imperial: String(format: "%.2f inHg", hpa * 0.02953)
            }
            air.pressureTrend = current.pressureTrend
        }
        if let gust = current.windGustKph ?? today?.maxWindGustKph {
            air.gustText = windText(gust, unitSystem: unitSystem)
        }
        if let direction = current.windDirectionDegrees {
            air.windDirectionDegrees = direction
            air.windFromText = L10n.formatted("air_wind_from", Self.compassText(direction))
        }
        if let km = current.visibilityKm {
            air.visibilityText = switch unitSystem {
            case .metric: km >= 10 ? String(format: "%.0f km", km) : String(format: "%.1f km", km)
            case .imperial: String(format: "%.0f mi", km / 1.60934)
            }
        }
        air.cloudCover = current.cloudCover
        if let sunrise = today?.sunrise, let sunset = today?.sunset, sunset > sunrise {
            air.sunrise = sunrise
            air.sunset = sunset
            let minutes = Int(sunset.timeIntervalSince(sunrise) / 60)
            air.daylightText = L10n.formatted("air_daylight_length", String(minutes / 60), String(format: "%02d", minutes % 60))
        }
        air.moonPhase = today?.moonPhase

        return air.hasContent ? air : nil
    }

    static func compassText(_ degrees: Double) -> String {
        let keys = ["compass_n", "compass_ne", "compass_e", "compass_se", "compass_s", "compass_sw", "compass_w", "compass_nw"]
        let normalized = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let index = Int((normalized + 22.5) / 45) % 8
        return L10n.text(keys[index])
    }
}

private extension HomeViewStateFactory {
    func windText(_ kph: Double?, unitSystem: UnitSystem) -> String {
        guard let kph else { return "–" }
        switch unitSystem {
        case .metric: return L10n.formatted("unit_kmh", String(format: "%.0f", kph))
        case .imperial: return String(format: "%.0f mph", kph / 1.60934)
        }
    }

    func lastUpdatedText(for date: Date) -> String {
        if abs(date.timeIntervalSince(dateProvider.now)) < 60 {
            return L10n.text("updated_just_now")
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = L10n.locale
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: dateProvider.now)
    }
}

fileprivate extension String {
    var lowercasedFirst: String {
        guard !isEmpty else { return self }
        return prefix(1).lowercased() + dropFirst()
    }
}
