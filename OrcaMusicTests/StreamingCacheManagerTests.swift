import XCTest
@testable import OrcaMusic

final class StreamingCacheManagerTests: XCTestCase {

    func testLegacySongIdOnlyIndexIsPurgedOnInit() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("streaming_cache_legacy_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let legacyAudio = tempDir.appendingPathComponent("cache_12345.mp3")
        try Data(repeating: 0x11, count: 1024).write(to: legacyAudio)

        let legacyIndex = """
        [
            {
                "songId": 12345,
                "fileName": "cache_12345.mp3",
                "fileSize": 1024,
                "lastAccessedAt": 0
            }
        ]
        """.data(using: .utf8)!
        try legacyIndex.write(to: tempDir.appendingPathComponent("streaming_cache_index.json"))

        let manager = StreamingCacheManager(cacheDirectory: tempDir)
        let hit = await manager.cachedAudio(for: 12345, quality: "hires")
        XCTAssertNil(hit)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyAudio.path))
    }

    func testQualityIsolationAndSpecPreservation() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("streaming_cache_quality_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileName = "cache_555_standard.mp3"
        try Data(repeating: 0xAA, count: 40_000).write(to: tempDir.appendingPathComponent(fileName))

        let spec = AudioQualitySpec(
            level: "standard",
            format: "MP3",
            bitrate: 128000,
            sampleRate: 44100,
            bitDepth: 16,
            size: 40_000
        )
        let record = StreamingCacheManager.CacheRecord(
            songId: 555,
            quality: "standard",
            audioSpec: spec,
            fileName: fileName,
            fileSize: 40_000,
            lastAccessedAt: Date()
        )
        let encoded = try JSONEncoder().encode([record])
        try encoded.write(to: tempDir.appendingPathComponent("streaming_cache_index.json"))

        let manager = StreamingCacheManager(cacheDirectory: tempDir)

        // Switching to hires must NOT hit the cached standard MP3
        let hiresHit = await manager.cachedAudio(for: 555, quality: "hires")
        XCTAssertNil(hiresHit)

        // Requesting standard hits and restores AudioQualitySpec
        let standardHit = await manager.cachedAudio(for: 555, quality: "standard")
        XCTAssertNotNil(standardHit)
        XCTAssertEqual(standardHit?.spec, spec)
    }

    func testTrialCacheRecordIsPurgedAndLegacySpecDecodesSafely() async throws {
        let legacySpecJSON = """
        {
            "level": "exhigh",
            "format": "MP3",
            "bitrate": 320000,
            "sampleRate": 44100,
            "bitDepth": 16,
            "size": 1024
        }
        """.data(using: .utf8)!
        let decodedSpec = try JSONDecoder().decode(AudioQualitySpec.self, from: legacySpecJSON)
        XCTAssertFalse(decodedSpec.isTrial)
        XCTAssertNil(decodedSpec.sourceName)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("streaming_cache_trial_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileName = "cache_777_exhigh.mp3"
        let fileURL = tempDir.appendingPathComponent(fileName)
        try Data(repeating: 0xBB, count: 40_000).write(to: fileURL)

        let trialSpec = AudioQualitySpec(
            level: "exhigh",
            format: "MP3",
            bitrate: 320_000,
            sampleRate: 44_100,
            bitDepth: 16,
            size: 40_000,
            isTrial: true,
            sourceName: "网易云试听"
        )
        let record = StreamingCacheManager.CacheRecord(
            songId: 777,
            quality: "exhigh",
            audioSpec: trialSpec,
            fileName: fileName,
            fileSize: 40_000,
            lastAccessedAt: Date()
        )
        try JSONEncoder().encode([record]).write(to: tempDir.appendingPathComponent("streaming_cache_index.json"))

        let manager = StreamingCacheManager(cacheDirectory: tempDir)
        let hit = await manager.cachedAudio(for: 777, quality: "exhigh")
        XCTAssertNil(hit)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }
}
