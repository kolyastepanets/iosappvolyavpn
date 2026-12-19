import Foundation

struct TunnelSpec: Codable, Equatable {
    struct Wss: Codable, Equatable {
        var host: String
        var port: Int
        var path: String
        var localPort: Int
        var remotePort: Int
    }

    struct Route: Codable, Equatable {
        var transport: String
        var endpoint: String
        var wss: Wss?
        var handshakeTimeout: Double
    }

    struct Obfuscation: Codable, Equatable {
        var jc: Int
        var jmin: Int
        var jmax: Int
        var s1: Int
        var s2: Int
        var h1: String
        var h2: String
        var h3: String
        var h4: String
    }

    var serverName: String
    var privateKey: String
    var addresses: [String]
    var dns: [String]
    var mtu: Int
    var obfuscation: Obfuscation?
    var peerPublicKey: String
    var endpoint: String
    var allowedIPs: [String]
    var persistentKeepalive: Int
    var handshakeTimeout: Double?
    var wss: Wss?
    var peerId: Int?
    var serverId: Int?
    var routes: [Route]?

    static let providerConfigurationKey = "tunnelSpec"
    static let defaultHandshakeTimeout: Double = 12

    func providerConfiguration() throws -> [String: Any] {
        [Self.providerConfigurationKey: try JSONEncoder().encode(self)]
    }

    init(
        serverName: String,
        privateKey: String,
        addresses: [String],
        dns: [String],
        mtu: Int,
        obfuscation: Obfuscation?,
        peerPublicKey: String,
        endpoint: String,
        allowedIPs: [String],
        persistentKeepalive: Int,
        handshakeTimeout: Double? = nil,
        wss: Wss? = nil,
        peerId: Int? = nil,
        serverId: Int? = nil,
        routes: [Route]? = nil
    ) {
        self.serverName = serverName
        self.privateKey = privateKey
        self.addresses = addresses
        self.dns = dns
        self.mtu = mtu
        self.obfuscation = obfuscation
        self.peerPublicKey = peerPublicKey
        self.endpoint = endpoint
        self.allowedIPs = allowedIPs
        self.persistentKeepalive = persistentKeepalive
        self.handshakeTimeout = handshakeTimeout
        self.wss = wss
        self.peerId = peerId
        self.serverId = serverId
        self.routes = routes
    }

    init?(providerConfiguration: [String: Any]?) {
        guard
            let data = providerConfiguration?[Self.providerConfigurationKey] as? Data,
            let spec = try? JSONDecoder().decode(TunnelSpec.self, from: data)
        else { return nil }
        self = spec
    }

    var currentRoute: Route {
        routes?.first { $0.endpoint == endpoint && $0.wss == wss }
            ?? Route(
                transport: wss == nil ? "direct" : "wss",
                endpoint: endpoint,
                wss: wss,
                handshakeTimeout: handshakeTimeout ?? Self.defaultHandshakeTimeout
            )
    }

    var plannedRoutes: [Route] {
        guard let routes, !routes.isEmpty else { return [currentRoute] }
        return routes
    }

    func route(matching other: Route) -> Route {
        plannedRoutes.first { $0.transport == other.transport } ?? plannedRoutes[0]
    }

    func using(_ route: Route) -> TunnelSpec {
        var spec = self
        spec.endpoint = route.endpoint
        spec.wss = route.wss
        spec.handshakeTimeout = route.handshakeTimeout
        return spec
    }

    static func loopbackEndpoint(port: Int) -> String {
        "127.0.0.1:\(port)"
    }

    static func splitList(_ value: String) -> [String] {
        value
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

enum TunnelFailure: Int {
    case invalidConfiguration = 1
    case adapterFailed = 2
    case handshakeTimeout = 3

    static let domain = "com.volyavpn.tunnel"

    var error: NSError {
        NSError(domain: Self.domain, code: rawValue, userInfo: [NSLocalizedDescriptionKey: message])
    }

    init?(error: Error) {
        let nsError = error as NSError
        guard nsError.domain == Self.domain else { return nil }
        self.init(rawValue: nsError.code)
    }

    var message: String {
        switch self {
        case .invalidConfiguration:
            return String(localized: "The VPN configuration is invalid. Please try again.")
        case .adapterFailed:
            return String(localized: "Couldn't start the VPN tunnel.")
        case .handshakeTimeout:
            return String(localized: "Couldn't reach the VPN server. Your network may be blocking the connection.")
        }
    }
}

enum WireGuardRuntimeStatus {
    private static let handshakePrefix = "last_handshake_time_sec="

    static func hasCompletedHandshake(_ uapiConfiguration: String) -> Bool {
        latestHandshake(uapiConfiguration) > 0
    }

    static func latestHandshake(_ uapiConfiguration: String) -> TimeInterval {
        uapiConfiguration
            .split(whereSeparator: \.isNewline)
            .compactMap { line -> Int64? in
                guard line.hasPrefix(handshakePrefix) else { return nil }
                return Int64(line.dropFirst(handshakePrefix.count))
            }
            .max()
            .map { TimeInterval($0) } ?? 0
    }
}
