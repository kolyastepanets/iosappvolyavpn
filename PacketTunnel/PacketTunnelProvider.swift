import NetworkExtension
import WireGuardKit
import os

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private static let log = Logger(subsystem: "com.volyavpn.app.PacketTunnel", category: "tunnel")
    private static let handshakePollInterval: TimeInterval = 0.5
    private static let retryPause: TimeInterval = 1.5
    private static let callbackTimeout: TimeInterval = 15

    private var wssBridge: WssBridge?
    private var activeSpec: TunnelSpec?
    private var watchdog: Task<Void, Never>?
    private var isStopping = false

    private lazy var tokenStore = TokenStore(
        keychain: Keychain(service: AppConfig.appBundleIdentifier),
        clearsOnFreshInstall: false
    )
    private lazy var api = VolyaAPI(client: APIClient(hosts: APIHosts(AppConfig.apiBaseURLs), tokenStore: tokenStore))
    private lazy var connectReporter = ConnectReporter(api: api)

    private lazy var adapter = WireGuardAdapter(with: self) { level, message in
        switch level {
        case .error:
            Self.log.error("\(message, privacy: .public)")
        default:
            Self.log.debug("\(message, privacy: .public)")
        }
    }

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        DispatchQueue.main.async {
            self.isStopping = false
        }
        let providerConfiguration = (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration
        let spec: TunnelSpec
        let configuration: TunnelConfiguration
        do {
            guard let parsed = TunnelSpec(providerConfiguration: providerConfiguration) else {
                throw TunnelSpecError.missing
            }
            spec = parsed
            configuration = try parsed.tunnelConfiguration()
        } catch {
            Self.log.error("invalid tunnel configuration: \(String(describing: error), privacy: .public)")
            completionHandler(TunnelFailure.invalidConfiguration.error)
            return
        }
        let handshakeTimeout = spec.handshakeTimeout ?? TunnelSpec.defaultHandshakeTimeout

        guard let wss = spec.wss else {
            startAdapter(configuration, spec: spec, handshakeTimeout: handshakeTimeout, completionHandler: completionHandler)
            return
        }

        let bridge = WssBridge(config: wss, log: Self.log)
        wssBridge = bridge
        bridge.start { [weak self] error in
            guard let self else { return }
            if let error {
                Self.log.error("wss bridge failed to start: \(String(describing: error), privacy: .public)")
                self.stopBridge()
                completionHandler(TunnelFailure.adapterFailed.error)
                return
            }
            self.startAdapter(configuration, spec: spec, handshakeTimeout: handshakeTimeout, completionHandler: completionHandler)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            self.isStopping = true
            self.watchdog?.cancel()
            self.watchdog = nil
        }
        adapter.stop { [weak self] error in
            if let error {
                Self.log.error("adapter stop failed: \(String(describing: error), privacy: .public)")
            }
            self?.stopBridge()
            completionHandler()
        }
    }

    private func startAdapter(
        _ configuration: TunnelConfiguration,
        spec: TunnelSpec,
        handshakeTimeout: TimeInterval,
        completionHandler: @escaping (Error?) -> Void
    ) {
        adapter.start(tunnelConfiguration: configuration) { [weak self] adapterError in
            guard let self else { return }
            if let adapterError {
                Self.log.error("adapter start failed: \(String(describing: adapterError), privacy: .public)")
                self.stopBridge()
                completionHandler(TunnelFailure.adapterFailed.error)
                return
            }
            let deadline = Date().addingTimeInterval(handshakeTimeout)
            self.awaitHandshake(until: deadline) { handshaken in
                if handshaken {
                    completionHandler(nil)
                    self.startWatchdog(spec)
                } else {
                    Self.log.error("no handshake within \(handshakeTimeout, privacy: .public)s")
                    self.adapter.stop { _ in
                        self.stopBridge()
                        completionHandler(TunnelFailure.handshakeTimeout.error)
                    }
                }
            }
        }
    }

    private func stopBridge() {
        wssBridge?.stop()
        wssBridge = nil
    }

    private func awaitHandshake(until deadline: Date, completion: @escaping (Bool) -> Void) {
        adapter.getRuntimeConfiguration { [weak self] uapi in
            if let uapi, WireGuardRuntimeStatus.hasCompletedHandshake(uapi) {
                completion(true)
                return
            }
            guard let self, Date() < deadline else {
                completion(false)
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + Self.handshakePollInterval) {
                self.awaitHandshake(until: deadline, completion: completion)
            }
        }
    }
}

extension PacketTunnelProvider {
    private func startWatchdog(_ spec: TunnelSpec) {
        DispatchQueue.main.async {
            guard !self.isStopping else { return }
            self.activeSpec = spec
            self.watchdog?.cancel()
            self.watchdog = Task { @MainActor [weak self] in
                await self?.watchHandshakes()
            }
        }
    }

    @MainActor
    private func watchHandshakes() async {
        var detector = StallDetector()
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: Self.nanoseconds(StallDetector.pollInterval))
            if Task.isCancelled { return }
            guard let latest = await latestHandshake() else { continue }
            let now = Date().timeIntervalSince1970
            let stalled = detector.shouldReconnect(
                latestHandshake: latest,
                wallNow: now,
                monotonicNow: ProcessInfo.processInfo.systemUptime
            )
            guard stalled else { continue }
            guard await recover(silentFor: latest > 0 ? now - latest : nil) else { return }
        }
    }

    @MainActor
    private func recover(silentFor: TimeInterval?) async -> Bool {
        guard let previous = activeSpec else { return false }
        let note = "auto-reconnect: " + (silentFor.map { "no handshake for \(Int($0))s" } ?? "no handshake since the tunnel came up")
        Self.log.error("\(note, privacy: .public)")

        if await establish(previous, note: note) { return true }
        if Task.isCancelled { return false }

        switch StallRecovery.afterFailedReconnect(await checkPlan()) {
        case .freshSession:
            return await reconnectWithFreshSession(replacing: previous)
        case .disconnect:
            giveUp("the account has no access")
            return false
        case .restore:
            await pause()
            return await restore(previous)
        }
    }

    @MainActor
    private func checkPlan() async -> PlanCheck {
        guard tokenStore.isLoggedIn else { return .failed(httpStatus: nil) }
        do {
            return .answered(subscribed: try await api.me().subscribed)
        } catch {
            return .failed(httpStatus: (error as? APIError)?.status)
        }
    }

    @MainActor
    private func reconnectWithFreshSession(replacing previous: TunnelSpec) async -> Bool {
        guard let serverId = previous.serverId,
              let publicKey = PrivateKey(base64Key: previous.privateKey)?.publicKey.base64Key
        else {
            await pause()
            return await restore(previous)
        }

        let session: VpnSessionDTO
        do {
            session = try await api.createVpnSession(
                serverId: serverId,
                deviceName: DeviceInfo.deviceName(publicKey: publicKey),
                devicePublicKey: publicKey
            ).vpnSession
        } catch {
            if Task.isCancelled { return false }
            if StallRecovery.afterSessionError(httpStatus: (error as? APIError)?.status) == .disconnect {
                giveUp("the API refused a new session")
                return false
            }
            await pause()
            return await restore(previous)
        }

        let fresh = TunnelSpec(
            session: session,
            privateKey: previous.privateKey,
            serverName: previous.serverName,
            serverId: serverId
        )
        await pause()
        if await establish(fresh, note: "auto-reconnect: new session") { return true }
        if Task.isCancelled { return false }
        await pause()
        return await restore(fresh.using(fresh.route(matching: previous.currentRoute)))
    }

    @MainActor
    private func establish(_ base: TunnelSpec, note: String) async -> Bool {
        let pending = base.peerId.map { connectReporter.begin(peerId: $0) }
        let routes = base.plannedRoutes
        var failure: String?
        for (index, route) in routes.enumerated() {
            if Task.isCancelled { return false }
            let startedAt = Date().timeIntervalSince1970
            if let error = await apply(route, of: base) {
                failure = error
                continue
            }
            failure = nil
            if await awaitHandshake(since: startedAt, timeout: route.handshakeTimeout) {
                if let pending {
                    connectReporter.finish(pending, outcome: .connected, transport: route.transport, attempts: index + 1, errorMessage: note)
                }
                return true
            }
        }
        if let pending {
            connectReporter.finish(
                pending,
                outcome: failure == nil ? .handshakeTimeout : .tunnelError,
                transport: routes.last?.transport,
                attempts: routes.count,
                errorMessage: failure.map { "\(note); \($0)" } ?? note
            )
        }
        return false
    }

    @MainActor
    private func restore(_ spec: TunnelSpec) async -> Bool {
        if Task.isCancelled { return false }
        if let error = await apply(spec.currentRoute, of: spec) {
            giveUp("could not restore the previous route: \(error)")
            return false
        }
        return true
    }

    @MainActor
    private func apply(_ route: TunnelSpec.Route, of base: TunnelSpec) async -> String? {
        let spec = base.using(route)
        let configuration: TunnelConfiguration
        do {
            configuration = try spec.tunnelConfiguration()
        } catch {
            return "invalid configuration: \(error)"
        }

        if let wss = route.wss {
            stopBridge()
            let bridge = WssBridge(config: wss, log: Self.log)
            wssBridge = bridge
            let bridgeError: String? = await Self.callback(fallback: "wss bridge start timed out" as String?) { finish in
                bridge.start { error in finish(error.map { "wss bridge: \(ConnectReporter.describe($0))" }) }
            }
            if let bridgeError {
                stopBridge()
                return bridgeError
            }
        }

        let adapter = self.adapter
        let updateError: String? = await Self.callback(fallback: "adapter update timed out" as String?) { finish in
            adapter.update(tunnelConfiguration: configuration) { error in finish(error.map { "adapter update: \($0)" }) }
        }
        if let updateError { return updateError }

        if route.wss == nil {
            stopBridge()
        }
        activeSpec = spec
        return nil
    }

    @MainActor
    private func awaitHandshake(since start: TimeInterval, timeout: TimeInterval) async -> Bool {
        let threshold = start.rounded(.down)
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let latest = await latestHandshake(), latest >= threshold { return true }
            if Task.isCancelled { return false }
            try? await Task.sleep(nanoseconds: Self.nanoseconds(Self.handshakePollInterval))
        } while Date() < deadline
        return false
    }

    @MainActor
    private func latestHandshake() async -> TimeInterval? {
        let adapter = self.adapter
        let uapi: String? = await Self.callback(fallback: nil as String?) { finish in
            adapter.getRuntimeConfiguration { finish($0) }
        }
        return uapi.map(WireGuardRuntimeStatus.latestHandshake)
    }

    @MainActor
    private func giveUp(_ reason: String) {
        guard !Task.isCancelled else { return }
        Self.log.error("auto-reconnect stopped the tunnel: \(reason, privacy: .public)")
        watchdog = nil
        cancelTunnelWithError(nil)
    }

    private func pause() async {
        try? await Task.sleep(nanoseconds: Self.nanoseconds(Self.retryPause))
    }

    private static func nanoseconds(_ seconds: TimeInterval) -> UInt64 {
        UInt64(seconds * 1_000_000_000)
    }

    private static func callback<T>(fallback: T, _ start: (@escaping (T) -> Void) -> Void) async -> T {
        await withCheckedContinuation { continuation in
            let lock = NSLock()
            var finished = false
            let finish: (T) -> Void = { value in
                lock.lock()
                defer { lock.unlock() }
                guard !finished else { return }
                finished = true
                continuation.resume(returning: value)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + callbackTimeout) { finish(fallback) }
            start(finish)
        }
    }
}
