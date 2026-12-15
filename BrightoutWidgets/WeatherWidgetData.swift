import Foundation
import CryptoKit

struct WeatherWidgetData: Codable, Equatable, Sendable {
    let locationName: String
    let currentTemperature: Double
    let currentConditionSymbol: String
    let currentConditionDescription: String
    let outdoorScore: Int
    let dailyForecasts: [WidgetDailyForecast]
    let lastUpdated: Date
    let attributionName: String
    let languageCode: String

    static let appGroupSuiteName = "group.forewiz"
    static let userDefaultsKey = "com.forewiz.widget.weatherData"

    enum LoadResult: Equatable, Sendable {

        case success(WeatherWidgetData)

        case noSuite

        case noData

        case corrupted(String)

        case stale(WeatherWidgetData, ageSeconds: TimeInterval)

        var isStale: Bool {
            if case .stale = self { return true }
            return false
        }

        var data: WeatherWidgetData? {
            switch self {
            case .success(let d), .stale(let d, _):
                return d
            case .noSuite, .noData, .corrupted:
                return nil
            }
        }
    }

    static let staleThreshold: TimeInterval = 3600 * 2

    /// Whether this forecast is too old to show as current at `date`.
    func isStale(at date: Date) -> Bool {
        date.timeIntervalSince(lastUpdated) > Self.staleThreshold
    }

    static func loadDetailed(at now: Date = Date()) -> LoadResult {
        guard let defaults = UserDefaults(suiteName: Self.appGroupSuiteName) else {
            return .noSuite
        }

        guard let encrypted = defaults.data(forKey: Self.userDefaultsKey) else {
            return .noData
        }

        let decrypted: Data
        do {
            decrypted = try Self.decryptWidgetData(encrypted)
        } catch {
            return .corrupted("Decryption failed: \(error.localizedDescription)")
        }

        do {
            let decoded = try JSONDecoder().decode(Self.self, from: decrypted)
            let age = now.timeIntervalSince(decoded.lastUpdated)
            if age > staleThreshold {
                return .stale(decoded, ageSeconds: age)
            }
            return .success(decoded)
        } catch {
            return .corrupted(error.localizedDescription)
        }
    }

    static func load() -> WeatherWidgetData? {
        loadDetailed().data
    }

    static func decryptWidgetData(_ data: Data) throws -> Data {
        let key = loadEncryptionKey() ?? deterministicKey()
        let sealedBox = try AES.GCM.SealedBox(combined: data)
        return try AES.GCM.open(sealedBox, using: key)
    }

    private static func loadEncryptionKey() -> SymmetricKey? {
        guard let url = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupSuiteName)?
            .appendingPathComponent(".widget-encryption-key-v1"),
              let keyData = try? Data(contentsOf: url),
              keyData.count == 32 else { return nil }
        return SymmetricKey(data: keyData)
    }

    private static func deterministicKey() -> SymmetricKey {
        let material = "com.forewiz.widget.encryption.v1.\(appGroupSuiteName)"
        return SymmetricKey(data: SHA256.hash(data: Data(material.utf8)))
    }
}

struct WidgetDailyForecast: Codable, Equatable, Sendable, Identifiable {
    var id: String { "\(date.timeIntervalSince1970)" }

    let date: Date
    let dayName: String
    let highTemp: Double
    let lowTemp: Double
    let conditionSymbol: String
    let outdoorScore: Int
    let isToday: Bool
    let precipitationChance: Double
}

/// Hourly scores written by the app (see WidgetHoursStore in the app target).
struct WidgetHours: Codable, Equatable, Sendable {
    let locationName: String
    let hours: [Hour]
    let writtenAt: Date

    struct Hour: Codable, Equatable, Sendable {
        let date: Date
        let score: Int
        let temperatureCelsius: Double
        let symbolName: String
        let precipitationChance: Double
    }

    static let key = "com.forewiz.widget.hours.v1"

    static func load() -> WidgetHours? {
        guard let defaults = UserDefaults(suiteName: WeatherWidgetData.appGroupSuiteName),
              let sealed = defaults.data(forKey: key),
              let data = try? WeatherWidgetData.decryptWidgetData(sealed) else { return nil }
        return try? JSONDecoder().decode(WidgetHours.self, from: data)
    }

    /// Hours from the one containing `date` onward.
    func upcoming(from date: Date) -> [Hour] {
        hours.filter { $0.date.addingTimeInterval(3600) > date }
    }
}

/// Same rule as the app's DayVerdict: 65+ is a good hour; a window counts if it opens within 16 hours.
struct WidgetVerdict: Equatable {
    enum Kind: Equatable {
        case go(until: Date)
        case wait(from: Date)
        case skip
    }

    let kind: Kind
    let score: Int

    static let goodThreshold = 65

    static func make(hours: [WidgetHours.Hour], at now: Date) -> WidgetVerdict? {
        guard let first = hours.first else { return nil }
        if first.score >= goodThreshold {
            var end = first.date.addingTimeInterval(3600)
            for hour in hours.dropFirst() {
                guard hour.score >= goodThreshold else { break }
                end = hour.date.addingTimeInterval(3600)
            }
            return WidgetVerdict(kind: .go(until: end), score: first.score)
        }
        if let next = hours.first(where: { $0.score >= goodThreshold && $0.date.timeIntervalSince(now) <= 16 * 3600 }) {
            return WidgetVerdict(kind: .wait(from: next.date), score: first.score)
        }
        return WidgetVerdict(kind: .skip, score: first.score)
    }

    var signal: String {
        switch kind {
        case .go: "go"
        case .wait: "wait"
        case .skip: "skip"
        }
    }
}
