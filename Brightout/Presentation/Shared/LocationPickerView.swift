import SwiftUI

/// The list of places the forecast can follow. Current location first, saved places below.
struct LocationPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sky) private var sky
    @Binding var savedLocations: [SavedLocation]
    @Binding var selectedLocationID: String
    let onSelect: (SavedLocation) -> Void
    let onLocationsChanged: ([SavedLocation]) -> Void

    @State private var showAddLocation = false
    @State private var isEditing = false
    @State private var appears = false

    private var current: SavedLocation? {
        savedLocations.first { $0.id == SavedLocation.currentLocation.id }
    }

    private var others: [SavedLocation] {
        savedLocations.filter { $0.id != SavedLocation.currentLocation.id }
    }

    var body: some View {
        ZStack {
            PulseBackground()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    header
                        .pulseReveal(0, active: appears)

                    if let current {
                        PulseCard {
                            row(current, isCurrent: true)
                        }
                        .pulseReveal(1, active: appears)
                    }

                    if !others.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            PulseSectionHeader(index: 1, title: L10n.text("location_picker_saved"))
                            PulseCard {
                                VStack(spacing: 0) {
                                    ForEach(Array(others.enumerated()), id: \.element.id) { index, location in
                                        row(location, isCurrent: false)
                                            .transition(.asymmetric(
                                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                                removal: .scale(scale: 0.9).combined(with: .opacity)
                                            ))
                                        if index < others.count - 1 {
                                            Rectangle().fill(sky.rule).frame(height: 1)
                                        }
                                    }
                                }
                            }
                        }
                        .pulseReveal(2, active: appears)
                    } else if current == nil {
                        emptyState
                            .pulseReveal(1, active: appears)
                    }

                    addButton
                        .pulseReveal(3, active: appears)
                }
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 40)
            }
        }
        .onAppear { appears = true }
        .sheet(isPresented: $showAddLocation) {
            ModernAddLocationView { location in
                // A place you just added is the place you want to see: select it, go back to the
                // home page and load its forecast.
                withAnimation(PulseMotion.settle) {
                    savedLocations.append(location)
                    selectedLocationID = location.id
                }
                onLocationsChanged(savedLocations)
                onSelect(location)
                dismiss()
            }
            .darkSurface()
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(L10n.text("location_picker_title"))
                .font(PulseType.display(30))
                .foregroundStyle(sky.ink)
            Spacer()
            if !others.isEmpty {
                Button {
                    HapticEngine.shared.light()
                    withAnimation(PulseMotion.snappy) { isEditing.toggle() }
                } label: {
                    Text(isEditing ? L10n.text("location_picker_done") : L10n.text("location_picker_edit"))
                        .font(PulseType.bodyStrong)
                        .foregroundStyle(sky.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(sky.leaf, in: Capsule())
                        .overlay(Capsule().strokeBorder(sky.rule, lineWidth: 1))
                }
                .buttonStyle(PulsePressStyle())
            }
            Button {
                HapticEngine.shared.light()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(sky.paper)
                    .frame(width: 36, height: 36)
                    .background(sky.sun, in: Circle())
            }
            .buttonStyle(PulsePressStyle())
            .accessibilityLabel(L10n.text("settings_done"))
        }
    }

    // MARK: Rows

    private func row(_ location: SavedLocation, isCurrent: Bool) -> some View {
        let isSelected = location.id == selectedLocationID
        return HStack(spacing: 14) {
            if isEditing && !isCurrent {
                Button {
                    deleteLocation(location)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(sky.paper)
                        .frame(width: 26, height: 26)
                        .background(sky.skip, in: Circle())
                }
                .buttonStyle(PulsePressStyle())
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel(L10n.text("location_delete"))
            }

            Image(systemName: isCurrent ? "location.fill" : "mappin")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isCurrent ? sky.paper : sky.ink)
                .frame(width: 34, height: 34)
                .background(isCurrent ? sky.sun : sky.leaf, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(location.displayName)
                    .font(PulseType.bodyStrong)
                    .foregroundStyle(sky.ink)
                    .fixedSize(horizontal: false, vertical: true)
                let detail = isCurrent ? L10n.text("location_currently_selected") : location.address
                if !detail.isEmpty {
                    Text(detail)
                        .font(PulseType.caption)
                        .foregroundStyle(sky.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 8)

            if isSelected {
                Circle()
                    .fill(sky.sun)
                    .frame(width: 10, height: 10)
                    .shadow(color: sky.sun.opacity(0.9), radius: 6)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.vertical, isCurrent ? 2 : 12)
        .contentShape(Rectangle())
        .onTapGesture { selectLocation(location) }
        .contextMenu {
            if !isCurrent {
                Button(role: .destructive) { deleteLocation(location) } label: {
                    Label(L10n.text("location_delete"), systemImage: "trash")
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var addButton: some View {
        Button {
            HapticEngine.shared.light()
            showAddLocation = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(sky.paper)
                    .frame(width: 34, height: 34)
                    .background(sky.ink, in: Circle())
                Text(others.isEmpty ? L10n.text("location_picker_add_first") : L10n.text("location_picker_add_button"))
                    .font(PulseType.bodyStrong)
                    .foregroundStyle(sky.ink)
                Spacer()
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(sky.ink.opacity(0.22), style: StrokeStyle(lineWidth: 1.5, dash: [5, 6]))
            )
        }
        .buttonStyle(PulsePressStyle())
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("location_picker_empty"))
                .font(PulseType.title())
                .foregroundStyle(sky.ink)
            Text(L10n.text("location_picker_empty_hint"))
                .font(PulseType.body)
                .foregroundStyle(sky.inkSoft)
        }
        .padding(.vertical, 12)
    }

    // MARK: Actions

    private func selectLocation(_ location: SavedLocation) {
        guard !isEditing else { return }
        HapticEngine.shared.light()
        withAnimation(PulseMotion.snappy) {
            selectedLocationID = location.id
        }
        onSelect(location)
        dismiss()
    }

    private func deleteLocation(_ location: SavedLocation) {
        guard location.id != SavedLocation.currentLocation.id else { return }
        withAnimation(PulseMotion.settle) {
            savedLocations.removeAll { $0.id == location.id }
            if selectedLocationID == location.id {
                selectedLocationID = SavedLocation.currentLocation.id
            }
            if others.isEmpty { isEditing = false }
        }
        onLocationsChanged(savedLocations)
        HapticEngine.shared.medium()
    }
}
