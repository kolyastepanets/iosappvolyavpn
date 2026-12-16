import Foundation
import Network
import os

enum WssBridgeError: Error {
    case invalidPort(Int)
}

final class WssBridge {
    private static let maxPendingDatagrams = 64
    private static let pingInterval: TimeInterval = 20

    private let config: TunnelSpec.Wss
    private let log: Logger
    private let queue = DispatchQueue(label: "com.volyavpn.app.PacketTunnel.wss")
    private var listener: NWListener?
    private var local: NWConnection?
    private var remote: NWConnection?
    private var remoteReady = false
    private var pending: [Data] = []
    private var pingTimer: DispatchSourceTimer?
    private var stopped = false

    init(config: TunnelSpec.Wss, log: Logger) {
        self.config = config
        self.log = log
    }

    func start(completion: @escaping (Error?) -> Void) {
        guard config.localPort > 0, let port = NWEndpoint.Port(rawValue: UInt16(clamping: config.localPort)) else {
            completion(WssBridgeError.invalidPort(config.localPort))
            return
        }

        let parameters = NWParameters.udp
        parameters.requiredInterfaceType = .loopback
        parameters.allowLocalEndpointReuse = true

        let listener: NWListener
        do {
            listener = try NWListener(using: parameters, on: port)
        } catch {
            completion(error)
            return
        }

        var reported = false
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                guard !reported else { return }
                reported = true
                completion(nil)
            case .failed(let error):
                self?.log.error("wss listener failed: \(String(describing: error), privacy: .public)")
                guard !reported else { return }
                reported = true
                completion(error)
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }

        queue.async {
            self.listener = listener
            listener.start(queue: self.queue)
            self.connectRemote()
            self.startPings()
        }
    }

    func stop() {
        queue.async {
            self.stopped = true
            self.pingTimer?.cancel()
            self.pingTimer = nil
            self.listener?.cancel()
            self.listener = nil
            self.local?.cancel()
            self.local = nil
            let remote = self.remote
            self.remote = nil
            self.remoteReady = false
            remote?.cancel()
            self.pending.removeAll()
        }
    }

    private func accept(_ connection: NWConnection) {
        guard !stopped else {
            connection.cancel()
            return
        }
        local?.cancel()
        local = connection
        connection.start(queue: queue)
        receiveLocal(connection)
    }

    private func receiveLocal(_ connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self, connection === self.local else { return }
            if let data, !data.isEmpty {
                self.forward(data)
            }
            if error == nil {
                self.receiveLocal(connection)
            }
        }
    }

    private func forward(_ datagram: Data) {
        guard !stopped else { return }
        guard let remote, remoteReady else {
            if pending.count < Self.maxPendingDatagrams {
                pending.append(datagram)
            }
            connectRemote()
            return
        }
        send(datagram, over: remote)
    }

    private func send(_ datagram: Data, over connection: NWConnection) {
        let metadata = NWProtocolWebSocket.Metadata(opcode: .binary)
        let context = NWConnection.ContentContext(identifier: "datagram", metadata: [metadata])
        connection.send(content: datagram, contentContext: context, isComplete: true, completion: .contentProcessed { [weak self] error in
            if let error {
                self?.log.error("wss send failed: \(String(describing: error), privacy: .public)")
            }
        })
    }

    private func connectRemote() {
        guard !stopped, remote == nil else { return }

        var components = URLComponents()
        components.scheme = "wss"
        components.host = config.host
        components.port = config.port
        components.path = WstunnelToken.upgradePath(prefix: config.path)
        guard let url = components.url else {
            log.error("wss: cannot build a URL for host \(self.config.host, privacy: .public)")
            return
        }

        let webSocket = NWProtocolWebSocket.Options()
        webSocket.autoReplyPing = true
        webSocket.setSubprotocols(["v1", WstunnelToken.headerPrefix + WstunnelToken.udp(remotePort: config.remotePort)])

        let parameters = NWParameters(tls: NWProtocolTLS.Options(), tcp: NWProtocolTCP.Options())
        parameters.defaultProtocolStack.applicationProtocols.insert(webSocket, at: 0)

        let connection = NWConnection(to: .url(url), using: parameters)
        remote = connection
        remoteReady = false
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, connection === self.remote else { return }
            switch state {
            case .ready:
                self.log.info("wss: connected to \(self.config.host, privacy: .public)")
                self.remoteReady = true
                let queued = self.pending
                self.pending.removeAll()
                queued.forEach { self.send($0, over: connection) }
                self.receiveRemote(connection)
            case .failed(let error), .waiting(let error):
                self.log.error("wss connection to \(self.config.host, privacy: .public): \(String(describing: error), privacy: .public)")
                self.resetRemote(connection)
            case .cancelled:
                self.resetRemote(connection)
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func receiveRemote(_ connection: NWConnection) {
        connection.receiveMessage { [weak self] data, context, _, error in
            guard let self, connection === self.remote else { return }
            if let data, !data.isEmpty,
               let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata,
               metadata.opcode == .binary {
                self.local?.send(content: data, completion: .idempotent)
            }
            if let error {
                self.log.error("wss receive failed: \(String(describing: error), privacy: .public)")
                self.resetRemote(connection)
            } else {
                self.receiveRemote(connection)
            }
        }
    }

    private func resetRemote(_ connection: NWConnection) {
        guard connection === remote else { return }
        remote = nil
        remoteReady = false
        connection.cancel()
    }

    private func startPings() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + Self.pingInterval, repeating: Self.pingInterval)
        timer.setEventHandler { [weak self] in
            guard let self, let remote = self.remote, self.remoteReady else { return }
            let metadata = NWProtocolWebSocket.Metadata(opcode: .ping)
            let context = NWConnection.ContentContext(identifier: "ping", metadata: [metadata])
            remote.send(content: Data(), contentContext: context, isComplete: true, completion: .idempotent)
        }
        timer.resume()
        pingTimer = timer
    }
}
