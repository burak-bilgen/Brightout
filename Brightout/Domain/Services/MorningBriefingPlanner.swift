import Foundation
import WizPathKit

enum MorningBriefingPlanner {

    static func makePlan(
        recommendation: DailyRecommendation,
        profile: UserComfortProfile,
        now: Date,
        calendar: Calendar,
        commuteService: CommuteRouteService? = nil,
        forecastAt: ((Date) -> DailyRecommendation?)? = nil
    ) async -> NotificationPlan? {
        let preference = profile.notificationPreferences.first { $0.category == .morningBriefing }
        let preferredTime = preference?.preferredTime ?? DateComponents(hour: 7, minute: 0)

        var matchingComponents = preferredTime
        matchingComponents.calendar = calendar
        matchingComponents.timeZone = calendar.timeZone
        matchingComponents.second = 0
        matchingComponents.nanosecond = 0
        matchingComponents.year = calendar.component(.year, from: now)
        matchingComponents.month = calendar.component(.month, from: now)
        matchingComponents.day = calendar.component(.day, from: now)

        guard var fireDate = matchingComponents.date else { return nil }

        if fireDate <= now {
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: fireDate) else {
                return nil
            }
            fireDate = nextDay
        }

        // Words about the morning it arrives in. Without a forecast for then, fall back to today's
        // advice only when it is about the same day (planned early that morning).
        let morningAdvice: DailyRecommendation?
        if let forecast = forecastAt?(fireDate) {
            morningAdvice = forecast
        } else if calendar.isDate(fireDate, inSameDayAs: now) {
            morningAdvice = recommendation
        } else {
            // No forecast for that morning: say nothing about it rather than repeat today's advice.
            morningAdvice = nil
        }

        let commuteBriefing = await buildCommuteBriefing(profile: profile, commuteService: commuteService, at: fireDate)
        let title: String
        let body: String
        if let morningAdvice {
            title = Self.title(for: morningAdvice.outdoorDecision)
            body = buildBody(
                recommendation: morningAdvice,
                now: fireDate,
                calendar: calendar,
                commuteBriefing: commuteBriefing
            )
        } else {
            title = L10n.text("notif_morning_title_generic")
            let commute = commuteBriefing.map { [buildCommuteSection($0)] } ?? []
            body = ([L10n.text("notif_morning_body_generic")] + commute).joined(separator: " ")
        }

        return NotificationPlan(
            id: NotificationPlanHelpers.stableID(category: .morningBriefing, fireDate: fireDate, calendar: calendar),
            category: .morningBriefing,
            fireDate: fireDate,
            title: title,
            body: body,
            priority: 70,
            reason: "morning_weather_summary"
        )
    }

    private static func buildCommuteBriefing(
        profile: UserComfortProfile,
        commuteService: CommuteRouteService?,
        at departure: Date
    ) async -> CommuteBriefing? {
        guard let commuteService = commuteService else { return nil }
        // The commute line plans a real route, which is a Plus feature.
        guard UserDefaults(suiteName: AppKeys.appGroupSuiteName)?.bool(forKey: "plus_active") == true else { return nil }
        guard let home = profile.homeLocation, let work = profile.workLocation else { return nil }

        return await commuteService.commuteBriefing(
            home: home,
            work: work,
            mode: TravelMode(rawValue: home.commuteModeRaw) ?? .car,
            now: departure
        )
    }

    private static func buildCommuteSection(_ briefing: CommuteBriefing) -> String {
        L10n.formatted("notif_morning_commute_line", briefing.destinationName, briefing.headline, briefing.detail)
    }

    /// The title carries the verdict, so the notification says something even when it's only glanced at.
    private static func title(for decision: OutdoorDecision) -> String {
        switch decision {
        case .good: L10n.text("notif_morning_title_good")
        case .moderate: L10n.text("notif_morning_title_moderate")
        case .risky: L10n.text("notif_morning_title_risky")
        case .avoid: L10n.text("notif_morning_title_avoid")
        }
    }

    private static func buildBody(
        recommendation: DailyRecommendation,
        now: Date,
        calendar: Calendar,
        commuteBriefing: CommuteBriefing?
    ) -> String {
        var parts: [String] = []

        if let window = recommendation.bestOutdoorWindow, window.end > now {
            let key = recommendation.outdoorDecision == .good ? "notif_morning_window_good" : "notif_morning_window_ok"
            parts.append(L10n.formatted(key, window.shortDisplayText))
        }

        if let activity = recommendation.bestActivityWindows.first(where: {
            $0.activityType != .goingOutside && $0.bestWindow.end > now && $0.score.rawValue >= 60
        }) {
            parts.append(L10n.formatted("notif_morning_activity", activity.activityType.localizedTitle, activity.bestWindow.shortDisplayText))
        }

        if let risk = recommendation.risks.first(where: { $0.severity >= .high }) {
            parts.append(L10n.formatted("notif_morning_risk", actionTip(for: risk)))
        }

        if let briefing = commuteBriefing {
            parts.append(buildCommuteSection(briefing))
        }

        if parts.isEmpty {
            switch recommendation.outdoorDecision {
            case .good: parts.append(L10n.text("notif_morning_body_good"))
            case .moderate: parts.append(L10n.text("notif_morning_body_moderate"))
            case .risky: parts.append(L10n.text("notif_morning_body_risky"))
            case .avoid: parts.append(L10n.text("notif_morning_body_avoid"))
            }
        }

        return parts.joined(separator: " ")
    }

    private static func actionTip(for risk: WeatherRisk) -> String {
        switch risk.type {
        case .heat: return L10n.text("notif_tip_heat")
        case .uv: return L10n.text("notif_tip_uv")
        case .rain: return L10n.text("notif_tip_rain")
        case .wind, .storm: return L10n.text("notif_tip_wind")
        case .cold: return L10n.text("notif_tip_cold")
        case .humidity, .poorComfort: return L10n.text("notif_tip_comfort")
        case .airQuality: return L10n.text("notif_tip_air_quality")
        }
    }
}
