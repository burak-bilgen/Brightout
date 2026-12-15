import Foundation

struct HomeRecommendationResult: Equatable {
    let recommendation: DailyRecommendation
    let currentWeather: CurrentWeatherPoint
    let minutePoints: [MinuteWeatherPoint]
    let hourlyPoints: [HourlyWeatherPoint]
    let dailyPoints: [DailyWeatherPoint]
    let alerts: [WeatherAlertInfo]
    let availability: WeatherAvailabilityInfo?
    let isUsingCachedWeather: Bool
    let usedLocation: LocationCoordinate?
    let warningMessage: String?
    let weatherFetchedAt: Date
    let attribution: WeatherAttributionInfo?
    let rankedCandidates: [RecommendationCandidate]
    /// The forecast place's time zone. Hours and "today" on the page are read in it.
    var timeZone: TimeZone = .current

    /// A Gregorian calendar in the forecast place's time zone.
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Calendar.current.locale
        calendar.firstWeekday = Calendar.current.firstWeekday
        calendar.timeZone = timeZone
        return calendar
    }

    static func == (lhs: HomeRecommendationResult, rhs: HomeRecommendationResult) -> Bool {
        lhs.recommendation == rhs.recommendation &&
        lhs.isUsingCachedWeather == rhs.isUsingCachedWeather &&
        lhs.usedLocation == rhs.usedLocation &&
        lhs.warningMessage == rhs.warningMessage &&
        lhs.weatherFetchedAt == rhs.weatherFetchedAt
    }
}

protocol LoadHomeRecommendationUseCase {
    func execute(forceRefresh: Bool, targetLocation: LocationCoordinate?) async throws -> HomeRecommendationResult
}

extension LoadHomeRecommendationUseCase {
    func execute(forceRefresh: Bool) async throws -> HomeRecommendationResult {
        try await execute(forceRefresh: forceRefresh, targetLocation: nil)
    }
}
