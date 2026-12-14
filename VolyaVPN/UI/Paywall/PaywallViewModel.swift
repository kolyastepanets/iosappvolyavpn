import Foundation
import StoreKit

struct PlanOption: Identifiable {
    let product: Product
    let title: String
    let price: String
    let introOffer: String?
    let badge: String?

    var id: String { product.id }
}

@MainActor
final class PaywallViewModel: ObservableObject {
    @Published private(set) var plans: [PlanOption] = []
    @Published private(set) var isLoading = true
    @Published private(set) var isPurchasing = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var isRestoring = false
    @Published private(set) var purchased = false
    @Published var error: String?

    private struct PlanMeta {
        let order: Int
        let title: String
        let badge: String?
    }

    private static var planMeta: [String: PlanMeta] {
        [
            "com.volyavpn.app.monthly": PlanMeta(order: 0, title: String(localized: "Monthly"), badge: nil),
            "com.volyavpn.app.annual": PlanMeta(order: 1, title: String(localized: "Annual"), badge: String(localized: "Best value"))
        ]
    }

    private let app: AppModel
    private var started = false

    init(app: AppModel) {
        self.app = app
    }

    var isBusy: Bool { isPurchasing || isRestoring }

    func start() {
        guard !started else { return }
        started = true
        Task { await loadPlans() }
        Task {
            if (try? await app.store.restoreOwnedPurchases(syncWithAppStore: false)) == true {
                purchased = true
            }
        }
    }

    func purchase(_ plan: PlanOption) {
        guard !isBusy else { return }
        isPurchasing = true
        error = nil
        Task {
            defer { isPurchasing = false }
            do {
                switch try await app.store.purchase(plan.product) {
                case .verified(let entitlement):
                    if entitlement.subscribed {
                        purchased = true
                    } else {
                        error = String(localized: "Purchase not active yet. Try again shortly.")
                    }
                case .pending:
                    error = String(localized: "Your purchase is waiting for approval. You'll get access once it's approved.")
                case .cancelled:
                    break
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func restorePurchases() {
        guard !isBusy else { return }
        isRestoring = true
        error = nil
        Task {
            defer { isRestoring = false }
            do {
                if try await app.store.restoreOwnedPurchases(syncWithAppStore: true) {
                    purchased = true
                } else {
                    error = String(localized: "No active App Store subscription found for this Apple ID.")
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func refreshEntitlement() {
        guard !isRefreshing else { return }
        isRefreshing = true
        error = nil
        Task {
            defer { isRefreshing = false }
            do {
                let entitlement = try await app.api.me()
                if entitlement.subscribed {
                    purchased = true
                } else {
                    error = String(localized: "No active subscription found yet. If you just subscribed, give it a moment and try again.")
                }
            } catch {
                self.error = String(localized: "Failed to load account: \(error.localizedDescription)")
            }
        }
    }

    private func loadPlans() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let products = try await app.store.loadProducts()
            var options: [PlanOption] = []
            for product in products {
                let meta = Self.planMeta[product.id]
                options.append(PlanOption(
                    product: product,
                    title: meta?.title ?? product.displayName,
                    price: Self.priceText(product),
                    introOffer: await Self.introOfferText(product),
                    badge: meta?.badge
                ))
            }
            plans = options.sorted {
                (Self.planMeta[$0.id]?.order ?? Int.max) < (Self.planMeta[$1.id]?.order ?? Int.max)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private static func priceText(_ product: Product) -> String {
        guard let period = product.subscription?.subscriptionPeriod else { return product.displayPrice }
        return "\(product.displayPrice) / \(periodText(period))"
    }

    private static func introOfferText(_ product: Product) async -> String? {
        guard let subscription = product.subscription,
              let offer = subscription.introductoryOffer,
              await subscription.isEligibleForIntroOffer
        else { return nil }

        let duration = durationText(offer.period.value * max(offer.periodCount, 1), offer.period.unit)
        switch offer.paymentMode {
        case .freeTrial:
            return String(localized: "First \(duration) free")
        default:
            return String(localized: "\(offer.displayPrice) for the first \(duration)")
        }
    }

    private static func periodText(_ period: Product.SubscriptionPeriod) -> String {
        guard period.value == 1 else { return durationText(period.value, period.unit) }
        switch period.unit {
        case .day: return String(localized: "day")
        case .week: return String(localized: "week")
        case .month: return String(localized: "month")
        case .year: return String(localized: "year")
        @unknown default: return durationText(period.value, period.unit)
        }
    }

    nonisolated static func durationText(_ value: Int, _ unit: Product.SubscriptionPeriod.Unit, locale: Locale = AppConfig.appLocale) -> String {
        var components = DateComponents()
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        switch unit {
        case .day:
            components.day = value
            formatter.allowedUnits = [.day]
        case .week:
            components.weekOfMonth = value
            formatter.allowedUnits = [.weekOfMonth]
        case .month:
            components.month = value
            formatter.allowedUnits = [.month]
        case .year:
            components.year = value
            formatter.allowedUnits = [.year]
        @unknown default:
            return String(value)
        }
        return formatter.string(from: components) ?? String(value)
    }
}
