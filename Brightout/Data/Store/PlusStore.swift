import Foundation
import Observation
import StoreKit

/// Brightout Plus: one subscription group, monthly or yearly. No lifetime tier, no ads, ever.
/// Built on StoreKit 2 directly, so no third party sees purchase data.
@MainActor
@Observable
final class PlusStore {
    enum Plan: String, CaseIterable {
        case yearly = "bilgenworks.forewiz.plus.yearly"
        case monthly = "bilgenworks.forewiz.plus.monthly"
    }

    enum PurchaseOutcome: Equatable {
        case purchased
        case pending
        case cancelled
        case failed
    }

    private(set) var products: [Product] = []
    private(set) var isPlus = false
    private(set) var isLoadingProducts = false
    /// Free-trial length per plan, set only when this Apple Account can still take the offer.
    /// Apple allows one introductory offer per subscription group, so both plans share eligibility.
    private(set) var trialPeriods: [Plan: Product.SubscriptionPeriod] = [:]

    /// Worded at read time, so it follows the app language if that changes after the products loaded.
    func trialText(for plan: Plan) -> String? {
        trialPeriods[plan].map(Self.periodText)
    }

    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private let defaults = UserDefaults(suiteName: "group.forewiz") ?? .standard
    private static let cachedKey = "plus_active"

    init() {
        // Last known state, so the UI doesn't flash locked content while StoreKit answers.
        isPlus = defaults.bool(forKey: Self.cachedKey)
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update {
                    await transaction.finish()
                }
                await self?.refreshEntitlements()
            }
        }
        Task {
            await refreshEntitlements()
            await loadProducts()
        }
    }

    func product(for plan: Plan) -> Product? {
        products.first { $0.id == plan.rawValue }
    }

    func loadProducts() async {
        guard products.isEmpty, !isLoadingProducts else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }
        do {
            let loaded = try await Product.products(for: Plan.allCases.map(\.rawValue))
            products = loaded.sorted { $0.price > $1.price }
            var trials: [Plan: Product.SubscriptionPeriod] = [:]
            for plan in Plan.allCases {
                guard let subscription = product(for: plan)?.subscription,
                      let offer = subscription.introductoryOffer,
                      offer.paymentMode == .freeTrial,
                      await subscription.isEligibleForIntroOffer else { continue }
                trials[plan] = offer.period
            }
            trialPeriods = trials
        } catch {
            products = []
        }
    }

    func purchase(_ plan: Plan) async -> PurchaseOutcome {
        guard let product = product(for: plan) else { return .failed }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else { return .failed }
                await transaction.finish()
                await refreshEntitlements()
                return .purchased
            case .pending:
                return .pending
            case .userCancelled:
                return .cancelled
            @unknown default:
                return .failed
            }
        } catch {
            return .failed
        }
    }

    func restore() async {
        try? await AppStore.sync()
        await refreshEntitlements()
    }

    func refreshEntitlements() async {
        var active = false
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement,
                  Plan(rawValue: transaction.productID) != nil,
                  transaction.revocationDate == nil else { continue }
            active = true
        }
        #if DEBUG
        // `xcrun simctl spawn booted defaults write bilgenworks.forewiz.app debugPlus -bool YES`
        if UserDefaults.standard.bool(forKey: "debugPlus") { active = true }
        #endif
        isPlus = active
        defaults.set(active, forKey: Self.cachedKey)
    }

    /// How much the yearly plan saves over twelve months of monthly, rounded down.
    var yearlySavingsPercent: Int? {
        guard let yearly = product(for: .yearly), let monthly = product(for: .monthly) else { return nil }
        let twelve = NSDecimalNumber(decimal: monthly.price * 12).doubleValue
        let year = NSDecimalNumber(decimal: yearly.price).doubleValue
        guard twelve > 0, year < twelve else { return nil }
        return Int(((twelve - year) / twelve * 100).rounded(.down))
    }

    static func periodText(_ period: Product.SubscriptionPeriod) -> String {
        let unit: String = switch period.unit {
        case .day: period.value == 7 ? "week" : "day"
        case .week: "week"
        case .month: "month"
        case .year: "year"
        @unknown default: "day"
        }
        let value = period.unit == .day && period.value == 7 ? 1 : period.value
        return L10n.formatted("plus_period_\(unit)", String(value))
    }
}
