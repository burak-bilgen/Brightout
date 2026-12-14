import SwiftUI

/// While the forecast loads, the ribbon breathes in place of the page.
struct TodayLoadingView: View {
    @Environment(\.sky) private var sky
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 22) {
            Wordmark(size: 30)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(0..<14, id: \.self) { i in
                        let phase = sin(t * 2.4 - Double(i) * 0.45)
                        Capsule()
                            .fill(sky.ink.opacity(0.18 + 0.22 * (phase + 1) / 2))
                            .frame(width: 6, height: 14 + 22 * CGFloat((phase + 1) / 2))
                    }
                }
                .frame(height: 40, alignment: .bottom)
            }
            Text(L10n.text("loading_reading_sky"))
                .font(PulseFonts.text(17, weight: 460))
                .foregroundStyle(sky.inkSoft)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text("loading_reading_sky"))
    }
}

struct TodayErrorView: View {
    let message: String
    let retry: () -> Void
    var pickCity: (() -> Void)?
    var openSettings: (() -> Void)?
    @Environment(\.sky) private var sky

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Wordmark(size: 24)
            Spacer()
            Text(L10n.text("error_headline"))
                .font(PulseType.display(30))
                .foregroundStyle(sky.ink)
            Text(message)
                .font(PulseType.body)
                .foregroundStyle(sky.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                HapticEngine.shared.medium()
                retry()
            } label: {
                Text(L10n.text("action_try_again"))
                    .font(PulseType.bodyStrong)
                    .foregroundStyle(sky.paper)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 14)
                    .background(sky.sun, in: Capsule())
            }
            .buttonStyle(PulsePressStyle())
            if pickCity != nil || openSettings != nil {
                HStack(spacing: 10) {
                    if let pickCity {
                        secondaryButton(L10n.text("error_action_pick_city"), action: pickCity)
                    }
                    if let openSettings {
                        secondaryButton(L10n.text("error_action_open_settings"), action: openSettings)
                    }
                }
            }
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            HapticEngine.shared.light()
            action()
        } label: {
            Text(title)
                .font(PulseType.bodyStrong)
                .foregroundStyle(sky.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(sky.leaf, in: Capsule())
                .overlay(Capsule().strokeBorder(sky.rule, lineWidth: 1))
        }
        .buttonStyle(PulsePressStyle())
    }
}
