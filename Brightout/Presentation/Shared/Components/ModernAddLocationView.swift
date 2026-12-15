import OSLog
import SwiftUI
import MapKit

/// Search for a place, see it on a dark map, add it.
struct ModernAddLocationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sky) private var sky
    let onAdd: (SavedLocation) -> Void

    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var searchText = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var selectedMapItem: MKMapItem?
    @State private var searchTask: Task<Void, Never>?
    @State private var showSearchResults = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            Map(position: $cameraPosition, interactionModes: [.pan, .zoom]) {
                if let item = selectedMapItem {
                    Annotation(item.name ?? "", coordinate: item.placemark.coordinate, anchor: .center) {
                        PulsingPin(color: sky.sun)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .environment(\.colorScheme, .dark)
            .ignoresSafeArea()

            // Fade the map into the canvas at the top so the search reads cleanly.
            LinearGradient(colors: [sky.paper.opacity(0.92), sky.paper.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 220)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                searchHeader
                Spacer()
                if let item = selectedMapItem {
                    previewPanel(item: item)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(PulseMotion.settle, value: selectedMapItem)
        .onAppear { searchFocused = true }
    }

    // MARK: Search

    private var searchHeader: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(sky.sun)

                    TextField(L10n.text("settings_search_location"), text: $searchText)
                        .font(PulseType.body)
                        .foregroundStyle(sky.ink)
                        .tint(sky.sun)
                        .focused($searchFocused)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.search)
                        .onChange(of: searchText) { _, newValue in
                            searchTask?.cancel()
                            guard newValue.count >= 2 else {
                                searchResults = []
                                showSearchResults = false
                                return
                            }
                            searchTask = Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 300_000_000)
                                guard !Task.isCancelled else { return }
                                await search()
                            }
                        }
                        .onSubmit { searchTask?.cancel(); Task { await search() } }

                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                            searchResults = []
                            showSearchResults = false
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(sky.inkSoft)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 50)
                .background(sky.paperDeep.opacity(0.9), in: Capsule())
                .overlay(Capsule().strokeBorder(sky.rule, lineWidth: 1))

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(sky.ink)
                        .frame(width: 50, height: 50)
                        .background(sky.paperDeep.opacity(0.9), in: Circle())
                        .overlay(Circle().strokeBorder(sky.rule, lineWidth: 1))
                }
                .buttonStyle(PulsePressStyle())
                .accessibilityLabel(L10n.text("settings_cancel"))
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)

            if showSearchResults, !searchResults.isEmpty {
                VStack(spacing: 0) {
                    let results = Array(searchResults.prefix(5))
                    ForEach(Array(results.enumerated()), id: \.offset) { index, item in
                        Button {
                            selectMapItem(item)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "mappin")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(sky.ink)
                                    .frame(width: 30, height: 30)
                                    .background(sky.leaf, in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name ?? "")
                                        .font(PulseType.bodyStrong)
                                        .foregroundStyle(sky.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if let address = addressText(for: item) {
                                        Text(address)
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
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PulsePressStyle())
                        .pulseReveal(index, active: showSearchResults)

                        if index < results.count - 1 {
                            Rectangle().fill(sky.rule).frame(height: 1).padding(.leading, 58)
                        }
                    }
                }
                .padding(.vertical, 4)
                .background(sky.paperDeep.opacity(0.94), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(sky.rule, lineWidth: 1))
                .padding(.horizontal, 16)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(PulseMotion.snappy, value: showSearchResults)
    }

    // MARK: Preview

    private func previewPanel(item: MKMapItem) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name ?? L10n.text("location_picker_unnamed"))
                    .font(PulseType.display(22))
                    .foregroundStyle(sky.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let address = addressText(for: item) {
                    Text(address)
                        .font(PulseType.caption)
                        .foregroundStyle(sky.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button {
                addLocation(item)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .heavy))
                    Text(L10n.text("location_picker_add_button"))
                        .font(PulseType.bodyStrong)
                }
                .foregroundStyle(sky.paper)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(sky.sun, in: Capsule())
            }
            .buttonStyle(PulsePressStyle())
        }
        .padding(20)
        .background(sky.paperDeep.opacity(0.96), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(sky.rule, lineWidth: 1))
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    // MARK: Actions

    private func search() async {
        guard !searchText.isEmpty else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = searchText
        request.resultTypes = .address
        do {
            let response = try await MKLocalSearch(request: request).start()
            AppLogger.app.info("Place search returned \(response.mapItems.count, privacy: .public) results")
            searchResults = response.mapItems
            showSearchResults = true
        } catch {
            AppLogger.app.error("Place search failed: \(error.localizedDescription, privacy: .public)")
            searchResults = []
            showSearchResults = false
        }
    }

    private func selectMapItem(_ item: MKMapItem) {
        HapticEngine.shared.light()
        selectedMapItem = item
        searchText = ""
        searchResults = []
        showSearchResults = false
        searchFocused = false
        withAnimation(.easeInOut(duration: 1.1)) {
            cameraPosition = .region(MKCoordinateRegion(
                center: item.placemark.coordinate,
                latitudinalMeters: 2500,
                longitudinalMeters: 2500
            ))
        }
    }

    private func addLocation(_ item: MKMapItem) {
        let location = SavedLocation(
            name: item.name ?? L10n.text("location.picker.fallback_name"),
            latitude: item.placemark.coordinate.latitude,
            longitude: item.placemark.coordinate.longitude,
            address: addressText(for: item) ?? ""
        )
        onAdd(location)
        HapticEngine.shared.success()
        dismiss()
    }

    private func addressText(for item: MKMapItem) -> String? {
        let placemark = item.placemark
        let parts = [placemark.thoroughfare, placemark.subThoroughfare, placemark.locality, placemark.administrativeArea, placemark.country]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? placemark.title : parts.joined(separator: ", ")
    }
}

/// A lime dot with two rings breathing out of it.
private struct PulsingPin: View {
    let color: Color
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { ring in
                Circle()
                    .stroke(color, lineWidth: 2)
                    .frame(width: 18, height: 18)
                    .scaleEffect(pulse ? 3.2 : 1)
                    .opacity(pulse ? 0 : 0.8)
                    .animation(
                        reduceMotion ? nil : .easeOut(duration: 1.8).repeatForever(autoreverses: false).delay(Double(ring) * 0.9),
                        value: pulse
                    )
            }
            Circle()
                .fill(color)
                .frame(width: 18, height: 18)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.7), lineWidth: 3))
                .shadow(color: color.opacity(0.9), radius: 10)
        }
        .frame(width: 70, height: 70)
        .onAppear { pulse = true }
    }
}
