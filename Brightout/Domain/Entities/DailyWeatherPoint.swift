import Foundation

struct DailyWeatherPoint: Codable, Equatable, Identifiable, Sendable {
    var id: Date { date }

    let date: Date
    let highTemperatureCelsius: Double
    let lowTemperatureCelsius: Double
    let precipitationChance: Double?
    let uvIndex: Int?
    let conditionCode: String?
    let symbolName: String?
    let sunrise: Date?
    let sunset: Date?
    let moonPhase: MoonPhaseKind?
    let precipitationAmountMm: Double?
    let maxWindGustKph: Double?

    init(
        date: Date,
        highTemperatureCelsius: Double,
        lowTemperatureCelsius: Double,
        precipitationChance: Double?,
        uvIndex: Int?,
        conditionCode: String?,
        symbolName: String? = nil,
        sunrise: Date? = nil,
        sunset: Date? = nil,
        moonPhase: MoonPhaseKind? = nil,
        precipitationAmountMm: Double? = nil,
        maxWindGustKph: Double? = nil
    ) {
        self.date = date
        self.highTemperatureCelsius = highTemperatureCelsius
        self.lowTemperatureCelsius = lowTemperatureCelsius
        self.precipitationChance = precipitationChance
        self.uvIndex = uvIndex
        self.conditionCode = conditionCode
        self.symbolName = symbolName
        self.sunrise = sunrise
        self.sunset = sunset
        self.moonPhase = moonPhase
        self.precipitationAmountMm = precipitationAmountMm
        self.maxWindGustKph = maxWindGustKph
    }
}

enum MoonPhaseKind: String, Codable, Equatable, Sendable, CaseIterable {
    case new
    case waxingCrescent
    case firstQuarter
    case waxingGibbous
    case full
    case waningGibbous
    case lastQuarter
    case waningCrescent

    /// 0 = new, 0.5 = full, back toward 1 = new again. Drives the drawn moon.
    var cycleFraction: Double {
        Double(Self.allCases.firstIndex(of: self) ?? 0) / Double(Self.allCases.count)
    }
}
