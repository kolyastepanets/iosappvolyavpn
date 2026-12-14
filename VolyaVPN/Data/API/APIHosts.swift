import Foundation

final class APIHosts {
    let all: [URL]
    private let lock = NSLock()
    private var preferred: URL

    init(_ baseURLs: [URL]) {
        precondition(!baseURLs.isEmpty, "at least one API base URL is required")
        all = baseURLs
        preferred = baseURLs[0]
    }

    var current: URL {
        lock.lock()
        defer { lock.unlock() }
        return preferred
    }

    func inTryOrder() -> [URL] {
        let first = current
        return [first] + all.filter { $0 != first }
    }

    func markWorking(_ baseURL: URL) {
        lock.lock()
        preferred = baseURL
        lock.unlock()
    }
}
