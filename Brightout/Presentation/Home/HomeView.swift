import SwiftUI
import SwiftData
import WizPathKit

struct HomeView: View {
    @Bindable var viewModel: HomeViewModel
    @Binding var savedLocations: [SavedLocation]
    @Binding var selectedLocationID: String

    let onRecommendationLoaded: (DailyRecommendation) -> Void
    let onLocationsChanged: ([SavedLocation], String) -> Void
    let journeyPlanner: JourneyPlanner?
    let currentLocation: () async throws -> LocationCoordinate
    let homeLocation: SavedLocation?
    let workLocation: SavedLocation?
    let commuteModeRaw: String
    let onSaveSettings: (SavedLocation?, SavedLocation?, String) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var showLocationPicker = false
    @State private var showSettings = false
    @State private var editingHomeLocation: SavedLocation?
    @State private var editingWorkLocation: SavedLocation?
    @State private var editingCommuteMode: String = TravelMode.car.rawValue
    @State private var contentReady = false
    @State private var journeyModel: JourneyViewModel?
    @State private var showFeedbackSheet = false
    @State private var showPaywall = false
    @State private var commuteBriefing: CommuteBriefing?
    @State private var commuteLoading = false
    @Environment(PlusStore.self) private var store

    private var sky: SkyPalette {
        guard case .loaded(let state) = viewModel.state else { return .fallback }
        let hours = state.hourlyScores
        let isDay = hours.first?.isDaylight ?? true
        var palette = SkyPalette.make(
            phase: isDay ? .day : .night,
            mood: SkyPalette.Mood(symbolName: state.currentWeather.symbolName)
        )
        if hours.count > 1, hours[0].isDaylight != hours[1].isDaylight {
            palette = SkyPalette.make(phase: hours[1].isDaylight ? .dawn : .dusk, mood: palette.mood)
        }
        #if DEBUG
        // `defaults write bilgenworks.forewiz.app debugSkyPhase day` previews other times of day in the simulator.
        if let raw = UserDefaults.standard.string(forKey: "debugSkyPhase"), let phase = SkyPalette.Phase(rawValue: raw) {
            let mood = UserDefaults.standard.string(forKey: "debugSkyMood").flatMap(SkyPalette.Mood.init(rawValue:)) ?? palette.mood
            palette = SkyPalette.make(phase: phase, mood: mood)
        }
        #endif
        return palette
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PulseBackground()

                content
            }
            .toolbar(.hidden, for: .navigationBar)
            .environment(\.sky, sky)
            .preferredColorScheme(sky.colorScheme)
            .animation(PulseMotion.page, value: sky)
            .task { viewModel.onAppear() }
            .onChange(of: scenePhase) { _, phase in
                // Back from Settings with location turned on: load again without making them tap.
                if phase == .active, viewModel.failedOnLocation, case .failed = viewModel.state {
                    Task { await viewModel.refresh() }
                }
            }
            .onAppear {
                withAnimation(PulseMotion.settle.delay(0.1)) { contentReady = true }
            }
            .sheet(isPresented: $showLocationPicker) {
                LocationPickerView(
                    savedLocations: $savedLocations,
                    selectedLocationID: $selectedLocationID,
                    onSelect: { location in Task { await viewModel.changeLocation(to: location) } },
                    onLocationsChanged: { locations in
                        onLocationsChanged(locations, selectedLocationID)
                        Task { await viewModel.savedLocationsDidChange(locations) }
                    }
                )
                .darkSurface()
            }
            .sheet(isPresented: $showFeedbackSheet) {
                FeedbackSheetView()
                    .darkSurface()
            }
            .sheet(isPresented: $showSettings) {
                NavigationStack {
                    SettingsView(
                        homeLocation: $editingHomeLocation,
                        workLocation: $editingWorkLocation,
                        commuteModeRaw: $editingCommuteMode,
                        onSave: {
                            HapticEngine.shared.success()
                            onSaveSettings(editingHomeLocation, editingWorkLocation, editingCommuteMode)
                            showSettings = false
                        },
                        onFeedbackTap: {
                            showSettings = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showFeedbackSheet = true }
                        },
                        onResetLearning: { Task { await viewModel.resetLearning() } },
                        favoriteActivities: viewModel.favoriteActivities,
                        onActivitiesChanged: { list in viewModel.scheduleFavoriteActivitiesUpdate(list) }
                    )
                }
            }
            .onChange(of: showSettings) { _, newValue in
                if newValue {
                    editingHomeLocation = homeLocation
                    editingWorkLocation = workLocation
                    editingCommuteMode = commuteModeRaw
                }
            }
            .fullScreenCover(item: $journeyModel) { model in
                JourneyView(model: model, onClose: { journeyModel = nil })
                    .environment(\.sky, sky)
                    .darkSurface()
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView(reason: .commute)
                    .environment(\.sky, sky)
                    .darkSurface()
            }
            .onChange(of: viewModel.state) { _, newState in
                if case .loaded(let state) = newState {
                    onRecommendationLoaded(state.recommendation)
                }
            }
            .task {
                await computeCommuteBriefing()
            }
            .onChange(of: homeLocation) { _, _ in
                Task { await computeCommuteBriefing() }
            }
            .onChange(of: workLocation) { _, _ in
                Task { await computeCommuteBriefing() }
            }
            .onChange(of: commuteModeRaw) { _, _ in
                Task { await computeCommuteBriefing() }
            }
            .onChange(of: store.isPlus) { _, _ in
                Task { await computeCommuteBriefing() }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            TodayLoadingView()
                .transition(.opacity)
        case .failed(let message):
            TodayErrorView(
                message: message,
                retry: { Task { await viewModel.refresh() } },
                pickCity: viewModel.failedOnLocation ? { showLocationPicker = true } : nil,
                openSettings: viewModel.failedOnLocation ? {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } : nil
            )
                .transition(.opacity)
        case .loaded(let state):
            TodayContent(
                state: state,
                locationName: viewModel.displayedLocationName,
                contentReady: contentReady,
                commuteBriefing: commuteBriefing,
                homeName: homeLocation?.name,
                workName: workLocation?.name,
                feltFeedbackGiven: viewModel.hasGivenFeelFeedbackToday,
                temperatureOffset: viewModel.temperatureOffset,
                isPlus: store.isPlus,
                commuteLoading: commuteLoading,
                refresh: { await viewModel.refresh() },
                onLocationTap: { showLocationPicker = true },
                onSettingsTap: { showSettings = true },
                onJourneyTap: { openJourney() },
                onUnlockPlus: { showPaywall = true },
                onEditLocations: { showSettings = true },
                onFeedback: { feedback in Task { await viewModel.recordFeedback(feedback) } }
            )
            // Clock times on the page are the place's, not the phone's: 09:00 in Yakutsk is Yakutsk's morning.
            .environment(\.timeZone, state.timeZone)
            .transition(.opacity)
        }
    }

    private func openJourney() {
        guard let journeyPlanner else { return }
        HapticEngine.shared.light()
        let quick = [homeLocation, workLocation].compactMap { $0 }
            + savedLocations.filter { $0.id != SavedLocation.currentLocation.id }
        var seen = Set<String>()
        journeyModel = JourneyViewModel(
            planner: journeyPlanner,
            mode: TravelMode(rawValue: commuteModeRaw) ?? .car,
            quickPlaces: quick.filter { seen.insert("\($0.latitude),\($0.longitude)").inserted },
            currentLocation: currentLocation
        )
    }

    /// The commute card is a Plus feature: it plans the real route, so it costs requests.
    private func computeCommuteBriefing() async {
        guard store.isPlus, let home = homeLocation, let work = workLocation, let journeyPlanner else {
            commuteBriefing = nil
            return
        }
        commuteLoading = true
        defer { commuteLoading = false }
        let service = DefaultCommuteRouteService(planner: journeyPlanner)
        commuteBriefing = await service.commuteBriefing(
            home: home,
            work: work,
            mode: TravelMode(rawValue: commuteModeRaw) ?? .car
        )
    }
}

#Preview {
    PreviewHomeView()
}

private struct PreviewHomeView: View {
    var body: some View {
        if let container = try? ModelContainer(for: UserPreferencesModel.self, WeatherSnapshotModel.self) {
            let modelContext = container.mainContext
            let preferencesRepo = SwiftDataPreferencesRepository(modelContext: modelContext)
            let weatherCacheRepo = SwiftDataWeatherCacheRepository(modelContext: modelContext)
            let dateProvider = SystemDateProvider()
            let activityEngine = DefaultActivityWindowScoringEngine()
            let outfitEngine = DefaultOutfitDecisionEngine()
            let weatherEngine = DefaultWeatherDecisionEngine(
                activityWindowScoringEngine: activityEngine,
                outfitDecisionEngine: outfitEngine
            )
            let factory = HomeViewStateFactory(
                dateProvider: dateProvider,
                activityWindowScoringEngine: activityEngine
            )
            HomeView(
                viewModel: HomeViewModel(
                    loadHomeRecommendationUseCase: DefaultLoadHomeRecommendationUseCase(
                        locationRepository: MockLocationRepository(),
                        weatherRepository: MockWeatherRepository(),
                        weatherCacheRepository: weatherCacheRepo,
                        preferencesRepository: preferencesRepo,
                        weatherDecisionEngine: weatherEngine,
                        dateProvider: dateProvider
                    ),
                    scheduleSmartNotificationsUseCase: DefaultScheduleSmartNotificationsUseCase(
                        notificationRepository: UserNotificationRepository(),
                        notificationPlanningEngine: DefaultNotificationPlanningEngine(),
                        dateProvider: dateProvider
                    ),
                    preferencesRepository: preferencesRepo,
                    homeViewStateFactory: factory
                ),
                savedLocations: .constant([]),
                selectedLocationID: .constant("current"),
                onRecommendationLoaded: { _ in },
                onLocationsChanged: { _, _ in },
                journeyPlanner: nil,
                currentLocation: { LocationCoordinate(latitude: 41.0, longitude: 29.0) },
                homeLocation: nil,
                workLocation: nil,
                commuteModeRaw: TravelMode.car.rawValue,
                onSaveSettings: { _, _, _ in }
            )
            .environment(PlusStore())
        } else {
            Text(L10n.text("preview_unavailable"))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
        }
    }
}
