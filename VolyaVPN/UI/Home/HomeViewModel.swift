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
    @Published private(set) var freeUsage: FreeUsageDTO?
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
                self.error = String(localized: "Failed to load servers: \(error.localizedDescription)")
            }
        }
    }

    func checkEntitlement() {
        Task {
            if let entitlement = try? await app.api.me() {
                isSubscribed = entitlement.subscribed
                freeUsage = entitlement.freeUsage
            }
        }
    }

    func server(named name: String) -> ServerDTO? {
        servers.first { $0.name == name }
    }

    func displayName(ofServerNamed name: String) -> String {
        server(named: name)?.displayName ?? name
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
            error = String(localized: "Please select a server first")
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
                try await connectTunnel(response.vpnSession, to: server)
            } catch let failure as ExitUnreachableError {
                connectionSuggestion = ConnectionSuggestion(
                    failedServerName: displayName(ofServerNamed: failure.serverName),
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
                    error = message ?? String(localized: "Failed to create VPN session (\(status))")
                default:
                    error = String(localized: "Failed to create VPN session: \(apiError.localizedDescription)")
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func connectTunnel(_ session: VpnSessionDTO, to server: ServerDTO) async throws {
        let reporter = app.connectReporter
        let pending = reporter.begin(peerId: session.peerId)
        do {
            try await tunnel.connect(
                session: session,
                serverName: server.name,
                serverId: server.id,
                privateKey: app.wgKeyStore.privateKeyBase64
            )
            let stats = tunnel.lastConnectStats
            reporter.finish(pending, outcome: .connected, transport: stats.transport, attempts: stats.attempts)
        } catch let failure as ExitUnreachableError {
            let stats = tunnel.lastConnectStats
            reporter.finish(pending, outcome: .exitUnreachable, transport: stats.transport, attempts: stats.attempts)
            throw failure
        } catch let failure as TunnelConnectError {
            let stats = tunnel.lastConnectStats
            switch failure.kind {
            case .handshakeTimeout:
                reporter.finish(pending, outcome: .handshakeTimeout, transport: stats.transport, attempts: stats.attempts, errorMessage: failure.detail)
            case .other:
                reporter.finish(pending, outcome: .tunnelError, transport: stats.transport, attempts: stats.attempts, errorMessage: failure.detail ?? failure.message)
            }
            throw failure
        } catch {
            let stats = tunnel.lastConnectStats
            reporter.finish(pending, outcome: .tunnelError, transport: stats.transport, attempts: stats.attempts, errorMessage: ConnectReporter.describe(error))
            throw error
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
