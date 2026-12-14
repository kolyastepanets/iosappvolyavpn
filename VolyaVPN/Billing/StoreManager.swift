import Foundation
import StoreKit

enum PurchaseOutcome {
    case verified(EntitlementResponse)
    case cancelled
    case pending
}

struct StoreError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
final class StoreManager {
    private let api: VolyaAPI
    private let isLoggedIn: () -> Bool
    private var updatesTask: Task<Void, Never>?

    init(api: VolyaAPI, isLoggedIn: @escaping () -> Bool) {
        self.api = api
        self.isLoggedIn = isLoggedIn
    }

    func startListeningForTransactions() {
        guard updatesTask == nil else { return }
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                _ = try? await self.submit(result)
            }
        }
    }

    func loadProducts() async throws -> [Product] {
        let products: [Product]
        do {
            products = try await Product.products(for: AppConfig.appStoreProductIDs)
        } catch {
            throw StoreError(message: String(localized: "Failed to load plans: \(error.localizedDescription)"))
        }
        guard !products.isEmpty else {
            throw StoreError(message: String(localized: "Failed to load plans: no subscriptions available from the App Store"))
        }
        return products
    }

    func purchase(_ product: Product) async throws -> PurchaseOutcome {
        let result: Product.PurchaseResult
        do {
            result = try await product.purchase()
        } catch {
            throw StoreError(message: String(localized: "App Store error: \(error.localizedDescription)"))
        }

        switch result {
        case .success(let verification):
            return .verified(try await submit(verification))
        case .userCancelled:
            return .cancelled
        case .pending:
            return .pending
        @unknown default:
            return .cancelled
        }
    }

    func restoreOwnedPurchases(syncWithAppStore: Bool) async throws -> Bool {
        if syncWithAppStore {
            do {
                try await AppStore.sync()
            } catch {
                throw StoreError(message: String(localized: "Couldn't reach the App Store: \(error.localizedDescription)"))
            }
        }
        var entitled = false
        for await result in Transaction.currentEntitlements {
            if let entitlement = try? await submit(result) {
                entitled = entitled || entitlement.subscribed
            }
        }
        return entitled
    }

    private func submit(_ verification: VerificationResult<Transaction>) async throws -> EntitlementResponse {
        guard case .verified(let transaction) = verification else {
            throw StoreError(message: String(localized: "The App Store couldn't verify this purchase."))
        }
        guard isLoggedIn() else {
            throw StoreError(message: String(localized: "Log in to activate your subscription."))
        }

        do {
            let entitlement = try await api.verifyAppStorePurchase(
                signedTransaction: verification.jwsRepresentation,
                signedRenewalInfo: await renewalInfoJWS(for: transaction)
            )
            await transaction.finish()
            return entitlement
        } catch let error as APIError {
            if let status = error.status, (400..<500).contains(status), status != 401 {
                await transaction.finish()
            }
            throw error
        }
    }

    private func renewalInfoJWS(for transaction: Transaction) async -> String? {
        guard let groupID = transaction.subscriptionGroupID,
              let statuses = try? await Product.SubscriptionInfo.status(for: groupID)
        else { return nil }
        let match = statuses.first { status in
            if case .verified(let latest) = status.transaction {
                return latest.originalID == transaction.originalID
            }
            return false
        }
        return match?.renewalInfo.jwsRepresentation
    }
}
