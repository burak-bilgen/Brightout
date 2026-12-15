import MapKit
import SwiftUI
import WizPathKit

/// Weather along a route, at the time you will actually be at each point,
/// and whether waiting a little would make the trip better.
struct JourneyView: View {
    @Bindable var model: JourneyViewModel
    let onClose: () -> Void

    @Environment(\.sky) private var sky
    @Environment(PlusStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var showPaywall = false
    /// The screen the map is drawn on, so a route can be fitted between the top bar and the panel.
    @State private var screen = Screen()
    @FocusState private var searchFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            let _ = updateScreen(proxy)
            ZStack(alignment: .top) {
                map
                    .ignoresSafeArea()

                LinearGradient(colors: [sky.paper.opacity(0.85), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 140)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                    Spacer(minLength: 0)
                    panel
                        .frame(height: panelHeight(in: proxy.size.height))
                }
            }
        }
        .animation(PulseMotion.settle, value: model.phase)
        .onChange(of: model.selectedRouteID) { _, _ in frameRoute() }
        .onChange(of: model.plan) { _, _ in frameRoute() }
        .sheet(isPresented: $showPaywall) {
            PaywallView(reason: .journey)
                .darkSurface()
        }
        .onAppear {
            model.allowsLaterDepartures = store.isPlus
            if model.phase == .choosing { searchFocused = true }
        }
        .onChange(of: store.isPlus) { _, isPlus in model.allowsLaterDepartures = isPlus }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refreshTrip() } }
        }
        .task {
            await model.locate()
            // MapKit drops a camera change made before the map has drawn once.
            try? await Task.sleep(for: .milliseconds(250))
            centerOnOrigin()
        }
    }

    private func panelHeight(in height: CGFloat) -> CGFloat {
        switch model.phase {
        case .choosing: height * 0.8
        case .planning: 220
        case .planned: height * 0.6
        case .failed: 260
        }
    }

    // MARK: Map

    private func centerOnOrigin() {
        guard model.plan == nil, let origin = model.origin else { return }
        let center = CLLocationCoordinate2D(latitude: origin.latitude, longitude: origin.longitude)
        withAnimation(.easeInOut(duration: 0.6)) {
            camera = .region(MKCoordinateRegion(center: center, latitudinalMeters: 8_000, longitudinalMeters: 8_000))
        }
    }

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()

            if let plan = model.plan {
                ForEach(plan.routes.filter { $0.id != model.selectedRoute?.id }) { route in
                    MapPolyline(coordinates: route.route.coordinates.map(\.clLocation))
                        .stroke(sky.ink.opacity(0.28), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }
            }

            if let route = model.selectedRoute, let assessment = model.assessment {
                ForEach(Array(JourneyGeometry.stretches(route: route, assessment: assessment).enumerated()), id: \.offset) { _, stretch in
                    MapPolyline(coordinates: stretch.coordinates)
                        .stroke(color(forScore: stretch.score), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                }

                ForEach(Array(JourneyGeometry.hazardMarks(assessment).enumerated()), id: \.offset) { _, mark in
                    Annotation("", coordinate: mark.coordinate, anchor: .center) {
                        Image(systemName: JourneyText.hazardSymbol(mark.hazard.kind))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(sky.paper)
                            .frame(width: 28, height: 28)
                            .background(mark.hazard.level == .danger ? sky.skip : sky.wait, in: Circle())
                            .overlay(Circle().strokeBorder(sky.paper.opacity(0.6), lineWidth: 2))
                    }
                    .annotationTitles(.hidden)
                }
            }

            if let destination = model.destination {
                Annotation(destination.name, coordinate: destination.coordinate.clLocation, anchor: .center) {
                    Circle()
                        .fill(sky.sun)
                        .frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(sky.paper, lineWidth: 3))
                        .shadow(color: sky.sun.opacity(0.9), radius: 10)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .environment(\.colorScheme, .dark)
        .mapControls { }
    }

    private struct Screen: Equatable {
        var size: CGSize = .zero
        var insets = EdgeInsets()
    }

    private func updateScreen(_ proxy: GeometryProxy) {
        let current = Screen(size: proxy.size, insets: proxy.safeAreaInsets)
        guard current != screen else { return }
        DispatchQueue.main.async { screen = current }
    }

    /// Fits the selected route into the part of the map that is not covered:
    /// below the top bar and above the panel.
    private func frameRoute() {
        guard let route = model.selectedRoute else { return }
        let points = route.route.coordinates.map { MKMapPoint($0.clLocation) }
        guard let first = points.first else { return }
        var rect = MKMapRect(origin: first, size: MKMapSize(width: 0, height: 0))
        for point in points.dropFirst() {
            rect = rect.union(MKMapRect(origin: point, size: MKMapSize(width: 0, height: 0)))
        }

        let width = screen.size.width
        let fullHeight = screen.size.height + screen.insets.top + screen.insets.bottom
        guard width > 0, fullHeight > 0 else {
            withAnimation(.easeInOut(duration: 1.0)) { camera = .rect(rect.insetBy(dx: -rect.width * 0.3, dy: -rect.height * 0.3)) }
            return
        }
        let topCovered = screen.insets.top + 80
        let bottomCovered = panelHeight(in: screen.size.height) + screen.insets.bottom
        let visibleHeight = max(fullHeight - topCovered - bottomCovered, 120)
        let margin: CGFloat = 28

        // Map points per screen point, so the route fills the visible box with a margin.
        let routeWidth = max(rect.width, 400)
        let routeHeight = max(rect.height, 400)
        let scale = max(routeWidth / Double(width - margin * 2), routeHeight / Double(visibleHeight - margin * 2))

        let cameraWidth = Double(width) * scale
        let cameraHeight = Double(fullHeight) * scale
        let centerY = Double(topCovered + visibleHeight / 2) * scale
        let cameraRect = MKMapRect(
            x: rect.midX - cameraWidth / 2,
            y: rect.midY - centerY,
            width: cameraWidth,
            height: cameraHeight
        )
        withAnimation(.easeInOut(duration: 1.0)) {
            camera = .rect(cameraRect)
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(sky.ink)
                    .frame(width: 42, height: 42)
                    .background(sky.paperDeep.opacity(0.9), in: Circle())
                    .overlay(Circle().strokeBorder(sky.rule, lineWidth: 1))
            }
            .buttonStyle(PulsePressStyle())
            .accessibilityLabel(L10n.text("settings_done"))

            Spacer()

            HStack(spacing: 8) {
                Image(systemName: "point.topright.arrow.triangle.backward.to.point.bottomleft.scurvepath")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(sky.sun)
                Text(L10n.text("journey_title"))
                    .font(PulseFonts.display(14, weight: 700))
                    .foregroundStyle(sky.ink)
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(sky.paperDeep.opacity(0.9), in: Capsule())
            .overlay(Capsule().strokeBorder(sky.rule, lineWidth: 1))

            Spacer()

            Color.clear.frame(width: 42, height: 42)
        }
    }

    // MARK: Panel

    private var panel: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(sky.ink.opacity(0.2))
                .frame(width: 38, height: 5)
                .padding(.top, 10)
                .padding(.bottom, 6)

            Group {
                switch model.phase {
                case .choosing:
                    choosing
                case .planning:
                    planning
                case .planned:
                    planned
                case .failed(let message):
                    failed(message)
                }
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34, style: .continuous)
                .fill(sky.paper.opacity(0.97))
                .overlay(
                    UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34, style: .continuous)
                        .strokeBorder(sky.rule, lineWidth: 1)
                )
                .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: Choosing

    private var choosing: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Text(L10n.text("journey_where_to"))
                    .font(PulseType.display(32))
                    .foregroundStyle(sky.ink)

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(sky.sun)
                    TextField(L10n.text("journey_search_placeholder"), text: $model.query)
                        .font(PulseType.body)
                        .foregroundStyle(sky.ink)
                        .tint(sky.sun)
                        .focused($searchFocused)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !model.query.isEmpty {
                        Button { model.query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(sky.inkSoft)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 52)
                .background(sky.paperDeep, in: Capsule())
                .overlay(Capsule().strokeBorder(searchFocused ? sky.sun : sky.rule, lineWidth: searchFocused ? 1.5 : 1))

                modePicker

                if model.query.count < 2, !model.quickPlaces.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L10n.text("journey_your_places").uppercased(with: L10n.locale))
                            .font(PulseType.label)
                            .tracking(1.2)
                            .foregroundStyle(sky.inkSoft)
                        ForEach(Array(model.quickPlaces.enumerated()), id: \.element.id) { index, place in
                            resultRow(icon: "mappin", title: place.name, subtitle: place.address) {
                                searchFocused = false
                                Task { await model.choose(place) }
                            }
                            .pulseReveal(index, active: true)
                        }
                    }
                }

                ForEach(Array(model.search.results.enumerated()), id: \.offset) { index, result in
                    resultRow(icon: "mappin.and.ellipse", title: result.title, subtitle: result.subtitle) {
                        searchFocused = false
                        Task { await model.choose(result) }
                    }
                    .pulseReveal(index, active: true)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var modePicker: some View {
        HStack(spacing: 8) {
            ForEach(TravelMode.allCases) { mode in
                let selected = model.mode == mode
                Button {
                    HapticEngine.shared.selectionChanged()
                    Task { await model.setMode(mode) }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: mode.symbolName)
                            .font(.system(size: 13, weight: .bold))
                        Text(JourneyText.modeTitle(mode))
                            .font(PulseFonts.text(14, weight: 620))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(selected ? sky.paper : sky.ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(selected ? sky.sun : sky.leaf, in: Capsule())
                    .overlay(Capsule().strokeBorder(selected ? .clear : sky.rule, lineWidth: 1))
                }
                .buttonStyle(PulsePressStyle())
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func resultRow(icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(sky.ink)
                    .frame(width: 34, height: 34)
                    .background(sky.leaf, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(PulseType.bodyStrong)
                        .foregroundStyle(sky.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(PulseType.caption)
                            .foregroundStyle(sky.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(sky.inkSoft)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(PulsePressStyle())
    }

    // MARK: Planning

    private var planning: some View {
        VStack(spacing: 18) {
            ScanningDots()
                .frame(height: 40)
            VStack(spacing: 6) {
                Text(L10n.text("journey_reading_route"))
                    .font(PulseType.bodyStrong)
                    .foregroundStyle(sky.ink)
                if let destination = model.destination {
                    Text(destination.name)
                        .font(PulseType.caption)
                        .foregroundStyle(sky.inkSoft)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }

    // MARK: Failed

    private func failed(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.text("error_headline"))
                .font(PulseType.display(24))
                .foregroundStyle(sky.ink)
            Text(message)
                .font(PulseType.body)
                .foregroundStyle(sky.inkSoft)
            HStack(spacing: 10) {
                pillButton(L10n.text("action_try_again"), filled: true) { Task { await model.retry() } }
                pillButton(L10n.text("journey_change_destination"), filled: false) { model.reset() }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Planned

    private var planned: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                if let destination = model.destination {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(destination.name)
                                .font(PulseType.display(22))
                                .foregroundStyle(sky.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            if !destination.subtitle.isEmpty {
                                Text(destination.subtitle)
                                    .font(PulseType.caption)
                                    .foregroundStyle(sky.inkSoft)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 12)
                        Button {
                            HapticEngine.shared.light()
                            model.reset()
                            searchFocused = true
                        } label: {
                            Text(L10n.text("journey_change"))
                                .font(PulseType.bodyStrong)
                                .foregroundStyle(sky.ink)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(sky.leaf, in: Capsule())
                                .overlay(Capsule().strokeBorder(sky.rule, lineWidth: 1))
                                .fixedSize()
                        }
                        .buttonStyle(PulsePressStyle())
                    }
                }

                modePicker

                if let route = model.selectedRoute, let assessment = model.assessment {
                    JourneyPoster(route: route, assessment: assessment, isNow: model.selectedDeparture == 0)
                        .pulseReveal(0, active: true)

                    departureSection(route)
                        .pulseReveal(1, active: true)

                    if let plan = model.plan, plan.routes.count > 1 {
                        routesSection(plan)
                            .pulseReveal(2, active: true)
                    }

                    timelineSection(assessment)
                        .pulseReveal(3, active: true)

                    tripButton
                        .pulseReveal(4, active: true)

                    Text(L10n.text("journey_footnote"))
                        .font(PulseType.caption)
                        .foregroundStyle(sky.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 34)
        }
    }

    private func sectionLabel(_ text: String, trailing: String? = nil) -> some View {
        HStack {
            Text(text.uppercased(with: L10n.locale))
                .font(PulseType.label)
                .tracking(1.2)
                .foregroundStyle(sky.inkSoft)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(PulseType.label)
                    .foregroundStyle(sky.sun)
            }
        }
    }

    // When to leave: a dot column per departure slot, height = how good the trip would be.
    private func departureSection(_ route: PlannedRoute) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel(L10n.text("journey_when_to_leave"), trailing: store.isPlus ? nil : "PLUS")
            ZStack {
                DepartureStrip(
                    options: route.options,
                    selected: store.isPlus ? $model.selectedDeparture : .constant(0),
                    best: bestIndex(route)
                )
                .blur(radius: store.isPlus ? 0 : 6)
                .allowsHitTesting(store.isPlus)

                if !store.isPlus {
                    Button {
                        HapticEngine.shared.light()
                        showPaywall = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 12, weight: .bold))
                            Text(L10n.text("journey_unlock_when"))
                                .font(PulseType.bodyStrong)
                        }
                        .foregroundStyle(sky.paper)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(sky.sun, in: Capsule())
                        .shadow(color: sky.sun.opacity(0.4), radius: 14)
                    }
                    .buttonStyle(PulsePressStyle())
                }
            }
        }
    }

    private func bestIndex(_ route: PlannedRoute) -> Int? {
        if case .leaveAt(let date, _) = route.advice {
            return route.options.firstIndex { $0.departure == date }
        }
        return nil
    }

    private func routesSection(_ plan: JourneyPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel(L10n.text("journey_routes"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(plan.routes) { route in
                        let selected = route.id == model.selectedRoute?.id
                        let option = route.options[min(model.selectedDeparture, route.options.count - 1)]
                        Button {
                            HapticEngine.shared.selectionChanged()
                            withAnimation(PulseMotion.snappy) { model.selectedRouteID = route.id }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Circle().fill(color(forScore: option.score)).frame(width: 8, height: 8)
                                    Text(JourneyText.durationText(minutes: Int(route.route.expectedTravelTime / 60)))
                                        .font(PulseFonts.display(15, weight: 650))
                                }
                                Text(route.route.name.isEmpty ? JourneyText.distanceText(meters: route.route.distanceMeters) : route.route.name)
                                    .font(PulseType.caption)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .foregroundStyle(selected ? sky.ink : sky.inkSoft)
                            }
                            .foregroundStyle(sky.ink)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(width: 150, alignment: .leading)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .background(selected ? sky.paperDeep : sky.leaf, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(selected ? sky.sun : sky.rule, lineWidth: selected ? 1.5 : 1))
                        }
                        .buttonStyle(PulsePressStyle())
                    }
                }
                // Equal-height cards even when one street name wraps to two lines.
                .fixedSize(horizontal: false, vertical: true)
            }
            // Cards slide out to the screen edge instead of being cut at the panel's margin.
            .scrollClipDisabled()
        }
    }

    private func timelineSection(_ assessment: JourneyAssessment) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel(L10n.text("journey_on_the_way"))
            VStack(spacing: 0) {
                ForEach(Array(assessment.outlooks.enumerated()), id: \.offset) { index, outlook in
                    TimelineRow(
                        outlook: outlook,
                        isFirst: index == 0,
                        isLast: index == assessment.outlooks.count - 1,
                        color: color(forScore: outlook.score)
                    )
                }
            }
        }
    }

    private var tripButton: some View {
        let active = model.activeActivityID != nil
        return Button {
            guard store.isPlus else {
                showPaywall = true
                return
            }
            Task { await model.toggleTrip() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: active ? "stop.fill" : (store.isPlus ? "location.north.line.fill" : "lock.fill"))
                    .font(.system(size: 14, weight: .bold))
                Text(active ? L10n.text("journey_end_trip") : L10n.text("journey_start_trip"))
                    .font(PulseType.bodyStrong)
            }
            .foregroundStyle(active ? sky.ink : sky.paper)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(active ? sky.leaf : sky.ink, in: Capsule())
            .overlay(Capsule().strokeBorder(active ? sky.rule : .clear, lineWidth: 1))
        }
        .buttonStyle(PulsePressStyle())
        .disabled(!model.canStartTrip && !active)
    }

    private func pillButton(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(PulseType.bodyStrong)
                .foregroundStyle(filled ? sky.paper : sky.ink)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(filled ? sky.sun : sky.leaf, in: Capsule())
                .overlay(Capsule().strokeBorder(filled ? .clear : sky.rule, lineWidth: 1))
        }
        .buttonStyle(PulsePressStyle())
    }

    private func color(forScore score: Int?) -> Color {
        guard let score else { return sky.ink.opacity(0.35) }
        return sky.signal(forScore: score)
    }
}

// MARK: - Poster

private struct JourneyPoster: View {
    let route: PlannedRoute
    let assessment: JourneyAssessment
    let isNow: Bool

    @Environment(\.sky) private var sky
    private let ink = Color(hex: "#0B0B0D")

    /// When a later slot is picked, the poster speaks about that departure.
    private var advice: JourneyAdvice {
        if isNow { return route.advice }
        guard let score = assessment.score else { return .unknown }
        return score >= 45 ? .goNow : .rough
    }

    private var signal: String { JourneyText.signal(for: advice, score: assessment.score) }

    private var gradient: [Color] {
        switch signal {
        case "go": [Color(hex: "#D9FF4A"), Color(hex: "#7CF06B"), Color(hex: "#14C8A0")]
        case "skip": [Color(hex: "#FF6B8B"), Color(hex: "#E23D8F"), Color(hex: "#6C2BFF")]
        default: [Color(hex: "#FFD23F"), Color(hex: "#FF9A2E"), Color(hex: "#FF5B3A")]
        }
    }

    private var headline: String {
        isNow ? JourneyText.headline(for: route.advice) : L10n.formatted("journey_leaving_at", JourneyText.time(assessment.departure))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(headline)
                .font(PulseType.display(28))
                .foregroundStyle(ink)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
            Text(JourneyText.detail(
                advice: advice,
                hazards: assessment.hazards,
                travelMinutes: Int(route.route.expectedTravelTime / 60),
                mode: route.mode
            ))
            .font(PulseType.body)
            .foregroundStyle(ink.opacity(0.72))
            .fixedSize(horizontal: false, vertical: true)

            Rectangle().fill(ink.opacity(0.14)).frame(height: 1)

            HStack(alignment: .top) {
                stat(L10n.text("journey_stat_time"), JourneyText.durationText(minutes: Int(route.route.expectedTravelTime / 60)))
                Spacer()
                stat(L10n.text("journey_stat_distance"), JourneyText.distanceText(meters: route.route.distanceMeters))
                Spacer()
                stat(L10n.text("journey_stat_arrive"), JourneyText.time(assessment.arrival))
            }

            if !assessment.hazards.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(assessment.hazards, id: \.self) { hazard in
                            HStack(spacing: 5) {
                                Image(systemName: JourneyText.hazardSymbol(hazard.kind))
                                    .font(.system(size: 11, weight: .bold))
                                Text(JourneyText.hazardTitle(hazard.kind))
                                    .font(PulseFonts.text(13, weight: 640))
                            }
                            .foregroundStyle(hazard.level == .danger ? Color.white : ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(hazard.level == .danger ? ink : ink.opacity(0.1), in: Capsule())
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GrainGradient(colors: gradient))
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: gradient[1].opacity(0.35), radius: 22, y: 10)
        .animation(PulseMotion.settle, value: signal)
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased(with: L10n.locale))
                .font(PulseFonts.text(10.5, weight: 700))
                .tracking(1)
                .foregroundStyle(ink.opacity(0.55))
            Text(value)
                .font(PulseFonts.display(17, weight: 650))
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

// MARK: - Departure strip

/// Thirteen departure slots as dot columns. Tall and green is a good time to leave.
private struct DepartureStrip: View {
    let options: [JourneyAssessment]
    @Binding var selected: Int
    let best: Int?

    @Environment(\.sky) private var sky
    @State private var shown = false
    private let rows = 6

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                let lit = option.score.map { max(1, Int((Double($0) / 100 * Double(rows)).rounded())) } ?? 0
                let color = option.score.map { sky.signal(forScore: $0) } ?? sky.ink.opacity(0.3)
                Button {
                    HapticEngine.shared.selectionChanged()
                    withAnimation(PulseMotion.snappy) { selected = index }
                } label: {
                    VStack(spacing: 4) {
                        if index == best {
                            Image(systemName: "star.fill")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(sky.sun)
                        }
                        ForEach((0..<rows).reversed(), id: \.self) { row in
                            Circle()
                                .fill(row < lit && shown ? color : sky.ink.opacity(0.08))
                                .frame(width: 7, height: 7)
                                .animation(.spring(response: 0.4, dampingFraction: 0.7).delay(Double(index) * 0.03 + Double(row) * 0.02), value: shown)
                        }
                        // The label sits in an overlay so a long time ("23:45") never widens its column
                        // and pushes the strip, and the whole panel, past the screen edge.
                        Color.clear
                            .frame(height: 12)
                            .overlay(alignment: index == 0 ? .leading : .center) {
                                Text(index == 0 ? L10n.text("ribbon_now") : label(option.departure))
                                    .font(PulseFonts.display(9, weight: index == selected ? 700 : 500))
                                    .foregroundStyle(index == selected ? sky.sun : sky.inkSoft)
                                    .fixedSize()
                                    .opacity(showsLabel(at: index) ? 1 : 0)
                            }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(index == selected ? sky.sun.opacity(0.8) : .clear, lineWidth: 1.5)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(index == 0 ? L10n.text("ribbon_now") : label(option.departure))
                .accessibilityValue(option.score.map { "\($0)" } ?? "–")
                .accessibilityAddTraits(index == selected ? .isSelected : [])
            }
        }
        .onAppear { shown = true }
    }

    private func label(_ date: Date) -> String {
        JourneyText.time(date)
    }

    /// A column is narrower than a time label, so labels go on every other column
    /// and step aside for the selected one instead of running into it.
    private func showsLabel(at index: Int) -> Bool {
        if index == selected { return true }
        guard index == 0 || index % 2 == 0 else { return false }
        return abs(index - selected) >= 2
    }
}

// MARK: - Timeline

private struct TimelineRow: View {
    let outlook: SampleOutlook
    let isFirst: Bool
    let isLast: Bool
    let color: Color

    @Environment(\.sky) private var sky

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Rectangle().fill(isFirst ? .clear : sky.rule).frame(width: 2, height: 12)
                Circle()
                    .fill(color)
                    .frame(width: isFirst || isLast ? 14 : 10, height: isFirst || isLast ? 14 : 10)
                    .overlay(Circle().strokeBorder(sky.paper, lineWidth: 2))
                Rectangle().fill(isLast ? .clear : sky.rule).frame(width: 2).frame(maxHeight: .infinity)
            }
            .frame(width: 16)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(JourneyText.time(outlook.arrival))
                        .font(PulseType.data)
                        .foregroundStyle(sky.ink)
                    Text(isFirst ? L10n.text("journey_start") : (isLast ? L10n.text("journey_arrive") : JourneyText.distanceText(meters: outlook.sample.distanceFromStart)))
                        .font(PulseType.caption)
                        .foregroundStyle(sky.inkSoft)
                    Spacer()
                    if let hour = outlook.hour {
                        Image(systemName: hour.symbolName)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(sky.ink)
                        Text("\(Int(hour.temperatureCelsius.rounded()))°")
                            .font(PulseType.data)
                            .foregroundStyle(sky.ink)
                            .frame(width: 34, alignment: .trailing)
                    } else {
                        Text(L10n.text("journey_no_data"))
                            .font(PulseType.caption)
                            .foregroundStyle(sky.inkSoft)
                    }
                }
                if !outlook.hazards.isEmpty {
                    Text(outlook.hazards.map { JourneyText.hazardTitle($0.kind) }.joined(separator: " · "))
                        .font(PulseType.caption)
                        .foregroundStyle(outlook.hazards.contains { $0.level == .danger } ? sky.skip : sky.wait)
                }
            }
            .padding(.bottom, 14)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Loader

/// A row of dots that light up in a wave, like the forecast being read point by point.
private struct ScanningDots: View {
    @Environment(\.sky) private var sky

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 8) {
                ForEach(0..<9, id: \.self) { index in
                    let phase = (sin(t * 4 - Double(index) * 0.6) + 1) / 2
                    Circle()
                        .fill(index == 8 ? sky.sun : sky.ink)
                        .frame(width: 9, height: 9)
                        .opacity(0.2 + phase * 0.8)
                        .scaleEffect(0.7 + phase * 0.5)
                }
            }
        }
    }
}

// MARK: - Geometry

enum JourneyGeometry {
    struct Stretch {
        let coordinates: [CLLocationCoordinate2D]
        let score: Int?
    }

    struct HazardMark {
        let coordinate: CLLocationCoordinate2D
        let hazard: JourneyHazard
    }

    /// Splits the route line at the sample points so each stretch takes the colour of the
    /// weather you meet there.
    static func stretches(route: PlannedRoute, assessment: JourneyAssessment) -> [Stretch] {
        let coordinates = route.route.coordinates
        guard coordinates.count > 1, !assessment.outlooks.isEmpty else { return [] }
        var cumulative: [Double] = [0]
        for index in 1..<coordinates.count {
            cumulative.append(cumulative[index - 1] + coordinates[index - 1].distance(to: coordinates[index]))
        }
        let outlooks = assessment.outlooks
        var result: [Stretch] = []
        var pointIndex = 0
        for (index, outlook) in outlooks.enumerated() {
            let end = index + 1 < outlooks.count ? outlooks[index + 1].sample.distanceFromStart : (cumulative.last ?? 0)
            var points: [CLLocationCoordinate2D] = []
            if pointIndex > 0 { points.append(coordinates[pointIndex - 1].clLocation) }
            while pointIndex < coordinates.count && cumulative[pointIndex] <= end {
                points.append(coordinates[pointIndex].clLocation)
                pointIndex += 1
            }
            if points.count > 1 {
                result.append(Stretch(coordinates: points, score: outlook.score))
            }
        }
        return result
    }

    /// One marker where each hazard first appears.
    static func hazardMarks(_ assessment: JourneyAssessment) -> [HazardMark] {
        var seen = Set<HazardKind>()
        var marks: [HazardMark] = []
        for outlook in assessment.outlooks {
            guard let worst = outlook.hazards.max(by: { $0.level < $1.level }), worst.kind != .dark, !seen.contains(worst.kind) else { continue }
            seen.insert(worst.kind)
            marks.append(HazardMark(coordinate: outlook.sample.coordinate.clLocation, hazard: worst))
        }
        return marks
    }
}

extension JourneyCoordinate {
    var clLocation: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
