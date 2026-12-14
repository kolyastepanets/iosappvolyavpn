import StoreKit
import XCTest
@testable import VolyaVPN

final class DTODecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: Data(json.utf8))
    }

    func testDecodesAmneziaSession() throws {
        let response = try decode(VpnSessionResponse.self, """
        {"vpn_session":{"peer_id":7,
          "interface":{"address":"10.8.0.5/32","dns":"1.1.1.1, 1.0.0.1","mtu":1280,"amnezia":true,
            "awg":{"jc":4,"jmin":40,"jmax":70,"s1":15,"s2":68,"h1":1234567890,"h2":3000000000,"h3":"5-10","h4":4}},
          "peer":{"public_key":"cGVlcg==","endpoint":"130.0.238.92:51820","allowed_ips":"0.0.0.0/0, ::/0","persistent_keepalive":25}}}
        """)
        let session = response.vpnSession
        XCTAssertEqual(session.peerId, 7)
        XCTAssertTrue(session.interface.amnezia)
        XCTAssertEqual(session.interface.awg.jc, 4)
        XCTAssertEqual(session.interface.awg.h1, "1234567890")
        XCTAssertEqual(session.interface.awg.h2, "3000000000")
        XCTAssertEqual(session.interface.awg.h3, "5-10")
        XCTAssertEqual(session.peer.allowedIps, "0.0.0.0/0, ::/0")
        XCTAssertEqual(session.peer.persistentKeepalive, 25)
        XCTAssertNil(session.transport)
    }

    func testDefaultsMissingAndNullObfuscationFields() throws {
        let response = try decode(VpnSessionResponse.self, """
        {"vpn_session":{"peer_id":1,
          "interface":{"address":"10.8.0.2/32","dns":"1.1.1.1","mtu":1420,
            "awg":{"jc":null,"jmin":null,"jmax":null,"s1":null,"s2":null,"h1":null,"h2":null,"h3":null,"h4":null}},
          "peer":{"public_key":"cGVlcg==","endpoint":"vpn.example.com:51820","allowed_ips":"0.0.0.0/0","persistent_keepalive":25},
          "transport":{"type":"wss","host":"edge.example.com","path":"/t","local_port":51821}}}
        """)
        let session = response.vpnSession
        XCTAssertFalse(session.interface.amnezia)
        XCTAssertEqual(session.interface.awg.jc, 0)
        XCTAssertEqual(session.interface.awg.h1, "0")
        XCTAssertEqual(session.transport?.isWss, true)
        XCTAssertEqual(session.transport?.port, 443)
        XCTAssertEqual(session.transport?.localPort, 51821)
    }

    func testDecodesEntitlement() throws {
        let entitlement = try decode(EntitlementResponse.self, """
        {"subscribed":true,"subscription":{"provider":"app_store","plan_key":"annual","status":"active",
         "current_period_end":"2027-11-13T10:00:00.000Z","cancel_at_period_end":false},
         "user":{"id":3,"email":"a@b.c"}}
        """)
        XCTAssertTrue(entitlement.subscribed)
        XCTAssertEqual(entitlement.subscription?.provider, SubscriptionDTO.appStoreProvider)
        XCTAssertEqual(entitlement.subscription?.planKey, "annual")
        XCTAssertEqual(entitlement.user?.email, "a@b.c")
    }

    func testEncodesSnakeCaseRequests() throws {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let signup = try encoder.encode(SignupRequest(user: .init(email: "a@b.c", password: "p", passwordConfirmation: "p")))
        let signupJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: signup) as? [String: [String: String]])
        XCTAssertEqual(signupJSON["user"]?["password_confirmation"], "p")

        let purchase = try encoder.encode(AppStorePurchaseRequest(signedTransaction: "jws", signedRenewalInfo: nil))
        let purchaseJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: purchase) as? [String: String])
        XCTAssertEqual(purchaseJSON, ["signed_transaction": "jws"])
    }
}

final class APIErrorTests: XCTestCase {
    func testPrefersErrorsArray() {
        let data = Data(#"{"message":"Sign up failed.","errors":["Email has already been taken"," "]}"#.utf8)
        XCTAssertEqual(APIError.serverMessage(from: data), "Email has already been taken")
    }

    func testFallsBackToErrorThenMessage() {
        XCTAssertEqual(APIError.serverMessage(from: Data(#"{"error":"Device limit reached"}"#.utf8)), "Device limit reached")
        XCTAssertEqual(APIError.serverMessage(from: Data(#"{"message":"Google sign in failed."}"#.utf8)), "Google sign in failed.")
        XCTAssertNil(APIError.serverMessage(from: Data("<html>".utf8)))
    }
}

final class TunnelSpecTests: XCTestCase {
    func testHandshakeDetection() {
        let waiting = "private_key=abc\npublic_key=def\nlast_handshake_time_sec=0\nlast_handshake_time_nsec=0\n"
        let done = "public_key=def\nlast_handshake_time_sec=1763030000\nlast_handshake_time_nsec=12\n"
        XCTAssertFalse(WireGuardRuntimeStatus.hasCompletedHandshake(waiting))
        XCTAssertTrue(WireGuardRuntimeStatus.hasCompletedHandshake(done))
        XCTAssertFalse(WireGuardRuntimeStatus.hasCompletedHandshake(""))
    }

    func testBuildsSpecFromSession() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let session = try decoder.decode(VpnSessionResponse.self, from: Data("""
        {"vpn_session":{"peer_id":1,
          "interface":{"address":"10.8.0.2/32","dns":"1.1.1.1, 1.0.0.1","mtu":1000,"amnezia":false},
          "peer":{"public_key":"cGVlcg==","endpoint":"vpn.example.com:51820","allowed_ips":"0.0.0.0/0, ::/0","persistent_keepalive":25}}}
        """.utf8)).vpnSession

        let spec = TunnelSpec(session: session, privateKey: "key", serverName: "USA")
        XCTAssertEqual(spec.addresses, ["10.8.0.2/32"])
        XCTAssertEqual(spec.dns, ["1.1.1.1", "1.0.0.1"])
        XCTAssertEqual(spec.allowedIPs, ["0.0.0.0/0", "::/0"])
        XCTAssertNil(spec.obfuscation)
        XCTAssertEqual(spec.mtu, 1000)

        let restored = TunnelSpec(providerConfiguration: try spec.providerConfiguration())
        XCTAssertEqual(restored, spec)
        XCTAssertNil(TunnelSpec(providerConfiguration: [:]))
    }

    func testTunnelFailureRoundTrip() {
        let error = TunnelFailure.handshakeTimeout.error
        XCTAssertEqual(TunnelFailure(error: error), .handshakeTimeout)
        XCTAssertNil(TunnelFailure(error: NSError(domain: "other", code: 3)))
    }
}

final class FreePlanTests: XCTestCase {
    private func decode(_ json: String) throws -> EntitlementResponse {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(EntitlementResponse.self, from: Data(json.utf8))
    }

    func testFreePlanExposesUsage() throws {
        let entitlement = try decode("""
        {"subscribed":false,"plan":"free","free":{"used_bytes":3435973837,"cap_bytes":10737418240},"subscription":null}
        """)
        XCTAssertFalse(entitlement.subscribed)
        XCTAssertEqual(entitlement.freeUsage, FreeUsageDTO(usedBytes: 3_435_973_837, capBytes: 10_737_418_240))
    }

    func testPremiumAndOlderBackendsHaveNoFreeUsage() throws {
        XCTAssertNil(try decode(#"{"subscribed":true,"plan":"premium","free":null}"#).freeUsage)
        XCTAssertNil(try decode(#"{"subscribed":false}"#).freeUsage)
    }

    func testFormatsGigabytesWithOneDecimal() {
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(Gigabytes.format(3_435_973_837, locale: locale), "3.2")
        XCTAssertEqual(Gigabytes.format(10_737_418_240, locale: locale), "10")
        XCTAssertEqual(Gigabytes.format(0, locale: locale), "0")
        XCTAssertEqual(Gigabytes.format(3_435_973_837, locale: Locale(identifier: "uk_UA")), "3,2")
    }

    func testPlanNameFallsBackToCapitalizedKey() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let subscription = try decoder.decode(SubscriptionDTO.self, from: Data("""
        {"provider":"stripe","plan_key":"intro","status":"active","current_period_end":null,"cancel_at_period_end":false}
        """.utf8))
        XCTAssertEqual(subscription.planName, "Intro")
    }
}

final class APIHostsTests: XCTestCase {
    func testParsesSpaceSeparatedBaseURLs() {
        let urls = AppConfig.parseBaseURLs("https://feed.example.com  https://volyavpn.com nonsense ftp://x.y")
        XCTAssertEqual(urls.map(\.absoluteString), ["https://feed.example.com", "https://volyavpn.com"])
        XCTAssertTrue(AppConfig.parseBaseURLs("").isEmpty)
    }

    func testTriesPreferredHostFirst() {
        let a = URL(string: "https://a.example")!
        let b = URL(string: "https://b.example")!
        let hosts = APIHosts([a, b])
        XCTAssertEqual(hosts.inTryOrder(), [a, b])
        hosts.markWorking(b)
        XCTAssertEqual(hosts.current, b)
        XCTAssertEqual(hosts.inTryOrder(), [b, a])
    }
}

final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    static var seenHosts: [String] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.seenHosts.append(request.url?.host ?? "")
        do {
            guard let handler = Self.handler else { throw URLError(.unknown) }
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class APIClientFailoverTests: XCTestCase {
    private let primary = URL(string: "https://primary.example")!
    private let fallback = URL(string: "https://fallback.example")!
    private var hosts: APIHosts!
    private var client: APIClient!
    private var lastLanguage: String?

    override func setUp() {
        super.setUp()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let defaults = UserDefaults(suiteName: "APIClientFailoverTests")!
        defaults.set(true, forKey: "has_launched_before")
        let tokenStore = TokenStore(keychain: Keychain(service: "com.volyavpn.tests.\(UUID().uuidString)"), defaults: defaults)
        hosts = APIHosts([primary, fallback])
        client = APIClient(hosts: hosts, tokenStore: tokenStore, session: URLSession(configuration: configuration), languageCode: { "uk" })
        StubURLProtocol.seenHosts = []
    }

    override func tearDown() {
        StubURLProtocol.handler = nil
        super.tearDown()
    }

    private func ok(_ request: URLRequest, headers: [String: String] = [:]) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: headers)!
        return (response, Data(#"[{"id":1,"country":"Ukraine","name":"Ukraine"}]"#.utf8))
    }

    func testMovesToNextHostOnNetworkErrorAndSticksToIt() async throws {
        StubURLProtocol.handler = { request in
            self.lastLanguage = request.value(forHTTPHeaderField: "Accept-Language")
            if request.url?.host == "primary.example" { throw URLError(.cannotConnectToHost) }
            return self.ok(request)
        }

        let servers: [ServerDTO] = try await client.get("/api/v1/servers")
        XCTAssertEqual(servers.first?.displayName.isEmpty, false)
        XCTAssertEqual(StubURLProtocol.seenHosts, ["primary.example", "fallback.example"])
        XCTAssertEqual(hosts.current, fallback)
        XCTAssertEqual(lastLanguage, "uk")

        StubURLProtocol.seenHosts = []
        let _: [ServerDTO] = try await client.get("/api/v1/servers")
        XCTAssertEqual(StubURLProtocol.seenHosts, ["fallback.example"])
    }

    func testSkipsHostThatAnswersWithCloudflareChallenge() async throws {
        StubURLProtocol.handler = { request in
            if request.url?.host == "primary.example" {
                return self.ok(request, headers: ["cf-mitigated": "challenge"])
            }
            return self.ok(request)
        }

        let _: [ServerDTO] = try await client.get("/api/v1/servers")
        XCTAssertEqual(hosts.current, fallback)
    }

    func testHTTPErrorsDoNotFailOver() async {
        StubURLProtocol.handler = { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 422, httpVersion: nil, headerFields: nil)!
            return (response, Data(#"{"error":"Device limit reached"}"#.utf8))
        }

        do {
            let _: [ServerDTO] = try await client.get("/api/v1/servers")
            XCTFail("expected an HTTP error")
        } catch let error as APIError {
            XCTAssertEqual(error.status, 422)
            XCTAssertEqual(error.errorDescription, "Device limit reached")
        } catch {
            XCTFail("unexpected \(error)")
        }
        XCTAssertEqual(StubURLProtocol.seenHosts, ["primary.example"])
        XCTAssertEqual(hosts.current, primary)
    }
}

final class ConnectReportTests: XCTestCase {
    func testEncodesSnakeCaseAndOmitsNilFields() throws {
        let report = ConnectReportDTO(
            peerId: 42, outcome: ConnectOutcome.handshakeTimeout.rawValue, transport: nil, attempts: 0,
            durationMs: 12_345, networkType: "wifi", errorMessage: nil, appVersion: "1.0.0 (1)", platform: ConnectReporter.platform
        )
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(ConnectReportRequest(connectReport: report))) as? [String: [String: Any]])
        let body = try XCTUnwrap(json["connect_report"])
        XCTAssertEqual(body["peer_id"] as? Int, 42)
        XCTAssertEqual(body["outcome"] as? String, "handshake_timeout")
        XCTAssertEqual(body["duration_ms"] as? Int, 12_345)
        XCTAssertEqual(body["network_type"] as? String, "wifi")
        XCTAssertEqual(body["platform"] as? String, "ios")
        XCTAssertNil(body["transport"])
        XCTAssertNil(body["error_message"])
    }
}

final class DurationTextTests: XCTestCase {
    func testUsesFullUnitNames() {
        let locale = Locale(identifier: "en")
        XCTAssertEqual(PaywallViewModel.durationText(7, .day, locale: locale), "7 days")
        XCTAssertEqual(PaywallViewModel.durationText(1, .week, locale: locale), "1 week")
        XCTAssertEqual(PaywallViewModel.durationText(3, .month, locale: locale), "3 months")
    }
}
