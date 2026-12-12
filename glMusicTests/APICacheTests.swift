import XCTest
import os
import NeteaseCloudMusicAPI
@testable import glMusic

private nonisolated struct TestPayload: Codable, Equatable, Sendable {
    let id: Int
    let title: String
}

final class APICacheTests: XCTestCase {

    override func setUp() async throws {
        await APICache.shared.clearAll()
    }

    override func tearDown() async throws {
        await APICache.shared.clearAll()
    }

    func testMemoryCacheHitAndExpiration() async {
        let key = "test_key_memory"
        let payload = TestPayload(id: 100, title: "Test Title")

        // 写入 10 秒有效期的缓存
        await APICache.shared.set(key, value: payload, ttl: 10.0)

        // 立即读取应命中
        let cached: TestPayload? = await APICache.shared.get(key)
        XCTAssertEqual(cached, payload)

        // 写入已过期的缓存 (-1秒)
        let expiredKey = "test_key_expired"
        await APICache.shared.set(expiredKey, value: payload, ttl: -1.0)

        let expired: TestPayload? = await APICache.shared.get(expiredKey)
        XCTAssertNil(expired)
    }

    func testRemoveAndClearAll() async {
        let key1 = "test_k1"
        let key2 = "test_k2"
        let payload1 = TestPayload(id: 1, title: "P1")
        let payload2 = TestPayload(id: 2, title: "P2")

        await APICache.shared.set(key1, value: payload1, ttl: 60)
        await APICache.shared.set(key2, value: payload2, ttl: 60)

        let read1: TestPayload? = await APICache.shared.get(key1)
        XCTAssertEqual(read1, payload1)

        await APICache.shared.remove(key1)
        let readRemoved: TestPayload? = await APICache.shared.get(key1)
        XCTAssertNil(readRemoved)

        // key2 仍然存在
        let read2: TestPayload? = await APICache.shared.get(key2)
        XCTAssertEqual(read2, payload2)

        // 清空所有
        await APICache.shared.clearAll()
        let read2AfterClear: TestPayload? = await APICache.shared.get(key2)
        XCTAssertNil(read2AfterClear)
    }

    func testDiskPersistenceClearRaceAndLRUEviction() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("apicache_phase2_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = APICache(diskCacheDirectory: tempDir, maxDiskBytes: 500)

        let payload1 = TestPayload(id: 1, title: String(repeating: "a", count: 80))
        let payload2 = TestPayload(id: 2, title: String(repeating: "b", count: 80))
        let payload3 = TestPayload(id: 3, title: String(repeating: "c", count: 80))

        await cache.set("k1", value: payload1, ttl: 60)
        await cache.waitForPendingDiskOperations()
        try await Task.sleep(for: .milliseconds(50))
        await cache.set("k2", value: payload2, ttl: 60)
        await cache.waitForPendingDiskOperations()
        try await Task.sleep(for: .milliseconds(50))
        await cache.set("k3", value: payload3, ttl: 60)
        await cache.waitForPendingDiskOperations()

        let writtenFiles = try FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: [.fileSizeKey])
        XCTAssertEqual(writtenFiles.count, 3, "Files on disk: \(writtenFiles.map(\.lastPathComponent))")

        // 验证 L1 清空后可以从 L2 磁盘恢复
        await cache.clearMemoryCacheOnly()
        let restored: TestPayload? = await cache.get("k3")
        XCTAssertEqual(restored, payload3)

        // 触发 LRU 淘汰，确保超出配额时最早写入的 k1 被淘汰，最新的 k3 仍保留
        await cache.trimDiskCacheIfNeeded(force: true)
        await cache.waitForPendingDiskOperations()
        await cache.clearMemoryCacheOnly()

        let readK1AfterTrim: TestPayload? = await cache.get("k1")
        let readK3AfterTrim: TestPayload? = await cache.get("k3")
        XCTAssertNil(readK1AfterTrim)
        XCTAssertEqual(readK3AfterTrim, payload3)
    }

    func testProductionDTOsRoundTripThroughL2Disk() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("apicache_dto_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = APICache(diskCacheDirectory: tempDir)
        let sampleSongs = [APISong(id: 42, name: "Track42", artists: nil, album: nil, duration: 180_000)]
        let sampleLyric = LyricResponse(
            lrc: LyricContent(lyric: "[00:01.00]Hello"),
            tlyric: nil,
            klyric: nil,
            yrc: nil,
            code: 200
        )

        await cache.set("prod_songs", value: sampleSongs, ttl: 60)
        await cache.set("prod_lyric", value: sampleLyric, ttl: 60)
        await cache.waitForPendingDiskOperations()
        await cache.clearMemoryCacheOnly()

        let restoredSongs: [APISong]? = await cache.get("prod_songs")
        let restoredLyric: LyricResponse? = await cache.get("prod_lyric")
        XCTAssertEqual(restoredSongs?.map(\.id), [42])
        XCTAssertEqual(restoredLyric?.lrc?.lyric, "[00:01.00]Hello")
    }

    func testSingleFlightDeduplicatesConcurrentFetchesAndSkipsEmptyResults() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("apicache_singleflight_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = APICache(diskCacheDirectory: tempDir)
        let fetchCount = OSAllocatedUnfairLock(initialState: 0)

        // 并发发起 5 次相同 key 请求，验证底层只拉取 1 次
        try await withThrowingTaskGroup(of: [TestPayload].self) { group in
            for _ in 0..<5 {
                group.addTask {
                    try await cache.getOrFetch(
                        "shared_items",
                        ttl: 60,
                        shouldCache: { !$0.isEmpty }
                    ) {
                        fetchCount.withLock { $0 += 1 }
                        try await Task.sleep(for: .milliseconds(40))
                        return [TestPayload(id: 7, title: "Shared")]
                    }
                }
            }
            for try await result in group {
                XCTAssertEqual(result, [TestPayload(id: 7, title: "Shared")])
            }
        }
        XCTAssertEqual(fetchCount.withLock { $0 }, 1)

        // 空数组返回不应污染缓存
        let emptyResult: [TestPayload] = try await cache.getOrFetch(
            "empty_key",
            ttl: 60,
            shouldCache: { !$0.isEmpty }
        ) {
            []
        }
        XCTAssertTrue(emptyResult.isEmpty)
        let cachedEmpty: [TestPayload]? = await cache.get("empty_key")
        XCTAssertNil(cachedEmpty)
    }

    @MainActor
    func testDecodeResponseRejectsNon200StatusCodeByDefault() throws {
        let errorResp = APIResponse(status: 200, body: ["code": 301], cookies: [])
        XCTAssertThrowsError(try NetworkManager.shared.decodeResponse(errorResp) as BaseAPIResponse)

        let allowedNon200 = APIResponse(status: 200, body: ["code": 801], cookies: [])
        let decoded: QRCheckResponse = try NetworkManager.shared.decodeResponse(
            allowedNon200,
            requireSuccessCode: false
        )
        XCTAssertEqual(decoded.code, 801)
    }
}
