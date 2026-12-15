import Foundation

struct DefaultNotificationPlanningEngine: NotificationPlanningEngine {
    var commuteService: CommuteRouteService = DefaultCommuteRouteService()

    func makePlans(
        recommendation: DailyRecommendation,
        profile: UserComfortProfile,
        now: Date,
        calendar: Calendar = .current,
        forecastAt: ((Date) -> DailyRecommendation?)? = nil
    ) async -> [NotificationPlan] {
        let enabledCategories = Set(
            profile.notificationPreferences
                .filter(\.isEnabled)
                .map(\.category)
        )

        var candidates: [NotificationPlan] = []

        if enabledCategories.contains(.morningBriefing),
           let morningPlan = await MorningBriefingPlanner.makePlan(
            recommendation: recommendation,
            profile: profile,
            now: now,
            calendar: calendar,
            commuteService: commuteService,
            forecastAt: forecastAt
           ) {
            candidates.append(morningPlan)
        }

        candidates.append(
            contentsOf: RiskPlanBuilder.makeAlertPlans(
                recommendation: recommendation,
                now: now,
                calendar: calendar
            )
        )

        let deduplicated = NotificationPlanHelpers.deduplicateSmart(candidates)

        let filtered = deduplicated
            .filter { $0.fireDate >= now }
            .filter { NotificationPlanHelpers.isQuiet($0.fireDate, quietHours: profile.quietHours, calendar: calendar) == false }
            .filter { NotificationPlanHelpers.isWorthNotifying(plan: $0, calendar: calendar) }

        let sorted = filtered.sorted { p0, p1 in
            if p0.priority == p1.priority {
                if p0.fireDate == p1.fireDate {
                    return p0.category.rawValue < p1.category.rawValue
                }
                return p0.fireDate < p1.fireDate
            }
            return p0.priority > p1.priority
        }

        // The morning notification is never pushed out by today's alerts (it used to be, as soon as
        // two high risks were found). The user's "notifications per day" counts today's: a morning
        // notification for tomorrow takes nothing from today, and one alert always gets through.
        let morning = sorted.filter { $0.category == .morningBriefing }
        let others = sorted.filter { $0.category != .morningBriefing }
        let morningToday = morning.filter { calendar.isDate($0.fireDate, inSameDayAs: now) }.count
        let alertBudget = max(1, profile.maximumDailyNotifications - morningToday)
        return morning + Array(others.prefix(alertBudget))
    }
}
