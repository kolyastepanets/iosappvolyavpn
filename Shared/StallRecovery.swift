import Foundation

struct StallDetector {
    static let pollInterval: TimeInterval = 20
    static let stallAfter: TimeInterval = 180
    static let retryAfter: TimeInterval = 300
    private static let confirmingChecks = 2

    private var staleChecks = 0
    private var lastAttemptAt: TimeInterval?

    mutating func shouldReconnect(latestHandshake: TimeInterval, wallNow: TimeInterval, monotonicNow: TimeInterval) -> Bool {
        if latestHandshake > 0 && wallNow - latestHandshake <= Self.stallAfter {
            staleChecks = 0
            lastAttemptAt = nil
            return false
        }
        staleChecks += 1
        if staleChecks < Self.confirmingChecks { return false }
        if let lastAttemptAt, monotonicNow - lastAttemptAt < Self.retryAfter { return false }
        lastAttemptAt = monotonicNow
        return true
    }
}

enum PlanCheck: Equatable {
    case answered(subscribed: Bool)
    case failed(httpStatus: Int?)
}

enum StallRecovery: Equatable {
    case freshSession
    case disconnect
    case restore

    static func afterFailedReconnect(_ check: PlanCheck) -> StallRecovery {
        switch check {
        case .answered(let subscribed):
            return subscribed ? .freshSession : .disconnect
        case .failed(let httpStatus):
            return httpStatus == 401 ? .disconnect : .restore
        }
    }

    static func afterSessionError(httpStatus: Int?) -> StallRecovery {
        switch httpStatus {
        case 401, 402, 403, 404:
            return .disconnect
        default:
            return .restore
        }
    }
}
