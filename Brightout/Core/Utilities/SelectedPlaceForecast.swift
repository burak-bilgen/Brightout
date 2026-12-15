import Foundation

/// The forecast for the place the user has selected on the home screen.
///
/// Siri and the background refresh used to load "wherever the phone is", so with Yakutsk selected
/// they answered for Istanbul, and the background refresh then overwrote the widget with it.
@MainActor
enum SelectedPlaceForecast {
    struct Loaded {
        let result: HomeRecommendationResult
        let profile: UserComfortProfile
        /// The saved place's name; nil for the current location, whose name comes from geocoding.
        let placeName: String?
    }

    static func load(container: DependencyContainer, forceRefresh: Bool) async throws -> Loaded {
        let profile = try await container.preferencesRepository.loadProfile()
        let place = selectedPlace(in: profile)
        let target = place.map { LocationCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
        let result = try await container.loadHomeRecommendationUseCase.execute(
            forceRefresh: forceRefresh,
            targetLocation: target
        )
        return Loaded(result: result, profile: profile, placeName: place?.name)
    }

    nonisolated static func selectedPlace(in profile: UserComfortProfile) -> SavedLocation? {
        guard profile.selectedLocationID != SavedLocation.currentLocation.id else { return nil }
        return profile.savedLocations.first { $0.id == profile.selectedLocationID }
    }
}
