import Foundation
import NetworkExtension

enum VpnState {
    case disconnected
    case connecting
    case connected
}

struct ExitUnreachableError: LocalizedError {
    let serverName: String
    var errorDescription: String? { String(localized: "This location isn't carrying traffic from your network right now.") }
}

struct TunnelConnectError: LocalizedError {
    enum Kind {
        case handshakeTimeout
        case other
    }

    let message: String
    var kind: Kind = .other
    var detail: String?
    var errorDescription: String? { message }
}

struct VpnPermissionDeniedError: LocalizedError {
    var errorDescription: String? { String(localized: "Allow VolyaVPN to add a VPN configuration to connect.") }
}

@MainActor
final class TunnelManager: ObservableObject {
    @Published private(set) var state: VpnState = .disconnected
    @Published private(set) var connectedServer: String?
    private(set) var lastConnectStats = ConnectStats(transport: ConnectRoute.direct.transportName, attempts: 0)

    private let healthProbe: TunnelHealthProbe
    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?
    private var isConnectFlowActive = false

    init(healthProbe: TunnelHealthProbe = TunnelHealthProbe()) {
        self.healthProbe = healthProbe
    }

    func restore() async {
        let managers = (try? await NETunnelProviderManager.loadAllFromPreferences()) ?? []
        guard let existing = managers.first(where: Self.isOurs) else { return }
        attach(existing)
        syncWithSystemStatus()
    }

    func connect(session: VpnSessionDTO, serverName: String, serverId: Int, privateKey: String) async throws {
        isConnectFlowActive = true
        state = .connecting
        defer { isConnectFlowActive = false }

        let routes = ConnectPlan.routes(for: session)
        lastConnectStats = ConnectStats(transport: routes[0].transportName, attempts: 0)

        do {
            var lastFailure: TunnelConnectError?
            for (index, route) in routes.enumerated() {
                if index > 0 {
                    try await pauseBeforeRetry()
                }
                lastConnectStats = ConnectStats(transport: route.transportName, attempts: index + 1)
                do {
                    try await attempt(
                        route,
                        session: session,
                        serverName: serverName,
                        serverId: serverId,
                        privateKey: privateKey,
                        timeout: ConnectPlan.timeout(routes: routes, index: index)
                    )
                    lastFailure = nil
                    break
                } catch let failure as TunnelConnectError where failure.kind == .handshakeTimeout || route.isFallback {
                    lastFailure = failure
                }
            }
            if let lastFailure {
                throw lastFailure
            }

            guard await healthProbe.isExitUsable() else {
                if let manager {
                    await stop(manager)
                }
                throw ExitUnreachableError(serverName: serverName)
            }

            connectedServer = serverName
            state = .connected
        } catch {
            connectedServer = nil
            state = .disconnected
            throw error
        }
    }

    private func attempt(
        _ route: ConnectRoute,
        session: VpnSessionDTO,
        serverName: String,
        serverId: Int,
        privateKey: String,
        timeout: TimeInterval
    ) async throws {
        let spec = TunnelSpec(
            session: session,
            privateKey: privateKey,
            serverName: serverName,
            serverId: serverId,
            endpoint: route.endpointOverride,
            wss: route.wssTransport,
            handshakeTimeout: timeout
        )
        let manager = try await install(spec)

        do {
            try manager.connection.startVPNTunnel()
        } catch {
            throw TunnelConnectError(
                message: String(localized: "Couldn't start the VPN: \(error.localizedDescription)"),
                detail: ConnectReporter.describe(error)
            )
        }

        let status = await waitForOutcome(of: manager.connection, timeout: timeout + Self.extensionStartAllowance)
        guard status == .connected else {
            if manager.connection.status != .disconnected && manager.connection.status != .invalid {
                await stop(manager)
            }
            throw await connectFailure(for: manager.connection)
        }
    }

    private func pauseBeforeRetry() async throws {
        if let manager, manager.connection.status != .disconnected, manager.connection.status != .invalid {
            await stop(manager)
        }
        try await Task.sleep(nanoseconds: Self.retryPauseNanoseconds)
    }

    func refreshStatus() {
        syncWithSystemStatus()
    }

    func disconnect() async {
        if let manager {
            await stop(manager)
        }
        connectedServer = nil
        state = .disconnected
    }

    func forgetConfiguration() async {
        await disconnect()
        guard let manager else { return }
        let proto = (manager.protocolConfiguration as? NETunnelProviderProtocol) ?? NETunnelProviderProtocol()
        proto.providerConfiguration = [:]
        manager.protocolConfiguration = proto
        manager.isEnabled = false
        try? await manager.saveToPreferences()
    }

    private func install(_ spec: TunnelSpec) async throws -> NETunnelProviderManager {
        let manager = self.manager ?? NETunnelProviderManager()

        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = AppConfig.tunnelBundleIdentifier
        proto.serverAddress = spec.wss?.host ?? spec.endpoint
        proto.providerConfiguration = try spec.providerConfiguration()
        manager.protocolConfiguration = proto
        manager.localizedDescription = AppConfig.tunnelDescription
        manager.isEnabled = true

        do {
            try await manager.saveToPreferences()
            try await manager.loadFromPreferences()
        } catch let error as NEVPNError where error.code == .configurationReadWriteFailed {
            throw VpnPermissionDeniedError()
        } catch {
            throw TunnelConnectError(message: String(localized: "Couldn't save the VPN configuration: \(error.localizedDescription)"))
        }

        attach(manager)
        return manager
    }

    private func attach(_ manager: NETunnelProviderManager) {
        guard self.manager !== manager || statusObserver == nil else { return }
        if let statusObserver {
            NotificationCenter.default.removeObserver(statusObserver)
        }
        self.manager = manager
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: manager.connection,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.syncWithSystemStatus() }
        }
    }

    private func syncWithSystemStatus() {
        guard !isConnectFlowActive, let manager else { return }
        switch manager.connection.status {
        case .connected:
            let spec = TunnelSpec(providerConfiguration: (manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration)
            connectedServer = spec?.serverName
            state = .connected
        case .connecting, .reasserting:
            state = .connecting
        case .disconnecting, .disconnected, .invalid:
            connectedServer = nil
            state = .disconnected
        @unknown default:
            connectedServer = nil
            state = .disconnected
        }
    }

    private func waitForOutcome(of connection: NEVPNConnection, timeout: TimeInterval) async -> NEVPNStatus {
        let started = Date()
        var sawProgress = false
        while Date().timeIntervalSince(started) < timeout {
            let status = connection.status
            switch status {
            case .connected:
                return status
            case .connecting, .reasserting:
                sawProgress = true
            case .disconnected, .invalid:
                if sawProgress || Date().timeIntervalSince(started) > 3 { return status }
            default:
                break
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return connection.status
    }

    private func stop(_ manager: NETunnelProviderManager) async {
        manager.connection.stopVPNTunnel()
        let started = Date()
        while Date().timeIntervalSince(started) < 5 {
            let status = manager.connection.status
            if status == .disconnected || status == .invalid { return }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    private func connectFailure(for connection: NEVPNConnection) async -> Error {
        let lastError: Error? = await withCheckedContinuation { continuation in
            connection.fetchLastDisconnectError { error in
                continuation.resume(returning: error)
            }
        }
        guard let lastError else {
            return TunnelConnectError(
                message: TunnelFailure.handshakeTimeout.message,
                kind: .handshakeTimeout,
                detail: "no disconnect error from the extension, status \(connection.status.rawValue)"
            )
        }
        guard let failure = TunnelFailure(error: lastError) else {
            return TunnelConnectError(message: TunnelFailure.adapterFailed.message, detail: ConnectReporter.describe(lastError))
        }
        return TunnelConnectError(
            message: failure.message,
            kind: failure == .handshakeTimeout ? .handshakeTimeout : .other,
            detail: "extension: \(failure)"
        )
    }

    private static let extensionStartAllowance: TimeInterval = 18
    private static let retryPauseNanoseconds: UInt64 = 1_000_000_000

    private static func isOurs(_ manager: NETunnelProviderManager) -> Bool {
        (manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == AppConfig.tunnelBundleIdentifier
    }
}
