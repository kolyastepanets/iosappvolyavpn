import Foundation

final class TokenStore {
    private enum Key {
        static let jwt = "jwt_token"
        static let email = "account_email"
        static let installMarker = "has_launched_before"
    }

    private let keychain: Keychain
    private let defaults: UserDefaults

    init(keychain: Keychain, defaults: UserDefaults = .standard, clearsOnFreshInstall: Bool = true) {
        self.keychain = keychain
        self.defaults = defaults
        if clearsOnFreshInstall {
            clearIfFreshInstall()
        }
    }

    var token: String? { keychain.string(for: Key.jwt) }

    var email: String? { keychain.string(for: Key.email) }

    var isLoggedIn: Bool { token != nil }

    func saveToken(_ token: String) {
        keychain.set(token, for: Key.jwt)
    }

    func saveEmail(_ email: String) {
        keychain.set(email, for: Key.email)
    }

    func clear() {
        keychain.remove(Key.jwt)
        keychain.remove(Key.email)
    }

    private func clearIfFreshInstall() {
        guard !defaults.bool(forKey: Key.installMarker) else { return }
        clear()
        defaults.set(true, forKey: Key.installMarker)
    }
}
