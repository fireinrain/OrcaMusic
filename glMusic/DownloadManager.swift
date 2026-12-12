//
//  DownloadManager.swift
//  glMusic
//
//  Created by go love on 10/29/26.
//

import Foundation
import SwiftUI
import AppKit
import os

// MARK: - Download Manager

@MainActor
@Observable
final class DownloadManager: NSObject, @unchecked Sendable {
    static let shared = DownloadManager()

    // MARK: - State

    var downloadedSongs: [DownloadedSong] = []
    /// O(1) 字典索引（按 songId 直查，替代 O(n) 线性扫描与 didSet 全量重建 Set）
    var downloadedSongsById: [Int: DownloadedSong] = [:]
    /// 内存缓存已下载 ID 集合，加速 isDownloaded 频繁查询 (O(1) 替代文件系统 I/O)
    var downloadedSongIds: Set<Int> = []
    /// 独立内存缓存正在排队与正在下载的歌曲 ID 集合
    /// 仅在任务开始、入队、完成、失败或取消时变迁，绝不在高频网络数据包 tick 时变迁，
    /// 彻底消除列表视图因下载进度更新引发的全局重绘风暴。
    var downloadingSongIds: Set<Int> = []
    /// 离散失败 ID 集合（仅失败条目才去读取 downloadErrors）
    var failedSongIds: Set<Int> = []

    var activeDownloads: [Int: Double] = [:]       // songId -> progress (0.0 ... 1.0)
    var downloadErrors: [Int: String] = [:]       // songId -> errorMessage
    var isImporting: Bool = false
    var importStatusMessage: String?

    var lastProgressReportTime: [Int: TimeInterval] = [:]

    var localImportedCount: Int {
        downloadedSongs.filter(\.isLocal).count
    }

    var remoteDownloadedCount: Int {
        downloadedSongs.filter { !$0.isLocal }.count
    }

    // MARK: - Concurrency & Queue Management

    let maxConcurrentDownloads = 3
    var waitingQueue: [APISong] = []
    var waitingQueueHeadIndex: Int = 0
    var waitingSongIds: Set<Int> = []
    var activeSongIds: Set<Int> = []

    // MARK: - Internal Tasks & Metadata

    var urlSession: URLSession!
    var downloadTasks: [Int: URLSessionDownloadTask] = [:]
    var setupTasks: [Int: Task<Void, Never>] = [:]
    var pendingItems: [Int: (song: DownloadedSong, destination: URL)] = [:]
    var metadataSaveTask: Task<Void, Never>?
    var metadataSaveGeneration: UInt64 = 0
    nonisolated let delegateProgressThrottle = OSAllocatedUnfairLock<[Int: (time: CFTimeInterval, progress: Double)]>(
        initialState: [:]
    )

    // MARK: - Directory Paths

    /// 沙盒内持久化下载目录 (Documents/Downloads)，启动时初始化一次避免重复 I/O
    let downloadsDirectory: URL

    private var metadataFileURL: URL {
        downloadsDirectory.appendingPathComponent("downloads_metadata.json")
    }

    // MARK: - Init

    override init() {
        let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let baseDir: URL
        if isRunningTests {
            baseDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("glMusic_tests_\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        } else {
            baseDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        }
        let dir = baseDir.appendingPathComponent("Downloads", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        }
        self.downloadsDirectory = dir

        super.init()

        // Preview 环境或单元测试宿主下跳过 URLSession 和阻塞式磁盘元数据加载
        guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1",
              !isRunningTests else { return }

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 600
        self.urlSession = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        Task { @MainActor [weak self] in
            await self?.loadSavedMetadataAsync()
        }
    }

    // MARK: - Queries

    /// 极速内存查询已下载状态，无文件系统阻塞
    func isDownloaded(_ songId: Int) -> Bool {
        downloadedSongIds.contains(songId)
    }

    /// 查询歌曲是否正在排队或下载中 (O(1) 离散状态查询，杜绝订阅 activeDownloads 引发全列表高频重绘)
    func isDownloading(_ songId: Int) -> Bool {
        downloadingSongIds.contains(songId)
    }

    func isWaiting(_ songId: Int) -> Bool {
        waitingSongIds.contains(songId)
    }

    func updateDownloadingSongIds() {
        let combined = waitingSongIds.union(activeSongIds)
        if downloadingSongIds != combined {
            downloadingSongIds = combined
        }
    }

    func isFailed(_ songId: Int) -> Bool {
        failedSongIds.contains(songId)
    }

    func setDownloadError(_ message: String, for songId: Int) {
        downloadErrors[songId] = message
        failedSongIds.insert(songId)
    }

    func clearDownloadError(for songId: Int) {
        downloadErrors.removeValue(forKey: songId)
        failedSongIds.remove(songId)
    }

    func upsertDownloadedSong(_ song: DownloadedSong) {
        if downloadedSongsById[song.id] != nil {
            downloadedSongs.removeAll { $0.id == song.id }
        }
        downloadedSongs.insert(song, at: 0)
        downloadedSongsById[song.id] = song
        downloadedSongIds.insert(song.id)
    }

    func upsertDownloadedSongs(_ songs: [DownloadedSong]) {
        guard !songs.isEmpty else { return }
        let replacingIds = Set(songs.map(\.id))
        let replacingFiles = Set(songs.map(\.fileName))
        if !downloadedSongs.isEmpty {
            downloadedSongs.removeAll { existing in
                if replacingIds.contains(existing.id) || replacingFiles.contains(existing.fileName) {
                    downloadedSongsById.removeValue(forKey: existing.id)
                    downloadedSongIds.remove(existing.id)
                    return true
                }
                return false
            }
        }
        downloadedSongs.insert(contentsOf: songs.reversed(), at: 0)
        for song in songs {
            downloadedSongsById[song.id] = song
            downloadedSongIds.insert(song.id)
        }
    }

    func removeDownloadedSong(id songId: Int) {
        downloadedSongs.removeAll { $0.id == songId }
        downloadedSongsById.removeValue(forKey: songId)
        downloadedSongIds.remove(songId)
    }

    func clearDownloadedSongs() {
        downloadedSongs.removeAll()
        downloadedSongsById.removeAll()
        downloadedSongIds.removeAll()
    }

    func replaceAllDownloadedSongs(_ songs: [DownloadedSong]) {
        downloadedSongs = songs
        var map: [Int: DownloadedSong] = Dictionary(minimumCapacity: songs.count)
        var ids = Set<Int>(minimumCapacity: songs.count)
        for song in songs {
            map[song.id] = song
            ids.insert(song.id)
        }
        downloadedSongsById = map
        downloadedSongIds = ids
    }

    func downloadProgress(_ songId: Int) -> Double? {
        activeDownloads[songId]
    }

    func downloadStatus(_ songId: Int) -> DownloadStatus {
        if isDownloaded(songId) {
            return .downloaded
        }
        if let prog = activeDownloads[songId] {
            return .downloading(progress: prog)
        }
        if isWaiting(songId) {
            return .waiting
        }
        if let err = downloadErrors[songId] {
            return .failed(error: err)
        }
        return .notDownloaded
    }

    /// 获取本地已下载的音频文件路径 (存在则返回，用于 PlayerManager 离线播放)
    func localAudioURL(for songId: Int) -> URL? {
        guard let song = downloadedSongsById[songId] else { return nil }
        let fileURL = downloadsDirectory.appendingPathComponent(song.fileName)
        return FileManager.default.fileExists(atPath: fileURL.path) ? fileURL : nil
    }

    /// 获取本地已下载的歌词文本 (存在则返回)
    func localLyrics(for songId: Int) -> String? {
        guard let song = downloadedSongsById[songId],
              let lrcName = song.localLyricName else { return nil }
        let lrcURL = downloadsDirectory.appendingPathComponent(lrcName)
        return try? String(contentsOf: lrcURL, encoding: .utf8)
    }

    /// 获取本地已下载的歌词翻译文本 (存在则返回)
    func localTranslation(for songId: Int) -> String? {
        let transURL = downloadsDirectory.appendingPathComponent("\(songId)_trans.lrc")
        return try? String(contentsOf: transURL, encoding: .utf8)
    }

    /// 获取本地已下载的封面图片路径
    func localCoverURL(for songId: Int) -> URL? {
        guard let song = downloadedSongsById[songId],
              let coverName = song.localCoverName else { return nil }
        let coverURL = downloadsDirectory.appendingPathComponent(coverName)
        return FileManager.default.fileExists(atPath: coverURL.path) ? coverURL : nil
    }

    var totalDiskSpaceText: String {
        let total = downloadedSongs.reduce(Int64(0)) { $0 + $1.fileSize }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }

    // MARK: - Persistence

    private func loadSavedMetadataAsync() async {
        let metaURL = metadataFileURL
        let dirURL = downloadsDirectory
        let filtered = await Task.detached(priority: .userInitiated) { () -> [DownloadedSong] in
            guard FileManager.default.fileExists(atPath: metaURL.path),
                  let data = try? Data(contentsOf: metaURL),
                  let items = try? JSONDecoder().decode([DownloadedSong].self, from: data) else {
                return []
            }
            return items.filter { song in
                let path = dirURL.appendingPathComponent(song.fileName).path
                return FileManager.default.fileExists(atPath: path)
            }
        }.value
        self.replaceAllDownloadedSongs(filtered)
    }

    func saveMetadata() {
        metadataSaveGeneration &+= 1
        let generation = metadataSaveGeneration
        let songs = downloadedSongs
        let targetURL = metadataFileURL
        metadataSaveTask?.cancel()
        metadataSaveTask = Task.detached(priority: .background) { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let isLatest = await MainActor.run { [weak self] in
                self?.metadataSaveGeneration == generation
            }
            guard isLatest else { return }
            if let data = try? JSONEncoder().encode(songs) {
                try? data.write(to: targetURL, options: .atomic)
            }
        }
    }

    nonisolated static func sanitizeFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\?%*|\"<>:")
        let cleaned = name.components(separatedBy: invalid).joined(separator: "_")
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > 100 {
            return String(trimmed.prefix(100))
        }
        return trimmed.isEmpty ? "song" : trimmed
    }

    func sanitizeFileName(_ name: String) -> String {
        Self.sanitizeFileName(name)
    }

}
