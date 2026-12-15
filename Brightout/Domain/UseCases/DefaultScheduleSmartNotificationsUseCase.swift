import Foundation

final class DefaultScheduleSmartNotificationsUseCase: ScheduleSmartNotificationsUseCase {
    private let notificationRepository: NotificationRepository
    private let notificationPlanningEngine: NotificationPlanningEngine
    private let dateProvider: DateProvider
    private let throttlingService: NotificationThrottlingService
    private let decisionEngine: WeatherDecisionEngine

    init(
        notificationRepository: NotificationRepository,
        notificationPlanningEngine: NotificationPlanningEngine,
        dateProvider: DateProvider,
        throttlingService: NotificationThrottlingService = NotificationThrottlingService(),
        decisionEngine: WeatherDecisionEngine = DefaultWeatherDecisionEngine()
    ) {
        self.notificationRepository = notificationRepository
        self.notificationPlanningEngine = notificationPlanningEngine
        self.dateProvider = dateProvider
        self.throttlingService = throttlingService
        self.decisionEngine = decisionEngine
    }

    func execute(
        recommendation: DailyRecommendation,
        profile: UserComfortProfile,
        hourlyPoints: [HourlyWeatherPoint],
        timeZone: TimeZone
    ) async throws -> [NotificationPlan] {
        let status = await notificationRepository.authorizationStatus()
        guard status == .authorized || status == .provisional else {
            return []
        }

        let now = dateProvider.now
        let calendar = Calendar.current

        let allPlans = await notificationPlanningEngine.makePlans(
            recommendation: recommendation,
            profile: profile,
            now: now,
            calendar: calendar
        ) { [decisionEngine] date in
            Self.recommendation(
                at: date, hourly: hourlyPoints, profile: profile, timeZone: timeZone, engine: decisionEngine
            )
        }

        let throttledPlans = throttlingService.throttle(allPlans, now: now)

        try await notificationRepository.schedule(throttledPlans)

        throttlingService.didSchedule(throttledPlans, now: now)

        return throttledPlans
    }

    /// The day's advice as it will read at `date`, from the hourly forecast alone.
    /// Nil when the forecast doesn't cover that day's outdoor hours.
    static func recommendation(
        at date: Date,
        hourly: [HourlyWeatherPoint],
        profile: UserComfortProfile,
        timeZone: TimeZone,
        engine: WeatherDecisionEngine
    ) -> DailyRecommendation? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        // The hour that contains `date` counts, like "now" does on the home screen.
        let ahead = hourly.filter { $0.date.addingTimeInterval(3600) > date }
        let sameDay = ahead.filter { calendar.isDate($0.date, inSameDayAs: date) }
        guard sameDay.count >= 6, let first = ahead.min(by: { $0.date < $1.date }) else { return nil }
        let current = CurrentWeatherPoint(
            date: date,
            temperatureCelsius: first.temperatureCelsius,
            apparentTemperatureCelsius: first.apparentTemperatureCelsius,
            humidity: first.humidity,
            windSpeedKph: first.windSpeedKph,
            precipitationChance: first.precipitationChance,
            precipitationAmountMm: first.precipitationAmountMm,
            uvIndex: first.uvIndex,
            conditionCode: first.conditionCode,
            isDaylight: first.isDaylight,
            severeWeatherRisk: first.severeWeatherRisk
        )
        let snapshot = WeatherSnapshot(
            location: LocationCoordinate(latitude: 0, longitude: 0),
            current: current,
            hourly: hourly,
            daily: [],
            fetchedAt: date,
            attribution: nil,
            timeZoneIdentifier: timeZone.identifier
        )
        return engine.makeDailyRecommendation(snapshot: snapshot, profile: profile, now: date, calendar: calendar)
    }
}
