import Foundation
import SwiftData

/// One cached forecast per place, so switching cities never shows the previous city's weather.
@MainActor
final class SwiftDataWeatherCacheRepository: WeatherCacheRepository {
    private let modelContext: ModelContext
    private let cachePolicy: WeatherCachePolicy
    /// Places kept at once. Older places are dropped first.
    private let maximumPlaces: Int
    private let now: () -> Date

    init(
        modelContext: ModelContext,
        cachePolicy: WeatherCachePolicy = .init(),
        maximumPlaces: Int = 8,
        now: @escaping () -> Date = Date.init
    ) {
        self.modelContext = modelContext
        self.cachePolicy = cachePolicy
        self.maximumPlaces = maximumPlaces
        self.now = now
    }

    func loadLatest() async throws -> WeatherSnapshot? {
        try usableSnapshots().first
    }

    func load(for location: LocationCoordinate) async throws -> WeatherSnapshot? {
        try usableSnapshots().first { $0.location.isNear(location) }
    }

    func save(_ snapshot: WeatherSnapshot) async throws {
        let existing = try modelContext.fetch(FetchDescriptor<WeatherSnapshotModel>(
            sortBy: [SortDescriptor(\.fetchedAt, order: .reverse)]
        ))

        var kept = 0
        for model in existing {
            let place = LocationCoordinate(latitude: model.locationLatitude, longitude: model.locationLongitude)
            if place.isNear(snapshot.location) {
                modelContext.delete(model)
            } else {
                kept += 1
                if kept >= maximumPlaces { modelContext.delete(model) }
            }
        }

        modelContext.insert(try WeatherSnapshotModel(snapshot: snapshot))
        try modelContext.save()
    }

    func deleteAll() async throws {
        let models = try modelContext.fetch(FetchDescriptor<WeatherSnapshotModel>())
        models.forEach { modelContext.delete($0) }
        try modelContext.save()
    }

    /// Newest first. Expired entries and entries that no longer decode are removed on the way.
    private func usableSnapshots() throws -> [WeatherSnapshot] {
        let models = try modelContext.fetch(FetchDescriptor<WeatherSnapshotModel>(
            sortBy: [SortDescriptor(\.fetchedAt, order: .reverse)]
        ))
        var result: [WeatherSnapshot] = []
        var removed = false
        for model in models {
            guard let snapshot = try? model.toSnapshot(),
                  cachePolicy.isRetainable(fetchedAt: snapshot.fetchedAt, now: now())
            else {
                modelContext.delete(model)
                removed = true
                continue
            }
            result.append(snapshot)
        }
        if removed { try modelContext.save() }
        return result
    }
}
