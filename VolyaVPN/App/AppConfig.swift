import Foundation

enum AppConfig {
    static let defaultAPIBaseURLs = [
        URL(string: "https://feed.littleplanespotter.com")!,
        URL(string: "https://volyavpn.com")!
    ]

    static let apiBaseURLs: [URL] = {
        let raw = Bundle.main.object(forInfoDictionaryKey: "API_BASE_URLS") as? String ?? ""
        let parsed = parseBaseURLs(raw)
        return parsed.isEmpty ? defaultAPIBaseURLs : parsed
    }()

    static func parseBaseURLs(_ raw: String) -> [URL] {
        raw
            .split(whereSeparator: { $0 == " " || $0 == "," || $0.isNewline })
            .compactMap { URL(string: String($0)) }
            .filter { $0.host != nil && ($0.scheme == "https" || $0.scheme == "http") }
    }

    static let googleClientID: String? = {
        let value = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String ?? ""
        let suffix = ".apps.googleusercontent.com"
        guard value.hasSuffix(suffix), value.count > suffix.count else { return nil }
        return value
    }()

    static let appBundleIdentifier = Bundle.main.object(forInfoDictionaryKey: "VolyaAppBundleID") as? String
        ?? Bundle.main.bundleIdentifier
        ?? "com.volyavpn.app"

    static let tunnelBundleIdentifier = appBundleIdentifier + ".PacketTunnel"

    static let tunnelDescription = "VolyaVPN"

    static let appStoreProductIDs = [
        "com.volyavpn.app.monthly",
        "com.volyavpn.app.annual"
    ]

    static let termsURL = URL(string: "https://volyavpn.com/terms")!
    static let privacyURL = URL(string: "https://volyavpn.com/privacy")!

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    static var languageCode: String {
        Bundle.main.preferredLocalizations.first ?? "en"
    }

    static var appLocale: Locale {
        Locale(identifier: languageCode)
    }
}
