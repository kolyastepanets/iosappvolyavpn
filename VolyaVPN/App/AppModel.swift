import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var isAuthenticated: Bool

    let tokenStore: TokenStore
    let wgKeyStore: WgKeyStore
    let api: VolyaAPI
    let tunnel: TunnelManager
    let store: StoreManager

    init() {
        let keychain = Keychain(service: Bundle.main.bundleIdentifier ?? "com.volyavpn.app")
        let tokenStore = TokenStore(keychain: keychain)
        let client = APIClient(baseURL: AppConfig.apiBaseURL, tokenStore: tokenStore)
        let api = VolyaAPI(client: client)

        self.tokenStore = tokenStore
        self.wgKeyStore = WgKeyStore(keychain: keychain)
        self.api = api
        self.tunnel = TunnelManager()
        self.store = StoreManager(api: api, isLoggedIn: { tokenStore.isLoggedIn })
        self.isAuthenticated = tokenStore.isLoggedIn

        client.onSessionExpired = { [weak self] in
            Task { @MainActor in self?.handleSessionExpired() }
        }
    }

    func start() async {
        store.startListeningForTransactions()
        await tunnel.restore()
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
