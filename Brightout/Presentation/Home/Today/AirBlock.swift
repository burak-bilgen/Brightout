import SwiftUI

/// The numbers behind the feel of the day, laid out as a small bento grid.
/// Dew point leads because it answers "will it be sticky?", which humidity alone can't.
struct AirBlock: View {
    @Environment(\.timeZone) private var timeZone
    let air: AtmosphereViewState

    @Environment(\.sky) private var sky
    @State private var shown = false

    var body: some View {
        VStack(spacing: 10) {
            if let dew = air.dewPointText, let level = air.dewLevel {
                dewTile(value: dew, level: level)
            }

            HStack(spacing: 10) {
                if let pressure = air.pressureText {
                    tile(L10n.text("air_pressure")) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            value(pressure)
                            if let trend = air.pressureTrend { trendArrow(trend) }
                        }
                    } footer: {
                        air.pressureTrend.map { L10n.text("trend_\($0.rawValue)") }
                    }
                }
                if let gust = air.gustText {
                    tile(L10n.text("air_gusts")) {
                        HStack(spacing: 10) {
                            value(gust)
                            Spacer(minLength: 0)
                            if let direction = air.windDirectionDegrees { compass(direction) }
                        }
                    } footer: {
                        air.windFromText
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                if let visibility = air.visibilityText {
                    tile(L10n.text("air_visibility")) {
                        value(visibility)
                    } footer: {
                        nil
                    }
                }
                if let cover = air.cloudCover {
                    tile(L10n.text("air_clouds")) {
                        VStack(alignment: .leading, spacing: 8) {
                            value(L10n.percent(cover))
                            cloudDots(cover)
                        }
                    } footer: {
                        nil
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            if air.sunrise != nil || air.moonPhase != nil {
                skyTile
            }
        }
        .onAppear {
            withAnimation(.spring(response: 1.1, dampingFraction: 0.72).delay(0.15)) { shown = true }
        }
    }

    // MARK: Tiles

    private func tile<Content: View>(
        _ label: String,
        @ViewBuilder content: () -> Content,
        footer: () -> String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label.uppercased(with: L10n.locale))
                .font(PulseType.label)
                .tracking(1.2)
                .foregroundStyle(sky.inkSoft)
            content()
            if let footer = footer() {
                Text(footer)
                    .font(PulseType.caption)
                    .foregroundStyle(sky.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .background(sky.leaf, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(sky.rule, lineWidth: 1))
    }

    private func value(_ text: String) -> some View {
        Text(text)
            .font(PulseFonts.display(20, weight: 600))
            .foregroundStyle(sky.ink)
            .lineLimit(1)
            // Shrinks rather than cutting off: "27 km/sa" beside the compass must stay whole.
            .minimumScaleFactor(0.45)
            .allowsTightening(true)
    }

    // MARK: Dew point

    private var dewColors: [Color] { [sky.rain, sky.go, sky.wait, Color(red: 1, green: 0.42, blue: 0.24), sky.skip] }

    private func dewTile(value text: String, level: AtmosphereViewState.DewLevel) -> some View {
        let color = dewColors[level.rawValue]
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.text("air_dew_point").uppercased(with: L10n.locale))
                    .font(PulseType.label)
                    .tracking(1.2)
                    .foregroundStyle(sky.inkSoft)
                Spacer()
                Text(L10n.text(level.titleKey))
                    .font(PulseType.bodyStrong)
                    .foregroundStyle(color)
            }
            HStack(alignment: .center, spacing: 16) {
                Text(text)
                    .font(PulseFonts.display(40, weight: 700))
                    .foregroundStyle(sky.ink)
                    .contentTransition(.numericText())
                dewScale(level: level)
            }
            Text(L10n.text("air_dew_hint"))
                .font(PulseType.caption)
                .foregroundStyle(sky.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(RadialGradient(colors: [color.opacity(0.22), .clear], center: .topTrailing, startRadius: 4, endRadius: 260))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(sky.leaf))
        }
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(color.opacity(0.35), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    /// Five segments from dry to oppressive; the marker slides to today's level.
    private func dewScale(level: AtmosphereViewState.DewLevel) -> some View {
        GeometryReader { proxy in
            let count = AtmosphereViewState.DewLevel.allCases.count
            let gap: CGFloat = 4
            let segment = (proxy.size.width - gap * CGFloat(count - 1)) / CGFloat(count)
            let target = (segment + gap) * CGFloat(level.rawValue) + segment / 2
            ZStack(alignment: .leading) {
                HStack(spacing: gap) {
                    ForEach(0..<count, id: \.self) { index in
                        Capsule()
                            .fill(dewColors[index].opacity(index == level.rawValue ? 1 : 0.28))
                            .frame(height: 8)
                    }
                }
                Circle()
                    .fill(sky.ink)
                    .frame(width: 16, height: 16)
                    .overlay(Circle().fill(dewColors[level.rawValue]).padding(4))
                    .shadow(color: dewColors[level.rawValue].opacity(0.8), radius: 8)
                    .offset(x: (shown ? target : 0) - 8)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 20)
    }

    // MARK: Small visuals

    private func trendArrow(_ trend: PressureTrendKind) -> some View {
        let angle: Double = switch trend {
        case .rising: -45
        case .falling: 45
        case .steady: 0
        }
        return Image(systemName: "arrow.right")
            .font(.system(size: 13, weight: .heavy))
            .foregroundStyle(trend == .falling ? sky.wait : sky.go)
            .rotationEffect(.degrees(shown ? angle : 0))
    }

    /// Needle points where the wind blows *to*, the way a flag would lean.
    private func compass(_ degrees: Double) -> some View {
        ZStack {
            Circle().strokeBorder(sky.rule, lineWidth: 1)
            ForEach(0..<4, id: \.self) { index in
                Capsule()
                    .fill(sky.inkSoft.opacity(0.5))
                    .frame(width: 1.5, height: 4)
                    .offset(y: -13)
                    .rotationEffect(.degrees(Double(index) * 90))
            }
            Image(systemName: "location.north.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(sky.go)
                .rotationEffect(.degrees(shown ? degrees + 180 : 0))
        }
        .frame(width: 34, height: 34)
        .accessibilityHidden(true)
    }

    private func cloudDots(_ cover: Double) -> some View {
        let lit = Int((cover * 10).rounded())
        return HStack(spacing: 4) {
            ForEach(0..<10, id: \.self) { index in
                Circle()
                    .fill(index < lit && shown ? sky.ink : sky.ink.opacity(0.12))
                    .frame(width: 6, height: 6)
                    .animation(.easeOut(duration: 0.25).delay(0.3 + Double(index) * 0.05), value: shown)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Sun and moon

    private var skyTile: some View {
        HStack(alignment: .center, spacing: 16) {
            if let sunrise = air.sunrise, let sunset = air.sunset {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.text("air_daylight").uppercased(with: L10n.locale))
                        .font(PulseType.label)
                        .tracking(1.2)
                        .foregroundStyle(sky.inkSoft)
                    SunArc(sunrise: sunrise, sunset: sunset, progressShown: shown)
                        .frame(height: 64)
                    HStack {
                        Text(time.string(from: sunrise))
                        Spacer()
                        Text(time.string(from: sunset))
                    }
                    .font(PulseType.data)
                    .foregroundStyle(sky.inkSoft)
                    if let length = air.daylightText {
                        Text(length)
                            .font(PulseType.caption)
                            .foregroundStyle(sky.ink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let phase = air.moonPhase {
                VStack(spacing: 10) {
                    Text(L10n.text("air_moon").uppercased(with: L10n.locale))
                        .font(PulseType.label)
                        .tracking(1.2)
                        .foregroundStyle(sky.inkSoft)
                    MoonDisc(fraction: phase.cycleFraction)
                        .frame(width: 54, height: 54)
                        .rotationEffect(.degrees(shown ? 0 : -40))
                        .scaleEffect(shown ? 1 : 0.6)
                    Text(L10n.text("moon_\(phase.rawValue)"))
                        .font(PulseType.caption)
                        .foregroundStyle(sky.inkSoft)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 96)
            }
        }
        .padding(16)
        .background(sky.leaf, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(sky.rule, lineWidth: 1))
    }

    private var time: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter
    }
}

/// A dotted half-arc from sunrise to sunset with the sun riding it to the current time.
private struct SunArc: View {
    let sunrise: Date
    let sunset: Date
    let progressShown: Bool

    @Environment(\.sky) private var sky

    private var progress: Double {
        let total = sunset.timeIntervalSince(sunrise)
        guard total > 0 else { return 0 }
        return min(max(Date.now.timeIntervalSince(sunrise) / total, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let radiusX = w / 2 - 8
            let radiusY = h - 10
            let center = CGPoint(x: w / 2, y: h - 2)
            let shownProgress = progressShown ? progress : 0
            let angle = Double.pi * (1 - shownProgress)
            let sun = CGPoint(x: center.x + radiusX * cos(angle), y: center.y - radiusY * sin(angle))

            ZStack {
                Path { path in
                    let steps = 48
                    for step in 0...steps {
                        let a = Double.pi * (1 - Double(step) / Double(steps))
                        let point = CGPoint(x: center.x + radiusX * cos(a), y: center.y - radiusY * sin(a))
                        step == 0 ? path.move(to: point) : path.addLine(to: point)
                    }
                }
                .stroke(sky.ink.opacity(0.3), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [0.1, 8]))

                Path { path in
                    path.move(to: CGPoint(x: 0, y: center.y))
                    path.addLine(to: CGPoint(x: w, y: center.y))
                }
                .stroke(sky.rule, lineWidth: 1)

                Circle()
                    .fill(sky.sun)
                    .frame(width: 14, height: 14)
                    .shadow(color: sky.sun.opacity(0.9), radius: 10)
                    .position(sun)
            }
            .animation(.spring(response: 1.4, dampingFraction: 0.8).delay(0.2), value: progressShown)
        }
        .accessibilityHidden(true)
    }
}

/// A moon drawn from its place in the cycle: a lit disc with a shadow disc sliding across it.
private struct MoonDisc: View {
    /// 0 new, 0.5 full.
    let fraction: Double

    @Environment(\.sky) private var sky

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let r = size.width / 2
            // Lit amount: 0 at new, 1 at full.
            let lit = 1 - abs(fraction - 0.5) * 2
            let waxing = fraction < 0.5

            context.fill(Circle().path(in: rect), with: .color(Color(white: 0.16)))
            var litLayer = context
            litLayer.clip(to: Circle().path(in: rect))
            litLayer.fill(Circle().path(in: rect), with: .color(Color(red: 0.96, green: 0.95, blue: 0.86)))
            // Shadow disc shifted by the lit amount, toward the dark side.
            let shift = CGFloat(lit) * 2 * r * (waxing ? -1 : 1)
            litLayer.fill(Circle().path(in: rect.offsetBy(dx: shift, dy: 0)), with: .color(Color(white: 0.16)))
        }
        .shadow(color: Color(red: 0.96, green: 0.95, blue: 0.86).opacity(0.25 + (1 - abs(fraction - 0.5) * 2) * 0.35), radius: 12)
        .accessibilityHidden(true)
    }
}
