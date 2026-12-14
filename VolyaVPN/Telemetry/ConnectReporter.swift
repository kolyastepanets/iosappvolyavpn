import Foundation
import Network

enum ConnectOutcome: String {
    case connected
    case handshakeTimeout = "handshake_timeout"
    case exitUnreachable = "exit_unreachable"
    case tunnelError = "tunnel_error"
}

struct PendingConnectReport {
    let peerId: Int
    let networkType: String
    let startedAt: TimeInterval
}

final class ConnectReporter {
    static let platform = "ios"
    static let maxErrorLength = 500

    private let api: VolyaAPI
    private let monitor = NWPathMonitor()
    private let clock: () -> TimeInterval

    init(api: VolyaAPI, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.api = api
        self.clock = clock
        monitor.start(queue: DispatchQueue(label: "com.volyavpn.app.network-path"))
    }

    deinit {
        monitor.cancel()
    }

    func begin(peerId: Int) -> PendingConnectReport {
        PendingConnectReport(peerId: peerId, networkType: Self.networkType(of: monitor.currentPath), startedAt: clock())
    }

    func finish(_ pending: PendingConnectReport, outcome: ConnectOutcome, transport: String?, attempts: Int, errorMessage: String? = nil) {
        let report = makeReport(pending, outcome: outcome, transport: transport, attempts: attempts, errorMessage: errorMessage)
        let api = self.api
        Task {
            try? await api.createConnectReport(report)
        }
    }

    func makeReport(_ pending: PendingConnectReport, outcome: ConnectOutcome, transport: String?, attempts: Int, errorMessage: String?) -> ConnectReportDTO {
        ConnectReportDTO(
            peerId: pending.peerId,
            outcome: outcome.rawValue,
            transport: transport,
            attempts: attempts,
            durationMs: max(0, Int((clock() - pending.startedAt) * 1000)),
            networkType: pending.networkType,
            errorMessage: errorMessage.map { String($0.prefix(Self.maxErrorLength)) },
            appVersion: AppConfig.appVersion,
            platform: Self.platform
        )
    }

    static func describe(_ error: Error) -> String {
        let nsError = error as NSError
        let text = "\(type(of: error)) \(nsError.domain)#\(nsError.code): \(error.localizedDescription)"
        return String(text.prefix(maxErrorLength))
    }

    static func networkType(of path: NWPath) -> String {
        guard path.status == .satisfied else { return "none" }
        if path.usesInterfaceType(.wifi) { return "wifi" }
        if path.usesInterfaceType(.cellular) { return "cellular" }
        if path.usesInterfaceType(.wiredEthernet) { return "ethernet" }
        return "other"
    }
}
