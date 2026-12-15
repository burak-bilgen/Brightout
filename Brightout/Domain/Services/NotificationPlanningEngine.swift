import Foundation

protocol NotificationPlanningEngine {
    /// - Parameter forecastAt: the day's advice as it will stand at a given moment. The morning
    ///   notification is planned the day before; its words must be about the morning it arrives,
    ///   not about the evening it was planned in.
    func makePlans(
        recommendation: DailyRecommendation,
        profile: UserComfortProfile,
        now: Date,
        calendar: Calendar,
        forecastAt: ((Date) -> DailyRecommendation?)?
    ) async -> [NotificationPlan]
}

extension NotificationPlanningEngine {
    func makePlans(
        recommendation: DailyRecommendation,
        profile: UserComfortProfile,
        now: Date,
        calendar: Calendar
    ) async -> [NotificationPlan] {
        await makePlans(recommendation: recommendation, profile: profile, now: now, calendar: calendar, forecastAt: nil)
    }
}
