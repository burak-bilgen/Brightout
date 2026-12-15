import Foundation
import Testing

/// `WeatherWidgetData.swift` is compiled into this target as well, so the widget's own rule is tested.
struct WidgetStalenessTests {
    private let fetched = Date(timeIntervalSince1970: 1_800_000_000)

    private var data: WeatherWidgetData {
        WeatherWidgetData(
            locationName: "Yakutsk",
            currentTemperature: -26,
            currentConditionSymbol: "snow",
            currentConditionDescription: "",
            outdoorScore: 20,
            dailyForecasts: [],
            lastUpdated: fetched,
            attributionName: "Weather",
            languageCode: "tr"
        )
    }

    @Test("Each timeline entry judges staleness at its own time, not when the timeline was built")
    func staleIsPerEntry() {
        // A timeline built an hour after the fetch reaches four hours ahead.
        let entries = (1...4).map { fetched.addingTimeInterval(Double($0) * 3600) }
        #expect(entries.map(data.isStale(at:)) == [false, false, true, true])
    }

    @Test("Up to the threshold the data still counts as fresh")
    func threshold() {
        #expect(!data.isStale(at: fetched.addingTimeInterval(WeatherWidgetData.staleThreshold)))
        #expect(data.isStale(at: fetched.addingTimeInterval(WeatherWidgetData.staleThreshold + 1)))
    }
}
