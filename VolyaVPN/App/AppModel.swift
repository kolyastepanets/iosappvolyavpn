import Foundation

@MainActor
final class AppModel: ObservableObject {
    private static let privacyNoticeKey = "privacy_notice_accepted_v1"

    @Published private(set) var isAuthenticated: Bool
    @Published private(set) var hasAcceptedPrivacyNotice: Bool

    let tokenStore: TokenStore
    let wgKeyStore: WgKeyStore
    let api: VolyaAPI
    let tunnel: TunnelManager
    let store: StoreManager
    let connectReporter: ConnectReporter

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        let keychain = Keychain(service: Bundle.main.bundleIdentifier ?? "com.volyavpn.app")
        let tokenStore = TokenStore(keychain: keychain)
        let hosts = APIHosts(AppConfig.apiBaseURLs)
        let client = APIClient(hosts: hosts, tokenStore: tokenStore)
        let api = VolyaAPI(client: client)

        self.defaults = defaults
        self.tokenStore = tokenStore
        self.wgKeyStore = WgKeyStore(keychain: keychain)
        self.api = api
        self.tunnel = TunnelManager(healthProbe: TunnelHealthProbe(baseURL: { hosts.current }))
        self.store = StoreManager(api: api, isLoggedIn: { tokenStore.isLoggedIn })
        self.connectReporter = ConnectReporter(api: api)
        self.isAuthenticated = tokenStore.isLoggedIn
        self.hasAcceptedPrivacyNotice = defaults.bool(forKey: Self.privacyNoticeKey)

        client.onSessionExpired = { [weak self] in
            Task { @MainActor in self?.handleSessionExpired() }
        }
    }

    func start() async {
        store.startListeningForTransactions()
        await tunnel.restore()
    }

    func acceptPrivacyNotice() {
        defaults.set(true, forKey: Self.privacyNoticeKey)
        hasAcceptedPrivacyNotice = true
    }

    func didAuthenticate(email: String) {
        tokenStore.saveEmail(email)
        isAuthenticated = true
    }

    func logout() async {
        await tunnel.forgetConfiguration()
        try? await api.logout()
        tokenStore.clear()
        isAuthenticated = false
    }

    func accountDeleted() async {
        await tunnel.forgetConfiguration()
        tokenStore.clear()
        isAuthenticated = false
    }

    func handleSessionExpired() {
        tokenStore.clear()
        isAuthenticated = false
    }
}
