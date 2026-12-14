import StoreKit
import SwiftUI

/// Brightout Plus. Says plainly what you get, what it costs, and how to cancel.
struct PaywallView: View {
    enum Reason {
        case journey
        case commute
        case settings
    }

    let reason: Reason

    @Environment(\.dismiss) private var dismiss
    @Environment(\.sky) private var sky
    @Environment(PlusStore.self) private var store
    @State private var plan: PlusStore.Plan = .yearly
    @State private var isPurchasing = false
    @State private var message: String?
    @State private var appears = false
    @State private var burst = 0
    @State private var showManage = false

    var body: some View {
        ZStack {
            PulseBackground()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 26) {
                    HStack {
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(sky.ink)
                                .frame(width: 36, height: 36)
                                .background(sky.leaf, in: Circle())
                                .overlay(Circle().strokeBorder(sky.rule, lineWidth: 1))
                        }
                        .buttonStyle(PulsePressStyle())
                        .accessibilityLabel(L10n.text("settings_done"))
                    }

                    hero
                        .pulseReveal(0, active: appears)

                    VStack(spacing: 10) {
                        feature(index: 0, symbol: "clock.arrow.2.circlepath", title: L10n.text("plus_feature_when_title"), detail: L10n.text("plus_feature_when_detail"))
                        feature(index: 1, symbol: "platter.filled.bottom.iphone", title: L10n.text("plus_feature_live_title"), detail: L10n.text("plus_feature_live_detail"))
                        feature(index: 2, symbol: "building.2", title: L10n.text("plus_feature_commute_title"), detail: L10n.text("plus_feature_commute_detail"))
                    }

                    if store.isPlus {
                        activeState
                    } else {
                        plans
                            .pulseReveal(4, active: appears)
                        purchaseButton
                            .pulseReveal(5, active: appears)
                        finePrint
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 40)
            }
        }
        .onAppear { appears = true }
        .task { await store.loadProducts() }
        .manageSubscriptionsSheet(isPresented: $showManage)
    }

    // MARK: Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                WordmarkGlyph(size: 30)
                Text("PLUS")
                    .font(PulseFonts.display(12, weight: 800))
                    .tracking(2)
                    .foregroundStyle(sky.paper)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(sky.sun, in: Capsule())
            }
            StaggeredText(
                text: L10n.text(reason == .commute ? "plus_headline_commute" : "plus_headline"),
                font: PulseType.display(34),
                color: sky.ink,
                tracking: -0.8,
                delay: 0.1
            )
            Text(L10n.text("plus_subtitle"))
                .font(PulseType.body)
                .foregroundStyle(sky.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func feature(index: Int, symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(sky.paper)
                .frame(width: 40, height: 40)
                .background(sky.sun, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(PulseType.bodyStrong)
                    .foregroundStyle(sky.ink)
                Text(detail)
                    .font(PulseType.caption)
                    .foregroundStyle(sky.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(sky.paperDeep.opacity(0.82), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(sky.rule, lineWidth: 1))
        .pulseReveal(index + 1, active: appears)
    }

    // MARK: Plans

    @ViewBuilder
    private var plans: some View {
        if store.products.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if store.isLoadingProducts {
                    ProgressView().tint(sky.ink)
                } else {
                    Text(L10n.text("plus_unavailable"))
                        .font(PulseType.body)
                        .foregroundStyle(sky.inkSoft)
                    Button(L10n.text("action_try_again")) {
                        Task { await store.loadProducts() }
                    }
                    .font(PulseType.bodyStrong)
                    .foregroundStyle(sky.sun)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(spacing: 10) {
                ForEach(PlusStore.Plan.allCases, id: \.self) { option in
                    if let product = store.product(for: option) {
                        planRow(option, product: product)
                    }
                }
            }
        }
    }

    private func planRow(_ option: PlusStore.Plan, product: Product) -> some View {
        let selected = plan == option
        return Button {
            HapticEngine.shared.selectionChanged()
            withAnimation(PulseMotion.snappy) { plan = option }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().strokeBorder(selected ? sky.sun : sky.ink.opacity(0.3), lineWidth: 2)
                    if selected {
                        Circle().fill(sky.sun).padding(5)
                    }
                }
                .frame(width: 22, height: 22)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(L10n.text(option == .yearly ? "plus_plan_yearly" : "plus_plan_monthly"))
                            .font(PulseType.bodyStrong)
                            .foregroundStyle(sky.ink)
                        if option == .yearly, let savings = store.yearlySavingsPercent {
                            Text(L10n.formatted("plus_save", String(savings)))
                                .font(PulseFonts.text(11, weight: 760))
                                .foregroundStyle(sky.paper)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(sky.go, in: Capsule())
                        }
                    }
                    if let trial = store.trialText(for: option) {
                        Text(L10n.formatted(option == .yearly ? "plus_trial_then" : "plus_trial_then_monthly", trial))
                            .font(PulseType.caption)
                            .foregroundStyle(sky.inkSoft)
                    } else if option == .yearly {
                        Text(L10n.formatted("plus_per_month", monthlyEquivalent(product)))
                            .font(PulseType.caption)
                            .foregroundStyle(sky.inkSoft)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(product.displayPrice)
                        .font(PulseFonts.display(17, weight: 650))
                        .foregroundStyle(sky.ink)
                    Text(L10n.text(option == .yearly ? "plus_per_year" : "plus_per_month_short"))
                        .font(PulseType.caption)
                        .foregroundStyle(sky.inkSoft)
                }
            }
            .padding(16)
            .background(selected ? sky.paperDeep : sky.leaf, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(selected ? sky.sun : sky.rule, lineWidth: selected ? 1.5 : 1))
        }
        .buttonStyle(PulsePressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func monthlyEquivalent(_ product: Product) -> String {
        (product.price / 12).formatted(product.priceFormatStyle)
    }

    private var purchaseButton: some View {
        let hasTrial = store.trialText(for: plan) != nil
        return VStack(spacing: 10) {
            Button {
                Task { await buy() }
            } label: {
                HStack(spacing: 10) {
                    if isPurchasing { ProgressView().tint(sky.paper) }
                    Text(L10n.text(hasTrial ? "plus_cta_trial" : "plus_cta_subscribe"))
                        .font(PulseType.bodyStrong)
                }
                .foregroundStyle(sky.paper)
                .frame(maxWidth: .infinity)
                .frame(height: 58)
                .background(sky.sun, in: Capsule())
                .shadow(color: sky.sun.opacity(0.4), radius: 20, y: 6)
            }
            .buttonStyle(PulsePressStyle())
            .disabled(isPurchasing || store.product(for: plan) == nil)
            .opacity(store.product(for: plan) == nil ? 0.4 : 1)

            if let message {
                Text(message)
                    .font(PulseType.caption)
                    .foregroundStyle(sky.wait)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var finePrint: some View {
        VStack(spacing: 12) {
            Text(finePrintText)
                .font(PulseType.caption)
                .foregroundStyle(sky.inkSoft)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 18) {
                Button(L10n.text("plus_restore")) {
                    Task {
                        await store.restore()
                        message = store.isPlus ? nil : L10n.text("plus_restore_none")
                    }
                }
                Link(L10n.text("plus_terms"), destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                Link(L10n.text("settings_privacy_policy"), destination: URL(string: "https://burak-bilgen.github.io/Brightout/privacy/")!)
            }
            .font(PulseFonts.text(13, weight: 620))
            .foregroundStyle(sky.ink)
        }
        .frame(maxWidth: .infinity)
    }

    /// With a trial, say plainly that the price starts when it ends unless cancelled first.
    private var finePrintText: String {
        guard let trial = store.trialText(for: plan), let product = store.product(for: plan) else {
            return L10n.text("plus_fine_print")
        }
        return L10n.formatted(plan == .yearly ? "plus_fine_print_trial_yearly" : "plus_fine_print_trial_monthly", trial, product.displayPrice)
    }

    private var activeState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(sky.sun)
                    .frame(width: 72, height: 72)
                    .shadow(color: sky.sun.opacity(0.7), radius: 20)
                Image(systemName: "checkmark")
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundStyle(sky.paper)
            }
            .overlay(DotBurst(trigger: burst, colors: [sky.sun, sky.go, sky.rain, sky.wait]))
            Text(L10n.text("plus_active"))
                .font(PulseType.display(24))
                .foregroundStyle(sky.ink)
            Button(L10n.text("plus_manage")) { showManage = true }
                .font(PulseType.bodyStrong)
                .foregroundStyle(sky.sun)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 10)
        .onAppear { burst += 1 }
    }

    private func buy() async {
        isPurchasing = true
        message = nil
        defer { isPurchasing = false }
        switch await store.purchase(plan) {
        case .purchased:
            HapticEngine.shared.success()
        case .pending:
            message = L10n.text("plus_pending")
        case .cancelled:
            break
        case .failed:
            HapticEngine.shared.error()
            message = L10n.text("plus_failed")
        }
    }
}
