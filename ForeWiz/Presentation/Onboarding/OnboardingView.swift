import SwiftUI
import WizPathKit

/// Three pages: what Brightout is, where you are, what you do outside.
/// Home and work are optional here and live in Settings for later.
struct OnboardingView: View {
    @Bindable var viewModel: OnboardingViewModel
    let existingProfile: UserComfortProfile
    let onCompleted: (UserComfortProfile) async throws -> Void

    @State private var page = 0
    @State private var isCompleting = false
    @State private var showCitySearchSheet = false
    @State private var languageRefreshID = UUID()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let sky = SkyPalette.make(phase: .dawn, mood: .clear)
    private let pageCount = 3

    var body: some View {
        ZStack {
            PulseBackground()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 22)
                    .padding(.top, 8)

                TabView(selection: $page) {
                    introPage.tag(0)
                    placePage.tag(1)
                    activitiesPage.tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(PulseMotion.settle, value: page)
                .id(languageRefreshID)

                bottomBar
                    .padding(.horizontal, 22)
                    .padding(.bottom, 12)
            }
        }
        .environment(\.sky, sky)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showCitySearchSheet) {
            ModernAddLocationView { location in
                viewModel.addManualLocation(location)
            }
            .darkSurface()
        }
        .onChange(of: viewModel.locationStatus) { _, new in
            if new == .authorized {
                HapticEngine.shared.success()
            } else if new == .denied || new == .restricted {
                HapticEngine.shared.warning()
            }
        }
        .onChange(of: viewModel.notificationStatus) { _, new in
            if new == .authorized || new == .provisional { HapticEngine.shared.success() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .appLanguageDidChange)) { _ in
            languageRefreshID = UUID()
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack {
            Wordmark(size: 22)
            Spacer()
            HStack(spacing: 4) {
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    let selected = viewModel.selectedLanguage == language
                    Button {
                        HapticEngine.shared.selectionChanged()
                        viewModel.selectLanguage(language)
                    } label: {
                        Text((language.localeIdentifier ?? "en").uppercased(with: L10n.locale))
                            .font(PulseType.label)
                            .foregroundStyle(selected ? sky.paper : sky.ink)
                            .frame(width: 38, height: 28)
                            .background(selected ? sky.sun : .clear, in: Capsule())
                    }
                    .buttonStyle(PulsePressStyle())
                    .accessibilityLabel(language.localizedTitle)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(3)
            .overlay(Capsule().stroke(sky.rule, lineWidth: 1))
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 18) {
            HStack(spacing: 6) {
                ForEach(0..<pageCount, id: \.self) { index in
                    Capsule()
                        .fill(index == page ? sky.ink : sky.rule)
                        .frame(width: index == page ? 22 : 7, height: 7)
                }
            }
            .animation(PulseMotion.snappy, value: page)

            if let error = viewModel.errorMessage {
                Text(error)
                    .font(PulseType.caption)
                    .foregroundStyle(sky.skip)
                    .multilineTextAlignment(.center)
            }

            Button(action: advance) {
                ZStack {
                    if isCompleting {
                        ProgressView().tint(sky.paper)
                    } else {
                        HStack(spacing: 10) {
                            Text(primaryTitle)
                                .font(PulseType.bodyStrong)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 14, weight: .semibold))
                        }
                    }
                }
                .foregroundStyle(sky.paper)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(sky.sun, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .opacity(primaryEnabled ? 1 : 0.35)
            }
            .buttonStyle(PulsePressStyle())
            .disabled(!primaryEnabled || isCompleting)
        }
    }

    private var primaryTitle: String {
        switch page {
        case 0: L10n.text("onboarding_begin")
        case 1: L10n.text("onboarding_next")
        default: L10n.text("onboarding_open_today")
        }
    }

    private var primaryEnabled: Bool {
        page != 1 || viewModel.canContinue
    }

    private func advance() {
        HapticEngine.shared.medium()
        if page < pageCount - 1 {
            page += 1
            return
        }
        guard !isCompleting else { return }
        isCompleting = true
        Task {
            do {
                try await onCompleted(viewModel.makeProfile())
            } catch {
                viewModel.setErrorMessage(AppError.persistenceFailed.userMessage)
                isCompleting = false
            }
        }
    }

    // MARK: Pages

    private var introPage: some View {
        VStack(alignment: .leading, spacing: 26) {
            Spacer(minLength: 10)
            Text(L10n.text("onboarding_kicker").uppercased(with: L10n.locale))
                .font(PulseType.label)
                .tracking(1.6)
                .foregroundStyle(sky.sun)
            Text(L10n.text("onboarding_headline"))
                .font(PulseType.display(34))
                .foregroundStyle(sky.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(L10n.text("onboarding_body"))
                .font(PulseFonts.text(20, weight: 460))
                .foregroundStyle(sky.inkSoft)
                .fixedSize(horizontal: false, vertical: true)

            DemoRibbon()
                .padding(.top, 8)

            VStack(alignment: .leading, spacing: 12) {
                promise("1", L10n.text("onboarding_promise_when"))
                promise("2", L10n.text("onboarding_promise_wear"))
                promise("3", L10n.text("onboarding_promise_learn"))
            }
            Spacer(minLength: 10)
        }
        .padding(.horizontal, 22)
    }

    private func promise(_ number: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(number)
                .font(PulseType.label)
                .monospacedDigit()
                .foregroundStyle(sky.sun)
                .frame(width: 14, alignment: .leading)
            Text(text)
                .font(PulseType.body)
                .foregroundStyle(sky.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var placePage: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                Text(L10n.text("onboarding_place_title"))
                    .font(PulseType.display(30))
                    .foregroundStyle(sky.ink)
                    .padding(.top, 30)
                Text(L10n.text("onboarding_place_body"))
                    .font(PulseType.body)
                    .foregroundStyle(sky.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 0) {
                    permissionRow(
                        icon: "location",
                        title: L10n.text("onboarding_location_title"),
                        detail: L10n.text("onboarding_location_detail"),
                        granted: viewModel.locationStatus == .authorized,
                        denied: viewModel.locationStatus == .denied || viewModel.locationStatus == .restricted,
                        action: viewModel.requestLocationPermission
                    )
                    Rectangle().fill(sky.rule).frame(height: 1)
                    permissionRow(
                        icon: "bell",
                        title: L10n.text("onboarding_notifications_title"),
                        detail: L10n.text("onboarding_notifications_detail"),
                        granted: viewModel.notificationStatus == .authorized || viewModel.notificationStatus == .provisional,
                        denied: viewModel.notificationStatus == .denied,
                        action: viewModel.requestNotificationPermission
                    )
                }

                let cities = viewModel.profile.savedLocations.filter { $0.id != "current-location" }
                Button {
                    HapticEngine.shared.light()
                    showCitySearchSheet = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                        Text(cities.isEmpty ? L10n.text("onboarding_pick_city") : cities.map(\.name).joined(separator: ", "))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Image(systemName: cities.isEmpty ? "plus" : "checkmark")
                            .foregroundStyle(cities.isEmpty ? sky.inkSoft : sky.go)
                    }
                    .font(PulseType.body)
                    .foregroundStyle(sky.ink)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 50)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(sky.rule, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                }
                .buttonStyle(PulsePressStyle())

                Text(L10n.text("onboarding_privacy_note"))
                    .font(PulseType.caption)
                    .foregroundStyle(sky.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 22)
        }
    }

    private func permissionRow(icon: String, title: String, detail: String, granted: Bool, denied: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticEngine.shared.light()
            action()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: granted ? icon + ".fill" : icon)
                    .font(.system(size: 18))
                    .foregroundStyle(granted ? sky.go : sky.ink)
                    .frame(width: 28)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(PulseType.bodyStrong).foregroundStyle(sky.ink)
                    Text(detail).font(PulseType.caption).foregroundStyle(sky.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text(granted ? L10n.text("onboarding_allowed") : denied ? L10n.text("onboarding_denied") : L10n.text("onboarding_allow"))
                    .font(PulseType.label)
                    .foregroundStyle(granted ? sky.go : denied ? sky.skip : sky.paper)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(granted || denied ? Color.clear : sky.ink, in: Capsule())
            }
            .padding(.vertical, 16)
        }
        .buttonStyle(PulsePressStyle())
        .disabled(granted || denied)
    }

    private var activitiesPage: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                Text(L10n.text("onboarding_activities_title"))
                    .font(PulseType.display(30))
                    .foregroundStyle(sky.ink)
                    .padding(.top, 30)
                Text(L10n.text("onboarding_activities_body"))
                    .font(PulseType.body)
                    .foregroundStyle(sky.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)

                ActivityPicker(
                    selected: viewModel.favoriteActivities,
                    toggle: viewModel.toggleActivity
                )
            }
            .padding(.horizontal, 22)
        }
    }
}

/// Grid of activities to follow. Shared by onboarding and Settings.
struct ActivityPicker: View {
    let selected: [ActivityType]
    let toggle: (ActivityType) -> Void

    @Environment(\.sky) private var sky

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(ActivityType.allCases.filter { $0 != .goingOutside }, id: \.self) { activity in
                let isOn = selected.contains(activity)
                Button {
                    HapticEngine.shared.selectionChanged()
                    withAnimation(PulseMotion.snappy) { toggle(activity) }
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: activity.iconName)
                            .font(.system(size: 22))
                            .symbolEffect(.bounce, value: isOn)
                        Text(activity.localizedTitle)
                            .font(PulseType.caption)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 6)
                    .foregroundStyle(isOn ? sky.paper : sky.ink)
                    .frame(maxWidth: .infinity, minHeight: 84)
                    .background(isOn ? sky.sun : sky.leaf, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(sky.rule, lineWidth: 1))
                }
                .buttonStyle(PulsePressStyle())
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

/// A sample day ribbon that draws itself in on the intro page, so the first thing a new user sees is the product's picture.
private struct DemoRibbon: View {
    @Environment(\.sky) private var sky
    @State private var shown = false
    private let scores = [40, 45, 52, 60, 72, 80, 86, 88, 84, 76, 62, 50, 44, 38, 35, 42]
    private let heights: [CGFloat] = [30, 34, 40, 48, 58, 66, 74, 78, 76, 70, 60, 50, 44, 38, 34, 32]

    var body: some View {
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(scores.indices, id: \.self) { i in
                Capsule()
                    .fill(sky.signal(forScore: scores[i]))
                    .frame(height: shown ? heights[i] : 4)
                    .animation(.spring(response: 0.6, dampingFraction: 0.7).delay(0.3 + Double(i) * 0.04), value: shown)
            }
        }
        .frame(height: 84, alignment: .bottom)
        .overlay(alignment: .bottomLeading) {
            GeometryReader { proxy in
                let slot = proxy.size.width / CGFloat(scores.count)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(sky.go.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .frame(width: shown ? slot * 6 : 0, height: 92)
                    .offset(x: slot * 4 - 2, y: -4)
                    .animation(.easeOut(duration: 0.6).delay(1.1), value: shown)
            }
        }
        .onAppear { shown = true }
        .accessibilityHidden(true)
    }
}

#Preview {
    OnboardingView(
        viewModel: OnboardingViewModel(
            locationRepository: MockLocationRepository(),
            notificationRepository: UserNotificationRepository()
        ),
        existingProfile: .default,
        onCompleted: { _ in }
    )
}
