import Foundation

struct WeatherAttributionInfo: Codable, Equatable, Identifiable, Sendable {
    let serviceName: String
    let legalPageURLString: String?
    let legalAttributionText: String?

    var id: String {
        [
            serviceName,
            legalPageURLString ?? "",
            legalAttributionText ?? ""
        ].joined(separator: "|")
    }
}

struct WeatherSnapshot: Codable, Equatable, Sendable {
    let location: LocationCoordinate
    let current: CurrentWeatherPoint
    let minute: [MinuteWeatherPoint]?
    let hourly: [HourlyWeatherPoint]
    let daily: [DailyWeatherPoint]
    let alerts: [WeatherAlertInfo]?
    let availability: WeatherAvailabilityInfo?
    let fetchedAt: Date
    let attribution: WeatherAttributionInfo?
    let airQuality: AirQualityInfo?
    /// The place's own time zone (IANA identifier), so hours, "today" and sunrise read in local time.
    /// Nil in snapshots cached before this was stored.
    let timeZoneIdentifier: String?

    init(
        location: LocationCoordinate,
        current: CurrentWeatherPoint,
        minute: [MinuteWeatherPoint]? = nil,
        hourly: [HourlyWeatherPoint],
        daily: [DailyWeatherPoint],
        alerts: [WeatherAlertInfo]? = nil,
        availability: WeatherAvailabilityInfo? = nil,
        fetchedAt: Date,
        attribution: WeatherAttributionInfo?,
        airQuality: AirQualityInfo? = nil,
        timeZoneIdentifier: String? = nil
    ) {
        self.location = location
        self.current = current
        self.minute = minute
        self.hourly = hourly
        self.daily = daily
        self.alerts = alerts
        self.availability = availability
        self.fetchedAt = fetchedAt
        self.attribution = attribution
        self.airQuality = airQuality
        self.timeZoneIdentifier = timeZoneIdentifier
    }

    /// The place's time zone. Falls back to the offset implied by the daily forecast, whose days start
    /// at local midnight, and then to the device's zone.
    var timeZone: TimeZone {
        if let timeZoneIdentifier, let zone = TimeZone(identifier: timeZoneIdentifier) {
            return zone
        }
        if let firstDay = daily.first?.date, let zone = Self.zone(fromLocalMidnight: firstDay) {
            return zone
        }
        return .current
    }

    /// A Gregorian calendar in the place's time zone.
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Calendar.current.locale
        calendar.firstWeekday = Calendar.current.firstWeekday
        calendar.timeZone = timeZone
        return calendar
    }

    func with(timeZoneIdentifier: String?) -> WeatherSnapshot {
        WeatherSnapshot(
            location: location, current: current, minute: minute, hourly: hourly, daily: daily,
            alerts: alerts, availability: availability, fetchedAt: fetchedAt, attribution: attribution,
            airQuality: airQuality, timeZoneIdentifier: timeZoneIdentifier
        )
    }

    /// `date` is midnight somewhere: the zone whose midnight it is, rounded to 15 minutes.
    static func zone(fromLocalMidnight date: Date) -> TimeZone? {
        let secondsIntoUTCDay = Int(date.timeIntervalSince1970.rounded()) % 86_400
        var offset = (86_400 - (secondsIntoUTCDay + 86_400) % 86_400) % 86_400
        if offset > 14 * 3600 { offset -= 86_400 }
        let rounded = Int((Double(offset) / 900).rounded()) * 900
        guard (-12 * 3600...14 * 3600).contains(rounded) else { return nil }
        if rounded == TimeZone.current.secondsFromGMT(for: date) { return .current }
        return TimeZone(secondsFromGMT: rounded)
    }
}

struct MinuteWeatherPoint: Codable, Equatable, Identifiable, Sendable {
    var id: Date { date }

    let date: Date
    let precipitationChance: Double
    let precipitationIntensityMmPerHour: Double
    let precipitationType: String
}

struct WeatherAlertInfo: Codable, Equatable, Identifiable, Sendable {
    var id: String { [summary, region ?? "", source, detailsURLString].joined(separator: "|") }

    let summary: String
    let region: String?
    let source: String
    let severity: RiskLevel
    let detailsURLString: String
}

struct WeatherAvailabilityInfo: Codable, Equatable, Sendable {
    let minuteForecast: String
    let alerts: String
}
