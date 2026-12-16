import NetworkExtension
import WireGuardKit
import os

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private static let log = Logger(subsystem: "com.volyavpn.app.PacketTunnel", category: "tunnel")
    private static let defaultHandshakeTimeout: TimeInterval = 12
    private static let handshakePollInterval: TimeInterval = 0.5

    private var wssBridge: WssBridge?

    private lazy var adapter = WireGuardAdapter(with: self) { level, message in
        switch level {
        case .error:
            Self.log.error("\(message, privacy: .public)")
        default:
            Self.log.debug("\(message, privacy: .public)")
        }
    }

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        let providerConfiguration = (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration
        let configuration: TunnelConfiguration
        let handshakeTimeout: TimeInterval
        let wss: TunnelSpec.Wss?
        do {
            guard let spec = TunnelSpec(providerConfiguration: providerConfiguration) else {
                throw TunnelSpecError.missing
            }
            configuration = try spec.tunnelConfiguration()
            handshakeTimeout = spec.handshakeTimeout ?? Self.defaultHandshakeTimeout
            wss = spec.wss
        } catch {
            Self.log.error("invalid tunnel configuration: \(String(describing: error), privacy: .public)")
            completionHandler(TunnelFailure.invalidConfiguration.error)
            return
        }

        guard let wss else {
            startAdapter(configuration, handshakeTimeout: handshakeTimeout, completionHandler: completionHandler)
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
            self.startAdapter(configuration, handshakeTimeout: handshakeTimeout, completionHandler: completionHandler)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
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
