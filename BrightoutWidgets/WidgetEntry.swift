import Foundation
import WidgetKit

enum WidgetEmptyState: Equatable, Sendable {

    case awaitingFirstData

    case configurationError

    case corruptedData(String)

    case staleData
}

struct BrightoutWidgetEntry: TimelineEntry {
    let date: Date
    let widgetData: WeatherWidgetData?
    let emptyState: WidgetEmptyState?
    var hours: [WidgetHours.Hour] = []
    var hoursLocation: String?

    var verdict: WidgetVerdict? { WidgetVerdict.make(hours: hours, at: date) }

    var hasData: Bool { widgetData != nil }

    static let awaitingFirstData = BrightoutWidgetEntry(
        date: Date(),
        widgetData: nil,
        emptyState: .awaitingFirstData
    )

    static let configurationError = BrightoutWidgetEntry(
        date: Date(),
        widgetData: nil,
        emptyState: .configurationError
    )

    static func with(data: WeatherWidgetData, at date: Date = Date(), isStale: Bool = false, hours: WidgetHours? = nil) -> BrightoutWidgetEntry {
        BrightoutWidgetEntry(
            date: date,
            widgetData: data,
            emptyState: isStale ? .staleData : nil,
            hours: hours?.upcoming(from: date) ?? [],
            hoursLocation: hours?.locationName
        )
    }

    /// What the widget gallery shows before the app has ever run: a believable afternoon.
    static var sample: BrightoutWidgetEntry {
        let now = Date()
        let start = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
        let scores = [48, 55, 63, 72, 81, 86, 84, 78, 66, 52, 40, 35]
        let hours = scores.enumerated().map { index, score in
            WidgetHours.Hour(
                date: start.addingTimeInterval(Double(index) * 3600),
                score: score,
                temperatureCelsius: 17 + Double(min(index, 5)),
                symbolName: index < 3 ? "cloud.sun.fill" : "sun.max.fill",
                precipitationChance: 0.1
            )
        }
        let data = WeatherWidgetData(
            locationName: "Lisboa",
            currentTemperature: 17,
            currentConditionSymbol: "cloud.sun.fill",
            currentConditionDescription: "",
            outdoorScore: 72,
            dailyForecasts: [],
            lastUpdated: now,
            attributionName: "Weather",
            languageCode: "en"
        )
        return BrightoutWidgetEntry(date: now, widgetData: data, emptyState: nil, hours: hours, hoursLocation: "Lisboa")
    }
}
