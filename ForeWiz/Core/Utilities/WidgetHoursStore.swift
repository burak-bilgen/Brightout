import Foundation
import WidgetKit

/// The same hourly scores the Today ribbon draws, handed to the widget so it can say
/// "go now / wait / skip" for whatever hour it happens to be rendering.
/// Encrypted like the rest of the widget cache. The widget target decodes an identical shape.
enum WidgetHoursStore {
    static let key = "com.forewiz.widget.hours.v1"

    struct Snapshot: Codable {
        let locationName: String
        let hours: [Hour]
        let writtenAt: Date
    }

    struct Hour: Codable {
        let date: Date
        let score: Int
        let temperatureCelsius: Double
        let symbolName: String
        let precipitationChance: Double
    }

    static func write(_ items: [HourlyScoreItem], locationName: String) {
        guard !items.isEmpty, let defaults = UserDefaults(suiteName: AppKeys.appGroupSuiteName) else { return }
        let snapshot = Snapshot(
            locationName: locationName,
            hours: items.map {
                Hour(
                    date: $0.date,
                    score: $0.score,
                    temperatureCelsius: $0.temperatureCelsius,
                    symbolName: $0.symbolName,
                    precipitationChance: $0.precipitationChance
                )
            },
            writtenAt: .now
        )
        guard let data = try? JSONEncoder().encode(snapshot),
              let sealed = try? WidgetDataCrypto.encrypt(data, key: WidgetKeyManager.loadOrCreateKey()) else { return }
        defaults.set(sealed, forKey: key)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
