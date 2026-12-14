import SwiftUI

// MARK: - Logo

/// The mark: a 3×3 dot matrix with a rising diagonal lit — a good window climbing out of a dull day.
/// It speaks the same dot language as the day ribbon. Lights up dot by dot when it appears.
struct WordmarkGlyph: View {
    var size: CGFloat = 24
    var animated: Bool = true
    @Environment(\.sky) private var sky
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0

    /// Row-major from the top-left. Lit: bottom-left → centre → top-right, plus the dot under the peak.
    private let litOrder: [Int: Int] = [6: 0, 4: 1, 2: 2, 5: 3]

    var body: some View {
        let dot = size / 4.2
        let gap = (size - dot * 3) / 2
        VStack(spacing: gap) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: gap) {
                    ForEach(0..<3, id: \.self) { column in
                        let index = row * 3 + column
                        let order = litOrder[index]
                        let isLit = order.map { $0 < step } ?? false
                        Circle()
                            .fill(isLit ? (index == 2 ? sky.sun : sky.ink) : sky.ink.opacity(0.18))
                            .frame(width: dot, height: dot)
                            .scaleEffect(isLit ? 1 : 0.8)
                            .shadow(color: index == 2 && isLit ? sky.sun.opacity(0.8) : .clear, radius: dot * 0.8)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .onAppear {
            guard animated, !reduceMotion else { step = 4; return }
            for i in 1...4 {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.55).delay(0.15 + Double(i) * 0.12)) { step = i }
            }
        }
    }
}

// MARK: - Text

/// Reveals text one character at a time: each letter rises, un-blurs and fades in.
struct StaggeredText: View {
    let text: String
    let font: Font
    let color: Color
    var tracking: CGFloat = 0
    var delay: Double = 0

    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Wrap on words so letters never split across lines.
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        WrappingHStack(spacing: 0, lineSpacing: 0) {
            ForEach(Array(words.enumerated()), id: \.offset) { wordIndex, word in
                let base = words.prefix(wordIndex).reduce(0) { $0 + $1.count + 1 }
                HStack(spacing: 0) {
                    ForEach(Array((word + (wordIndex < words.count - 1 ? " " : "")).enumerated()), id: \.offset) { charIndex, char in
                        Text(String(char))
                            .font(font)
                            .tracking(tracking)
                            .foregroundStyle(color)
                            .opacity(shown ? 1 : 0)
                            .offset(y: shown || reduceMotion ? 0 : 22)
                            .blur(radius: shown || reduceMotion ? 0 : 6)
                            .animation(
                                .spring(response: 0.5, dampingFraction: 0.7).delay(delay + Double(base + charIndex) * 0.025),
                                value: shown
                            )
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .onAppear { shown = true }
        .onChange(of: text) { _, _ in
            shown = false
            DispatchQueue.main.async { shown = true }
        }
    }
}

/// Minimal flow layout for words.
struct WrappingHStack: Layout {
    var spacing: CGFloat = 0
    var lineSpacing: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 {
                x = 0; y += lineHeight + lineSpacing; lineHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x)
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX; y += lineHeight + lineSpacing; lineHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

/// Counts a number up from zero when it first appears, then animates between values.
struct CountingText: View, Animatable {
    var value: Double
    let format: (Int) -> String

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(format(Int(value.rounded())))
    }
}

// MARK: - Weather particles

/// Weather drawn live inside a view: slanted rain streaks, drifting snow, slow sun rays or passing cloud puffs.
struct WeatherParticles: View {
    let mood: SkyPalette.Mood
    var color: Color = .black
    var density: Double = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 40, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                switch mood {
                case .wet, .storm:
                    let count = Int(46 * density)
                    for i in 0..<count {
                        let seed = Double(i) * 12.9898
                        let speed = 260 + (sin(seed) + 1) * 140
                        let x = (fract(sin(seed) * 43758.5) * (size.width + 80)) - 40
                        let y = (fract(t * speed / Double(size.height + 40) + fract(cos(seed) * 9.1)) * (size.height + 40)) - 20
                        let length = 10 + (cos(seed) + 1) * 7
                        var path = Path()
                        path.move(to: CGPoint(x: x, y: y))
                        path.addLine(to: CGPoint(x: x - length * 0.35, y: y + length))
                        ctx.stroke(path, with: .color(color.opacity(0.18 + 0.12 * fract(seed))), lineWidth: 1.4)
                    }
                    if mood == .storm, fract(t * 0.21) > 0.965 {
                        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.25)))
                    }
                case .snow:
                    for i in 0..<Int(38 * density) {
                        let seed = Double(i) * 7.31
                        let fall = fract(t * (0.04 + 0.03 * fract(seed)) + fract(seed * 3.7))
                        let x = fract(seed * 1.618) * size.width + sin(t * 0.8 + seed) * 12
                        let y = fall * (size.height + 20) - 10
                        let r = 1.5 + 2.5 * fract(seed * 5.3)
                        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)), with: .color(color.opacity(0.35)))
                    }
                case .clear:
                    // Slow rotating rays from the top-right corner.
                    let center = CGPoint(x: size.width * 0.92, y: -size.height * 0.05)
                    let rays = 14
                    for i in 0..<rays {
                        let angle = Double(i) / Double(rays) * .pi * 2 + t * 0.08
                        var path = Path()
                        path.move(to: center)
                        path.addLine(to: CGPoint(x: center.x + cos(angle - 0.05) * 900, y: center.y + sin(angle - 0.05) * 900))
                        path.addLine(to: CGPoint(x: center.x + cos(angle + 0.05) * 900, y: center.y + sin(angle + 0.05) * 900))
                        path.closeSubpath()
                        ctx.fill(path, with: .color(.white.opacity(0.07)))
                    }
                case .cloudy:
                    ctx.addFilter(.blur(radius: 18))
                    for i in 0..<5 {
                        let seed = Double(i) * 2.7
                        let x = fract(t * 0.012 * (1 + fract(seed)) + fract(seed)) * (size.width + 240) - 120
                        let y = size.height * (0.15 + 0.7 * fract(seed * 1.9))
                        let w = 120 + 80 * fract(seed * 3.3)
                        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: w * 0.45)), with: .color(.white.opacity(0.22)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func fract(_ x: Double) -> Double { x - floor(x) }
}

// MARK: - Interaction

/// Tilts content in 3D toward the finger while pressed, springs back flat on release, with a moving sheen.
struct TiltOnDrag: ViewModifier {
    var maxAngle: Double = 10
    @State private var tilt: CGSize = .zero
    @State private var pressing = false
    @State private var size: CGSize = .zero
    @State private var touchStart: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
            content
                .background(GeometryReader { proxy in
                    Color.clear
                        .onAppear { size = proxy.size }
                        .onChange(of: proxy.size) { _, new in size = new }
                })
                .overlay {
                    LinearGradient(
                        colors: [.white.opacity(0), .white.opacity(pressing ? 0.35 : 0), .white.opacity(0)],
                        startPoint: UnitPoint(x: 0.5 - tilt.width, y: 0),
                        endPoint: UnitPoint(x: 0.9 - tilt.width, y: 1)
                    )
                    .blendMode(.overlay)
                    .allowsHitTesting(false)
                }
                .rotation3DEffect(.degrees(Double(-tilt.height) * maxAngle), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                .rotation3DEffect(.degrees(Double(tilt.width) * maxAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                .scaleEffect(pressing ? 0.98 : 1)
                .modifier(TouchTracking(onChanged: touchMoved, onEnded: { touchStart = nil; release() }))
    }

    private func touchMoved(_ location: CGPoint) {
        guard !reduceMotion else { return }
        let start = touchStart ?? location
        touchStart = start
        // Once the finger travels, the touch is a scroll: let the card settle instead of following it.
        guard hypot(location.x - start.x, location.y - start.y) < 14 else {
            release()
            return
        }
        if !pressing { HapticEngine.shared.soft() }
        withAnimation(.interactiveSpring(response: 0.25, dampingFraction: 0.7)) {
            pressing = true
            tilt = CGSize(
                width: (location.x / max(size.width, 1)) - 0.5,
                height: (location.y / max(size.height, 1)) - 0.5
            )
        }
    }

    private func release() {
        guard pressing || tilt != .zero else { return }
        withAnimation(.spring(response: 0.6, dampingFraction: 0.45)) {
            pressing = false
            tilt = .zero
        }
    }
}

/// Follows a touch on the view without taking it from an enclosing scroll view.
private struct TouchTracking: ViewModifier {
    let onChanged: (CGPoint) -> Void
    let onEnded: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(PassiveTouchGesture(onChanged: onChanged, onEnded: onEnded))
        } else {
            content.simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { onChanged($0.location) }
                    .onEnded { _ in onEnded() }
            )
        }
    }
}

/// A burst of dots flying out from the centre, used to celebrate a tap.
struct DotBurst: View {
    let trigger: Int
    let colors: [Color]

    @State private var progress: Double = 1

    var body: some View {
        Canvas { ctx, size in
            guard progress < 1 else { return }
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            for i in 0..<18 {
                let angle = Double(i) / 18 * .pi * 2 + Double(trigger)
                let distance = 18 + progress * 70 * (0.7 + 0.3 * sin(Double(i) * 3.1))
                let r = 4 * (1 - progress)
                let p = CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                         with: .color(colors[i % colors.count].opacity(1 - progress)))
            }
        }
        .modifier(BurstProgress(progress: progress))
        .allowsHitTesting(false)
        .onChange(of: trigger) { _, _ in
            progress = 0
            withAnimation(.easeOut(duration: 0.8)) { progress = 1 }
        }
    }
}

/// Lets Canvas redraw on every animation frame of `progress`.
private struct BurstProgress: ViewModifier, Animatable {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    func body(content: Content) -> some View { content }
}

extension View {
    func tiltOnDrag(maxAngle: Double = 10) -> some View {
        modifier(TiltOnDrag(maxAngle: maxAngle))
    }

    /// Cards grow into place as they scroll in and shrink and fade as they leave.
    func scrollPop() -> some View {
        scrollTransition(.interactive.threshold(.visible(0.35)), axis: .vertical) { content, phase in
            content
                .scaleEffect(phase.isIdentity ? 1 : 0.94)
                .opacity(phase.isIdentity ? 1 : 0.55)
                .blur(radius: phase.isIdentity ? 0 : 1.5)
                .rotation3DEffect(.degrees(phase.value * -8), axis: (x: 1, y: 0, z: 0))
        }
    }
}
