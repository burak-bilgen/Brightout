import CoreText
import SwiftUI
import UIKit

// MARK: - Fonts

/// Unbounded (wide, geometric) speaks the verdict and the big numbers.
/// Bricolage Grotesque carries everything else. Both are SIL OFL 1.1, bundled under Resources/Fonts.
enum PulseFonts {
    private static let wghtAxis = 0x77676874 // 'wght'
    private static let opszAxis = 0x6F70737A // 'opsz'
    private static var registered = false

    static func registerIfNeeded() {
        guard !registered else { return }
        registered = true
        for name in ["Unbounded", "BricolageGrotesque"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func uiFont(family: String, size: CGFloat, weight: CGFloat, opticalSize: CGFloat? = nil) -> UIFont {
        registerIfNeeded()
        var variations: [Int: CGFloat] = [wghtAxis: weight]
        if let opticalSize { variations[opszAxis] = opticalSize }
        let descriptor = UIFontDescriptor(fontAttributes: [
            .family: family,
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): variations
        ])
        return UIFont(descriptor: descriptor, size: size)
    }

    static func display(_ size: CGFloat, weight: CGFloat = 700) -> Font {
        Font(uiFont(family: "Unbounded", size: UIFontMetrics.default.scaledValue(for: size), weight: weight))
    }

    static func text(_ size: CGFloat, weight: CGFloat = 420) -> Font {
        Font(uiFont(family: "Bricolage Grotesque", size: UIFontMetrics.default.scaledValue(for: size), weight: weight, opticalSize: min(max(size, 12), 96)))
    }
}

enum PulseType {
    static func display(_ size: CGFloat = 46) -> Font { PulseFonts.display(size, weight: 760) }
    static func displayLight(_ size: CGFloat = 46) -> Font { PulseFonts.display(size, weight: 300) }
    static func title(_ size: CGFloat = 22) -> Font { PulseFonts.text(size, weight: 680) }
    static let body: Font = PulseFonts.text(16, weight: 420)
    static let bodyStrong: Font = PulseFonts.text(16, weight: 640)
    static let caption: Font = PulseFonts.text(13.5, weight: 440)
    static let label: Font = PulseFonts.text(11.5, weight: 700)
    static let data: Font = PulseFonts.display(13, weight: 500)
}

enum PulseMotion {
    static let settle: Animation = .spring(response: 0.55, dampingFraction: 0.82)
    static let snappy: Animation = .spring(response: 0.28, dampingFraction: 0.72)
    static let page: Animation = .easeInOut(duration: 1.2)
}

// MARK: - Background

/// Slowly drifting blobs of coloured light over the black canvas, with film grain on top.
/// Colours come from the sky palette, so a stormy night and a clear morning feel different before you read a word.
struct PulseBackground: View {
    var intensity: Double = 1
    @Environment(\.sky) private var sky
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            sky.paper
            TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                Canvas { ctx, size in
                    ctx.addFilter(.blur(radius: 70))
                    let blobs: [(Color, CGFloat, CGFloat, CGFloat, Double)] = [
                        (sky.aura[0], 0.15, 0.05, 0.85, 0.00),
                        (sky.aura[1], 0.85, 0.12, 0.70, 1.70),
                        (sky.aura[2], 0.50, 0.38, 0.95, 3.10)
                    ]
                    for (color, bx, by, radius, phase) in blobs {
                        let dx = sin(t * 0.11 + phase) * 0.12
                        let dy = cos(t * 0.09 + phase * 1.3) * 0.06
                        let r = size.width * radius * 0.55
                        let center = CGPoint(x: size.width * (bx + dx), y: size.height * (by + dy))
                        let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                        ctx.fill(Path(ellipseIn: rect), with: .color(color.opacity(0.55 * intensity)))
                    }
                }
            }
            LinearGradient(colors: [.clear, sky.paper.opacity(0.85), sky.paper], startPoint: .top, endPoint: .init(x: 0.5, y: 0.62))
            Grain(opacity: 0.07)
        }
        .ignoresSafeArea()
        .animation(PulseMotion.page, value: sky)
    }
}

/// Static film grain. Drawn once into an image so it costs nothing per frame.
struct Grain: View {
    var opacity: Double = 0.08

    var body: some View {
        Image(uiImage: GrainTexture.image)
            .resizable(resizingMode: .tile)
            .opacity(opacity)
            .blendMode(.overlay)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private enum GrainTexture {
    static let image: UIImage = {
        let size = CGSize(width: 160, height: 160)
        let renderer = UIGraphicsImageRenderer(size: size)
        var generator = SystemRandomNumberGenerator()
        return renderer.image { ctx in
            for _ in 0..<5200 {
                let x = CGFloat.random(in: 0..<size.width, using: &generator)
                let y = CGFloat.random(in: 0..<size.height, using: &generator)
                let white = CGFloat.random(in: 0...1, using: &generator)
                ctx.cgContext.setFillColor(UIColor(white: white, alpha: 1).cgColor)
                ctx.cgContext.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
    }()
}

/// A gradient swatch with grain, used where a block should feel like a printed poster.
struct GrainGradient: View {
    let colors: [Color]
    var body: some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [colors.last?.opacity(0.9) ?? .clear, .clear], center: .bottomTrailing, startRadius: 10, endRadius: 260)
            Grain(opacity: 0.18)
        }
    }
}

// MARK: - Building blocks

/// Dark raised card with a hairline edge.
struct PulseCard<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content
    @Environment(\.sky) private var sky

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(sky.paperDeep.opacity(0.82), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(sky.rule, lineWidth: 1))
    }
}

/// "01  WHEN" heading: a numbered lime pill and a tracked label.
struct PulseSectionHeader: View {
    let index: Int
    let title: String
    var trailing: String?

    @Environment(\.sky) private var sky

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(String(format: "%02d", index))
                .font(PulseFonts.display(10, weight: 700))
                .foregroundStyle(sky.paper)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(sky.sun, in: Capsule())
            Text(title.uppercased(with: L10n.locale))
                .font(PulseType.label)
                .tracking(1.8)
                .foregroundStyle(sky.ink)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing.uppercased(with: L10n.locale))
                    .font(PulseType.label)
                    .tracking(1.2)
                    .foregroundStyle(sky.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct PulseChip: View {
    let text: String
    var systemImage: String?
    var tint: Color?

    @Environment(\.sky) private var sky

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint ?? sky.inkSoft)
            }
            Text(text)
                .font(PulseType.caption)
                .foregroundStyle(sky.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(sky.leaf, in: Capsule())
        .overlay(Capsule().stroke(sky.rule, lineWidth: 1))
    }
}

struct PulsePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .animation(PulseMotion.snappy, value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// Rises, un-blurs and fades in once, staggered by `order`.
struct PulseReveal: ViewModifier {
    let order: Int
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isActive ? 1 : 0)
            .blur(radius: isActive || reduceMotion ? 0 : 8)
            .offset(y: isActive || reduceMotion ? 0 : 28)
            .scaleEffect(isActive || reduceMotion ? 1 : 0.97, anchor: .top)
            .animation(PulseMotion.settle.delay(Double(order) * 0.06), value: isActive)
    }
}

extension View {
    func pulseReveal(_ order: Int, active: Bool) -> some View {
        modifier(PulseReveal(order: order, isActive: active))
    }

    /// Screens that predate Pulse (map, search, feedback) assume a dark surface. Pin them to dark.
    func darkSurface() -> some View {
        environment(\.colorScheme, .dark)
            .preferredColorScheme(.dark)
    }
}
