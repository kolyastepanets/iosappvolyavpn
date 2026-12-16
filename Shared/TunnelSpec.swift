import Foundation

struct TunnelSpec: Codable, Equatable {
    struct Wss: Codable, Equatable {
        var host: String
        var port: Int
        var path: String
        var localPort: Int
        var remotePort: Int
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

    static let providerConfigurationKey = "tunnelSpec"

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
        wss: Wss? = nil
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
    }

    init?(providerConfiguration: [String: Any]?) {
        guard
            let data = providerConfiguration?[Self.providerConfigurationKey] as? Data,
            let spec = try? JSONDecoder().decode(TunnelSpec.self, from: data)
        else { return nil }
        self = spec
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
    static func hasCompletedHandshake(_ uapiConfiguration: String) -> Bool {
        uapiConfiguration
            .split(whereSeparator: \.isNewline)
            .contains { line in
                guard line.hasPrefix("last_handshake_time_sec=") else { return false }
                let value = line.dropFirst("last_handshake_time_sec=".count)
                return (Int64(value) ?? 0) > 0
            }
    }
}
