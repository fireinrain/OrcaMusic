import XCTest
import NeteaseCloudMusicAPI
@testable import OrcaMusic

final class NetworkResilienceTests: XCTestCase {

    func testRetriesTransientOperationUntilSuccess() async throws {
        let counter = AttemptCounter()
        let value = try await NetworkResilience.retry(
            policy: .init(maxAttempts: 3, baseDelay: 0.001, maxDelay: 0.002, jitter: false)
        ) {
            let attempt = await counter.increment()
            if attempt < 3 { throw URLError(.timedOut) }
            return "ok"
        }
        XCTAssertEqual(value, "ok")
        let attempts = await counter.value
        XCTAssertEqual(attempts, 3)
    }

    func testStopsAfterExhaustingAttempts() async {
        let counter = AttemptCounter()
        do {
            _ = try await NetworkResilience.retry(
                policy: .init(maxAttempts: 3, baseDelay: 0.001, maxDelay: 0.002, jitter: false)
            ) {
                _ = await counter.increment()
                throw URLError(.networkConnectionLost)
            }
            XCTFail("Expected retry to throw")
        } catch {
            XCTAssertTrue(error is URLError)
        }
        let attempts = await counter.value
        XCTAssertEqual(attempts, 3)
    }

    func testDoesNotRetryNonRetryableErrors() async {
        let counter = AttemptCounter()
        do {
            _ = try await NetworkResilience.retry(
                policy: .init(maxAttempts: 4, baseDelay: 0.001, maxDelay: 0.002, jitter: false)
            ) {
                _ = await counter.increment()
                throw NCMError.apiError(code: 400, body: [:])
            }
            XCTFail("Expected retry to throw")
        } catch {
            XCTAssertTrue(error is NCMError)
        }
        let attempts = await counter.value
        XCTAssertEqual(attempts, 1)
    }

    func testCancellationPreventsRetry() async {
        let counter = AttemptCounter()
        let task = Task {
            try await NetworkResilience.retry(
                policy: .init(maxAttempts: 5, baseDelay: 0.01, maxDelay: 0.02, jitter: false)
            ) {
                _ = await counter.increment()
                throw URLError(.timedOut)
            }
        }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        let attempts = await counter.value
        XCTAssertLessThanOrEqual(attempts, 1)
    }

    func testErrorClassification() {
        XCTAssertTrue(NetworkResilience.isRetryableHTTPStatus(408))
        XCTAssertTrue(NetworkResilience.isRetryableHTTPStatus(429))
        XCTAssertTrue(NetworkResilience.isRetryableHTTPStatus(503))
        XCTAssertFalse(NetworkResilience.isRetryableHTTPStatus(400))
        XCTAssertFalse(NetworkResilience.isRetryableHTTPStatus(404))

        XCTAssertTrue(NetworkResilience.isRetryable(URLError(.timedOut)))
        XCTAssertTrue(NetworkResilience.isRetryable(URLError(.notConnectedToInternet)))
        XCTAssertFalse(NetworkResilience.isRetryable(URLError(.cancelled)))
        XCTAssertFalse(NetworkResilience.isRetryable(URLError(.badURL)))

        XCTAssertTrue(NetworkResilience.isRetryable(NCMError.networkError(statusCode: -1, message: "offline")))
        XCTAssertTrue(NetworkResilience.isRetryable(NCMError.networkError(statusCode: 502, message: "bad gateway")))
        XCTAssertFalse(NetworkResilience.isRetryable(NCMError.apiError(code: 301, body: [:])))
        XCTAssertFalse(NetworkResilience.isRetryable(NetworkResilience.RetryableHTTPStatusError(statusCode: 400)))
        XCTAssertTrue(NetworkResilience.isRetryable(NetworkResilience.RetryableHTTPStatusError(statusCode: 500)))
    }

    func testRetryPolicyDelayIsBounded() {
        let policy = NetworkResilience.RetryPolicy(maxAttempts: 5, baseDelay: 0.5, maxDelay: 1.2, jitter: false)
        XCTAssertEqual(policy.delay(afterAttempt: 1), 0.5, accuracy: 0.0001)
        XCTAssertEqual(policy.delay(afterAttempt: 2), 1.0, accuracy: 0.0001)
        XCTAssertEqual(policy.delay(afterAttempt: 3), 1.2, accuracy: 0.0001)
        XCTAssertEqual(policy.delay(afterAttempt: 10), 1.2, accuracy: 0.0001)
    }
}

private actor AttemptCounter {
    private(set) var value = 0

    func increment() -> Int {
        value += 1
        return value
    }
}
