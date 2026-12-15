import Foundation

struct HomeViewState: Equatable {
    let recommendation: DailyRecommendation
    let assistant: HomeAssistantViewState
    let currentWeather: HomeCurrentWeatherViewState
    let dailyForecasts: [DailyForecastItem]
    let hourlyScores: [HourlyScoreItem]
    let lastUpdatedText: String
    let isUsingCachedWeather: Bool
    let warningMessage: String?
    let attribution: WeatherAttributionInfo?
    var atmosphere: AtmosphereViewState? = nil
    var nowcast: Nowcast? = nil
    var yesterdayText: String? = nil
    /// The place this forecast is for.
    var location: LocationCoordinate? = nil
    /// The place's time zone: every clock time on the page is shown in it.
    var timeZone: TimeZone = .current
}

struct HomeAssistantViewState: Equatable {
    let headline: String
    let summary: String
    let primaryActionTitle: String
    let primaryActionDetail: String
    let symbolName: String
    let tone: HomeAssistantTone
    let criticalAlert: HomeAssistantSignal?
}

struct HomeAssistantSignal: Equatable, Identifiable {
    let id: String
    let icon: String
    let title: String
    let subtitle: String
    let hint: String
    let tone: HomeAssistantTone
}

enum HomeAssistantTone: String, Equatable {
    case good
    case caution
    case danger
    case info
}

struct HourlyScoreItem: Equatable, Identifiable {
    var id: Date { date }

    let date: Date
    let hour: Int
    let score: Int
    let symbolName: String
    let temperatureText: String
    let precipitationChance: Double
    var temperatureCelsius: Double = 0
    var feelsLikeText: String = "–"
    var windText: String = "–"
    var uvIndex: Int?
    var isDaylight: Bool = true
}

struct HomeCurrentWeatherViewState: Equatable {
    let temperatureText: String
    let feelsLikeText: String
    let conditionText: String
    let symbolName: String
    let humidityText: String
    let windText: String
    let uvIndexText: String
    let highTempText: String
    let lowTempText: String
    let sunriseText: String?
    let sunsetText: String?
}

/// The quieter numbers WeatherKit gives us: what the air is doing beyond temperature and rain.
struct AtmosphereViewState: Equatable {
    /// 0 dry, 1 comfortable, 2 a bit sticky, 3 muggy, 4 oppressive.
    enum DewLevel: Int, CaseIterable, Equatable {
        case dry, comfortable, sticky, muggy, oppressive

        init(dewPointCelsius: Double) {
            switch dewPointCelsius {
            case ..<10: self = .dry
            case ..<16: self = .comfortable
            case ..<18: self = .sticky
            case ..<21: self = .muggy
            default: self = .oppressive
            }
        }

        var titleKey: String {
            switch self {
            case .dry: "dew_dry"
            case .comfortable: "dew_comfortable"
            case .sticky: "dew_sticky"
            case .muggy: "dew_muggy"
            case .oppressive: "dew_oppressive"
            }
        }
    }

    var dewPointText: String?
    var dewLevel: DewLevel?
    var pressureText: String?
    var pressureTrend: PressureTrendKind?
    var gustText: String?
    var windDirectionDegrees: Double?
    var windFromText: String?
    var visibilityText: String?
    var cloudCover: Double?
    var sunrise: Date?
    var sunset: Date?
    var daylightText: String?
    var moonPhase: MoonPhaseKind?

    var hasContent: Bool {
        dewPointText != nil || pressureText != nil || visibilityText != nil || cloudCover != nil || sunrise != nil || moonPhase != nil
    }
}
