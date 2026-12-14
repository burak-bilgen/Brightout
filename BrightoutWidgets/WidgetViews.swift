import SwiftUI
import WidgetKit

// Pulse, squeezed into a widget: near-black canvas, one loud signal colour, dot ribbon.

private enum W {
    static let canvas = Color(red: 0.035, green: 0.035, blue: 0.043)
    static let ink = Color(red: 0.96, green: 0.957, blue: 0.937)
    static let soft = Color(red: 0.96, green: 0.957, blue: 0.937).opacity(0.55)
    static let dim = Color.white.opacity(0.08)
    static let go = Color(red: 0.784, green: 1, blue: 0.239)
    static let wait = Color(red: 1, green: 0.698, blue: 0.141)
    static let skip = Color(red: 1, green: 0.31, blue: 0.475)

    static func color(forScore score: Int) -> Color {
        switch score {
        case 70...: go
        case 45..<70: wait
        default: skip
        }
    }

    static func color(for verdict: WidgetVerdict?) -> Color {
        switch verdict?.kind {
        case .go: go
        case .wait: wait
        case .skip: skip
        case nil: ink
        }
    }

    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy).width(.expanded)
    }

    static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}

private func temp(_ value: Double) -> String {
    "\(Int(value.rounded()))°"
}

private extension WidgetVerdict {
    var headline: String {
        switch kind {
        case .go: WidgetL10n.text("w_go")
        case .wait(let from): String(format: WidgetL10n.text("w_wait"), Self.atTime(W.time.string(from: from)))
        case .skip: WidgetL10n.text("w_skip")
        }
    }

    /// "07:00" → "07:00'de" in Turkish, following how the time is read aloud. Same rule as the app's DayVerdict.
    static func atTime(_ time: String) -> String {
        guard WidgetL10n.isTurkish else { return time }
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard let hour = parts.first else { return time }
        let spoken = (parts.count > 1 && parts[1] != 0) ? parts[1] : hour
        let suffix: String
        switch spoken % 10 {
        case 1, 2, 7, 8: suffix = "de"
        case 3, 4, 5: suffix = "te"
        case 6, 9: suffix = "da"
        default: suffix = [0, 10, 30].contains(spoken) ? "da" : (spoken == 40 ? "ta" : "de")
        }
        return time + "'" + suffix
    }

    var detail: String {
        switch kind {
        case .go(let until): String(format: WidgetL10n.text("w_go_until"), W.time.string(from: until))
        case .wait: WidgetL10n.text("w_wait_from")
        case .skip: WidgetL10n.text("w_skip_detail")
        }
    }

    var signalLabel: String {
        WidgetL10n.text("w_signal_\(signal)")
    }
}

/// Fallback when the app hasn't written hourly scores yet: lean on the day's outdoor score.
private func fallbackVerdict(_ data: WeatherWidgetData, at date: Date) -> WidgetVerdict {
    let score = data.outdoorScore
    if score >= WidgetVerdict.goodThreshold {
        return WidgetVerdict(kind: .go(until: Calendar.current.startOfDay(for: date).addingTimeInterval(20 * 3600)), score: score)
    }
    return WidgetVerdict(kind: .skip, score: score)
}

// MARK: - Pieces

private struct SignalChip: View {
    let verdict: WidgetVerdict

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(W.canvas).frame(width: 5, height: 5)
            Text(verdict.signalLabel)
                .font(.system(size: 9, weight: .heavy))
                .tracking(1.2)
        }
        .foregroundStyle(W.canvas)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(W.color(for: verdict), in: Capsule())
    }
}

private struct WidgetGlyph: View {
    var body: some View {
        let lit: Set<Int> = [6, 4, 2, 5]
        VStack(spacing: 2) {
            ForEach(0..<3) { row in
                HStack(spacing: 2) {
                    ForEach(0..<3) { column in
                        let index = row * 3 + column
                        Circle()
                            .fill(index == 2 ? W.go : (lit.contains(index) ? W.ink : W.ink.opacity(0.2)))
                            .frame(width: 3.5, height: 3.5)
                    }
                }
            }
        }
    }
}

/// Columns of dots, one per hour, as tall as the score. The same picture as the app's ribbon.
private struct DotRibbon: View {
    let hours: [WidgetHours.Hour]
    var rows = 6
    var dot: CGFloat = 4

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(hours.enumerated()), id: \.offset) { _, hour in
                let lit = max(1, Int((Double(hour.score) / 100 * Double(rows)).rounded()))
                VStack(spacing: dot * 0.55) {
                    ForEach(0..<rows, id: \.self) { row in
                        Circle()
                            .fill(rows - row <= lit ? W.color(forScore: hour.score) : W.dim)
                            .frame(width: dot, height: dot)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct EmptyWidget: View {
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetGlyph()
            Spacer(minLength: 0)
            Text(title)
                .font(W.display(14))
                .foregroundStyle(W.ink)
            Text(message)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(W.soft)
                .lineLimit(3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private func emptyContent(for state: WidgetEmptyState?) -> EmptyWidget {
    switch state {
    case .configurationError:
        EmptyWidget(title: WidgetL10n.text("widget_config_error"), message: WidgetL10n.text("widget_config_error_msg"))
    case .corruptedData:
        EmptyWidget(title: WidgetL10n.text("widget_corrupted_title"), message: WidgetL10n.text("widget_corrupted_msg"))
    default:
        EmptyWidget(title: WidgetL10n.text("widget_waiting_title"), message: WidgetL10n.text("widget_waiting_msg"))
    }
}

// MARK: - Small

struct BrightoutWidgetSmallView: View {
    let entry: BrightoutWidgetEntry

    var body: some View {
        if let data = entry.widgetData {
            let verdict = entry.verdict ?? fallbackVerdict(data, at: entry.date)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    SignalChip(verdict: verdict)
                    Spacer()
                    Image(systemName: entry.hours.first?.symbolName ?? data.currentConditionSymbol)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 15))
                }
                Spacer(minLength: 6)
                Text(verdict.headline)
                    .font(W.display(19))
                    .foregroundStyle(W.ink)
                    .minimumScaleFactor(0.7)
                    .lineLimit(2)
                Text(verdict.detail)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(W.color(for: verdict))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.top, 2)
                Spacer(minLength: 6)
                HStack(alignment: .lastTextBaseline) {
                    Text(temp(entry.hours.first?.temperatureCelsius ?? data.currentTemperature))
                        .font(.system(size: 26, weight: .light).width(.expanded))
                        .foregroundStyle(W.ink)
                    Spacer()
                    if entry.emptyState == .staleData {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(W.soft)
                    } else {
                        Text(entry.hoursLocation ?? data.locationName)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(W.soft)
                            .lineLimit(1)
                    }
                }
            }
        } else {
            emptyContent(for: entry.emptyState)
        }
    }
}

// MARK: - Medium

struct BrightoutWidgetMediumView: View {
    let entry: BrightoutWidgetEntry

    var body: some View {
        if let data = entry.widgetData {
            let verdict = entry.verdict ?? fallbackVerdict(data, at: entry.date)
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        SignalChip(verdict: verdict)
                        Text(entry.hoursLocation ?? data.locationName)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(W.soft)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(verdict.headline)
                        .font(W.display(20))
                        .foregroundStyle(W.ink)
                        .minimumScaleFactor(0.7)
                        .lineLimit(2)
                    Text(verdict.detail)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(W.color(for: verdict))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.top, 2)
                    Spacer(minLength: 4)
                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text(temp(entry.hours.first?.temperatureCelsius ?? data.currentTemperature))
                            .font(.system(size: 28, weight: .light).width(.expanded))
                            .foregroundStyle(W.ink)
                        Image(systemName: entry.hours.first?.symbolName ?? data.currentConditionSymbol)
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 14))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 6) {
                    Text(WidgetL10n.text("w_next_hours"))
                        .font(.system(size: 8, weight: .heavy))
                        .tracking(1)
                        .foregroundStyle(W.soft)
                    let hours = Array(entry.hours.prefix(12))
                    if hours.isEmpty {
                        dailyFallback(data)
                    } else {
                        DotRibbon(hours: hours, rows: 7, dot: 4.5)
                        HStack {
                            Text(WidgetL10n.text("widget_today"))
                                .foregroundStyle(W.go)
                            Spacer()
                            if hours.count > 6 { Text(W.time.string(from: hours[6].date)) }
                            Spacer()
                            if let last = hours.last { Text(W.time.string(from: last.date)) }
                        }
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(W.soft)
                        .monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            emptyContent(for: entry.emptyState)
        }
    }

    private func dailyFallback(_ data: WeatherWidgetData) -> some View {
        VStack(spacing: 5) {
            ForEach(data.dailyForecasts.prefix(4)) { day in
                HStack(spacing: 6) {
                    Text(day.dayName).frame(width: 30, alignment: .leading)
                    Circle().fill(W.color(forScore: day.outdoorScore)).frame(width: 6, height: 6)
                    Spacer()
                    Text("\(temp(day.lowTemp)) / \(temp(day.highTemp))").monospacedDigit()
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(W.ink)
            }
        }
    }
}

// MARK: - Accessories

struct BrightoutWidgetInlineView: View {
    let entry: BrightoutWidgetEntry

    var body: some View {
        if let data = entry.widgetData {
            let verdict = entry.verdict ?? fallbackVerdict(data, at: entry.date)
            Label("\(temp(entry.hours.first?.temperatureCelsius ?? data.currentTemperature)) · \(verdict.headline)", systemImage: entry.hours.first?.symbolName ?? data.currentConditionSymbol)
        } else {
            Text(WidgetL10n.text("widget_name"))
        }
    }
}

struct BrightoutWidgetCircularView: View {
    let entry: BrightoutWidgetEntry

    var body: some View {
        if let data = entry.widgetData {
            let score = entry.hours.first?.score ?? data.outdoorScore
            Gauge(value: Double(score), in: 0...100) {
                Image(systemName: entry.hours.first?.symbolName ?? data.currentConditionSymbol)
            } currentValueLabel: {
                Text(temp(entry.hours.first?.temperatureCelsius ?? data.currentTemperature))
            }
            .gaugeStyle(.accessoryCircular)
        } else {
            Image(systemName: "cloud.sun")
        }
    }
}

struct BrightoutWidgetRectangularView: View {
    let entry: BrightoutWidgetEntry

    var body: some View {
        if let data = entry.widgetData {
            let verdict = entry.verdict ?? fallbackVerdict(data, at: entry.date)
            VStack(alignment: .leading, spacing: 1) {
                Text(verdict.headline)
                    .font(.system(size: 15, weight: .heavy).width(.expanded))
                    .widgetAccentable()
                Text(verdict.detail)
                    .font(.system(size: 12, weight: .medium))
                Text("\(temp(entry.hours.first?.temperatureCelsius ?? data.currentTemperature)) · \(entry.hoursLocation ?? data.locationName)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(WidgetL10n.text("widget_waiting_title"))
        }
    }
}

// MARK: - Entry

struct BrightoutWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BrightoutWidgetEntry

    var body: some View {
        switch family {
        case .systemSmall:
            BrightoutWidgetSmallView(entry: entry)
                .containerBackground(W.canvas, for: .widget)
        case .accessoryInline:
            BrightoutWidgetInlineView(entry: entry)
                .containerBackground(.clear, for: .widget)
        case .accessoryCircular:
            BrightoutWidgetCircularView(entry: entry)
                .containerBackground(.clear, for: .widget)
        case .accessoryRectangular:
            BrightoutWidgetRectangularView(entry: entry)
                .containerBackground(.clear, for: .widget)
        default:
            BrightoutWidgetMediumView(entry: entry)
                .containerBackground(W.canvas, for: .widget)
        }
    }
}

#Preview(as: .systemMedium) {
    BrightoutWidget()
} timeline: {
    BrightoutWidgetEntry.awaitingFirstData
}
