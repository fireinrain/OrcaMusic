//
//  NetworkResilience.swift
//  OrcaMusic
//
//  Shared URLSession configurations, transient error classification and retry helpers.
//

import Foundation
import os
import NeteaseCloudMusicAPI

enum NetworkResilience {

    // MARK: - Shared Sessions

    /// 普通 API 请求：快速失败，由上层重试逻辑兜底
    static let apiSession: URLSession = makeSession(
        requestTimeout: 15,
        resourceTimeout: 45,
        waitsForConnectivity: false
    )

    /// 音频流 / 大文件下载：允许较长资源超时，离线恢复后自动继续
    static let mediaSession: URLSession = makeSession(
        requestTimeout: 20,
        resourceTimeout: 300,
        waitsForConnectivity: true
    )

    /// 封面 / 缩略图等轻量资源
    static let imageSession: URLSession = makeSession(
        requestTimeout: 10,
        resourceTimeout: 30,
        waitsForConnectivity: true
    )

    private static func makeSession(
        requestTimeout: TimeInterval,
        resourceTimeout: TimeInterval,
        waitsForConnectivity: Bool
    ) -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = resourceTimeout
        configuration.waitsForConnectivity = waitsForConnectivity
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpMaximumConnectionsPerHost = 6
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }

    // MARK: - Retry Policy

    struct RetryPolicy: Sendable {
        var maxAttempts: Int
        var baseDelay: TimeInterval
        var maxDelay: TimeInterval
        var jitter: Bool

        static let `default` = RetryPolicy(
            maxAttempts: 3,
            baseDelay: 0.35,
            maxDelay: 3.0,
            jitter: true
        )

        init(
            maxAttempts: Int = 3,
            baseDelay: TimeInterval = 0.35,
            maxDelay: TimeInterval = 3.0,
            jitter: Bool = true
        ) {
            self.maxAttempts = max(1, maxAttempts)
            self.baseDelay = max(0, baseDelay)
            self.maxDelay = max(self.baseDelay, maxDelay)
            self.jitter = jitter
        }

        /// 第 attempt 次失败后的等待时间（attempt 从 1 开始）
        func delay(afterAttempt attempt: Int) -> TimeInterval {
            let exponent = Double(max(0, attempt - 1))
            let exponential = min(maxDelay, baseDelay * pow(2.0, exponent))
            guard jitter, exponential > 0 else { return exponential }
            let jittered = exponential * Double.random(in: 0.8...1.2)
            return min(maxDelay, max(0, jittered))
        }
    }

    struct RetryableHTTPStatusError: Error, LocalizedError {
        let statusCode: Int

        var errorDescription: String? {
            "HTTP \(statusCode)"
        }
    }

    // MARK: - Error Classification

    static func isRetryableHTTPStatus(_ statusCode: Int) -> Bool {
        statusCode == 408 || statusCode == 429 || (500...599).contains(statusCode)
    }

    static func isRetryableURLError(_ code: URLError.Code) -> Bool {
        switch code {
        case .timedOut,
             .networkConnectionLost,
             .notConnectedToInternet,
             .cannotFindHost,
             .cannotConnectToHost,
             .dnsLookupFailed,
             .resourceUnavailable,
             .internationalRoamingOff,
             .dataNotAllowed,
             .callIsActive,
             .secureConnectionFailed,
             .cannotLoadFromNetwork:
            return true
        default:
            return false
        }
    }

    static func isRetryable(_ error: Error) -> Bool {
        if error is CancellationError { return false }
        if let urlError = error as? URLError {
            if urlError.code == .cancelled { return false }
            return isRetryableURLError(urlError.code)
        }
        if let statusError = error as? RetryableHTTPStatusError {
            return isRetryableHTTPStatus(statusError.statusCode)
        }
        if let ncmError = error as? NCMError {
            switch ncmError {
            case .networkError(let statusCode, _):
                return statusCode == -1 || isRetryableHTTPStatus(statusCode)
            case .apiError(let code, _):
                return isRetryableHTTPStatus(code)
            default:
                return false
            }
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return isRetryableURLError(URLError.Code(rawValue: nsError.code))
        }
        return false
    }

    // MARK: - Retry Engine

    @discardableResult
    static func retry<T>(
        policy: RetryPolicy = .default,
        shouldRetry: ((Error) -> Bool)? = nil,
        operation: () async throws -> T
    ) async throws -> T {
        var attempt = 1
        while true {
            if Task.isCancelled { throw CancellationError() }
            do {
                return try await operation()
            } catch {
                if error is CancellationError || Task.isCancelled {
                    throw CancellationError()
                }
                let retryable = shouldRetry?(error) ?? isRetryable(error)
                guard retryable, attempt < policy.maxAttempts else {
                    throw error
                }
                let delay = policy.delay(afterAttempt: attempt)
                AppLogger.network.warning("请求失败，将在 \(delay, privacy: .public)s 后进行第 \(attempt + 1) 次尝试: \(error.localizedDescription, privacy: .private)")
                if delay > 0 {
                    let nanoseconds = UInt64(delay * 1_000_000_000)
                    try await Task.sleep(nanoseconds: nanoseconds)
                }
                attempt += 1
            }
        }
    }

    // MARK: - Data / Download Helpers

    static func fetchData(
        for request: URLRequest,
        session: URLSession,
        policy: RetryPolicy = .default
    ) async throws -> (Data, HTTPURLResponse) {
        try await retry(policy: policy) {
            if Task.isCancelled { throw CancellationError() }
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            if isRetryableHTTPStatus(httpResponse.statusCode) {
                throw RetryableHTTPStatusError(statusCode: httpResponse.statusCode)
            }
            return (data, httpResponse)
        }
    }

    static func fetchData(
        from url: URL,
        session: URLSession,
        policy: RetryPolicy = .default
    ) async throws -> (Data, HTTPURLResponse) {
        try await fetchData(for: URLRequest(url: url), session: session, policy: policy)
    }

    static func download(
        from url: URL,
        session: URLSession = NetworkResilience.mediaSession,
        policy: RetryPolicy = .default
    ) async throws -> (URL, HTTPURLResponse) {
        try await retry(policy: policy) {
            if Task.isCancelled { throw CancellationError() }
            let (tempURL, response) = try await session.download(from: url)
            guard let httpResponse = response as? HTTPURLResponse else {
                try? FileManager.default.removeItem(at: tempURL)
                throw URLError(.badServerResponse)
            }
            if isRetryableHTTPStatus(httpResponse.statusCode) {
                try? FileManager.default.removeItem(at: tempURL)
                throw RetryableHTTPStatusError(statusCode: httpResponse.statusCode)
            }
            return (tempURL, httpResponse)
        }
    }
}
