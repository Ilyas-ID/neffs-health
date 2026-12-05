import Foundation

nonisolated enum EstimatorTransport {
    // Keep signed requests, photos and responses out of disk caches and redirect destinations.
    private final class DirectConnection: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 60
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration, delegate: DirectConnection(), delegateQueue: nil)
    }()

    static func post(to url: URL, body: [String: Any]) throws -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let encoded = try? JSONSerialization.data(withJSONObject: body) else {
            throw MealEstimateError.unreadableResponse
        }
        request.httpBody = encoded
        return request
    }

    static func send(_ request: URLRequest) async throws -> Data {
        for attempt in 0...1 {
            try Task.checkCancellation()
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw MealEstimateError.unreadableResponse }
                if (200..<300).contains(http.statusCode) { return data }
                if attempt == 0, let delay = retryDelay(for: http, data: data) {
                    try await Task.sleep(for: .seconds(delay))
                    continue
                }
                throw error(for: http.statusCode)
            } catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                if attempt == 0, [.timedOut, .networkConnectionLost, .dnsLookupFailed, .cannotConnectToHost].contains(error.code) {
                    try await Task.sleep(for: .seconds(1))
                    continue
                }
                throw error.code == .timedOut ? MealEstimateError.timeout : .network
            }
        }
        throw MealEstimateError.unavailable
    }

    static func error(for status: Int) -> MealEstimateError {
        switch status {
        case 401, 403: .invalidKey
        case 402, 429: .rateLimited
        case 404: .modelUnavailable
        case 408, 504: .timeout
        case 500...599: .unavailable
        default: .unreadableResponse
        }
    }

    static func retryDelay(for response: HTTPURLResponse, data: Data) -> Double? {
        switch response.statusCode {
        case 429:
            // Quota exhaustion cannot be fixed by resending the same paid request.
            let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let error = body?["error"] as? [String: Any]
            let reason = error?["code"] as? String ?? error?["type"] as? String
            guard reason == "rate_limit_exceeded" || reason == "rate_limit_error" else { return nil }
        case 408, 500, 502, 503, 504, 529: break
        default: return nil
        }
        if let header = response.value(forHTTPHeaderField: "Retry-After") {
            guard let seconds = Double(header), (0...10).contains(seconds) else { return nil }
            return seconds
        }
        return 1
    }
}
