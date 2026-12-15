import Foundation
import WidgetKit

struct BrightoutWidgetProvider: TimelineProvider {
    typealias Entry = BrightoutWidgetEntry

    func placeholder(in context: Context) -> Entry {
        .sample
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let entry = entryFromCache(at: Date())
        completion(context.isPreview && !entry.hasData ? .sample : entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date()
        let entry = entryFromCache(at: now)

        // One entry per hour boundary: the verdict moves with the clock even when the app hasn't run.
        var entries: [BrightoutWidgetEntry] = [entry]
        let calendar = Calendar.current
        if let nextHour = calendar.nextDate(after: now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) {
            for i in 0..<6 {
                if let date = calendar.date(byAdding: .hour, value: i, to: nextHour) {
                    entries.append(entryFromCache(at: date))
                }
            }
        }

        let lastEntryDate = entries.last?.date ?? now.addingTimeInterval(3600)
        let timeline = Timeline(entries: entries, policy: .after(lastEntryDate))
        completion(timeline)
    }

    private func entryFromCache(at date: Date = Date()) -> BrightoutWidgetEntry {
        // Staleness is judged at each entry's own time: an entry for 4 hours from now, made from a
        // forecast fetched an hour ago, is stale when it shows, even though the forecast is fresh now.
        let result = WeatherWidgetData.loadDetailed(at: date)
        let hours = WidgetHours.load()

        switch result {
        case .success(let data), .stale(let data, _):
            return .with(data: data, at: date, isStale: data.isStale(at: date), hours: hours)

        case .noSuite:
            return .configurationError

        case .noData:
            return .awaitingFirstData

        case .corrupted(let errorDescription):
            return BrightoutWidgetEntry(
                date: date,
                widgetData: nil,
                emptyState: .corruptedData(errorDescription)
            )
        }
    }
}
