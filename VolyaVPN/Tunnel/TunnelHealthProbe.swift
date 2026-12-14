import Foundation

struct TunnelHealthProbe {
    var baseURL: () -> URL = { AppConfig.apiBaseURLs[0] }
    var minBytes = 64 * 1024
    var timeout: TimeInterval = 10

    func isExitUsable() async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask { await download() }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                return false
            }
            let result = await group.next() ?? false
            group.cancelAll()
            return result
        }
    }

    private func download() async -> Bool {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let url = URL(string: "/api/v1/net_check", relativeTo: baseURL())!.absoluteURL
        var request = URLRequest(url: url)
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")

        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return false
            }
            var received = 0
            for try await _ in bytes {
                received += 1
                if received >= minBytes { return true }
            }
            return false
        } catch {
            return false
        }
    }
}
