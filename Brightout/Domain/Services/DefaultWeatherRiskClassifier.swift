import Foundation

struct DefaultWeatherRiskClassifier {
    let activityWindowScoringEngine: ActivityWindowScoringEngine

    func uniqueRisks(
        from hourly: [HourlyWeatherPoint],
        current: CurrentWeatherPoint?,
        calendar: Calendar
    ) -> [WeatherRisk] {
        let currentAsHour = current.map { current in
            HourlyWeatherPoint(
                date: current.date,
                temperatureCelsius: current.temperatureCelsius,
                apparentTemperatureCelsius: current.apparentTemperatureCelsius,
                humidity: current.humidity,
                windSpeedKph: current.windSpeedKph,
                precipitationChance: current.precipitationChance,
                precipitationAmountMm: current.precipitationAmountMm,
                uvIndex: current.uvIndex,
                conditionCode: current.conditionCode,
                isDaylight: current.isDaylight,
                severeWeatherRisk: current.severeWeatherRisk
            )
        }

        let allHours = (currentAsHour.map { [$0] } ?? []) + hourly
        let allRisks = allHours.flatMap { risks(for: $0, calendar: calendar) }
        var bestByType: [WeatherRiskType: WeatherRisk] = [:]

        // Rain is judged on the hourly forecast only: "now" carries an intensity in mm/h, not an
        // hourly amount, and the next-hour line already covers rain that is falling right now.
        if let mergedRain = mergeRainRisk(from: hourly.filter(isRainyHour), calendar: calendar) {
            bestByType[.rain] = mergedRain
        }

        let nonRainRisks = allRisks.filter { $0.type != .rain }
        for risk in nonRainRisks {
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

    func makeAvoidWindows(
        from hourly: [HourlyWeatherPoint],
        profile: UserComfortProfile,
        calendar: Calendar
    ) -> [AvoidWindowRecommendation] {
        let riskyHours = hourly.compactMap { hour -> (hour: HourlyWeatherPoint, risk: WeatherRisk)? in
            guard let risk = primaryAvoidRisk(for: hour, profile: profile, calendar: calendar) else {
                return nil
            }
            return (hour, risk)
        }

        guard riskyHours.isEmpty == false else {
            return []
        }

        var windows: [AvoidWindowRecommendation] = []
        var currentHours: [HourlyWeatherPoint] = []
        var currentRisk: WeatherRisk?

        for item in riskyHours {
            if shouldMerge(item: item, into: currentHours, currentRisk: currentRisk, calendar: calendar) {
                currentHours.append(item.hour)
            } else {
                appendAvoidWindow(hours: currentHours, risk: currentRisk, calendar: calendar, into: &windows)
                currentHours = [item.hour]
                currentRisk = item.risk
            }
        }

        appendAvoidWindow(hours: currentHours, risk: currentRisk, calendar: calendar, into: &windows)
        return windows
    }

    func risks(for hour: HourlyWeatherPoint, calendar: Calendar) -> [WeatherRisk] {
        [
            stormRisk(for: hour),
            heatRisk(for: hour, calendar: calendar),
            uvRisk(for: hour, calendar: calendar),
            rainRisk(for: hour),
            coldRisk(for: hour)
        ].compactMap { $0 }
    }

    private func shouldMerge(
        item: (hour: HourlyWeatherPoint, risk: WeatherRisk),
        into currentHours: [HourlyWeatherPoint],
        currentRisk: WeatherRisk?,
        calendar: Calendar
    ) -> Bool {
        guard
            let lastHour = currentHours.last,
            let expectedNext = calendar.date(byAdding: .hour, value: 1, to: lastHour.date)
        else {
            return false
        }

        return expectedNext == item.hour.date && currentRisk?.type == item.risk.type
    }

    private func appendAvoidWindow(
        hours: [HourlyWeatherPoint],
        risk: WeatherRisk?,
        calendar: Calendar,
        into windows: inout [AvoidWindowRecommendation]
    ) {
        guard let first = hours.first, let last = hours.last, let risk else {
            return
        }

        let end = calendar.date(byAdding: .hour, value: 1, to: last.date) ?? last.date
        let window = TimeWindow(start: first.date, end: end, timeZone: calendar.timeZone)
        windows.append(
            AvoidWindowRecommendation(
                window: window,
                risk: risk,
                reason: risk.message,
                severity: risk.severity
            )
        )
    }

    private func primaryAvoidRisk(
        for hour: HourlyWeatherPoint,
        profile: UserComfortProfile,
        calendar: Calendar
    ) -> WeatherRisk? {
        let hourOfDay = calendar.component(.hour, from: hour.date)

        if let stormRisk = risks(for: hour, calendar: calendar).first(where: { $0.type == .storm }) {
            return stormRisk
        }

        if hour.apparentTemperatureCelsius >= 35 && (11..<17).contains(hourOfDay) {
            return WeatherRisk(
                type: .heat,
                severity: hour.apparentTemperatureCelsius >= 38 ? .high : .medium,
                title: L10n.text("risk_feels_like_rising"),
                message: L10n.text("risk_feels_like_high")
            )
        }

        if !(6..<22).contains(hourOfDay) && hour.apparentTemperatureCelsius >= 28 {
            return WeatherRisk(
                type: .heat,
                severity: .medium,
                title: L10n.text("risk_night_heat"),
                message: L10n.text("risk_night_heat_message")
            )
        }

        if let uvIndex = hour.uvIndex, uvIndex >= 8 && (11..<16).contains(hourOfDay) {
            return WeatherRisk(
                type: .uv,
                severity: .high,
                title: L10n.text("risk_sun_protection"),
                message: L10n.text("risk_uv_high")
            )
        }

        if (hour.precipitationChance ?? 0) >= 0.7 || (hour.precipitationAmountMm ?? 0) >= 2 {
            return WeatherRisk(
                type: .rain,
                severity: .high,
                title: L10n.text("risk_rain_disrupt"),
                message: L10n.text("risk_rain_message")
            )
        }

        return poorComfortRisk(for: hour, profile: profile, calendar: calendar)
    }

    private func poorComfortRisk(
        for hour: HourlyWeatherPoint,
        profile: UserComfortProfile,
        calendar: Calendar
    ) -> WeatherRisk? {
        let score = activityWindowScoringEngine.score(
            hour: hour,
            activity: .goingOutside,
            profile: profile,
            calendar: calendar
        )

        guard score.rawValue < 40 else {
            return nil
        }

        return WeatherRisk(
            type: .poorComfort,
            severity: .medium,
            title: L10n.text("risk_poor_comfort"),
            message: L10n.text("risk_poor_comfort_message")
        )
    }

    private func stormRisk(for hour: HourlyWeatherPoint) -> WeatherRisk? {
        guard let severeWeatherRisk = hour.severeWeatherRisk, severeWeatherRisk >= .high else {
            return nil
        }

        return WeatherRisk(
            type: .storm,
            severity: severeWeatherRisk,
            title: L10n.text("risk_severe_weather"),
            message: L10n.text("risk_severe_weather_message")
        )
    }

    private func heatRisk(for hour: HourlyWeatherPoint, calendar: Calendar) -> WeatherRisk? {
        let hourOfDay = calendar.component(.hour, from: hour.date)
        let apparentTemp = hour.apparentTemperatureCelsius

        // Evenings: a warm 25°C evening is pleasant, not a danger. Only a genuinely hot one is flagged.
        if !(6..<20).contains(hourOfDay) && apparentTemp >= 28 && apparentTemp < 40 {
            let severity: RiskLevel = apparentTemp >= 32 ? .high : .medium
            return WeatherRisk(
                type: .heat,
                severity: severity,
                title: L10n.text("risk_night_heat"),
                message: L10n.text("risk_night_heat_message")
            )
        }

        if apparentTemp >= 40 {
            return WeatherRisk(
                type: .heat,
                severity: .extreme,
                title: L10n.text("risk_critical_heat"),
                message: L10n.text("risk_critical_heat_message")
            )
        }

        if apparentTemp >= 36 {
            return WeatherRisk(
                type: .heat,
                severity: .high,
                title: L10n.text("risk_hot_exhausting"),
                message: L10n.text("risk_feels_high_message")
            )
        }

        if apparentTemp >= 32 && (11..<17).contains(hourOfDay) {
            return WeatherRisk(
                type: .heat,
                severity: .medium,
                title: L10n.text("risk_midday_heating"),
                message: L10n.text("risk_midday_message")
            )
        }

        if apparentTemp >= 28 && (11..<16).contains(hourOfDay) {
            return WeatherRisk(
                type: .heat,
                severity: .low,
                title: L10n.text("risk_early_heat_warning"),
                message: L10n.text("risk_early_heat_message")
            )
        }

        return nil
    }

    private func uvRisk(for hour: HourlyWeatherPoint, calendar: Calendar) -> WeatherRisk? {
        let hourOfDay = calendar.component(.hour, from: hour.date)
        guard let uvIndex = hour.uvIndex, uvIndex >= 7, (11..<16).contains(hourOfDay) else {
            return nil
        }

        return WeatherRisk(
            type: .uv,
            severity: uvIndex >= 9 ? .high : .medium,
            title: L10n.text("risk_uv_need"),
            message: L10n.text("risk_uv_message")
        )
    }

    private func rainRisk(for hour: HourlyWeatherPoint) -> WeatherRisk? {
        let precipitationChance = hour.precipitationChance ?? 0
        let precipitationAmount = hour.precipitationAmountMm ?? 0
        guard precipitationChance >= 0.5 || precipitationAmount >= 1 else {
            return nil
        }

        return WeatherRisk(
            type: .rain,
            severity: precipitationChance >= 0.75 ? .high : .medium,
            title: L10n.text("risk_rain_high"),
            message: L10n.text("risk_rain_message2")
        )
    }

    private func coldRisk(for hour: HourlyWeatherPoint) -> WeatherRisk? {
        // Cold you dress for is not a danger: below freezing is worth a note, deep cold is serious.
        let feels = hour.apparentTemperatureCelsius
        guard feels <= 0 else {
            return nil
        }

        return WeatherRisk(
            type: .cold,
            severity: feels <= -20 ? .extreme : (feels <= -10 ? .high : .medium),
            title: L10n.text("risk_cold_feels"),
            message: L10n.text("risk_cold_message")
        )
    }
}

// MARK: - Rain spells

extension DefaultWeatherRiskClassifier {
    private func isRainyHour(_ hour: HourlyWeatherPoint) -> Bool {
        (hour.precipitationChance ?? 0) >= 0.5 || (hour.precipitationAmountMm ?? 0) >= 1
    }

    /// The first spell of rain: consecutive rainy hours only. Rain at 09:00 and again at 18:00 used to be
    /// reported as one long "09:00–19:00" spell.
    private func mergeRainRisk(from rainHours: [HourlyWeatherPoint], calendar: Calendar) -> WeatherRisk? {
        let sorted = rainHours.sorted { $0.date < $1.date }
        guard let first = sorted.first else { return nil }

        var spell = [first]
        for hour in sorted.dropFirst() {
            guard let last = spell.last, hour.date.timeIntervalSince(last.date) <= 3600 else { break }
            spell.append(hour)
        }

        // Severity looks at all the rain ahead; the times describe the first spell.
        let maxChance = sorted.map { $0.precipitationChance ?? 0 }.max() ?? 0
        let maxMm = sorted.map { $0.precipitationAmountMm ?? 0 }.max() ?? 0
        let severity: RiskLevel = (maxChance >= 0.75 || maxMm >= 2) ? .high : .medium

        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "HH:mm"

        let last = spell[spell.count - 1]
        let startTime = formatter.string(from: first.date)
        let endTime = formatter.string(from: last.date.addingTimeInterval(3600))
        let totalChance = spell.map { $0.precipitationChance ?? 0 }.reduce(0, +)
        let avgChance = Int((totalChance / Double(spell.count) * 100).rounded())
        let totalMm = spell.map { $0.precipitationAmountMm ?? 0 }.reduce(0, +)

        return WeatherRisk(
            type: .rain,
            severity: severity,
            title: L10n.text("risk_rain_high"),
            message: String(
                format: L10n.text("risk_rain_merged_message"),
                startTime,
                endTime,
                avgChance,
                String(format: "%.1f", totalMm)
            )
        )
    }
}
