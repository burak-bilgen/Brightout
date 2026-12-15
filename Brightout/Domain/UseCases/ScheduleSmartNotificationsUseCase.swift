import Foundation

protocol ScheduleSmartNotificationsUseCase {
    /// - Parameters:
    ///   - hourlyPoints: the forecast, used to word notifications that arrive on a later day.
    ///   - timeZone: the forecast place's time zone, for the clock times in the words.
    func execute(
        recommendation: DailyRecommendation,
        profile: UserComfortProfile,
        hourlyPoints: [HourlyWeatherPoint],
        timeZone: TimeZone
    ) async throws -> [NotificationPlan]
}

extension ScheduleSmartNotificationsUseCase {
    func execute(
        recommendation: DailyRecommendation,
        profile: UserComfortProfile,
        hourlyPoints: [HourlyWeatherPoint]
    ) async throws -> [NotificationPlan] {
        try await execute(
            recommendation: recommendation,
            profile: profile,
            hourlyPoints: hourlyPoints,
            timeZone: .current
        )
    }
}
