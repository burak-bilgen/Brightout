import SwiftUI

/// Colours for the "Pulse" design language: a near-black canvas, one loud signal colour for the verdict,
/// and an aura of slow-moving gradient light whose hues follow the sky (time of day and conditions).
struct SkyPalette: Equatable {
    enum Phase: String, Equatable {
        case dawn, day, dusk, night
    }

    enum Mood: String, Equatable {
        case clear, cloudy, wet, storm, snow
    }

    let phase: Phase
    let mood: Mood

    /// Canvas.
    let paper: Color
    /// Raised surface (cards).
    let paperDeep: Color
    let ink: Color
    let inkSoft: Color
    let rule: Color
    /// Quiet fill for chips and unlit dots.
    let leaf: Color

    let go: Color
    let wait: Color
    let skip: Color
    /// Brand accent: the dot in the wordmark, section indices, the "now" marker.
    let sun: Color
    /// Rain accent.
    let rain: Color
    /// Three colours the aura blends between, picked from phase and mood.
    let aura: [Color]

    var isDark: Bool { true }
    var colorScheme: ColorScheme { .dark }

    func signal(forScore score: Int) -> Color {
        switch score {
        case 70...: go
        case 45..<70: wait
        default: skip
        }
    }

    static func resolve(symbolName: String, isDaylight: Bool, now: Date = .now, sunrise: Date? = nil, sunset: Date? = nil) -> SkyPalette {
        make(
            phase: Phase.resolve(isDaylight: isDaylight, now: now, sunrise: sunrise, sunset: sunset),
            mood: Mood(symbolName: symbolName)
        )
    }

    static func make(phase: Phase, mood: Mood) -> SkyPalette {
        SkyPalette(
            phase: phase,
            mood: mood,
            paper: Color(hex: "#09090B"),
            paperDeep: Color(hex: "#141418"),
            ink: Color(hex: "#F5F4EF"),
            inkSoft: Color(hex: "#F5F4EF").opacity(0.56),
            rule: Color(hex: "#F5F4EF").opacity(0.09),
            leaf: Color(hex: "#F5F4EF").opacity(0.06),
            go: Color(hex: "#C8FF3D"),
            wait: Color(hex: "#FFB224"),
            skip: Color(hex: "#FF4F79"),
            sun: Color(hex: "#C8FF3D"),
            rain: Color(hex: "#4FD8FF"),
            aura: aura(phase: phase, mood: mood)
        )
    }

    private static func aura(phase: Phase, mood: Mood) -> [Color] {
        switch (phase, mood) {
        case (_, .storm): [Color(hex: "#6A2BFF"), Color(hex: "#FF2E88"), Color(hex: "#1B1446")]
        case (_, .wet): [Color(hex: "#1F6BFF"), Color(hex: "#20D3C2"), Color(hex: "#13213F")]
        case (_, .snow): [Color(hex: "#9AD8FF"), Color(hex: "#C7B8FF"), Color(hex: "#1E2A40")]
        case (.dawn, _): [Color(hex: "#FF7A45"), Color(hex: "#FF4F9A"), Color(hex: "#3A1E5C")]
        case (.dusk, _): [Color(hex: "#FF5E3A"), Color(hex: "#9B3DFF"), Color(hex: "#2A1440")]
        case (.night, _): [Color(hex: "#3B2DFF"), Color(hex: "#00B8D9"), Color(hex: "#0E0F2E")]
        case (.day, .cloudy): [Color(hex: "#7C8CFF"), Color(hex: "#B5F2E8"), Color(hex: "#2A3350")]
        case (.day, _): [Color(hex: "#FF9F1C"), Color(hex: "#C8FF3D"), Color(hex: "#1D6BFF")]
        }
    }

    static let fallback = make(phase: .night, mood: .clear)
}

extension SkyPalette.Mood {
    init(symbolName: String) {
        let s = symbolName.lowercased()
        if s.contains("bolt") || s.contains("storm") || s.contains("tornado") || s.contains("hurricane") {
            self = .storm
        } else if s.contains("snow") || s.contains("sleet") || s.contains("hail") {
            self = .snow
        } else if s.contains("rain") || s.contains("drizzle") {
            self = .wet
        } else if s.contains("cloud") || s.contains("fog") || s.contains("smoke") || s.contains("haze") {
            self = .cloudy
        } else {
            self = .clear
        }
    }
}

extension SkyPalette.Phase {
    static func resolve(isDaylight: Bool, now: Date, sunrise: Date?, sunset: Date?) -> Self {
        let edge: TimeInterval = 50 * 60
        if let sunrise, abs(now.timeIntervalSince(sunrise)) < edge { return .dawn }
        if let sunset, abs(now.timeIntervalSince(sunset)) < edge { return .dusk }
        return isDaylight ? .day : .night
    }
}

private struct SkyPaletteKey: EnvironmentKey {
    static let defaultValue = SkyPalette.fallback
}

extension EnvironmentValues {
    var sky: SkyPalette {
        get { self[SkyPaletteKey.self] }
        set { self[SkyPaletteKey.self] = newValue }
    }
}
