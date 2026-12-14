import Foundation

@MainActor
final class ProfileViewModel: ObservableObject {
    @Published private(set) var email: String?
    @Published private(set) var subscribed: Bool?
    @Published private(set) var subscription: SubscriptionDTO?
    @Published private(set) var freeUsage: FreeUsageDTO?
    @Published private(set) var isLoading = false
    @Published private(set) var isDeleting = false
    @Published var error: String?

    private let app: AppModel

    init(app: AppModel) {
        self.app = app
        email = app.tokenStore.email
    }

    func load() {
        isLoading = true
        Task {
            defer { isLoading = false }
            do {
                let entitlement = try await app.api.me()
                email = entitlement.user?.email ?? email
                subscribed = entitlement.subscribed
                subscription = entitlement.subscription
                freeUsage = entitlement.freeUsage
            } catch {
                self.error = String(localized: "Couldn't refresh account details")
            }
        }
    }

    func deleteAccount() {
        guard !isDeleting else { return }
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                try await app.api.deleteAccount()
                await app.accountDeleted()
            } catch {
                self.error = String(localized: "Couldn't delete your account: \(error.localizedDescription)")
            }
        }
    }

    static func formattedDate(_ value: String) -> String {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = parser.date(from: value) ?? {
            parser.formatOptions = [.withInternetDateTime]
            return parser.date(from: value)
        }()
        guard let date else { return String(value.prefix { $0 != "T" }) }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}
