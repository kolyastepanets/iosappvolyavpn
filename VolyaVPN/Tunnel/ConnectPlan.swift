import Foundation

enum ConnectRoute: Equatable {
    case direct
    case relay(endpoint: String)
    case wss(TransportDTO, isFallback: Bool)

    var transportName: String {
        switch self {
        case .direct: return "direct"
        case .relay: return "relay"
        case .wss: return "wss"
        }
    }

    var endpointOverride: String? {
        if case .relay(let endpoint) = self { return endpoint }
        return nil
    }

    var wssTransport: TransportDTO? {
        if case .wss(let transport, _) = self { return transport }
        return nil
    }

    var isFallback: Bool {
        switch self {
        case .direct: return false
        case .relay: return true
        case .wss(_, let isFallback): return isFallback
        }
    }
}

struct ConnectStats: Equatable {
    var transport: String
    var attempts: Int
}

enum ConnectPlan {
    static let defaultHandshakeTimeout: TimeInterval = 12
    static let directBeforeRelayTimeout: TimeInterval = 7
    static let directAttempts = 3
    static let forcedWssAttempts = 2

    static func routes(for session: VpnSessionDTO) -> [ConnectRoute] {
        if let forced = session.transport, forced.isWss {
            return Array(repeating: .wss(forced, isFallback: false), count: forcedWssAttempts)
        }
        let wss = session.fallbackTransport.flatMap { $0.isWss ? ConnectRoute.wss($0, isFallback: true) : nil }
        let relay = session.relayEndpoint
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .flatMap { $0.isEmpty ? nil : ConnectRoute.relay(endpoint: $0) }

        guard let relay else {
            if let wss {
                return session.fallbackFirst == true ? [wss, .direct] : [.direct, wss]
            }
            return Array(repeating: .direct, count: directAttempts)
        }
        if session.relayFirst == true {
            return [relay, .direct] + (wss.map { [$0] } ?? [])
        }
        if let wss, session.fallbackFirst == true {
            return [wss, .direct, relay]
        }
        return [.direct, relay, wss ?? .direct]
    }

    static func timeout(routes: [ConnectRoute], index: Int) -> TimeInterval {
        guard routes[index] == .direct, index + 1 < routes.count, routes[index + 1].endpointOverride != nil else {
            return defaultHandshakeTimeout
        }
        return directBeforeRelayTimeout
    }
}
