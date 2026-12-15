import SwiftUI
import WizPathKit

/// Today's page. Reads top to bottom as three questions — should I go, when, what do I wear —
/// followed by the things that make the answer personal: activities, how it felt, getting around, the week.
struct TodayContent: View {
    let state: HomeViewState
    let locationName: String
    let contentReady: Bool
    let commuteBriefing: CommuteBriefing?
    let homeName: String?
    let workName: String?
    let feltFeedbackGiven: Bool
    let temperatureOffset: Double
    var isPlus = false
    var commuteLoading = false
    let refresh: () async -> Void
    let onLocationTap: () -> Void
    let onSettingsTap: () -> Void
    let onJourneyTap: () -> Void
    var onUnlockPlus: () -> Void = {}
    let onEditLocations: () -> Void
    let onFeedback: (UserWeatherFeedback) -> Void

    @Environment(\.sky) private var sky
    @Environment(\.timeZone) private var timeZone
    @State private var selectedHour: Int?

    private var verdict: DayVerdict {
        DayVerdict.make(
            hours: state.hourlyScores,
            now: .now,
            hasSevereAlert: state.assistant.criticalAlert != nil,
            currentTemperatureText: state.currentWeather.temperatureText
        )
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                masthead
                    .pulseReveal(0, active: contentReady)

                if let alert = state.assistant.criticalAlert {
                    AlertStrip(signal: alert)
                        .pulseReveal(1, active: contentReady)
                }

                VerdictBlock(verdict: verdict, weather: state.currentWeather, selected: selectedHourItem, currentRain: state.hourlyScores.first?.precipitationChance ?? 0, nowcast: state.nowcast, yesterdayText: state.yesterdayText, place: locationName)
                    .pulseReveal(1, active: contentReady)

                section(1, L10n.text("section_when"), trailing: L10n.text("ribbon_legend")) {
                    DayRibbon(hours: state.hourlyScores, window: verdict.highlightedWindow, selectedIndex: $selectedHour)
                }
                .pulseReveal(2, active: contentReady)

                section(2, L10n.text("section_wear")) {
                    WearBlock(outfit: state.recommendation.outfit, risks: state.recommendation.risks)
                }
                .pulseReveal(3, active: contentReady)

                if !state.recommendation.bestActivityWindows.isEmpty || !state.recommendation.avoidWindows.isEmpty {
                    section(number(.plans), L10n.text("section_plans")) {
                        PlansBlock(
                            activities: Array(state.recommendation.bestActivityWindows.prefix(5)),
                            avoid: Array(state.recommendation.avoidWindows.prefix(3))
                        )
                    }
                    .pulseReveal(4, active: contentReady)
                }

                if let air = state.atmosphere {
                    section(number(.air), L10n.text("section_air")) {
                        AirBlock(air: air)
                    }
                    .pulseReveal(5, active: contentReady)
                }

                section(number(.felt), L10n.text("section_felt")) {
                    FeltBlock(given: feltFeedbackGiven, offset: temperatureOffset, onFeedback: onFeedback)
                }
                .pulseReveal(5, active: contentReady)

                section(number(.move), L10n.text("section_move")) {
                    MoveBlock(
                        commuteBriefing: commuteBriefing,
                        homeName: homeName,
                        workName: workName,
                        isPlus: isPlus,
                        isLoading: commuteLoading,
                        onJourneyTap: onJourneyTap,
                        onUnlockPlus: onUnlockPlus,
                        onEditLocations: onEditLocations
                    )
                }
                .pulseReveal(6, active: contentReady)

                section(
                    number(.week),
                    L10n.text("section_week"),
                    trailing: Self.dateFormatter(timeZone).string(from: .now)
                ) {
                    WeekBlock(days: state.dailyForecasts)
                }
                .pulseReveal(7, active: contentReady)

                footer
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .refreshable { await refresh() }
    }

    private enum Section: CaseIterable { case when, wear, plans, air, felt, move, week }

    /// Section numbers follow what is actually on screen, so hiding one never leaves a gap.
    private func number(_ section: Section) -> Int {
        let hasPlans = !state.recommendation.bestActivityWindows.isEmpty || !state.recommendation.avoidWindows.isEmpty
        let visible = Section.allCases.filter { item in
            switch item {
            case .plans: hasPlans
            case .air: state.atmosphere != nil
            default: true
            }
        }
        return (visible.firstIndex(of: section) ?? 0) + 1
    }

    private var selectedHourItem: HourlyScoreItem? {
        guard let selectedHour, state.hourlyScores.indices.contains(selectedHour) else { return nil }
        return state.hourlyScores[selectedHour]
    }

    private func section<Content: View>(_ index: Int, _ title: String, trailing: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 18) {
                PulseSectionHeader(index: index, title: title, trailing: trailing)
                content()
            }
        }
        .scrollPop()
    }

    // MARK: Masthead

    private var masthead: some View {
        HStack(alignment: .center, spacing: 8) {
            Wordmark()
                .fixedSize()
            Spacer(minLength: 4)
            iconButton("point.topright.arrow.triangle.backward.to.point.bottomleft.scurvepath", label: L10n.text("wizpath_plan_journey"), action: onJourneyTap)
            iconButton("location.fill", label: L10n.formatted("accessibility_change_location", locationName), action: onLocationTap)
            iconButton("slider.horizontal.3", label: L10n.text("settings_title"), action: onSettingsTap)
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 4)
    }

    private func iconButton(_ systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            HapticEngine.shared.light()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(sky.ink)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(sky.rule, lineWidth: 1))
        }
        .buttonStyle(PulsePressStyle())
        .accessibilityLabel(label)
    }

    private static func dateFormatter(_ timeZone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = L10n.locale
        f.timeZone = timeZone
        f.setLocalizedDateFormatFromTemplate("d MMMM")
        return f
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle().fill(sky.rule).frame(height: 1)
            if let attribution = state.attribution {
                Link(destination: URL(string: attribution.legalPageURLString ?? "https://weatherkit.apple.com/legal-attribution.html") ?? URL(string: "https://weatherkit.apple.com")!) {
                    Text(L10n.text("apple_weather_trademark"))
                        .font(PulseType.label)
                        .foregroundStyle(sky.inkSoft)
                        .underline()
                }
            }
            if !state.lastUpdatedText.isEmpty {
                Text(L10n.formatted("home_attribution_updated", state.lastUpdatedText))
                    .font(PulseType.label)
                    .foregroundStyle(sky.inkSoft.opacity(0.8))
            }
            if state.isUsingCachedWeather, let warning = state.warningMessage {
                Text(warning)
                    .font(PulseType.caption)
                    .foregroundStyle(sky.wait)
            }
        }
        .padding(.top, 6)
        .padding(.horizontal, 6)
    }
}

// MARK: - Wordmark

struct Wordmark: View {
    @Environment(\.sky) private var sky
    var size: CGFloat = 22

    var body: some View {
        HStack(alignment: .center, spacing: size * 0.18) {
            WordmarkGlyph(size: size * 1.05)
            Text("brightout")
                .font(PulseFonts.display(size, weight: 800))
                .tracking(-0.5)
                .foregroundStyle(sky.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Brightout")
    }
}

// MARK: - Verdict

private struct VerdictBlock: View {
    let verdict: DayVerdict
    let weather: HomeCurrentWeatherViewState
    let selected: HourlyScoreItem?
    let currentRain: Double
    var nowcast: Nowcast?
    var yesterdayText: String?
    /// Where the forecast is for; shown beside "Now" so the toolbar can stay icon-only.
    var place: String?

    @Environment(\.sky) private var sky
    @Environment(\.timeZone) private var timeZone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Above the big temperature: the place it is for, or the hour being scrubbed.
    @ViewBuilder
    private var readoutLabel: some View {
        if let selected {
            Text(String(format: "%02d:00", selected.hour))
        } else if let place, !place.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "location.fill")
                    .font(.system(size: 8.5, weight: .bold))
                Text(place.uppercased(with: L10n.locale))
                    .fixedSize(horizontal: false, vertical: true)
                    .minimumScaleFactor(0.85)
            }
        } else {
            Text(L10n.text("readout_now"))
        }
    }

    private var gradient: [Color] {
        switch verdict.kind {
        case .goNow: [Color(hex: "#D9FF4A"), Color(hex: "#7CF06B"), Color(hex: "#14C8A0")]
        case .waitFor: [Color(hex: "#FFD23F"), Color(hex: "#FF9A2E"), Color(hex: "#FF5B3A")]
        case .skip: [Color(hex: "#FF6B8B"), Color(hex: "#E23D8F"), Color(hex: "#6C2BFF")]
        }
    }

    /// What the card is, not a third copy of the verdict.
    private var signalLabel: String { L10n.text("verdict_label") }

    private var timeFormatter: DateFormatter {
        let f = DateFormatter()
        f.locale = L10n.locale
        f.timeZone = timeZone
        f.dateFormat = "HH:mm"
        return f
    }

    private let poster = Color(hex: "#0B0B0D")
    @State private var tempShown: Double = 0

    private var currentTemperature: Double {
        Double(weather.temperatureText.filter { $0.isNumber || $0 == "-" }) ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 7) {
                    Circle().fill(poster).frame(width: 7, height: 7)
                        .phaseAnimator([1.0, 0.25]) { view, value in view.opacity(value) } animation: { _ in .easeInOut(duration: 0.9) }
                    Text(signalLabel.uppercased(with: L10n.locale))
                        .font(PulseFonts.display(11, weight: 700))
                        .tracking(1.6)
                }
                .foregroundStyle(poster)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(poster.opacity(0.1), in: Capsule())
                .overlay(Capsule().stroke(poster.opacity(0.25), lineWidth: 1))

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: weather.symbolName)
                        .symbolRenderingMode(.monochrome)
                        .symbolEffect(.pulse, options: .repeating.speed(0.3))
                    Text(weather.conditionText)
                        .font(PulseFonts.text(13, weight: 620))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(poster)
            }

            StaggeredText(
                text: verdict.headline(formatter: timeFormatter),
                font: PulseType.display(38),
                color: poster,
                tracking: -1,
                delay: 0.35
            )
                .padding(.top, 26)

            Text(verdict.detail(formatter: timeFormatter))
                .font(PulseFonts.text(17, weight: 520))
                .foregroundStyle(poster.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            if nowcast != nil || yesterdayText != nil {
                VStack(alignment: .leading, spacing: 8) {
                    if let nowcast {
                        note(nowcast.symbolName, nowcast.text, strong: true)
                    }
                    if let yesterdayText {
                        note("arrow.left.arrow.right", yesterdayText, strong: false)
                    }
                }
                .padding(.top, 16)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Rectangle().fill(poster.opacity(0.15)).frame(height: 1).padding(.vertical, 20)

            readout
        }
        .padding(22)
        .background(posterBackground)
        .overlay(WeatherParticles(mood: SkyPalette.Mood(symbolName: weather.symbolName), color: poster))
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .tiltOnDrag(maxAngle: 9)
        .shadow(color: gradient[1].opacity(0.4), radius: 44, y: 20)
        .accessibilityElement(children: .combine)
        .onAppear {
            withAnimation(.easeOut(duration: 1.4).delay(0.5)) { tempShown = currentTemperature }
        }
        .onChange(of: weather.temperatureText) { _, _ in
            withAnimation(.easeOut(duration: 0.8)) { tempShown = currentTemperature }
        }
    }

    /// The gradient slowly turns, like light moving across printed paper.
    private var posterBackground: some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate * 0.25
            ZStack {
                LinearGradient(
                    colors: gradient,
                    startPoint: UnitPoint(x: 0.5 + 0.5 * cos(t), y: 0.5 + 0.5 * sin(t)),
                    endPoint: UnitPoint(x: 0.5 - 0.5 * cos(t), y: 0.5 - 0.5 * sin(t))
                )
                RadialGradient(colors: [.white.opacity(0.35), .clear], center: UnitPoint(x: 0.85 + 0.1 * sin(t * 1.3), y: 0.1), startRadius: 0, endRadius: 220)
                Grain(opacity: 0.22)
            }
        }
    }

    /// Current conditions, or the scrubbed hour while the ribbon is being dragged.
    private var readout: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                readoutLabel
                    .font(PulseFonts.display(10.5, weight: 600))
                    .tracking(1.2)
                    .foregroundStyle(poster.opacity(0.6))
                    .contentTransition(.numericText())
                Group {
                    if let selected {
                        Text(selected.temperatureText)
                    } else {
                        CountingText(value: tempShown) { "\($0)°" }
                    }
                }
                    .font(PulseType.displayLight(68))
                    .tracking(-3)
                    .foregroundStyle(poster)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }

            Spacer(minLength: 0)

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                fact(L10n.text("weather_feels_like"), selected?.feelsLikeText ?? weather.feelsLikeText.replacingOccurrences(of: L10n.text("weather_feels_like") + " ", with: ""))
                fact(L10n.text("readout_rain"), L10n.percent((selected?.precipitationChance) ?? currentRain))
                fact(L10n.text("readout_wind"), selected?.windText ?? weather.windText)
                if let uv = selected?.uvIndex.map(String.init) ?? (weather.uvIndexText == "–" ? nil : weather.uvIndexText) {
                    fact("UV", uv)
                }
            }
            .padding(.bottom, 8)
        }
        .animation(PulseMotion.snappy, value: selected?.hour)
    }

    /// A short line under the verdict: rain in the next hour, or how today compares with yesterday.
    private func note(_ symbol: String, _ text: String, strong: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .symbolEffect(.bounce, options: .nonRepeating, value: text)
                .frame(width: 18)
            Text(text)
                .font(PulseFonts.text(14, weight: strong ? 680 : 540))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(poster.opacity(strong ? 0.95 : 0.7))
        .padding(.horizontal, strong ? 12 : 0)
        .padding(.vertical, strong ? 8 : 0)
        .background(strong ? poster.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func fact(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label.uppercased(with: L10n.locale))
                .font(PulseFonts.text(10.5, weight: 700))
                .tracking(0.8)
                .foregroundStyle(poster.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
                .minimumScaleFactor(0.7)
            Text(value)
                .font(PulseFonts.display(12.5, weight: 600))
                .foregroundStyle(poster)
                .contentTransition(.numericText())
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Alert

private struct AlertStrip: View {
    let signal: HomeAssistantSignal
    @Environment(\.sky) private var sky

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(sky.skip)
                .symbolEffect(.pulse, options: .repeating)
            VStack(alignment: .leading, spacing: 4) {
                Text(signal.title).font(PulseType.bodyStrong).foregroundStyle(sky.ink)
                Text(signal.subtitle).font(PulseType.caption).foregroundStyle(sky.ink)
                Text(signal.hint).font(PulseType.label).foregroundStyle(sky.inkSoft)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(sky.skip.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .leading) {
            Rectangle().fill(sky.skip).frame(width: 3).clipShape(RoundedRectangle(cornerRadius: 2))
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Wear

private struct WearBlock: View {
    let outfit: OutfitRecommendation
    let risks: [WeatherRisk]
    @Environment(\.sky) private var sky

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(outfit.title)
                .font(PulseType.title(24))
                .foregroundStyle(sky.ink)
                .fixedSize(horizontal: false, vertical: true)

            FlowLayout(spacing: 8) {
                ForEach(Array(outfit.items.enumerated()), id: \.offset) { _, item in
                    PulseChip(text: item, systemImage: "tshirt")
                }
                ForEach(Array(outfit.accessories.enumerated()), id: \.offset) { _, item in
                    PulseChip(text: item, systemImage: accessoryIcon(item), tint: sky.sun)
                }
            }

            if let advice = outfit.detailedAdvice, !advice.isEmpty {
                Text(advice)
                    .font(PulseType.body)
                    .foregroundStyle(sky.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let warning = outfit.warning, !warning.isEmpty {
                Label(warning, systemImage: "exclamationmark.circle")
                    .font(PulseType.caption)
                    .foregroundStyle(sky.wait)
            }

            ForEach(risks.filter { $0.severity >= .medium }.prefix(2)) { risk in
                HStack(alignment: .top, spacing: 10) {
                    Text(risk.severity.localizedTitle.uppercased(with: L10n.locale))
                        .font(PulseType.label)
                        .foregroundStyle(risk.severity >= .high ? sky.skip : sky.wait)
                        .frame(width: 64, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(risk.title).font(PulseType.bodyStrong).foregroundStyle(sky.ink)
                        Text(risk.message).font(PulseType.caption).foregroundStyle(sky.inkSoft)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func accessoryIcon(_ text: String) -> String {
        let t = text.lowercased()
        if t.contains("umbrella") || t.contains("şemsiye") { return "umbrella" }
        if t.contains("sun") || t.contains("güneş") { return "sun.max" }
        if t.contains("hat") || t.contains("şapka") { return "sun.haze" }
        if t.contains("water") || t.contains("su") { return "drop" }
        return "bag"
    }
}

// MARK: - Plans

private struct PlansBlock: View {
    let activities: [ActivityRecommendation]
    let avoid: [AvoidWindowRecommendation]
    @Environment(\.sky) private var sky

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(activities.enumerated()), id: \.element.id) { index, item in
                row(
                    icon: item.activityType.iconName,
                    title: item.activityType.localizedTitle,
                    detail: qualityText(item.score.rawValue),
                    time: item.bestWindow.shortDisplayText,
                    color: sky.signal(forScore: item.score.rawValue),
                    score: item.score.rawValue
                )
                if index < activities.count - 1 || !avoid.isEmpty { divider }
            }
            ForEach(Array(avoid.enumerated()), id: \.element.id) { index, item in
                row(
                    icon: "nosign",
                    title: item.risk.title,
                    detail: item.reason,
                    time: item.window.shortDisplayText,
                    color: sky.skip,
                    score: nil
                )
                if index < avoid.count - 1 { divider }
            }
        }
    }

    private func qualityText(_ score: Int) -> String {
        switch score {
        case 80...: L10n.text("plan_quality_ideal")
        case 65..<80: L10n.text("plan_quality_good")
        case 45..<65: L10n.text("plan_quality_fair")
        default: L10n.text("plan_quality_poor")
        }
    }

    private var divider: some View {
        Rectangle().fill(sky.rule).frame(height: 1)
    }

    // The time sits beside the title and the detail gets the full width underneath, so a long
    // time range never squeezes the text into a narrow column.
    private func row(icon: String, title: String, detail: String, time: String, color: Color, score: Int?) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(color)
                .frame(width: 28, height: 22)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(title).font(PulseType.bodyStrong).foregroundStyle(sky.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(time).font(PulseType.data).foregroundStyle(sky.ink)
                        .fixedSize()
                }
                HStack(alignment: .top, spacing: 12) {
                    Text(detail).font(PulseType.caption).foregroundStyle(sky.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if let score {
                        ScoreTick(score: score, color: color)
                            .padding(.top, 4)
                    }
                }
            }
        }
        .padding(.vertical, 13)
        .accessibilityElement(children: .combine)
    }
}

/// Ten small ticks, filled to the score. Reads faster than a number and fits the ruled page.
private struct ScoreTick: View {
    let score: Int
    let color: Color
    @Environment(\.sky) private var sky
    @State private var shown = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<10, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < (shown ? Int((Double(score) / 10).rounded()) : 0) ? color : sky.rule)
                    .frame(width: 3, height: 9)
                    .animation(.easeOut(duration: 0.25).delay(Double(i) * 0.03), value: shown)
            }
        }
        .onAppear { shown = true }
        .accessibilityLabel("\(score)/100")
    }
}

// MARK: - Felt

private struct FeltBlock: View {
    let given: Bool
    let offset: Double
    let onFeedback: (UserWeatherFeedback) -> Void
    @Environment(\.sky) private var sky
    @State private var picked: Int?
    @State private var burst = 0

    private let options: [(UserWeatherFeedback, String, String)] = [
        (.tooCold, "snowflake", "felt_too_cold"),
        (.justRight, "hand.thumbsup", "felt_just_right"),
        (.tooHot, "flame", "felt_too_hot")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(given || picked != nil ? L10n.text("felt_thanks") : L10n.text("felt_question"))
                .font(PulseType.body)
                .foregroundStyle(sky.inkSoft)
                .contentTransition(.opacity)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                    Button {
                        guard picked == nil else { return }
                        HapticEngine.shared.success()
                        withAnimation(PulseMotion.settle) { picked = index }
                        burst += 1
                        onFeedback(option.0)
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: picked == index ? option.1 + ".fill" : option.1)
                                .font(.system(size: 18))
                                .symbolEffect(.bounce, value: picked == index)
                            Text(L10n.text(option.2))
                                .font(PulseType.caption)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .minimumScaleFactor(0.8)
                        }
                        .padding(.horizontal, 6)
                        .foregroundStyle(picked == index ? sky.paper : sky.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(picked == index ? sky.sun : sky.leaf, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(sky.rule, lineWidth: 1))
                        .opacity(picked != nil && picked != index ? 0.45 : 1)
                        .overlay {
                            DotBurst(trigger: picked == index ? burst : 0, colors: [sky.go, sky.wait, sky.rain, sky.skip])
                                .frame(width: 220, height: 220)
                        }
                    }
                    .buttonStyle(PulsePressStyle())
                    .disabled(given)
                }
            }

            if abs(offset) >= 0.25 {
                Text(L10n.formatted("felt_tuned", String(format: "%+.1f°", offset)))
                    .font(PulseType.label)
                    .foregroundStyle(sky.inkSoft)
            }
        }
    }
}

// MARK: - Move

private struct MoveBlock: View {
    let commuteBriefing: CommuteBriefing?
    let homeName: String?
    let workName: String?
    let isPlus: Bool
    let isLoading: Bool
    let onJourneyTap: () -> Void
    let onUnlockPlus: () -> Void
    let onEditLocations: () -> Void
    @Environment(\.sky) private var sky

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onJourneyTap) {
                rowLabel(
                    icon: "point.topright.arrow.triangle.backward.to.point.bottomleft.scurvepath",
                    title: L10n.text("wizpath_plan_journey"),
                    detail: L10n.text("move_journey_detail")
                )
            }
            .buttonStyle(PulsePressStyle())

            Rectangle().fill(sky.rule).frame(height: 1)

            commuteRow
        }
    }

    @ViewBuilder
    private var commuteRow: some View {
        if homeName == nil || workName == nil {
            Button(action: onEditLocations) {
                rowLabel(icon: "house", title: L10n.text("commute_setup_title"), detail: L10n.text("move_commute_setup_detail"))
            }
            .buttonStyle(PulsePressStyle())
        } else if !isPlus {
            Button(action: onUnlockPlus) {
                HStack(spacing: 14) {
                    Image(systemName: "building.2")
                        .font(.system(size: 17))
                        .foregroundStyle(sky.ink)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.text("move_commute_plus_title")).font(PulseType.bodyStrong).foregroundStyle(sky.ink)
                        Text(L10n.text("move_commute_plus_detail")).font(PulseType.caption).foregroundStyle(sky.inkSoft).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Text("PLUS")
                        .font(PulseFonts.display(10, weight: 800))
                        .tracking(1.4)
                        .foregroundStyle(sky.paper)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(sky.sun, in: Capsule())
                }
                .padding(.vertical, 14)
            }
            .buttonStyle(PulsePressStyle())
        } else if let briefing = commuteBriefing {
            Button(action: onJourneyTap) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: briefing.mode.symbolName).font(.system(size: 11, weight: .bold))
                        Text(briefing.originName).fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold))
                        Text(briefing.destinationName).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(PulseType.label)
                    .foregroundStyle(sky.inkSoft)
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle()
                            .fill(signalColor(briefing))
                            .frame(width: 9, height: 9)
                            .shadow(color: signalColor(briefing).opacity(0.8), radius: 5)
                        Text(briefing.headline)
                            .font(PulseFonts.display(19, weight: 700))
                            .foregroundStyle(sky.ink)
                    }
                    Text(briefing.detail)
                        .font(PulseType.caption)
                        .foregroundStyle(sky.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 14)
            }
            .buttonStyle(PulsePressStyle())
        } else {
            HStack(spacing: 12) {
                if isLoading {
                    ProgressView().tint(sky.ink)
                    Text(L10n.text("journey_reading_route")).font(PulseType.caption).foregroundStyle(sky.inkSoft)
                } else {
                    Text(L10n.text("journey_unknown_detail")).font(PulseType.caption).foregroundStyle(sky.inkSoft)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 16)
        }
    }

    private func signalColor(_ briefing: CommuteBriefing) -> Color {
        switch JourneyText.signal(for: briefing.advice, score: briefing.score) {
        case "go": sky.go
        case "skip": sky.skip
        default: sky.wait
        }
    }

    private func rowLabel(icon: String, title: String, detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundStyle(sky.ink)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(PulseType.bodyStrong).foregroundStyle(sky.ink)
                Text(detail).font(PulseType.caption).foregroundStyle(sky.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Image(systemName: "arrow.up.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(sky.inkSoft)
        }
        .padding(.vertical, 14)
    }
}

// MARK: - Week

private struct WeekBlock: View {
    let days: [DailyForecastItem]
    @Environment(\.sky) private var sky

    var body: some View {
        let low = days.map(\.lowTemp).min() ?? 0
        let high = days.map(\.highTemp).max() ?? 1
        VStack(spacing: 0) {
            ForEach(Array(days.prefix(7).enumerated()), id: \.element.id) { index, day in
                HStack(spacing: 12) {
                    Text(day.dayName)
                        .font(day.isToday ? PulseType.bodyStrong : PulseType.body)
                        .foregroundStyle(sky.ink)
                        .frame(width: 92, alignment: .leading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Image(systemName: day.conditionSymbol)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(sky.ink)
                        .frame(width: 24)
                    Text(day.precipitationChance >= 0.2 ? L10n.percent(day.precipitationChance) : "")
                        .font(PulseType.label)
                        .foregroundStyle(sky.rain)
                        .frame(width: 34, alignment: .leading)
                    Text("\(Int(day.lowTemp.rounded()))°")
                        .font(PulseType.data)
                        .foregroundStyle(sky.inkSoft)
                        .frame(width: 32, alignment: .trailing)
                    RangeBar(low: day.lowTemp, high: day.highTemp, min: low, max: high, color: sky.signal(forScore: day.outdoorScore))
                        .frame(height: 6)
                    Text("\(Int(day.highTemp.rounded()))°")
                        .font(PulseType.data)
                        .foregroundStyle(sky.ink)
                        .frame(width: 32, alignment: .leading)
                }
                .padding(.vertical, 11)
                .accessibilityElement(children: .combine)
                if index < min(days.count, 7) - 1 {
                    Rectangle().fill(sky.rule).frame(height: 1)
                }
            }
        }
    }
}

private struct RangeBar: View {
    let low: Double
    let high: Double
    let min: Double
    let max: Double
    let color: Color
    @Environment(\.sky) private var sky
    @State private var shown = false

    var body: some View {
        GeometryReader { proxy in
            let span = Swift.max(max - min, 1)
            let x = CGFloat((low - min) / span) * proxy.size.width
            let w = Swift.max(CGFloat((high - low) / span) * proxy.size.width, 6)
            ZStack(alignment: .leading) {
                Capsule().fill(sky.leaf)
                // One cold-to-hot gradient spans the whole week; each day shows its slice of it.
                LinearGradient(colors: [sky.rain, sky.go, sky.wait, sky.skip], startPoint: .leading, endPoint: .trailing)
                    .mask(alignment: .leading) {
                        Capsule()
                            .frame(width: shown ? w : 6)
                            .offset(x: x)
                    }
            }
        }
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.8).delay(0.2)) { shown = true } }
    }
}
