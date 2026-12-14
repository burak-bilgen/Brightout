import SwiftUI
import PhotosUI

/// Send a note to the developer: a type, a title, the message, optionally an email and a screenshot.
struct FeedbackSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sky) private var sky

    @State private var feedbackType: FeedbackService.FeedbackType = .generalFeedback
    @State private var title = ""
    @State private var message = ""
    @State private var email = ""
    @State private var isSubmitting = false
    @State private var submitSuccess = false
    @State private var errorMessage: String?
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedPhotoData: Data?
    @State private var appears = false
    @State private var burst = 0
    @FocusState private var focused: Field?

    private enum Field { case title, message, email }

    private var isFormValid: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
            && !message.trimmingCharacters(in: .whitespaces).isEmpty
            && (email.isEmpty || isValidEmail(email))
    }

    private var isEmailInvalid: Bool { !email.isEmpty && !isValidEmail(email) }

    private func isValidEmail(_ email: String) -> Bool {
        let pattern = "[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}"
        return NSPredicate(format: "SELF MATCHES %@", pattern).evaluate(with: email)
    }

    var body: some View {
        ZStack {
            PulseBackground()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 26) {
                    header
                        .pulseReveal(0, active: appears)

                    field(1, L10n.text("feedback_type_label")) {
                        HStack(spacing: 8) {
                            ForEach(FeedbackService.FeedbackType.allCases, id: \.self) { type in
                                typeChip(type)
                            }
                        }
                    }
                    .pulseReveal(1, active: appears)

                    field(2, L10n.text("feedback_title_label")) {
                        TextField(L10n.text("feedback_title_placeholder"), text: $title)
                            .focused($focused, equals: .title)
                            .submitLabel(.next)
                            .onSubmit { focused = .message }
                            .modifier(PulseInput(isFocused: focused == .title))
                    }
                    .pulseReveal(2, active: appears)

                    field(3, L10n.text("feedback_message_label")) {
                        TextEditor(text: $message)
                            .focused($focused, equals: .message)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 130)
                            .overlay(alignment: .topLeading) {
                                if message.isEmpty {
                                    Text(L10n.text("feedback_message_placeholder"))
                                        .foregroundStyle(sky.inkSoft.opacity(0.7))
                                        .padding(.top, 8)
                                        .padding(.leading, 5)
                                        .allowsHitTesting(false)
                                }
                            }
                            .modifier(PulseInput(isFocused: focused == .message))
                    }
                    .pulseReveal(3, active: appears)

                    field(4, L10n.text("feedback_email_label")) {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField(L10n.text("feedback_email_placeholder"), text: $email)
                                .focused($focused, equals: .email)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .modifier(PulseInput(isFocused: focused == .email, isInvalid: isEmailInvalid))
                            Text(isEmailInvalid ? L10n.text("feedback_email_invalid") : L10n.text("feedback_email_hint"))
                                .font(PulseType.caption)
                                .foregroundStyle(isEmailInvalid ? sky.skip : sky.inkSoft)
                        }
                    }
                    .pulseReveal(4, active: appears)

                    field(5, L10n.text("feedback_screenshot_label")) {
                        screenshotPicker
                    }
                    .pulseReveal(5, active: appears)

                    if let errorMessage {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(sky.skip)
                            Text(errorMessage)
                                .font(PulseType.caption)
                                .foregroundStyle(sky.ink)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(sky.skip.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    sendButton
                        .pulseReveal(6, active: appears)
                }
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)

            if submitSuccess {
                successOverlay
                    .transition(.opacity)
            }
        }
        .animation(PulseMotion.settle, value: errorMessage)
        .animation(PulseMotion.settle, value: submitSuccess)
        .interactiveDismissDisabled(isSubmitting)
        .onAppear { appears = true }
        .onChange(of: selectedPhotoItem) { _, newItem in
            Task {
                guard let newItem, let data = try? await newItem.loadTransferable(type: Data.self) else { return }
                await MainActor.run {
                    withAnimation(PulseMotion.snappy) { selectedPhotoData = data }
                    HapticEngine.shared.selectionChanged()
                }
            }
        }
    }

    // MARK: Pieces

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.text("feedback_sheet_title"))
                    .font(PulseType.display(30))
                    .foregroundStyle(sky.ink)
                Text(L10n.text("feedback_sheet_subtitle"))
                    .font(PulseType.body)
                    .foregroundStyle(sky.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button {
                HapticEngine.shared.light()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(sky.ink)
                    .frame(width: 36, height: 36)
                    .background(sky.leaf, in: Circle())
                    .overlay(Circle().strokeBorder(sky.rule, lineWidth: 1))
            }
            .buttonStyle(PulsePressStyle())
            .accessibilityLabel(L10n.text("feedback_dismiss"))
        }
    }

    private func field<Content: View>(_ index: Int, _ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PulseSectionHeader(index: index, title: title)
            content()
        }
    }

    private func typeChip(_ type: FeedbackService.FeedbackType) -> some View {
        let selected = feedbackType == type
        return Button {
            HapticEngine.shared.selectionChanged()
            withAnimation(PulseMotion.snappy) { feedbackType = type }
        } label: {
            Text(type.displayTitle)
                .font(PulseFonts.text(14, weight: 620))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(selected ? sky.paper : sky.ink)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(selected ? sky.sun : sky.leaf, in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? .clear : sky.rule, lineWidth: 1))
        }
        .buttonStyle(PulsePressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var screenshotPicker: some View {
        HStack(spacing: 10) {
            PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                HStack(spacing: 10) {
                    if let data = selectedPhotoData, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 34, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 34, height: 34)
                            .background(sky.leaf, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selectedPhotoData != nil ? L10n.text("feedback_screenshot_added") : L10n.text("feedback_screenshot_add"))
                            .font(PulseType.bodyStrong)
                        Text(L10n.text("feedback_screenshot_hint"))
                            .font(PulseType.caption)
                            .foregroundStyle(sky.inkSoft)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(sky.ink)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(selectedPhotoData != nil ? sky.go.opacity(0.5) : sky.ink.opacity(0.2), style: StrokeStyle(lineWidth: 1.5, dash: selectedPhotoData != nil ? [] : [5, 6]))
                )
            }

            if selectedPhotoData != nil {
                Button {
                    HapticEngine.shared.light()
                    withAnimation(PulseMotion.snappy) {
                        selectedPhotoItem = nil
                        selectedPhotoData = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(sky.ink)
                        .frame(width: 36, height: 36)
                        .background(sky.leaf, in: Circle())
                }
                .buttonStyle(PulsePressStyle())
                .transition(.scale.combined(with: .opacity))
            }
        }
    }

    private var sendButton: some View {
        Button(action: submitFeedback) {
            HStack(spacing: 10) {
                if isSubmitting {
                    ProgressView().tint(sky.paper)
                } else {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 14, weight: .bold))
                }
                Text(isSubmitting ? L10n.text("feedback_sending") : L10n.text("feedback_send"))
                    .font(PulseType.bodyStrong)
            }
            .foregroundStyle(isFormValid ? sky.paper : sky.inkSoft)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(isFormValid ? sky.sun : sky.leaf, in: Capsule())
            .overlay(Capsule().strokeBorder(isFormValid ? .clear : sky.rule, lineWidth: 1))
            .shadow(color: isFormValid ? sky.sun.opacity(0.35) : .clear, radius: 18, y: 6)
        }
        .buttonStyle(PulsePressStyle())
        .disabled(!isFormValid || isSubmitting)
        .animation(PulseMotion.snappy, value: isFormValid)
    }

    private var successOverlay: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            sky.paper.opacity(0.6).ignoresSafeArea()

            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(sky.sun)
                        .frame(width: 84, height: 84)
                        .shadow(color: sky.sun.opacity(0.7), radius: 24)
                    Image(systemName: "checkmark")
                        .font(.system(size: 32, weight: .heavy))
                        .foregroundStyle(sky.paper)
                }
                .overlay(DotBurst(trigger: burst, colors: [sky.sun, sky.go, sky.rain, sky.wait]))

                Text(L10n.text("feedback_thanks"))
                    .font(PulseType.display(28))
                    .foregroundStyle(sky.ink)
                Text(L10n.text("feedback_success_detail"))
                    .font(PulseType.body)
                    .foregroundStyle(sky.inkSoft)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Button {
                    HapticEngine.shared.light()
                    dismiss()
                } label: {
                    Text(L10n.text("feedback_dismiss"))
                        .font(PulseType.bodyStrong)
                        .foregroundStyle(sky.ink)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(sky.leaf, in: Capsule())
                        .overlay(Capsule().strokeBorder(sky.rule, lineWidth: 1))
                }
                .buttonStyle(PulsePressStyle())
                .padding(.top, 6)
            }
        }
        .onAppear { burst += 1 }
    }

    // MARK: Send

    private func submitFeedback() {
        guard isFormValid else { return }
        focused = nil
        isSubmitting = true
        errorMessage = nil
        HapticEngine.shared.medium()

        Task {
            do {
                try await FeedbackService.sendFeedback(
                    type: feedbackType,
                    title: title,
                    message: message,
                    email: email,
                    screenshotData: selectedPhotoData
                )
                await MainActor.run {
                    isSubmitting = false
                    submitSuccess = true
                    HapticEngine.shared.success()
                }
            } catch {
                await MainActor.run {
                    isSubmitting = false
                    errorMessage = error.localizedDescription
                    HapticEngine.shared.error()
                }
            }
        }
    }
}

/// Shared look for the text inputs on Pulse forms.
private struct PulseInput: ViewModifier {
    var isFocused: Bool
    var isInvalid = false
    @Environment(\.sky) private var sky

    func body(content: Content) -> some View {
        content
            .font(PulseType.body)
            .foregroundStyle(sky.ink)
            .tint(sky.sun)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(sky.paperDeep.opacity(0.85), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(isInvalid ? sky.skip : (isFocused ? sky.sun : sky.rule), lineWidth: isFocused || isInvalid ? 1.5 : 1)
            )
            .animation(PulseMotion.snappy, value: isFocused)
    }
}
