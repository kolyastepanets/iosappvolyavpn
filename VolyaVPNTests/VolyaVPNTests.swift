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

final class ConnectPlanTests: XCTestCase {
    private func session(_ extra: String = "") throws -> VpnSessionDTO {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(VpnSessionResponse.self, from: Data("""
        {"vpn_session":{"peer_id":1,
          "interface":{"address":"10.8.0.2/32","dns":"1.1.1.1","mtu":1200,"amnezia":false},
          "peer":{"public_key":"cGVlcg==","endpoint":"173.242.60.229:41642","allowed_ips":"0.0.0.0/0","persistent_keepalive":25}
          \(extra)}}
        """.utf8)).vpnSession
    }

    private let relay = ConnectRoute.relay(endpoint: "185.200.84.45:41642")

    func testWithoutRelayRetriesDirectThreeTimes() throws {
        let routes = ConnectPlan.routes(for: try session())
        XCTAssertEqual(routes, [.direct, .direct, .direct])
        XCTAssertEqual(routes.indices.map { ConnectPlan.timeout(routes: routes, index: $0) }, [12, 12, 12])
    }

    func testRelayIsTriedAfterAShortDirectAttempt() throws {
        let routes = ConnectPlan.routes(for: try session(#", "relay_endpoint": "185.200.84.45:41642""#))
        XCTAssertEqual(routes, [.direct, relay, .direct])
        XCTAssertEqual(routes.indices.map { ConnectPlan.timeout(routes: routes, index: $0) }, [7, 12, 12])
        XCTAssertEqual(routes.map(\.transportName), ["direct", "relay", "direct"])
    }

    func testRelayFirstStartsWithTheRelay() throws {
        let routes = ConnectPlan.routes(for: try session(#", "relay_endpoint": "185.200.84.45:41642", "relay_first": true"#))
        XCTAssertEqual(routes, [relay, .direct])
        XCTAssertEqual(routes.indices.map { ConnectPlan.timeout(routes: routes, index: $0) }, [12, 12])
    }

    func testBlankRelayAndRelayFirstAloneAreIgnored() throws {
        XCTAssertEqual(ConnectPlan.routes(for: try session(#", "relay_endpoint": " ""#)), [.direct, .direct, .direct])
        XCTAssertEqual(ConnectPlan.routes(for: try session(#", "relay_first": true"#)), [.direct, .direct, .direct])
    }

    func testRelayRouteOverridesTheEndpointAndCarriesTheTimeout() throws {
        let spec = TunnelSpec(
            session: try session(), privateKey: "key", serverName: "Ukraine",
            endpoint: relay.endpointOverride, handshakeTimeout: 7
        )
        XCTAssertEqual(spec.endpoint, "185.200.84.45:41642")
        XCTAssertEqual(spec.handshakeTimeout, 7)
        XCTAssertEqual(TunnelSpec(providerConfiguration: try spec.providerConfiguration()), spec)
        XCTAssertEqual(TunnelSpec(session: try session(), privateKey: "key", serverName: "Ukraine").endpoint, "173.242.60.229:41642")
    }

    func testConfigsSavedByOlderBuildsStillDecode() throws {
        let legacy = #"{"serverName":"Ukraine","privateKey":"key","addresses":["10.8.0.2/32"],"dns":["1.1.1.1"],"mtu":1200,"peerPublicKey":"cGVlcg==","endpoint":"173.242.60.229:41642","allowedIPs":["0.0.0.0/0"],"persistentKeepalive":25}"#
        let spec = try XCTUnwrap(TunnelSpec(providerConfiguration: [TunnelSpec.providerConfigurationKey: Data(legacy.utf8)]))
        XCTAssertNil(spec.handshakeTimeout)
        XCTAssertEqual(spec.serverName, "Ukraine")
    }
}

final class WssRouteTests: XCTestCase {
    private func session(_ extra: String = "") throws -> VpnSessionDTO {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(VpnSessionResponse.self, from: Data("""
        {"vpn_session":{"peer_id":1,
          "interface":{"address":"10.8.0.2/32","dns":"1.1.1.1","mtu":1200,"amnezia":false},
          "peer":{"public_key":"cGVlcg==","endpoint":"173.242.60.229:41642","allowed_ips":"0.0.0.0/0","persistent_keepalive":25}
          \(extra)}}
        """.utf8)).vpnSession
    }

    private let wssJSON = #""type":"wss","host":"media.littleplanespotter.com","port":443,"path":"s3cretpath","local_port":51820,"remote_port":41642"#

    private func wss(_ s: VpnSessionDTO, fallback: Bool) -> ConnectRoute {
        .wss(fallback ? s.fallbackTransport! : s.transport!, isFallback: fallback)
    }

    func testParsesFallbackTransportWithRemotePort() throws {
        let s = try session(", \"fallback_transport\": {\(wssJSON)}, \"fallback_first\": true")
        XCTAssertEqual(s.fallbackTransport?.remotePort, 41642)
        XCTAssertEqual(s.fallbackTransport?.isWss, true)
        XCTAssertEqual(s.fallbackFirst, true)
    }

    func testAutoServerWithoutRelayTriesDirectThenWss() throws {
        let s = try session(", \"fallback_transport\": {\(wssJSON)}")
        XCTAssertEqual(ConnectPlan.routes(for: s), [.direct, wss(s, fallback: true)])
    }

    func testFallbackFirstStartsWithWss() throws {
        let s = try session(", \"fallback_transport\": {\(wssJSON)}, \"fallback_first\": true")
        XCTAssertEqual(ConnectPlan.routes(for: s), [wss(s, fallback: true), .direct])
    }

    func testAutoServerWithRelayTriesDirectRelayThenWss() throws {
        let s = try session(", \"fallback_transport\": {\(wssJSON)}, \"relay_endpoint\": \"185.200.84.45:41642\"")
        let routes = ConnectPlan.routes(for: s)
        XCTAssertEqual(routes, [.direct, .relay(endpoint: "185.200.84.45:41642"), wss(s, fallback: true)])
        XCTAssertEqual(routes.indices.map { ConnectPlan.timeout(routes: routes, index: $0) }, [7, 12, 12])
        XCTAssertEqual(routes.map(\.transportName), ["direct", "relay", "wss"])
    }

    func testForcedWssServerGetsTwoWssAttempts() throws {
        let s = try session(", \"transport\": {\(wssJSON)}, \"relay_endpoint\": \"185.200.84.45:41642\"")
        XCTAssertEqual(ConnectPlan.routes(for: s), [wss(s, fallback: false), wss(s, fallback: false)])
    }

    func testWssSpecPointsWireGuardAtTheLocalBridge() throws {
        let s = try session(", \"fallback_transport\": {\(wssJSON)}")
        let spec = TunnelSpec(session: s, privateKey: "key", serverName: "Ukraine", wss: s.fallbackTransport, handshakeTimeout: 12)
        XCTAssertEqual(spec.endpoint, "127.0.0.1:51820")
        XCTAssertEqual(spec.wss, TunnelSpec.Wss(host: "media.littleplanespotter.com", port: 443, path: "s3cretpath", localPort: 51820, remotePort: 41642))
        XCTAssertEqual(TunnelSpec(providerConfiguration: try spec.providerConfiguration()), spec)
    }

    func testTokenCarriesTheUdpDestinationLikeWstunnel() throws {
        let id = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
        let parts = WstunnelToken.udp(remotePort: 41642, id: id).split(separator: ".").map(String.init)
        XCTAssertEqual(parts.count, 3)

        func json(_ part: String) throws -> [String: Any] {
            var base64 = part.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
            let data = try XCTUnwrap(Data(base64Encoded: base64))
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }

        XCTAssertEqual(try json(parts[0])["alg"] as? String, "HS256")
        let payload = try json(parts[1])
        XCTAssertEqual(payload["id"] as? String, "6f9619ff-8b86-d011-b42d-00c04fc964ff")
        XCTAssertEqual(payload["r"] as? String, "127.0.0.1")
        XCTAssertEqual(payload["rp"] as? Int, 41642)
        let udp = try XCTUnwrap((payload["p"] as? [String: Any])?["Udp"] as? [String: Any])
        XCTAssertTrue(udp["timeout"] is NSNull)
        XCTAssertFalse(parts[2].isEmpty)
    }

    func testUpgradePathMatchesWstunnel() {
        XCTAssertEqual(WstunnelToken.upgradePath(prefix: "s3cretpath"), "/s3cretpath/events")
        XCTAssertEqual(WstunnelToken.upgradePath(prefix: "/s3cretpath/"), "/s3cretpath/events")
    }
}

final class StallDetectorTests: XCTestCase {
    private let wallNow: TimeInterval = 1_800_000_000
    private let poll = StallDetector.pollInterval
    private var fresh: TimeInterval { wallNow - 60 }
    private var stale: TimeInterval { wallNow - StallDetector.stallAfter - 1 }

    func testFreshHandshakeNeverReconnects() {
        var detector = StallDetector()
        for check in 0..<5 {
            XCTAssertFalse(detector.shouldReconnect(latestHandshake: fresh, wallNow: wallNow, monotonicNow: Double(check) * poll))
        }
    }

    func testStaleHandshakeReconnectsOnTheSecondCheck() {
        var detector = StallDetector()
        XCTAssertFalse(detector.shouldReconnect(latestHandshake: stale, wallNow: wallNow, monotonicNow: 0))
        XCTAssertTrue(detector.shouldReconnect(latestHandshake: stale, wallNow: wallNow, monotonicNow: poll))
    }

    func testMissingHandshakeCountsAsStale() {
        var detector = StallDetector()
        XCTAssertFalse(detector.shouldReconnect(latestHandshake: 0, wallNow: wallNow, monotonicNow: 0))
        XCTAssertTrue(detector.shouldReconnect(latestHandshake: 0, wallNow: wallNow, monotonicNow: poll))
    }

    func testAFreshHandshakeBetweenChecksRestartsTheConfirmation() {
        var detector = StallDetector()
        XCTAssertFalse(detector.shouldReconnect(latestHandshake: stale, wallNow: wallNow, monotonicNow: 0))
        XCTAssertFalse(detector.shouldReconnect(latestHandshake: fresh, wallNow: wallNow, monotonicNow: poll))
        XCTAssertFalse(detector.shouldReconnect(latestHandshake: stale, wallNow: wallNow, monotonicNow: 2 * poll))
        XCTAssertTrue(detector.shouldReconnect(latestHandshake: stale, wallNow: wallNow, monotonicNow: 3 * poll))
    }

    func testAfterAFailedReconnectWaitsBeforeTryingAgain() {
        var detector = StallDetector()
        _ = detector.shouldReconnect(latestHandshake: 0, wallNow: wallNow, monotonicNow: 0)
        XCTAssertTrue(detector.shouldReconnect(latestHandshake: 0, wallNow: wallNow, monotonicNow: poll))
        XCTAssertFalse(detector.shouldReconnect(latestHandshake: 0, wallNow: wallNow, monotonicNow: 2 * poll))
        XCTAssertFalse(detector.shouldReconnect(latestHandshake: 0, wallNow: wallNow, monotonicNow: poll + StallDetector.retryAfter - 1))
        XCTAssertTrue(detector.shouldReconnect(latestHandshake: 0, wallNow: wallNow, monotonicNow: poll + StallDetector.retryAfter))
    }

    func testRecoveryClearsTheRetryWait() {
        var detector = StallDetector()
        _ = detector.shouldReconnect(latestHandshake: stale, wallNow: wallNow, monotonicNow: 0)
        XCTAssertTrue(detector.shouldReconnect(latestHandshake: stale, wallNow: wallNow, monotonicNow: poll))
        XCTAssertFalse(detector.shouldReconnect(latestHandshake: fresh, wallNow: wallNow, monotonicNow: 2 * poll))
        XCTAssertFalse(detector.shouldReconnect(latestHandshake: stale, wallNow: wallNow, monotonicNow: 3 * poll))
        XCTAssertTrue(detector.shouldReconnect(latestHandshake: stale, wallNow: wallNow, monotonicNow: 4 * poll))
    }
}

final class StallRecoveryTests: XCTestCase {
    func testPremiumAccountGetsAFreshSession() {
        XCTAssertEqual(StallRecovery.afterFailedReconnect(.answered(subscribed: true)), .freshSession)
    }

    func testFreeOrLapsedAccountDisconnectsInsteadOfFightingAnotherDevice() {
        XCTAssertEqual(StallRecovery.afterFailedReconnect(.answered(subscribed: false)), .disconnect)
    }

    func testExpiredLoginDisconnects() {
        XCTAssertEqual(StallRecovery.afterFailedReconnect(.failed(httpStatus: 401)), .disconnect)
    }

    func testUnreachableOrFailingAPIRestoresTheTunnel() {
        XCTAssertEqual(StallRecovery.afterFailedReconnect(.failed(httpStatus: nil)), .restore)
        XCTAssertEqual(StallRecovery.afterFailedReconnect(.failed(httpStatus: 502)), .restore)
    }

    func testRefusedSessionsDisconnect() {
        for status in [401, 402, 403, 404] {
            XCTAssertEqual(StallRecovery.afterSessionError(httpStatus: status), .disconnect, "HTTP \(status)")
        }
    }

    func testNetworkAndServerErrorsOnANewSessionRestoreTheTunnel() {
        for status in [nil, 500, 502, 503] as [Int?] {
            XCTAssertEqual(StallRecovery.afterSessionError(httpStatus: status), .restore, "HTTP \(String(describing: status))")
        }
    }
}

final class ReconnectRouteTests: XCTestCase {
    private func session(_ extra: String = "") throws -> VpnSessionDTO {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(VpnSessionResponse.self, from: Data("""
        {"vpn_session":{"peer_id":9,
          "interface":{"address":"10.8.0.2/32","dns":"1.1.1.1","mtu":1200,"amnezia":false},
          "peer":{"public_key":"cGVlcg==","endpoint":"173.242.60.229:41642","allowed_ips":"0.0.0.0/0","persistent_keepalive":25}
          \(extra)}}
        """.utf8)).vpnSession
    }

    private let relayJSON = #", "relay_endpoint": "185.200.84.45:41642""#
    private let wssJSON = #", "fallback_transport": {"type":"wss","host":"media.littleplanespotter.com","port":443,"path":"s3cretpath","local_port":51820,"remote_port":41642}"#

    func testSpecCarriesTheWholeRoutePlanForTheExtension() throws {
        let spec = TunnelSpec(session: try session(relayJSON), privateKey: "key", serverName: "Ukraine", serverId: 3)
        XCTAssertEqual(spec.peerId, 9)
        XCTAssertEqual(spec.serverId, 3)
        XCTAssertEqual(spec.routes?.map(\.transport), ["direct", "relay", "direct"])
        XCTAssertEqual(spec.routes?.map(\.endpoint), ["173.242.60.229:41642", "185.200.84.45:41642", "173.242.60.229:41642"])
        XCTAssertEqual(spec.routes?.map(\.handshakeTimeout), [7, 12, 12])
        XCTAssertEqual(TunnelSpec(providerConfiguration: try spec.providerConfiguration()), spec)
    }

    func testWssRoutePointsAtTheLocalBridge() throws {
        let spec = TunnelSpec(session: try session(wssJSON), privateKey: "key", serverName: "Ukraine", serverId: 3)
        let routes = try XCTUnwrap(spec.routes)
        XCTAssertEqual(routes.map(\.transport), ["direct", "wss"])
        XCTAssertEqual(routes[1].endpoint, "127.0.0.1:51820")
        XCTAssertEqual(routes[1].wss?.host, "media.littleplanespotter.com")
        XCTAssertNil(routes[0].wss)
    }

    func testCurrentRouteFollowsTheAppliedRoute() throws {
        let spec = TunnelSpec(session: try session(relayJSON), privateKey: "key", serverName: "Ukraine", serverId: 3)
        XCTAssertEqual(spec.currentRoute.transport, "direct")

        let relayed = spec.using(try XCTUnwrap(spec.routes)[1])
        XCTAssertEqual(relayed.endpoint, "185.200.84.45:41642")
        XCTAssertEqual(relayed.handshakeTimeout, 12)
        XCTAssertEqual(relayed.currentRoute.transport, "relay")
        XCTAssertEqual(spec.route(matching: relayed.currentRoute).endpoint, "185.200.84.45:41642")
    }

    func testSpecWithoutRoutesRetriesItsOwnEndpoint() throws {
        let legacy = #"{"serverName":"Ukraine","privateKey":"key","addresses":["10.8.0.2/32"],"dns":["1.1.1.1"],"mtu":1200,"peerPublicKey":"cGVlcg==","endpoint":"173.242.60.229:41642","allowedIPs":["0.0.0.0/0"],"persistentKeepalive":25}"#
        let spec = try XCTUnwrap(TunnelSpec(providerConfiguration: [TunnelSpec.providerConfigurationKey: Data(legacy.utf8)]))
        XCTAssertNil(spec.serverId)
        XCTAssertEqual(spec.plannedRoutes, [TunnelSpec.Route(transport: "direct", endpoint: "173.242.60.229:41642", wss: nil, handshakeTimeout: 12)])
    }

    func testLatestHandshakeTakesTheNewestPeer() {
        let uapi = "public_key=aa\nlast_handshake_time_sec=100\nlast_handshake_time_nsec=5\npublic_key=bb\nlast_handshake_time_sec=250\n"
        XCTAssertEqual(WireGuardRuntimeStatus.latestHandshake(uapi), 250)
        XCTAssertEqual(WireGuardRuntimeStatus.latestHandshake("last_handshake_time_sec=0\n"), 0)
        XCTAssertEqual(WireGuardRuntimeStatus.latestHandshake(""), 0)
    }
}
