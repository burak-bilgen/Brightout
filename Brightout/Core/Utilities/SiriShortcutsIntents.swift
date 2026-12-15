import AppIntents
import Foundation
import OSLog
import SwiftUI
import WidgetKit

/// Siri's words, kept apart from the intents so they can be tested.
enum SiriText {
    /// Rounded, in the user's units, with the unit. It used to cut 7.9°C down to "7" and say no unit.
    static func temperature(
        current: CurrentWeatherPoint,
        unitSystem: UnitSystem,
        mapper: WeatherPresentationMapper = WeatherPresentationMapper()
    ) -> String {
        L10n.formatted(
            "siri_response_temp_template",
            mapper.temperatureText(current.temperatureCelsius, unitSystem: unitSystem),
            mapper.temperatureText(current.apparentTemperatureCelsius, unitSystem: unitSystem)
        )
    }

    /// Out of 100, as the words say ("Score 85 out of 100"; it used to read "8.5 out of 100"),
    /// and passed as text: the template's %@ crashed when it was given a Double.
    static func score(_ score: WeatherScore) -> String {
        String(score.rawValue)
    }

    /// Clock times where the forecast is for.
    static func timeFormatter(timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.timeZone = timeZone
        formatter.timeStyle = .short
        return formatter
    }
}

@available(iOS 16.0, *)
struct GetWeatherRecommendationIntent: AppIntent {
    static var title: LocalizedStringResource { "Get Weather Recommendation" }
    static var description = IntentDescription("Get personalized weather recommendation for your current location")

    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        AppLogger.shortcuts.info("GetWeatherRecommendationIntent executed")

        let container = try await ContainerProvider.shared.container

        do {
            let result = try await SelectedPlaceForecast.load(container: container, forceRefresh: false).result
            let recommendation = result.recommendation

            let decisionText: String
            switch recommendation.outdoorDecision {
            case .good:
                decisionText = L10n.text("siri_response_great_weather")
            case .moderate:
                decisionText = L10n.text("siri_response_okay_weather")
            case .risky:
                decisionText = L10n.text("siri_response_stay_inside_consider")
            case .avoid:
                decisionText = L10n.text("siri_response_stay_indoors")
            }

            let outfitItems = recommendation.outfit.items.joined(separator: ", ")
            let accessories = recommendation.outfit.accessories.isEmpty ? "" : "\(L10n.text("siri_response_outfit_accessories_prefix")) \(recommendation.outfit.accessories.joined(separator: ", "))"

            let scoreText = L10n.formatted("siri_response_score_template", SiriText.score(recommendation.outdoorScore))
            let response = "\(decisionText) \(scoreText). " +
                          "\(L10n.text("siri_response_outfit_prefix")) \(outfitItems). \(accessories)"

            return .result(value: response, dialog: IntentDialog(stringLiteral: response))
        } catch {
            AppLogger.shortcuts.error("Failed to get recommendation: \(error.localizedDescription)")
            throw error
        }
    }
}

@available(iOS 16.0, *)
struct GetCurrentTemperatureIntent: AppIntent {
    static var title: LocalizedStringResource { "Get Current Temperature" }
    static var description = IntentDescription("Get the current temperature for your location")

    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        AppLogger.shortcuts.info("GetCurrentTemperatureIntent executed")

        let container = try await ContainerProvider.shared.container

        do {
            let result = try await SelectedPlaceForecast.load(container: container, forceRefresh: false).result
            let current = result.currentWeather

            let response = SiriText.temperature(current: current, unitSystem: .current)

            return .result(value: response, dialog: IntentDialog(stringLiteral: response))
        } catch {
            AppLogger.shortcuts.error("Failed to get temperature: \(error.localizedDescription)")
            throw error
        }
    }
}

@available(iOS 16.0, *)
struct GetOutfitRecommendationIntent: AppIntent {
    static var title: LocalizedStringResource { "Get Outfit Recommendation" }
    static var description = IntentDescription("Get clothing recommendations based on current weather")

    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        AppLogger.shortcuts.info("GetOutfitRecommendationIntent executed")

        let container = try await ContainerProvider.shared.container

        do {
            let result = try await SelectedPlaceForecast.load(container: container, forceRefresh: false).result
            let outfit = result.recommendation.outfit

            let items = outfit.items.joined(separator: ", ")
            let accessories = outfit.accessories.isEmpty ? "" : " \(L10n.text("siri_response_accessories_label")) \(outfit.accessories.joined(separator: ", "))."
            let warning = outfit.warning.map { " \(L10n.text("siri_response_note_label")) \($0)" } ?? ""

            let response = "\(L10n.text("siri_response_outfit_today_prefix")) \(items).\(accessories)\(warning)"

            return .result(value: response, dialog: IntentDialog(stringLiteral: response))
        } catch {
            AppLogger.shortcuts.error("Failed to get outfit: \(error.localizedDescription)")
            throw error
        }
    }
}

@available(iOS 16.0, *)
struct GetBestActivityWindowIntent: AppIntent {
    static var title: LocalizedStringResource { "Get Best Activity Window" }
    static var description = IntentDescription("Find the best time window for outdoor activities today")

    static var openAppWhenRun: Bool = false

    @Parameter(title: "Activity", description: "Type of activity you're planning")
    var activity: String?

    @MainActor
    func perform() async throws -> some IntentResult {
        AppLogger.shortcuts.info("GetBestActivityWindowIntent executed for activity: \(activity ?? "any")")

        let container = try await ContainerProvider.shared.container

        do {
            let result = try await SelectedPlaceForecast.load(container: container, forceRefresh: false).result
            let windows = result.recommendation.bestActivityWindows

            guard !windows.isEmpty else {
                return .result(value: L10n.text("siri_response_no_windows"),
                              dialog: IntentDialog(stringLiteral: L10n.text("siri_response_no_windows")))
            }

            let targetActivity: ActivityType = .goingOutside

            if let window = windows.first(where: { $0.activityType == targetActivity }) {
                let formatter = SiriText.timeFormatter(timeZone: result.timeZone)

                let startTime = formatter.string(from: window.bestWindow.start)
                let endTime = formatter.string(from: window.bestWindow.end)

                let response = L10n.formatted(
                    "siri_best_time_for_activity",
                    targetActivity.localizedTitle,
                    startTime,
                    endTime,
                    SiriText.score(window.score)
                )

                return .result(value: response, dialog: IntentDialog(stringLiteral: response))
            } else {
                let firstWindow = windows[0]
                let formatter = SiriText.timeFormatter(timeZone: result.timeZone)

                let startTime = formatter.string(from: firstWindow.bestWindow.start)
                let endTime = formatter.string(from: firstWindow.bestWindow.end)

                let response = L10n.formatted(
                    "siri_best_time_for_activity",
                    firstWindow.activityType.localizedTitle,
                    startTime,
                    endTime,
                    SiriText.score(firstWindow.score)
                )

                return .result(value: response, dialog: IntentDialog(stringLiteral: response))
            }
        } catch {
            AppLogger.shortcuts.error("Failed to get activity window: \(error.localizedDescription)")
            throw error
        }
    }
}

@available(iOS 16.0, *)
struct CheckWeatherRisksIntent: AppIntent {
    static var title: LocalizedStringResource { "Check Weather Risks" }
    static var description = IntentDescription("Check for any weather warnings or risks for today")

    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        AppLogger.shortcuts.info("CheckWeatherRisksIntent executed")

        let container = try await ContainerProvider.shared.container

        do {
            let result = try await SelectedPlaceForecast.load(container: container, forceRefresh: false).result
            let risks = result.recommendation.risks

            if risks.isEmpty {
                let response = L10n.text("siri_response_no_risks")
                return .result(value: response, dialog: IntentDialog(stringLiteral: response))
            }

            let riskDescriptions = risks.map { "\($0.severity.description) \($0.type.description)" }
            let joinedRisks = riskDescriptions.joined(separator: ", ")

            let response = L10n.formatted("siri_response_risks_template", joinedRisks)

            return .result(value: response, dialog: IntentDialog(stringLiteral: response))
        } catch {
            AppLogger.shortcuts.error("Failed to check risks: \(error.localizedDescription)")
            throw error
        }
    }
}

@available(iOS 16.0, *)
struct RefreshWeatherDataIntent: AppIntent {
    static var title: LocalizedStringResource { "Refresh Weather Data" }
    static var description = IntentDescription("Fetch the latest weather data for your location")

    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppLogger.shortcuts.info("RefreshWeatherDataIntent executed")

        let container = try await ContainerProvider.shared.container

        do {
            _ = try await SelectedPlaceForecast.load(container: container, forceRefresh: true)

            let response = L10n.text("siri_response_refreshed")
            return .result(value: response, dialog: IntentDialog(stringLiteral: response))
        } catch {
            AppLogger.shortcuts.error("Failed to refresh weather: \(error.localizedDescription)")
            throw error
        }
    }
}

@available(iOS 16.0, *)
struct BrightoutShortcuts {
    static var shortcuts: [AppShortcut] {
        [
            AppShortcut(
                intent: GetWeatherRecommendationIntent(),
                phrases: [
                    "\(.applicationName) weather recommendation",
                    "What's the weather like in \(.applicationName)",
                    "Should I go outside according to \(.applicationName)",
                    "\(.applicationName) outdoor advice"
                ],
                shortTitle: "Weather Recommendation",
                systemImageName: "cloud.sun.fill"
            ),
            AppShortcut(
                intent: GetCurrentTemperatureIntent(),
                phrases: [
                    "What's the temperature in \(.applicationName)",
                    "\(.applicationName) current temperature",
                    "How hot is it according to \(.applicationName)"
                ],
                shortTitle: "Current Temperature",
                systemImageName: "thermometer"
            ),
            AppShortcut(
                intent: GetOutfitRecommendationIntent(),
                phrases: [
                    "What should I wear according to \(.applicationName)",
                    "\(.applicationName) outfit recommendation",
                    "Clothing advice from \(.applicationName)"
                ],
                shortTitle: "Outfit Recommendation",
                systemImageName: "tshirt.fill"
            ),
            AppShortcut(
                intent: GetBestActivityWindowIntent(),
                phrases: [
                    "When should I exercise in \(.applicationName)",
                    "\(.applicationName) best time to run",
                    "When to go outside in \(.applicationName)"
                ],
                shortTitle: "Best Exercise Time",
                systemImageName: "figure.run"
            ),
            AppShortcut(
                intent: CheckWeatherRisksIntent(),
                phrases: [
                    "Are there weather warnings in \(.applicationName)",
                    "\(.applicationName) weather alerts",
                    "Any weather risks in \(.applicationName)"
                ],
                shortTitle: "Check Weather Risks",
                systemImageName: "exclamationmark.triangle.fill"
            ),
            AppShortcut(
                intent: RefreshWeatherDataIntent(),
                phrases: [
                    "Refresh \(.applicationName) data",
                    "Update weather in \(.applicationName)",
                    "Get latest weather from \(.applicationName)"
                ],
                shortTitle: "Refresh Weather",
                systemImageName: "arrow.clockwise"
            )
        ]
    }
}

extension RiskLevel {
    var description: String {
        switch self {
        case .low: return L10n.text("risk_level_low")
        case .medium: return L10n.text("risk_level_medium")
        case .high: return L10n.text("risk_level_high")
        case .extreme: return L10n.text("risk_level_extreme")
        }
    }
}

extension WeatherRiskType {
    var description: String {
        switch self {
        case .heat: return L10n.text("risk_type_heat")
        case .cold: return L10n.text("risk_type_cold")
        case .rain: return L10n.text("risk_type_rain")
        case .storm: return L10n.text("risk_type_storm")
        case .uv: return L10n.text("risk_type_uv")
        case .wind: return L10n.text("risk_type_wind")
        case .humidity: return L10n.text("risk_type_humidity")
        case .poorComfort: return L10n.text("risk_type_poor_comfort")
        case .airQuality: return L10n.text("risk_type_air_quality")
        }
    }
}
