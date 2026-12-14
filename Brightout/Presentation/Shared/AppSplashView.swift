import SwiftUI

/// Shown for the moment it takes to build the app's dependencies.
/// Same canvas and glyph as the home page, so launch flows straight into it.
struct AppSplashView: View {
    var body: some View {
        ZStack {
            PulseBackground()
            WordmarkGlyph(size: 56)
        }
        .environment(\.sky, .make(phase: .dawn, mood: .clear))
        .preferredColorScheme(.dark)
    }
}
