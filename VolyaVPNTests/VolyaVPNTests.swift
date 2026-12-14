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
