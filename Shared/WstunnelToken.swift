import CryptoKit
import Foundation

enum WstunnelToken {
    static let headerPrefix = "authorization.bearer."

    static func udp(remoteHost: String = "127.0.0.1", remotePort: Int, id: UUID = UUID()) -> String {
        let header = #"{"alg":"HS256","typ":"JWT"}"#
        let payload = #"{"id":"\#(id.uuidString.lowercased())","p":{"Udp":{"timeout":null}},"r":"\#(remoteHost)","rp":\#(remotePort)}"#
        let signingInput = base64URL(Data(header.utf8)) + "." + base64URL(Data(payload.utf8))
        let signature = HMAC<SHA256>.authenticationCode(for: Data(signingInput.utf8), using: SymmetricKey(size: .bits256))
        return signingInput + "." + base64URL(Data(signature))
    }

    static func upgradePath(prefix: String) -> String {
        "/" + prefix.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/events"
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
