import CryptoKit
import Foundation

final class WgKeyStore {
    private static let privateKeyKey = "wg_private_key"

    private let keychain: Keychain
    private var cached: Curve25519.KeyAgreement.PrivateKey?

    init(keychain: Keychain) {
        self.keychain = keychain
    }

    var privateKeyBase64: String {
        keyPair().rawRepresentation.base64EncodedString()
    }

    var publicKeyBase64: String {
        keyPair().publicKey.rawRepresentation.base64EncodedString()
    }

    private func keyPair() -> Curve25519.KeyAgreement.PrivateKey {
        if let cached { return cached }

        let key: Curve25519.KeyAgreement.PrivateKey
        if let stored = keychain.string(for: Self.privateKeyKey),
           let data = Data(base64Encoded: stored),
           let restored = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: data) {
            key = restored
        } else {
            key = Curve25519.KeyAgreement.PrivateKey()
            keychain.set(key.rawRepresentation.base64EncodedString(), for: Self.privateKeyKey)
        }
        cached = key
        return key
    }
}
