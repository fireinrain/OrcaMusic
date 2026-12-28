import XCTest
import NeteaseCloudMusicAPI
@testable import OrcaMusic

final class AudioSourceManagerTests: XCTestCase {

    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suite = "OrcaMusic.AudioSourceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (defaults, suite)
    }

    @MainActor
    func testDefaultsAndPersistenceRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio_source_tests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("audio_sources.json")
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let manager = AudioSourceManager(storageFileURL: fileURL, defaults: defaults, syncToNetwork: false)
        XCTAssertTrue(manager.autoUnblockEnabled)
        XCTAssertEqual(manager.sources.count, 2)
        XCTAssertEqual(manager.sources[0].displayName, "七零喵")

        let added = try manager.addCustomHTTP(
            name: "测试源",
            baseURL: "https://example.com/api/",
            urlTemplate: "{baseURL}?id={id}&br={quality}"
        )
        XCTAssertEqual(manager.sources.count, 3)
        XCTAssertEqual(manager.sources[0].id, added.id) // 新增置于首位

        manager.autoUnblockEnabled = false

        let reloaded = AudioSourceManager(storageFileURL: fileURL, defaults: defaults, syncToNetwork: false)
        XCTAssertFalse(reloaded.autoUnblockEnabled)
        XCTAssertEqual(reloaded.sources.count, 3)
        XCTAssertEqual(reloaded.sources[0].displayName, "测试源")
        XCTAssertEqual(reloaded.sources[0].detailDescription, "{baseURL}?id={id}&br={quality}")
    }

    @MainActor
    func testURLValidationRejectsInvalidSchemes() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio_source_invalid_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let manager = AudioSourceManager(
            storageFileURL: tempDir.appendingPathComponent("audio_sources.json"),
            defaults: defaults,
            syncToNetwork: false
        )

        XCTAssertThrowsError(try manager.addCustomHTTP(name: "Bad", baseURL: "ftp://example.com/api")) { error in
            XCTAssertEqual(error as? AudioSourceError, .invalidURL)
        }
        XCTAssertThrowsError(try manager.addServerBackend(name: "Bad", serverUrl: "not a url", mode: .match)) { error in
            XCTAssertEqual(error as? AudioSourceError, .invalidURL)
        }
    }

    @MainActor
    func testImportJSScriptExtractsMetadataAndRejectsEmpty() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio_source_js_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let manager = AudioSourceManager(
            storageFileURL: tempDir.appendingPathComponent("audio_sources.json"),
            defaults: defaults,
            syncToNetwork: false
        )

        let emptyFile = tempDir.appendingPathComponent("empty.js")
        try "   \n ".write(to: emptyFile, atomically: true, encoding: .utf8)
        do {
            _ = try await manager.addJSScript(from: emptyFile)
            XCTFail("Expected emptyScript error")
        } catch let error as AudioSourceError {
            XCTAssertEqual(error, .emptyScript)
        }

        let validScript = """
        // @name 示例测试音源
        function getUrl(id, quality) {
            return { url: "https://example.com/" + id + ".mp3", quality: quality };
        }
        """
        let validFile = tempDir.appendingPathComponent("sample.js")
        try validScript.write(to: validFile, atomically: true, encoding: .utf8)

        let imported = try await manager.addJSScript(from: validFile)
        XCTAssertEqual(imported.displayName, "示例测试音源")
        XCTAssertEqual(manager.sources.first?.id, imported.id)

        let sdkManager = AudioSourceManager.buildSDKManager(from: manager.sources)
        XCTAssertEqual(sdkManager.sources.count, 3)
        XCTAssertEqual(sdkManager.sources.first?.name, "示例测试音源")

        manager.toggleSource(id: imported.id)
        let afterToggle = AudioSourceManager.buildSDKManager(from: manager.sources)
        XCTAssertEqual(afterToggle.sources.count, 2)
        XCTAssertEqual(afterToggle.sources.first?.name, "七零喵")

        // Built-in source cannot be removed; custom source can
        manager.removeSource(id: UnblockSourceConfig.builtInGDId)
        XCTAssertTrue(manager.sources.contains(where: \.isBuiltIn))

        manager.removeSource(id: imported.id)
        XCTAssertEqual(manager.sources.count, 2)
    }

    func testNetworkAPIHelperSpecsAndURLValidation() {
        XCTAssertTrue(NetworkManager.isPlayableRemoteURL("https://cdn.example.com/song.mp3"))
        XCTAssertFalse(NetworkManager.isPlayableRemoteURL("file:///tmp/song.mp3"))
        XCTAssertFalse(NetworkManager.isPlayableRemoteURL(""))

        let lossyMismatch = UnblockResult(
            url: "https://cdn.example.com/track.mp3?token=1",
            quality: "999",
            platform: "Custom"
        )
        let lossySpec = NetworkManager.specFromUnblockResult(lossyMismatch)
        XCTAssertEqual(lossySpec.level, "exhigh")
        XCTAssertEqual(lossySpec.format, "MP3")
        XCTAssertFalse(lossySpec.isTrial)
        XCTAssertEqual(lossySpec.sourceName, "Custom")

        let losslessResult = UnblockResult(
            url: "https://cdn.example.com/track.flac",
            quality: "flac",
            platform: "CustomFLAC"
        )
        let losslessSpec = NetworkManager.specFromUnblockResult(losslessResult)
        XCTAssertEqual(losslessSpec.level, "lossless")
        XCTAssertEqual(losslessSpec.format, "FLAC")
        XCTAssertFalse(losslessSpec.isTrial)
        XCTAssertEqual(losslessSpec.sourceName, "CustomFLAC")
    }
}
