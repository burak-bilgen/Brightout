import ActivityKit
import SwiftUI
import WidgetKit
import WizPathKit

/// A trip in progress: where you're going, when you'll get there, and the one thing
/// the weather has in store on the way. Text comes pre-localized from the app.
struct JourneyLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: JourneyActivityAttributes.self) { context in
            LockScreenView(context: context)
                .environment(\.locale, context.attributes.locale)
                .activityBackgroundTint(Palette.canvas)
                .activitySystemActionForegroundColor(Palette.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.symbolName)
                        .symbolRenderingMode(.hierarchical)
                        .font(.system(size: 26))
                        .foregroundStyle(Palette.signal(context.state.signal))
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(context.state.arrival, style: .time)
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text(context.attributes.destinationName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                            .lineLimit(2)
                    }
                    .padding(.trailing, 4)
                    .environment(\.locale, context.attributes.locale)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(context.state.headline)
                            .font(.system(size: 15, weight: .semibold))
                        if let detail = context.state.detail {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Circle()
                    .fill(Palette.signal(context.state.signal))
                    .frame(width: 10, height: 10)
            } compactTrailing: {
                Text(context.state.arrival, style: .time)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .environment(\.locale, context.attributes.locale)
            } minimal: {
                Circle()
                    .fill(Palette.signal(context.state.signal))
                    .frame(width: 10, height: 10)
            }
            .keylineTint(Palette.signal(context.state.signal))
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<JourneyActivityAttributes>

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Palette.signal(context.state.signal))
                Image(systemName: context.state.symbolName)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Palette.canvas)
            }
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: TravelMode(rawValue: context.attributes.modeRaw)?.symbolName ?? "car.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text(context.attributes.destinationName)
                        .textCase(.uppercase)
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Palette.ink.opacity(0.6))
                Text(context.state.headline)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = context.state.detail {
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.ink.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 2) {
                Text(context.state.arrival, style: .time)
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink)
                Text(context.state.arrival, style: .relative)
                    .font(.system(size: 11, weight: .semibold))
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(Palette.signal(context.state.signal))
            }
        }
        .padding(16)
    }
}

private extension JourneyActivityAttributes {
    var locale: Locale {
        languageCode.map { Locale(identifier: $0) } ?? .current
    }
}

private enum Palette {
    static let canvas = Color(red: 0.035, green: 0.035, blue: 0.043)
    static let ink = Color(red: 0.96, green: 0.957, blue: 0.937)

    static func signal(_ raw: String) -> Color {
        switch raw {
        case "go": Color(red: 0.784, green: 1, blue: 0.239)
        case "skip": Color(red: 1, green: 0.31, blue: 0.475)
        default: Color(red: 1, green: 0.698, blue: 0.141)
        }
    }
}
