import XCTest
import AppKit
@testable import OrcaMusic

final class Phase2PersistenceAndCacheTests: XCTestCase {

    private func makeSong(id: Int, name: String) -> APISong {
        APISong(
            id: id,
            name: name,
            artists: [APIArtistBrief(id: 1, name: "Artist", picUrl: nil, img1v1Url: nil)],
            album: nil,
            duration: 180_000
        )
    }

    // MARK: - ThumbnailDiskCache & SongThumbnailCache

    func testThumbnailDiskCacheEnforcesMaxBytesViaLRU() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("thumb_disk_lru_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 3 条 150B 条目总计 450B > 390B，裁剪至 80%(312B) 仅应淘汰 1 条最旧未访问的 mid_key，保留 old_key 与 new_key (300B)
        let cache = ThumbnailDiskCache(diskURL: tempDir, maxDiskBytes: 390)
        let data1 = Data(repeating: 0x01, count: 150)
        let data2 = Data(repeating: 0x02, count: 150)
        let data3 = Data(repeating: 0x03, count: 150)

        cache.setData(data1, forKey: "old_key")
        cache.waitForPendingWrites()
        try await Task.sleep(for: .milliseconds(50))

        cache.setData(data2, forKey: "mid_key")
        cache.waitForPendingWrites()
        try await Task.sleep(for: .milliseconds(50))

        // 访问 old_key 使其 LRU 时间戳变新，然后写入 data3 触发淘汰，应淘汰 mid_key 而保留 old_key 与 new_key
        XCTAssertEqual(cache.data(forKey: "old_key"), data1)
        try await Task.sleep(for: .milliseconds(50))

        cache.setData(data3, forKey: "new_key")
        cache.waitForPendingWrites()
        cache.trimToLimitNow()

        XCTAssertNil(cache.data(forKey: "mid_key"))
        XCTAssertEqual(cache.data(forKey: "old_key"), data1)
        XCTAssertEqual(cache.data(forKey: "new_key"), data3)
    }

    func testSongThumbnailCacheAdjustsBudgetOnAppActiveNotifications() {
        let cache = SongThumbnailCache.shared
        NotificationCenter.default.post(name: NSApplication.willResignActiveNotification, object: nil)
        XCTAssertEqual(cache.currentCostLimit, SongThumbnailCache.backgroundCostLimitBytes)

        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        XCTAssertEqual(cache.currentCostLimit, SongThumbnailCache.activeCostLimitBytes)
    }

    // MARK: - HistoryManager Debounce

    @MainActor
    func testHistoryManagerDebouncesRapidWritesAndFlushesSync() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("history_debounce_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("play_history.json")
        let mgr = HistoryManager(fileURL: fileURL, loadOnInit: false)

        for idx in 1...5 {
            mgr.record(song: makeSong(id: idx, name: "Track \(idx)"))
        }

        // 500ms 防抖窗口内尚未落盘
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        // 轮询等待防抖异步落盘完成（兼容高负载 CI VM 调度延迟）
        let deadline = Date().addingTimeInterval(4.0)
        while !FileManager.default.fileExists(atPath: fileURL.path) && Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        let reloaded = HistoryManager(fileURL: fileURL, loadOnInit: true)
        XCTAssertEqual(reloaded.historyItems.count, 5)
        XCTAssertEqual(reloaded.historyItems.first?.song.id, 5)

        // flushPendingSaveSync 立即写入清理后的空列表
        mgr.clearAll()
        mgr.flushPendingSaveSync()
        let emptyReloaded = HistoryManager(fileURL: fileURL, loadOnInit: true)
        XCTAssertTrue(emptyReloaded.historyItems.isEmpty)
    }

    // MARK: - CustomPlaylistManager Debounce & Corrupt Backup

    @MainActor
    func testCustomPlaylistManagerBacksUpCorruptJSONAndDebouncesSaves() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("playlist_persist_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("custom_playlists.json")
        let corruptPayload = Data("{not_valid_json".utf8)
        try corruptPayload.write(to: fileURL)

        let mgr = CustomPlaylistManager(storageFileURL: fileURL, loadOnInit: true)
        XCTAssertTrue(mgr.playlists.isEmpty)

        let files = try FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)
        let backups = files.filter { $0.lastPathComponent.contains(".corrupt.") && $0.lastPathComponent.hasSuffix(".bak") }
        XCTAssertEqual(backups.count, 1)

        _ = mgr.createPlaylist(name: "Night Mix")
        // 在防抖时间内尚未落盘（仍为损坏原文件）
        let rawBeforeDebounce = try Data(contentsOf: fileURL)
        XCTAssertEqual(rawBeforeDebounce, corruptPayload)

        let deadline = Date().addingTimeInterval(4.0)
        while Date() < deadline {
            if let currentData = try? Data(contentsOf: fileURL), currentData != corruptPayload {
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        let reloaded = CustomPlaylistManager(storageFileURL: fileURL, loadOnInit: true)
        XCTAssertEqual(reloaded.playlists.map(\.name), ["Night Mix"])
    }

    // MARK: - DownloadManager O(1) Lookup & Queue State

    @MainActor
    func testDownloadManagerDictionaryUpsertRemoveAndQueueState() {
        let mgr = DownloadManager.shared
        let savedSongs = mgr.downloadedSongs
        defer {
            mgr.replaceAllDownloadedSongs(savedSongs)
        }

        let song = DownloadedSong(
            id: 990_001,
            name: "Phase2 Song",
            artist: "Tester",
            album: "Phase2",
            coverUrl: nil,
            durationMs: 200_000,
            fileName: "990001_phase2.mp3",
            localCoverName: nil,
            localLyricName: nil,
            fileSize: 1024,
            downloadedAt: Date(),
            isLocalImport: false
        )

        mgr.upsertDownloadedSong(song)
        XCTAssertTrue(mgr.isDownloaded(990_001))
        XCTAssertEqual(mgr.downloadedSongsById[990_001]?.fileName, "990001_phase2.mp3")

        mgr.setDownloadError("Network Error", for: 990_002)
        XCTAssertTrue(mgr.isFailed(990_002))
        mgr.clearDownloadError(for: 990_002)
        XCTAssertFalse(mgr.isFailed(990_002))

        mgr.removeDownloadedSong(id: 990_001)
        XCTAssertFalse(mgr.isDownloaded(990_001))
        XCTAssertNil(mgr.downloadedSongsById[990_001])
    }
}
