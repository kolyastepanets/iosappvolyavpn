import Foundation

struct ConnectionSuggestion: Identifiable {
    let id = UUID()
    let failedServerName: String
    let alternative: ServerDTO?
}

@MainActor
final class HomeViewModel: ObservableObject {
    @Published private(set) var servers: [ServerDTO] = []
    @Published private(set) var selectedServer: ServerDTO?
    @Published private(set) var isLoadingServers = false
    @Published private(set) var isConnecting = false
    @Published private(set) var isSubscribed: Bool?
    @Published var showServerError = false
    @Published var error: String?
    @Published var connectionSuggestion: ConnectionSuggestion?
    @Published var paywallRequested = false

    private let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    var tunnel: TunnelManager { app.tunnel }

    func refresh() {
        refreshServers()
        checkEntitlement()
    }

    func refreshServers() {
        Task {
            if servers.isEmpty { isLoadingServers = true }
            defer { isLoadingServers = false }
            do {
                let loaded = try await app.api.servers()
                let previous = selectedServer
                servers = loaded
                selectedServer = loaded.first { $0.id == previous?.id }
                    ?? loaded.first { $0.name == tunnel.connectedServer }
                    ?? loaded.first
            } catch {
                self.error = "Failed to load servers: \(error.localizedDescription)"
            }
        }
    }

    func checkEntitlement() {
        Task {
            if let entitlement = try? await app.api.me() {
                isSubscribed = entitlement.subscribed
            }
        }
    }

    func server(named name: String) -> ServerDTO? {
        servers.first { $0.name == name }
    }

    func select(_ server: ServerDTO) {
        selectedServer = server
        showServerError = false
    }

    func toggleConnection() {
        switch tunnel.state {
        case .disconnected:
            connect()
        case .connected:
            disconnect()
        case .connecting:
            break
        }
    }

    func connect() {
        guard !isConnecting else { return }
        guard app.tokenStore.isLoggedIn else {
            app.handleSessionExpired()
            return
        }
        guard let server = selectedServer else {
            showServerError = true
            error = "Please select a server first"
            return
        }

        isConnecting = true
        error = nil
        Task {
            defer { isConnecting = false }
            do {
                let publicKey = app.wgKeyStore.publicKeyBase64
                let response = try await app.api.createVpnSession(
                    serverId: server.id,
                    deviceName: DeviceInfo.deviceName(publicKey: publicKey),
                    devicePublicKey: publicKey
                )
                try await tunnel.connect(
                    session: response.vpnSession,
                    serverName: server.name,
                    privateKey: app.wgKeyStore.privateKeyBase64
                )
            } catch let failure as ExitUnreachableError {
                connectionSuggestion = ConnectionSuggestion(
                    failedServerName: failure.serverName,
                    alternative: alternative(to: server)
                )
            } catch let apiError as APIError {
                switch apiError {
                case .http(402, _):
                    isSubscribed = false
                    paywallRequested = true
                case .http(401, _):
                    break
                case .http(let status, let message):
                    error = message ?? "Failed to create VPN session (\(status))"
                default:
                    error = "Failed to create VPN session: \(apiError.localizedDescription)"
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func switchToSuggestion(_ server: ServerDTO) {
        connectionSuggestion = nil
        select(server)
        connect()
    }

    func disconnect() {
        Task { await tunnel.disconnect() }
    }

    func logout() {
        Task { await app.logout() }
    }

    func openPaywall() {
        paywallRequested = true
    }

    private func alternative(to failed: ServerDTO) -> ServerDTO? {
        servers.first { $0.isUkraine && $0.id != failed.id }
            ?? servers.first { $0.id != failed.id }
    }
}
