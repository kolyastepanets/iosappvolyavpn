import Foundation

struct UserDTO: Decodable, Equatable {
    let id: Int
    let email: String
}

struct AuthResponse: Decodable {
    let message: String?
    let user: UserDTO
}

struct ServerDTO: Decodable, Identifiable, Hashable {
    let id: Int
    let country: String
    let name: String

    var isUkraine: Bool { country.caseInsensitiveCompare("ukraine") == .orderedSame }

    var displayName: String {
        switch name {
        case "Ukraine": return String(localized: "Ukraine")
        case "USA": return String(localized: "USA")
        default: return name
        }
    }
}

struct EntitlementResponse: Decodable {
    let subscribed: Bool
    let planKey: String?
    let plan: String?
    let free: FreeUsageDTO?
    let subscription: SubscriptionDTO?
    let user: UserDTO?

    var freeUsage: FreeUsageDTO? { plan == "free" ? free : nil }
}

struct FreeUsageDTO: Decodable, Equatable {
    let usedBytes: Int64
    let capBytes: Int64
}

struct SubscriptionDTO: Decodable, Equatable {
    let provider: String
    let planKey: String?
    let status: String
    let currentPeriodEnd: String?
    let cancelAtPeriodEnd: Bool

    static let appStoreProvider = "app_store"

    var planName: String? {
        guard let planKey else { return nil }
        switch planKey {
        case "monthly": return String(localized: "Monthly")
        case "annual": return String(localized: "Annual")
        case "two_year": return String(localized: "2-Year")
        case "day_pass": return String(localized: "1-Day Pass")
        case "trial": return String(localized: "Trial")
        default: return planKey.prefix(1).uppercased() + planKey.dropFirst()
        }
    }
}

struct VpnSessionResponse: Decodable {
    let vpnSession: VpnSessionDTO
}

struct VpnSessionDTO: Decodable {
    let peerId: Int
    let interface: InterfaceDTO
    let peer: PeerDTO
    let transport: TransportDTO?
    let fallbackTransport: TransportDTO?
    let fallbackFirst: Bool?
    let relayEndpoint: String?
    let relayFirst: Bool?
}

struct InterfaceDTO: Decodable {
    let address: String
    let dns: String
    let mtu: Int
    let amnezia: Bool
    let awg: AwgDTO

    private enum CodingKeys: String, CodingKey {
        case address, dns, mtu, amnezia, awg
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        address = try container.decode(String.self, forKey: .address)
        dns = try container.decodeIfPresent(String.self, forKey: .dns) ?? ""
        mtu = try container.decodeIfPresent(Int.self, forKey: .mtu) ?? 0
        amnezia = try container.decodeIfPresent(Bool.self, forKey: .amnezia) ?? false
        awg = try container.decodeIfPresent(AwgDTO.self, forKey: .awg) ?? AwgDTO()
    }
}

struct AwgDTO: Decodable {
    var jc = 0
    var jmin = 0
    var jmax = 0
    var s1 = 0
    var s2 = 0
    var h1 = "0"
    var h2 = "0"
    var h3 = "0"
    var h4 = "0"

    private enum CodingKeys: String, CodingKey {
        case jc, jmin, jmax, s1, s2, h1, h2, h3, h4
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        jc = try container.decodeIfPresent(Int.self, forKey: .jc) ?? 0
        jmin = try container.decodeIfPresent(Int.self, forKey: .jmin) ?? 0
        jmax = try container.decodeIfPresent(Int.self, forKey: .jmax) ?? 0
        s1 = try container.decodeIfPresent(Int.self, forKey: .s1) ?? 0
        s2 = try container.decodeIfPresent(Int.self, forKey: .s2) ?? 0
        h1 = try Self.header(container, .h1)
        h2 = try Self.header(container, .h2)
        h3 = try Self.header(container, .h3)
        h4 = try Self.header(container, .h4)
    }

    private static func header(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) throws -> String {
        if let number = try? container.decodeIfPresent(Int64.self, forKey: key) {
            return String(number)
        }
        return try container.decodeIfPresent(String.self, forKey: key) ?? "0"
    }
}

struct TransportDTO: Decodable, Equatable {
    let type: String
    let host: String
    let port: Int
    let path: String
    let localPort: Int
    let remotePort: Int

    var isWss: Bool { type == "wss" }

    private enum CodingKeys: String, CodingKey {
        case type, host, port, path, localPort, remotePort
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decodeIfPresent(String.self, forKey: .type) ?? "direct"
        host = try container.decodeIfPresent(String.self, forKey: .host) ?? ""
        port = try container.decodeIfPresent(Int.self, forKey: .port) ?? 443
        path = try container.decodeIfPresent(String.self, forKey: .path) ?? ""
        localPort = try container.decodeIfPresent(Int.self, forKey: .localPort) ?? 51820
        remotePort = try container.decodeIfPresent(Int.self, forKey: .remotePort) ?? 443
    }
}

struct PeerDTO: Decodable {
    let publicKey: String
    let endpoint: String
    let allowedIps: String
    let persistentKeepalive: Int
}

struct LoginRequest: Encodable {
    struct Credentials: Encodable {
        let email: String
        let password: String
    }
    let user: Credentials
}

struct SignupRequest: Encodable {
    struct Credentials: Encodable {
        let email: String
        let password: String
        let passwordConfirmation: String
    }
    let user: Credentials
}

struct IdTokenRequest: Encodable {
    let idToken: String
}

struct AppleAuthRequest: Encodable {
    let idToken: String
    let authorizationCode: String?
}

struct VpnSessionRequest: Encodable {
    let serverId: Int
    let deviceName: String
    let devicePublicKey: String
}

struct AppStorePurchaseRequest: Encodable {
    let signedTransaction: String
    let signedRenewalInfo: String?
}

struct ConnectReportRequest: Encodable {
    let connectReport: ConnectReportDTO
}

struct ConnectReportDTO: Encodable, Equatable {
    let peerId: Int
    let outcome: String
    let transport: String?
    let attempts: Int
    let durationMs: Int
    let networkType: String
    let errorMessage: String?
    let appVersion: String
    let platform: String
}
