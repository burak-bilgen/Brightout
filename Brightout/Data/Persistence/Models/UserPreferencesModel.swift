import Foundation
import OSLog
import SwiftData

@Model
final class UserPreferencesModel {
    @Attribute(.unique) var id: UUID
    var quietHoursStartHour: Int
    var quietHoursStartMinute: Int
    var quietHoursEndHour: Int
    var quietHoursEndMinute: Int
    var quietHoursEnabled: Bool
    var onboardingCompleted: Bool
    var preferredLanguageRaw: String?
    var preferredAppearanceRaw: String?
    var preferredUnitSystemRaw: String?
    var workoutHour: Int?
    var workoutMinute: Int?
    var notificationPreferencesData: Data?
    var maximumDailyNotifications: Int = 2
    var accentPaletteRaw: String?
    var savedLocationsData: Data?
    var selectedLocationID: String = "current-location"
    var weatherParticleIntensity: Double = 0.15
    var homeLocationData: Data?
    var workLocationData: Data?
    var commuteModeRaw: String?
    /// Everything the app has learned from "how did it feel" answers plus the chosen activities.
    /// Stored as one JSON blob so the schema stays stable as the learning model grows.
    var learningData: Data?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        quietHours: TimeWindow? = nil,
        onboardingCompleted: Bool = false,
        preferredLanguage: AppLanguage? = nil,
        preferredAppearance: AppAppearance? = nil
    ) {
        self.id = id

        if let quietHours {
            let calendar = Calendar.current
            self.quietHoursStartHour = calendar.component(.hour, from: quietHours.start)
            self.quietHoursStartMinute = calendar.component(.minute, from: quietHours.start)
            self.quietHoursEndHour = calendar.component(.hour, from: quietHours.end)
            self.quietHoursEndMinute = calendar.component(.minute, from: quietHours.end)
            self.quietHoursEnabled = true
        } else {
            self.quietHoursStartHour = 22
            self.quietHoursStartMinute = 0
            self.quietHoursEndHour = 8
            self.quietHoursEndMinute = 0
            self.quietHoursEnabled = false
        }

        self.onboardingCompleted = onboardingCompleted
        self.preferredLanguageRaw = preferredLanguage?.rawValue
        self.preferredAppearanceRaw = preferredAppearance?.rawValue
        self.accentPaletteRaw = AppAccentPalette.sky.rawValue
        self.selectedLocationID = SavedLocation.currentLocation.id
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    func toProfile() -> UserComfortProfile {
        let defaultProfile = UserComfortProfile.default
        let language = preferredLanguageRaw.flatMap(AppLanguage.init(rawValue:)) ?? .english
        let appearance = preferredAppearanceRaw.flatMap(AppAppearance.init(rawValue:)) ?? .system
        let accentPalette = accentPaletteRaw.flatMap(AppAccentPalette.init(rawValue:)) ?? .sky
        let notifications = decoded(
            [NotificationPreference].self,
            from: notificationPreferencesData
        ) ?? defaultProfile.notificationPreferences
        let locations = normalizedSavedLocations(
            decoded([SavedLocation].self, from: savedLocationsData) ?? defaultProfile.savedLocations
        )
        let selectedID = locations.contains(where: { $0.id == selectedLocationID })
            ? selectedLocationID
            : SavedLocation.currentLocation.id

        var quietHours: TimeWindow?
        if quietHoursEnabled {
            let calendar = Calendar.current
            let now = Date()
            let start = calendar.date(
                bySettingHour: quietHoursStartHour,
                minute: quietHoursStartMinute,
                second: 0,
                of: now
            ) ?? now
            let end = calendar.date(
                bySettingHour: quietHoursEndHour,
                minute: quietHoursEndMinute,
                second: 0,
                of: now
            ) ?? now
            quietHours = TimeWindow(start: start, end: end, id: "quiet-hours")
        } else {
            quietHours = nil
        }

        let learning = decoded(StoredLearning.self, from: learningData) ?? StoredLearning()

        return UserComfortProfile(
            usualWorkoutTime: dateComponents(hour: workoutHour, minute: workoutMinute),
            quietHours: quietHours,
            notificationPreferences: normalizedNotificationPreferences(notifications),
            maximumDailyNotifications: maximumDailyNotifications,
            appearance: appearance,
            accentPalette: accentPalette,
            language: language,
            savedLocations: locations,
            selectedLocationID: selectedID,
            weatherParticleIntensity: weatherParticleIntensity.clamped(to: 0...1),
            temperatureOffset: learning.temperatureOffset,
            windSensitivityMultiplier: learning.windSensitivityMultiplier,
            uvSensitivityMultiplier: learning.uvSensitivityMultiplier,
            humiditySensitivityMultiplier: learning.humiditySensitivityMultiplier,
            preferredActivityStartHour: learning.preferredActivityStartHour,
            preferredActivityEndHour: learning.preferredActivityEndHour,
            hasRespiratoryCondition: learning.hasRespiratoryCondition,
            hasJointSensitivity: learning.hasJointSensitivity,
            feedbackCounts: learning.feedbackCounts,
            homeLocation: decoded(SavedLocation.self, from: homeLocationData),
            workLocation: decoded(SavedLocation.self, from: workLocationData),
            favoriteActivities: learning.favoriteActivities ?? UserComfortProfile.defaultFavoriteActivities
        )
    }

    func update(from profile: UserComfortProfile) {
        self.workoutHour = profile.usualWorkoutTime?.hour
        self.workoutMinute = profile.usualWorkoutTime?.minute

        if let quietHours = profile.quietHours {
            let calendar = Calendar.current
            self.quietHoursStartHour = calendar.component(.hour, from: quietHours.start)
            self.quietHoursStartMinute = calendar.component(.minute, from: quietHours.start)
            self.quietHoursEndHour = calendar.component(.hour, from: quietHours.end)
            self.quietHoursEndMinute = calendar.component(.minute, from: quietHours.end)
            self.quietHoursEnabled = true
        } else {
            self.quietHoursEnabled = false
        }

        self.preferredLanguageRaw = profile.language.rawValue
        self.preferredAppearanceRaw = profile.appearance.rawValue
        self.notificationPreferencesData = encoded(profile.notificationPreferences)
        self.maximumDailyNotifications = profile.maximumDailyNotifications.clamped(to: 1...3)
        self.accentPaletteRaw = profile.accentPalette.rawValue
        self.savedLocationsData = encoded(normalizedSavedLocations(profile.savedLocations))
        self.selectedLocationID = profile.selectedLocationID
        self.weatherParticleIntensity = profile.weatherParticleIntensity.clamped(to: 0...1)
        self.homeLocationData = encoded(profile.homeLocation)
        self.workLocationData = encoded(profile.workLocation)
        self.learningData = encoded(StoredLearning(profile: profile))
        self.updatedAt = Date()
    }

    private func dateComponents(hour: Int?, minute: Int?) -> DateComponents? {
        guard let hour else { return nil }
        return DateComponents(hour: hour, minute: minute ?? 0)
    }

    private func normalizedNotificationPreferences(
        _ preferences: [NotificationPreference]
    ) -> [NotificationPreference] {
        var byCategory: [NotificationCategory: NotificationPreference] = [:]
        preferences.forEach { byCategory[$0.category] = $0 }
        for category in NotificationCategory.allCases where byCategory[category] == nil {
            byCategory[category] = NotificationPreference(category: category, isEnabled: true, preferredTime: nil)
        }
        return NotificationCategory.allCases.compactMap { byCategory[$0] }
    }

    private func normalizedSavedLocations(_ locations: [SavedLocation]) -> [SavedLocation] {
        var result = locations
        if let index = result.firstIndex(where: { $0.id == SavedLocation.currentLocation.id }) {
            result[index] = SavedLocation.currentLocation
        } else {
            result.insert(.currentLocation, at: 0)
        }
        return result
    }

    private func encoded<T: Encodable>(_ value: T) -> Data? {
        try? JSONEncoder().encode(value)
    }

    private func decoded<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        guard let data, !data.isEmpty else { return nil }
        do {
            // An unset value (no home or work yet) is stored as `null`: nothing to report.
            return try JSONDecoder().decode(T?.self, from: data)
        } catch {
            AppLogger.persistence.error("Failed to decode \(String(describing: type)): \(error.localizedDescription, privacy: .public) — data size: \(data.count) bytes, returning nil")
            return nil
        }
    }
}

/// Persisted shape of the learned comfort profile. Every field has a default so older stores decode.
struct StoredLearning: Codable, Equatable {
    var temperatureOffset: Double = 0
    var windSensitivityMultiplier: Double = 1
    var uvSensitivityMultiplier: Double = 1
    var humiditySensitivityMultiplier: Double = 1
    var preferredActivityStartHour: Int?
    var preferredActivityEndHour: Int?
    var hasRespiratoryCondition: Bool = false
    var hasJointSensitivity: Bool = false
    var feedbackCounts = FeedbackCounts()
    var favoriteActivities: [ActivityType]?

    init() {}

    init(profile: UserComfortProfile) {
        temperatureOffset = profile.temperatureOffset
        windSensitivityMultiplier = profile.windSensitivityMultiplier
        uvSensitivityMultiplier = profile.uvSensitivityMultiplier
        humiditySensitivityMultiplier = profile.humiditySensitivityMultiplier
        preferredActivityStartHour = profile.preferredActivityStartHour
        preferredActivityEndHour = profile.preferredActivityEndHour
        hasRespiratoryCondition = profile.hasRespiratoryCondition
        hasJointSensitivity = profile.hasJointSensitivity
        feedbackCounts = profile.feedbackCounts
        favoriteActivities = profile.favoriteActivities
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        temperatureOffset = try c.decodeIfPresent(Double.self, forKey: .temperatureOffset) ?? 0
        windSensitivityMultiplier = try c.decodeIfPresent(Double.self, forKey: .windSensitivityMultiplier) ?? 1
        uvSensitivityMultiplier = try c.decodeIfPresent(Double.self, forKey: .uvSensitivityMultiplier) ?? 1
        humiditySensitivityMultiplier = try c.decodeIfPresent(Double.self, forKey: .humiditySensitivityMultiplier) ?? 1
        preferredActivityStartHour = try c.decodeIfPresent(Int.self, forKey: .preferredActivityStartHour)
        preferredActivityEndHour = try c.decodeIfPresent(Int.self, forKey: .preferredActivityEndHour)
        hasRespiratoryCondition = try c.decodeIfPresent(Bool.self, forKey: .hasRespiratoryCondition) ?? false
        hasJointSensitivity = try c.decodeIfPresent(Bool.self, forKey: .hasJointSensitivity) ?? false
        feedbackCounts = try c.decodeIfPresent(FeedbackCounts.self, forKey: .feedbackCounts) ?? FeedbackCounts()
        favoriteActivities = try c.decodeIfPresent([ActivityType].self, forKey: .favoriteActivities)
    }
}
