import SwiftUI
import WizPathKit

/// Settings as the back page of the almanac: places, language, what the app has learned about you, and the small print.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sky) private var sky

    @Binding var homeLocation: SavedLocation?
    @Binding var workLocation: SavedLocation?
    @Binding var commuteModeRaw: String

    let onSave: () -> Void
    var onFeedbackTap: (() -> Void)?
    var onHealthConsentTap: (() -> Void)?
    var onResetLearning: (() -> Void)?
    var favoriteActivities: [ActivityType] = UserComfortProfile.defaultFavoriteActivities
    var onActivitiesChanged: (([ActivityType]) -> Void)?

    @State private var showHomePicker = false
    @State private var showWorkPicker = false
    @State private var appears = false
    @State private var languageCode = L10n.currentLanguageCode
    @State private var didResetLearning = false
    @State private var activities: [ActivityType]?
    @State private var showPaywall = false
    @Environment(PlusStore.self) private var store

    var body: some View {
        ZStack {
            PulseBackground()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 34) {
                    header
                        .pulseReveal(0, active: appears)

                    plusCard
                        .pulseReveal(1, active: appears)

                    section(1, L10n.text("settings_section_places")) {
                        VStack(spacing: 0) {
                            placeRow(location: homeLocation, isHome: true)
                            Rectangle().fill(sky.rule).frame(height: 1)
                            placeRow(location: workLocation, isHome: false)
                            if let home = homeLocation, let work = workLocation,
                               home.latitude == work.latitude, home.longitude == work.longitude {
                                Text(L10n.text("settings_same_home_work_warning"))
                                    .font(PulseType.caption)
                                    .foregroundStyle(sky.wait)
                                    .padding(.top, 8)
                            }
                        }
                        commuteModePicker
                    }
                    .pulseReveal(1, active: appears)

                    if let onActivitiesChanged {
                        section(2, L10n.text("settings_section_activities")) {
                            ActivityPicker(selected: activities ?? favoriteActivities) { activity in
                                var list = activities ?? favoriteActivities
                                if let index = list.firstIndex(of: activity) {
                                    guard list.count > 1 else { return }
                                    list.remove(at: index)
                                } else {
                                    list.append(activity)
                                }
                                activities = list
                                onActivitiesChanged(list)
                            }
                        }
                        .pulseReveal(2, active: appears)
                    }

                    section(3, L10n.text("settings_language")) {
                        HStack(spacing: 8) {
                            ForEach(AppLanguage.allCases, id: \.self) { language in
                                choice(
                                    title: language.localizedTitle,
                                    icon: nil,
                                    selected: languageCode == language.localeIdentifier
                                ) {
                                    L10n.configure(language: language)
                                    languageCode = L10n.currentLanguageCode
                                    NotificationCenter.default.post(name: .appLanguageDidChange, object: nil)
                                }
                            }
                        }
                    }
                    .pulseReveal(2, active: appears)

                    section(4, L10n.text("settings_section_you")) {
                        VStack(spacing: 0) {
                            if let onHealthConsentTap {
                                linkRow(icon: "heart.text.square", title: L10n.text("health_consent_title"), detail: L10n.text("settings_health_detail")) {
                                    onHealthConsentTap()
                                }
                                Rectangle().fill(sky.rule).frame(height: 1)
                            }
                            if let onResetLearning {
                                linkRow(
                                    icon: "arrow.counterclockwise",
                                    title: L10n.text("settings_reset_learning"),
                                    detail: didResetLearning ? L10n.text("settings_reset_learning_done") : L10n.text("settings_reset_learning_detail")
                                ) {
                                    HapticEngine.shared.warning()
                                    onResetLearning()
                                    withAnimation(PulseMotion.settle) { didResetLearning = true }
                                }
                            }
                        }
                    }
                    .pulseReveal(3, active: appears)

                    section(5, L10n.text("settings_section_about")) {
                        VStack(spacing: 0) {
                            if let onFeedbackTap {
                                linkRow(icon: "paperplane", title: L10n.text("feedback_sheet_title"), detail: L10n.text("settings_feedback_detail"), action: onFeedbackTap)
                                Rectangle().fill(sky.rule).frame(height: 1)
                            }
                            linkRow(icon: "hand.raised", title: L10n.text("settings_privacy_policy"), detail: "burak-bilgen.github.io/ForeWiz/privacy") {
                                if let url = URL(string: "https://burak-bilgen.github.io/ForeWiz/privacy/") {
                                    UIApplication.shared.open(url)
                                }
                            }
                        }
                        Text(versionText)
                            .font(PulseType.label)
                            .foregroundStyle(sky.inkSoft)
                    }
                    .pulseReveal(4, active: appears)
                }
                .padding(.horizontal, 22)
                .padding(.top, 20)
                .padding(.bottom, 40)
            }
        }
        .navigationBarHidden(true)
        .onAppear { withAnimation(PulseMotion.settle) { appears = true } }
        .sheet(isPresented: $showHomePicker) { locationPickerSheet(for: .home) }
        .sheet(isPresented: $showWorkPicker) { locationPickerSheet(for: .work) }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(L10n.text("settings_title"))
                .font(PulseType.display(30))
                .foregroundStyle(sky.ink)
            Spacer()
            Button {
                HapticEngine.shared.light()
                onSave()
                dismiss()
            } label: {
                Text(L10n.text("settings_done"))
                    .font(PulseType.bodyStrong)
                    .foregroundStyle(sky.paper)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(sky.sun, in: Capsule())
            }
            .buttonStyle(PulsePressStyle())
        }
    }

    private var plusCard: some View {
        Button {
            HapticEngine.shared.light()
            showPaywall = true
        } label: {
            HStack(spacing: 14) {
                WordmarkGlyph(size: 26, animated: false)
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.isPlus ? L10n.text("plus_active") : L10n.text("plus_settings_title"))
                        .font(PulseFonts.display(17, weight: 700))
                        .foregroundStyle(sky.paper)
                    Text(store.isPlus ? L10n.text("plus_settings_active_detail") : L10n.text("plus_settings_detail"))
                        .font(PulseType.caption)
                        .foregroundStyle(sky.paper.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(sky.paper)
            }
            .padding(18)
            .background(GrainGradient(colors: [Color(hex: "#D9FF4A"), Color(hex: "#7CF06B"), Color(hex: "#14C8A0")]))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(PulsePressStyle())
        .environment(\.sky, sky)
        .sheet(isPresented: $showPaywall) {
            PaywallView(reason: .settings)
                .environment(\.sky, sky)
                .darkSurface()
        }
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"
        return "FOREWIZ \(version) (\(build))"
    }

    private func section<Content: View>(_ index: Int, _ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            PulseSectionHeader(index: index, title: title)
            content()
        }
    }

    private var commuteModePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.text("settings_commute_mode").uppercased(with: L10n.locale))
                .font(PulseType.label)
                .tracking(1.2)
                .foregroundStyle(sky.inkSoft)
            HStack(spacing: 8) {
                ForEach(TravelMode.allCases, id: \.self) { mode in
                    choice(title: JourneyText.modeTitle(mode), icon: mode.symbolName, selected: commuteModeRaw == mode.rawValue) {
                        commuteModeRaw = mode.rawValue
                    }
                }
            }
        }
        .padding(.top, 6)
    }

    private func choice(title: String, icon: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticEngine.shared.selectionChanged()
            withAnimation(PulseMotion.snappy) { action() }
        } label: {
            VStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 17))
                }
                Text(title)
                    .font(PulseType.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(selected ? sky.paper : sky.ink)
            .frame(maxWidth: .infinity, minHeight: icon == nil ? 44 : 60)
            .background(selected ? sky.sun : sky.leaf, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(sky.rule, lineWidth: 1))
        }
        .buttonStyle(PulsePressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func placeRow(location: SavedLocation?, isHome: Bool) -> some View {
        linkRow(
            icon: isHome ? "house" : "briefcase",
            title: location?.name ?? L10n.text(isHome ? "commute_home_prompt" : "commute_work_prompt"),
            detail: location.map { $0.address.isEmpty ? L10n.text(isHome ? "settings_home" : "settings_work") : $0.address } ?? L10n.text("settings_place_empty"),
            trailingIcon: location == nil ? "plus" : "chevron.right"
        ) {
            if isHome { showHomePicker = true } else { showWorkPicker = true }
        }
    }

    private func linkRow(icon: String, title: String, detail: String, trailingIcon: String = "chevron.right", action: @escaping () -> Void) -> some View {
        Button {
            HapticEngine.shared.light()
            action()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 17))
                    .foregroundStyle(sky.ink)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(PulseType.bodyStrong).foregroundStyle(sky.ink).lineLimit(1)
                    Text(detail).font(PulseType.caption).foregroundStyle(sky.inkSoft).lineLimit(2)
                        .contentTransition(.opacity)
                }
                Spacer(minLength: 8)
                Image(systemName: trailingIcon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(sky.inkSoft)
            }
            .padding(.vertical, 14)
        }
        .buttonStyle(PulsePressStyle())
    }

    private func locationPickerSheet(for type: LocationType) -> some View {
        NavigationStack {
            ModernAddLocationView { location in
                var updated = location
                updated.locationType = type
                switch type {
                case .home: homeLocation = updated
                case .work: workLocation = updated
                case .other: break
                }
            }
        }
        .darkSurface()
    }
}
