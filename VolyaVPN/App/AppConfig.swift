import Foundation

enum AppConfig {
    static let apiBaseURL: URL = {
        let raw = Bundle.main.object(forInfoDictionaryKey: "API_BASE_URL") as? String ?? ""
        return URL(string: raw.trimmingCharacters(in: .whitespaces)).flatMap { $0.host == nil ? nil : $0 }
            ?? URL(string: "https://volyavpn.com")!
    }()

    static let googleClientID: String? = {
        let value = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String ?? ""
        let suffix = ".apps.googleusercontent.com"
        guard value.hasSuffix(suffix), value.count > suffix.count else { return nil }
        return value
    }()

    static let tunnelBundleIdentifier = (Bundle.main.bundleIdentifier ?? "com.volyavpn.app") + ".PacketTunnel"

    static let tunnelDescription = "VolyaVPN"

    static let appStoreProductIDs = [
        "com.volyavpn.app.monthly",
        "com.volyavpn.app.annual"
    ]

    static let termsURL = URL(string: "https://volyavpn.com/terms")!
    static let privacyURL = URL(string: "https://volyavpn.com/privacy")!
}
