import Foundation
import OSLog
import WidgetKit

/// Writes the forecast the widget shows. The widget's current weather and its hourly verdict are always
/// written together, from the same result and under the same place name, so a widget can never show one
/// city's temperature next to another city's hours.
@MainActor
enum WidgetWeatherStore {
    static let key = "com.forewiz.widget.weatherData"

    static func write(
        result: HomeRecommendationResult,
        hourlyScores: [HourlyScoreItem],
        locationName: String,
        mapper: WeatherPresentationMapper = WeatherPresentationMapper()
    ) {
        guard let defaults = UserDefaults(suiteName: AppKeys.appGroupSuiteName) else { return }
        let calendar = result.calendar
        let dayFormatter = DateFormatter()
        dayFormatter.locale = L10n.locale
        dayFormatter.timeZone = result.timeZone
        dayFormatter.dateFormat = "EEE"
        let now = Date()

        let data = Payload(
            locationName: locationName,
            currentTemperature: result.currentWeather.temperatureCelsius,
            currentConditionSymbol: result.currentWeather.symbolName ?? "cloud.sun.fill",
            currentConditionDescription: mapper.conditionText(for: result.currentWeather.conditionCode),
            outdoorScore: result.recommendation.outdoorScore.rawValue,
            dailyForecasts: result.dailyPoints.map { day in
                DailyPayload(
                    date: day.date,
                    dayName: dayFormatter.string(from: day.date),
                    highTemp: day.highTemperatureCelsius,
                    lowTemp: day.lowTemperatureCelsius,
                    conditionSymbol: day.symbolName ?? "cloud.sun.fill",
                    outdoorScore: mapper.dailyScore(
                        highCelsius: day.highTemperatureCelsius,
                        lowCelsius: day.lowTemperatureCelsius,
                        precipitationChance: day.precipitationChance
                    ),
                    isToday: calendar.isDate(day.date, inSameDayAs: now),
                    precipitationChance: day.precipitationChance ?? 0
                )
            },
            lastUpdated: result.weatherFetchedAt,
            attributionName: result.attribution?.serviceName ?? "Weather",
            languageCode: L10n.currentLanguageCode
        )

        guard let encoded = try? JSONEncoder().encode(data) else { return }
        do {
            let sealed = try WidgetDataCrypto.encrypt(encoded, key: WidgetKeyManager.loadOrCreateKey())
            defaults.set(sealed, forKey: key)
        } catch {
            AppLogger.app.error("Failed to encrypt widget data: \(error.localizedDescription, privacy: .public)")
            return
        }
        WidgetHoursStore.write(hourlyScores, locationName: locationName)
    }

    /// The place name the widget shows now, for a background refresh of the current location,
    /// which has no geocoder answer to hand.
    static func lastLocationName() -> String? {
        guard let defaults = UserDefaults(suiteName: AppKeys.appGroupSuiteName),
              let sealed = defaults.data(forKey: key),
              let data = try? WidgetDataCrypto.decrypt(sealed, key: WidgetKeyManager.loadOrCreateKey()),
              let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        return payload.locationName
    }

    private struct Payload: Codable {
        let locationName: String
        let currentTemperature: Double
        let currentConditionSymbol: String
        let currentConditionDescription: String
        let outdoorScore: Int
        let dailyForecasts: [DailyPayload]
        let lastUpdated: Date
        let attributionName: String
        let languageCode: String
    }

    private struct DailyPayload: Codable {
        let date: Date
        let dayName: String
        let highTemp: Double
        let lowTemp: Double
        let conditionSymbol: String
        let outdoorScore: Int
        let isToday: Bool
        let precipitationChance: Double
    }
}
