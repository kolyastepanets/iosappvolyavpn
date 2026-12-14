import Foundation

enum APIError: LocalizedError {
    case http(status: Int, message: String?)
    case network(Error)
    case decoding(Error)

    var status: Int? {
        if case .http(let status, _) = self { return status }
        return nil
    }

    var errorDescription: String? {
        switch self {
        case .http(let status, let message):
            return message ?? String(localized: "Request failed (\(status))")
        case .network(let error):
            return String(localized: "Network error: \(error.localizedDescription)")
        case .decoding:
            return String(localized: "Unexpected response from the server")
        }
    }

    static func serverMessage(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let errors = object["errors"] as? [String] {
            let joined = errors.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: ", ")
            if !joined.isEmpty { return joined }
        }
        for key in ["error", "message"] {
            if let value = object[key] as? String, !value.trimmingCharacters(in: .whitespaces).isEmpty {
                return value
            }
        }
        return nil
    }
}

struct HostChallengedError: LocalizedError {
    let host: String
    var errorDescription: String? { "\(host) answered with a Cloudflare challenge" }
}

final class APIClient {
    private static let authPaths = ["/api/v1/login", "/api/v1/signup", "/api/v1/auth/google", "/api/v1/auth/apple"]
    private static let cloudflareMitigatedHeader = "cf-mitigated"

    let hosts: APIHosts
    private let tokenStore: TokenStore
    private let session: URLSession
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let languageCode: () -> String

    var onSessionExpired: (() -> Void)?

    init(
        hosts: APIHosts,
        tokenStore: TokenStore,
        session: URLSession = .shared,
        languageCode: @escaping () -> String = { AppConfig.languageCode }
    ) {
        self.hosts = hosts
        self.tokenStore = tokenStore
        self.session = session
        self.languageCode = languageCode
        encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
    }

    func get<Response: Decodable>(_ path: String) async throws -> Response {
        try decode(try await send("GET", path, body: nil))
    }

    func post<Body: Encodable, Response: Decodable>(_ path: String, _ body: Body) async throws -> Response {
        try decode(try await send("POST", path, body: try encoder.encode(body)))
    }

    func postWithoutResponse<Body: Encodable>(_ path: String, _ body: Body) async throws {
        _ = try await send("POST", path, body: try encoder.encode(body))
    }

    func delete(_ path: String) async throws {
        _ = try await send("DELETE", path, body: nil)
    }

    private func send(_ method: String, _ path: String, body: Data?) async throws -> Data {
        var lastError: Error = URLError(.cannotConnectToHost)
        for baseURL in hosts.inTryOrder() {
            guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL else {
                throw APIError.network(URLError(.badURL))
            }
            let request = makeRequest(method, url: url, body: body)

            let data: Data
            let http: HTTPURLResponse
            do {
                let (received, response) = try await session.data(for: request)
                guard let httpResponse = response as? HTTPURLResponse else {
                    throw URLError(.badServerResponse)
                }
                data = received
                http = httpResponse
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                    throw APIError.network(error)
                }
                lastError = error
                continue
            }

            if http.value(forHTTPHeaderField: Self.cloudflareMitigatedHeader) != nil {
                lastError = HostChallengedError(host: baseURL.host ?? baseURL.absoluteString)
                continue
            }

            hosts.markWorking(baseURL)
            return try handle(data, http, path: path)
        }
        throw APIError.network(lastError)
    }

    private func makeRequest(_ method: String, url: URL, body: Data?) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(languageCode(), forHTTPHeaderField: "Accept-Language")
        if let token = tokenStore.token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }

    private func handle(_ data: Data, _ http: HTTPURLResponse, path: String) throws -> Data {
        if let header = http.value(forHTTPHeaderField: "Authorization") {
            let token = header.replacingOccurrences(of: "Bearer ", with: "").trimmingCharacters(in: .whitespaces)
            if !token.isEmpty { tokenStore.saveToken(token) }
        }

        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 && !Self.authPaths.contains(path) {
                tokenStore.clear()
                onSessionExpired?()
            }
            throw APIError.http(status: http.statusCode, message: APIError.serverMessage(from: data))
        }
        return data
    }

    private func decode<Response: Decodable>(_ data: Data) throws -> Response {
        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw APIError.decoding(error)
        }
    }
}

final class VolyaAPI {
    let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func login(email: String, password: String) async throws -> AuthResponse {
        try await client.post("/api/v1/login", LoginRequest(user: .init(email: email, password: password)))
    }

    func signup(email: String, password: String, passwordConfirmation: String) async throws -> AuthResponse {
        try await client.post(
            "/api/v1/signup",
            SignupRequest(user: .init(email: email, password: password, passwordConfirmation: passwordConfirmation))
        )
    }

    func googleAuth(idToken: String) async throws -> AuthResponse {
        try await client.post("/api/v1/auth/google", IdTokenRequest(idToken: idToken))
    }

    func appleAuth(idToken: String, authorizationCode: String?) async throws -> AuthResponse {
        try await client.post("/api/v1/auth/apple", AppleAuthRequest(idToken: idToken, authorizationCode: authorizationCode))
    }

    func logout() async throws {
        try await client.delete("/api/v1/logout")
    }

    func deleteAccount() async throws {
        try await client.delete("/api/v1/account")
    }

    func servers() async throws -> [ServerDTO] {
        try await client.get("/api/v1/servers")
    }

    func createVpnSession(serverId: Int, deviceName: String, devicePublicKey: String) async throws -> VpnSessionResponse {
        try await client.post(
            "/api/v1/vpn_sessions",
            VpnSessionRequest(serverId: serverId, deviceName: deviceName, devicePublicKey: devicePublicKey)
        )
    }

    func me() async throws -> EntitlementResponse {
        try await client.get("/api/v1/me")
    }

    func verifyAppStorePurchase(signedTransaction: String, signedRenewalInfo: String?) async throws -> EntitlementResponse {
        try await client.post(
            "/api/v1/app_store_purchases",
            AppStorePurchaseRequest(signedTransaction: signedTransaction, signedRenewalInfo: signedRenewalInfo)
        )
    }

    func createConnectReport(_ report: ConnectReportDTO) async throws {
        try await client.postWithoutResponse("/api/v1/connect_reports", ConnectReportRequest(connectReport: report))
    }
}
