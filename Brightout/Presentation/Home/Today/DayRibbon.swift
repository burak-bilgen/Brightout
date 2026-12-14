import SwiftUI

/// The next 24 hours as a dot-matrix display. Each column is an hour: how many dots are lit is the
/// temperature, their colour is how good the hour is for being outside, and the bottom row is rain.
/// The window the verdict points at is framed. Drag across it to read any hour; each hour ticks.
struct DayRibbon: View {
    let hours: [HourlyScoreItem]
    let window: (start: Date, end: Date)?
    @Binding var selectedIndex: Int?

    @Environment(\.sky) private var sky
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var litProgress: Double = 0
    @State private var releaseTask: Task<Void, Never>?

    private let rows = 9
    private let dot: CGFloat = 7.5
    private let rowGap: CGFloat = 4

    private var matrixHeight: CGFloat { CGFloat(rows) * (dot + rowGap) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { proxy in
                let slot = proxy.size.width / CGFloat(max(hours.count, 1))
                ZStack(alignment: .topLeading) {
                    windowFrame(slot: slot)
                    matrix(slot: slot)
                    if let selectedIndex, hours.indices.contains(selectedIndex) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(sky.ink, lineWidth: 1.5)
                            .frame(width: slot + 2, height: matrixHeight + dot + rowGap * 3 + 10)
                            .offset(x: slot * CGFloat(selectedIndex) - 1, y: -5)
                            .transition(.opacity)
                    }
                }
                .contentShape(Rectangle())
                .modifier(ScrubGesture(
                    onChanged: { x in select(at: x, slot: slot) },
                    onEnded: scheduleRelease
                ))
                .onTapGesture(coordinateSpace: .local) { location in
                    select(at: location.x, slot: slot)
                    scheduleRelease()
                }
            }
            .frame(height: matrixHeight + dot + rowGap * 3)

            hourLabels
        }
        .onAppear {
            if reduceMotion {
                litProgress = 1
            } else {
                withAnimation(.easeOut(duration: 1.1).delay(0.25)) { litProgress = 1 }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text("ribbon_accessibility_label"))
        .accessibilityValue(accessibilitySummary)
        .accessibilityAdjustableAction { direction in
            let current = selectedIndex ?? 0
            switch direction {
            case .increment: selectedIndex = min(current + 1, hours.count - 1)
            case .decrement: selectedIndex = max(current - 1, 0)
            @unknown default: break
            }
        }
    }

    private func matrix(slot: CGFloat) -> some View {
        DotMatrix(
            hours: hours,
            colors: hours.map { sky.signal(forScore: $0.score) },
            sky: sky,
            slot: slot,
            rows: rows,
            dot: dot,
            rowGap: rowGap,
            selected: selectedIndex,
            temperatureRange: temperatureRange,
            progress: litProgress
        )
        .frame(height: matrixHeight + dot + rowGap)
    }

    @ViewBuilder
    private func windowFrame(slot: CGFloat) -> some View {
        if let (startIndex, endIndex) = windowIndices {
            let x = slot * CGFloat(startIndex)
            let width = slot * CGFloat(endIndex - startIndex + 1)
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(sky.go.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(sky.go.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                )
                .frame(width: width * litProgress, height: matrixHeight + 6)
                .offset(x: x, y: -6)
        }
    }

    private var windowIndices: (Int, Int)? {
        guard let window else { return nil }
        let inside = hours.indices.filter { hours[$0].date >= window.start.addingTimeInterval(-1) && hours[$0].date < window.end }
        guard let first = inside.first, let last = inside.last else { return nil }
        return (first, last)
    }

    private var hourLabels: some View {
        GeometryReader { proxy in
            let slot = proxy.size.width / CGFloat(max(hours.count, 1))
            let now = L10n.text("ribbon_now").uppercased(with: L10n.locale)
            // The wide display face runs about 0.8 em per capital; keep hour labels clear of "now".
            let nowEnd = CGFloat(now.count) * 9.5 * 0.82 + 8
            ZStack(alignment: .topLeading) {
                Text(now)
                    .font(PulseFonts.display(9.5, weight: 700))
                    .foregroundStyle(sky.sun)
                    .fixedSize()
                    .position(x: max(slot / 2, nowEnd / 2 - 4), y: 7)

                ForEach(Array(hours.enumerated()), id: \.element.id) { index, hour in
                    let x = slot * (CGFloat(index) + 0.5)
                    if index > 0, hour.hour % 3 == 0, x - 8 > nowEnd {
                        Text(String(format: "%02d", hour.hour))
                            .font(PulseFonts.display(9.5, weight: 400))
                            .foregroundStyle(sky.inkSoft)
                            .fixedSize()
                            .position(x: x, y: 7)
                    }
                }
            }
        }
        .frame(height: 14)
        .allowsHitTesting(false)
    }

    private func select(at x: CGFloat, slot: CGFloat) {
        releaseTask?.cancel()
        let index = Int((x / slot).rounded(.down))
        let clamped = min(max(index, 0), hours.count - 1)
        if clamped != selectedIndex {
            HapticEngine.shared.selectionChanged()
            withAnimation(PulseMotion.snappy) { selectedIndex = clamped }
        }
    }

    /// Keep the picked hour on screen for a moment so it can be read, then return to now.
    private func scheduleRelease() {
        releaseTask?.cancel()
        releaseTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            withAnimation(PulseMotion.settle) { selectedIndex = nil }
        }
    }

    private var temperatureRange: ClosedRange<Double> {
        let temps = hours.map(\.temperatureCelsius)
        guard let low = temps.min(), let high = temps.max() else { return 0...1 }
        return (low - 1)...(high + 1)
    }

    private var accessibilitySummary: String {
        if let selectedIndex, hours.indices.contains(selectedIndex) {
            let h = hours[selectedIndex]
            return L10n.formatted("ribbon_accessibility_hour", String(format: "%02d:00", h.hour), h.temperatureText, h.score)
        }
        return L10n.text("ribbon_accessibility_hint")
    }
}

/// Drawn in one Canvas (24 × 10 dots would be 240 views). Animatable so the dots light up column by column.
private struct DotMatrix: View, Animatable {
    let hours: [HourlyScoreItem]
    let colors: [Color]
    let sky: SkyPalette
    let slot: CGFloat
    let rows: Int
    let dot: CGFloat
    let rowGap: CGFloat
    let selected: Int?
    let temperatureRange: ClosedRange<Double>
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { ctx, _ in
            let matrixHeight = CGFloat(rows) * (dot + rowGap)
            let span = max(temperatureRange.upperBound - temperatureRange.lowerBound, 1)
            for (index, hour) in hours.enumerated() {
                let ratio = (hour.temperatureCelsius - temperatureRange.lowerBound) / span
                let lit = max(1, Int((ratio * Double(rows - 1)).rounded()) + 1)
                let columnDelay = Double(index) / Double(max(hours.count, 1)) * 0.6
                let columnProgress = min(max((progress - columnDelay) / 0.4, 0), 1)
                let visibleLit = Int((Double(lit) * columnProgress).rounded())
                let x = slot * CGFloat(index) + (slot - dot) / 2
                let dimmed = selected != nil && selected != index
                let color = colors[index]

                for row in 0..<rows {
                    let y = CGFloat(rows - 1 - row) * (dot + rowGap)
                    let rect = CGRect(x: x, y: y, width: dot, height: dot)
                    let isLit = row < visibleLit
                    if isLit {
                        let alpha = (hour.isDaylight ? 1 : 0.62) * (dimmed ? 0.3 : 1)
                        if row == visibleLit - 1 && !dimmed {
                            ctx.fill(Path(ellipseIn: rect.insetBy(dx: -3, dy: -3)), with: .color(color.opacity(0.2)))
                        }
                        ctx.fill(Path(ellipseIn: rect), with: .color(color.opacity(alpha)))
                    } else {
                        ctx.fill(Path(ellipseIn: rect), with: .color(sky.ink.opacity(0.07)))
                    }
                }

                let rainRect = CGRect(x: x, y: matrixHeight + rowGap, width: dot, height: dot)
                let wet = hour.precipitationChance >= 0.08
                let rainAlpha = wet ? (0.25 + 0.75 * hour.precipitationChance) * columnProgress : 0.07
                ctx.fill(Path(roundedRect: rainRect, cornerRadius: 2),
                         with: .color((wet ? sky.rain : sky.ink).opacity(rainAlpha * (dimmed ? 0.4 : 1))))
            }
        }
    }
}

/// Horizontal drags scrub the hours; vertical ones are left to the page so it keeps scrolling.
private struct ScrubGesture: ViewModifier {
    let onChanged: (CGFloat) -> Void
    let onEnded: () -> Void

    /// iOS 17 only: decided on the first movement of each drag.
    @State private var dragIsScrub: Bool?

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(HorizontalScrubGesture(
                onChanged: { onChanged($0.x) },
                onEnded: onEnded
            ))
        } else {
            content.simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        if dragIsScrub == nil {
                            dragIsScrub = abs(value.translation.width) > abs(value.translation.height)
                        }
                        if dragIsScrub == true { onChanged(value.location.x) }
                    }
                    .onEnded { _ in
                        if dragIsScrub == true { onEnded() }
                        dragIsScrub = nil
                    }
            )
        }
    }
}
