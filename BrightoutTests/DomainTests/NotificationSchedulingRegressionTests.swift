@testable import Brightout
import Foundation
import Testing
import WizPathKit

/// The app replans notifications on every forecast load. These follow a day of loads.
struct NotificationSchedulingRegressionTests {
    private let calendar = WeatherTestFixtures.calendar

    private func throttle() -> NotificationThrottlingService {
        let suite = "throttle-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return NotificationThrottlingService(defaults: defaults, calendar: calendar)
    }

    private func plan(
        _ id: String,
        _ category: NotificationCategory = .morningBriefing,
        at date: Date,
        body: String = "Body"
    ) -> NotificationPlan {
        NotificationPlan(
            id: id,
            category: category,
            fireDate: date,
            title: "Title",
            body: body,
            priority: 70,
            reason: "test"
        )
    }

    @Test("Tomorrow's morning notification survives a second load")
    func morningSurvivesReplanning() {
        let throttle = throttle()
        let evening = WeatherTestFixtures.date(month: 5, day: 10, hour: 18)
        let tomorrowMorning = WeatherTestFixtures.date(month: 5, day: 11, hour: 8)
        let morning = plan("morning.11", at: tomorrowMorning)

        let first = throttle.throttle([morning], now: evening)
        throttle.didSchedule(first, now: evening)
        // Scheduling removes everything pending, so the second load must schedule it again.
        let second = throttle.throttle(
            [plan("morning.11", at: tomorrowMorning, body: "Fresher words")],
            now: evening.addingTimeInterval(1800)
        )

        #expect(first.map(\.id) == ["morning.11"])
        #expect(second.map(\.id) == ["morning.11"])
        #expect(second.first?.body == "Fresher words")
    }

    @Test("An alert keeps its first time and is not sent again once delivered")
    func alertIsNotRepeated() {
        let throttle = throttle()
        let open1 = WeatherTestFixtures.date(month: 5, day: 10, hour: 10)
        let alert = plan("alert.rain.10", .weatherAlert, at: open1.addingTimeInterval(300))
        throttle.didSchedule(throttle.throttle([alert], now: open1), now: open1)

        // Opened again two minutes later: still pending, still at its first time.
        let open2 = open1.addingTimeInterval(120)
        let again = throttle.throttle(
            [plan("alert.rain.10", .weatherAlert, at: open2.addingTimeInterval(300))],
            now: open2
        )
        #expect(again.first?.fireDate == alert.fireDate)

        // Opened after it was delivered: not sent a second time.
        let open3 = open1.addingTimeInterval(3600)
        #expect(throttle.throttle(
            [plan("alert.rain.10", .weatherAlert, at: open3.addingTimeInterval(300))],
            now: open3
        ).isEmpty)
    }

    @Test("Content hashes are stable across launches")
    func stableHash() {
        let first = plan("x", at: .now)
        let sameWords = plan("y", at: .distantPast)
        // FNV-1a of the words, so the same text hashes the same in every launch, whatever the id or time.
        #expect(NotificationThrottlingService.contentHash(first) == NotificationThrottlingService.contentHash(sameWords))
    }

    @Test("A morning notification at 06:30 is kept, and two high risks don't push it out")
    func earlyMorningIsKept() async {
        let now = WeatherTestFixtures.date(month: 7, day: 10, hour: 18)
        var profile = WeatherTestFixtures.profile(maximumDailyNotifications: 2)
        profile.notificationPreferences = NotificationCategory.allCases.map {
            NotificationPreference(
                category: $0,
                isEnabled: true,
                preferredTime: $0 == .morningBriefing ? DateComponents(hour: 6, minute: 30) : nil
            )
        }
        let risky = DailyRecommendation.placeholder.with(risks: [
            WeatherRisk(type: .heat, severity: .high, title: "Heat", message: "Hot"),
            WeatherRisk(type: .rain, severity: .high, title: "Rain", message: "Wet"),
            WeatherRisk(type: .wind, severity: .high, title: "Wind", message: "Windy")
        ])
        let plans = await DefaultNotificationPlanningEngine().makePlans(
            recommendation: risky,
            profile: profile,
            now: now,
            calendar: calendar
        )
        #expect(plans.contains { $0.category == .morningBriefing })
        #expect(plans.filter { $0.category == .weatherAlert }.count == 2)
    }

    @Test("The morning notification planned in the evening is about the next morning")
    func morningWordsAreForTheMorning() async throws {
        let now = WeatherTestFixtures.date(month: 5, day: 10, hour: 18)
        let profile = WeatherTestFixtures.profile()
        // Today's advice says "rain". Tomorrow is dry.
        let today = DailyRecommendation.placeholder.with(risks: [WeatherRisk(
            type: .rain,
            severity: .high,
            title: "Rain",
            message: "Today rain"
        )])
        let tomorrow = DailyRecommendation.placeholder
        var asked: Date?
        let plans = await DefaultNotificationPlanningEngine(commuteService: NoCommute()).makePlans(
            recommendation: today, profile: profile, now: now, calendar: calendar
        ) { date in
            asked = date
            return tomorrow
        }
        let morning = try #require(plans.first { $0.category == .morningBriefing })
        #expect(asked.map { calendar.component(.day, from: $0) } == 11)
        #expect(morning.body.contains("Today rain") == false)
    }

    @Test("Tomorrow's advice is built from the hourly forecast at the fire time")
    func recommendationAtFireTime() throws {
        let now = WeatherTestFixtures.date(month: 5, day: 10, hour: 18)
        let snapshot = WeatherTestFixtures.snapshot(
            now: now,
            temperature: { _ in 20 },
            apparentTemperature: { _ in 20 },
            days: 2
        )
        let morning = WeatherTestFixtures.date(month: 5, day: 11, hour: 8)
        let rec = try #require(DefaultScheduleSmartNotificationsUseCase.recommendation(
            at: morning, hourly: snapshot.hourly, profile: WeatherTestFixtures.profile(),
            timeZone: calendar.timeZone, engine: DefaultWeatherDecisionEngine()
        ))
        #expect(rec.isTomorrowsRecommendation == false)
        #expect(rec.bestOutdoorWindow.map { calendar.component(.day, from: $0.start) } == 11)
    }
}

private struct NoCommute: CommuteRouteService {
    func commuteBriefing(
        home: SavedLocation,
        work: SavedLocation,
        mode: TravelMode,
        now: Date
    ) async -> CommuteBriefing? { nil }
}

private extension DailyRecommendation {
    func with(risks: [WeatherRisk]) -> DailyRecommendation {
        DailyRecommendation(
            generatedAt: generatedAt, outdoorDecision: outdoorDecision, outdoorScore: outdoorScore,
            bestOutdoorWindow: bestOutdoorWindow, bestActivityWindows: bestActivityWindows, avoidWindows: avoidWindows,
            outfit: outfit, risks: risks, summaryText: summaryText, explanation: explanation,
            isTomorrowsRecommendation: isTomorrowsRecommendation
        )
    }
}
