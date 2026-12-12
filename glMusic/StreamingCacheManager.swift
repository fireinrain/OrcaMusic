//
//  StreamingCacheManager.swift
//  glMusic
//
//  Created by go love on 11/9/26.
//

import Foundation
import os

/// 局域在线音频 LRU 磁盘缓存管理器（边播边存，二次收听 0 缓冲、0 流量、秒起播）
actor StreamingCacheManager {
    static let shared = StreamingCacheManager()

    struct CacheRecord: Codable, Sendable {
        let songId: Int
        let quality: String
        let audioSpec: AudioQualitySpec?
        let fileName: String
        let fileSize: Int64
        var lastAccessedAt: Date

        var cacheKey: String {
            StreamingCacheManager.makeCacheKey(songId: songId, quality: quality)
        }
    }

    private let cacheDirectory: URL
    private let indexFileURL: URL
    private let maxCacheSizeBytes: Int64 = 1500 * 1024 * 1024 // 默认配额 1.5 GB
    private let minValidAudioBytes: Int64 = 32 * 1024
    private var records: [String: CacheRecord] = [:]
    private var activeCachingTasks: [String: (id: UUID, task: Task<Void, Never>)] = [:]
    private var saveIndexTask: Task<Void, Never>?

    init(cacheDirectory: URL? = nil) {
        let dir: URL
        if let customDir = cacheDirectory {
            dir = customDir
        } else if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("glMusic_tests_\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
                .appendingPathComponent("StreamingAudio", isDirectory: true)
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            dir = caches.appendingPathComponent("StreamingAudio", isDirectory: true)
        }
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        self.cacheDirectory = dir
        self.indexFileURL = dir.appendingPathComponent("streaming_cache_index.json")

        let (loaded, needsCleanup) = Self.loadIndex(from: indexFileURL, directory: dir)
        self.records = loaded
        if needsCleanup {
            let list = Array(loaded.values)
            if let data = try? JSONEncoder().encode(list) {
                try? data.write(to: indexFileURL, options: .atomic)
            }
        }
    }

    static func makeCacheKey(songId: Int, quality: String) -> String {
        "\(songId)_\(quality.lowercased())"
    }

    /// 查询本地是否已缓存指定音质的在线音频并已校验存在
    func cachedAudio(for songId: Int, quality: String) -> (url: URL, spec: AudioQualitySpec?)? {
        let key = Self.makeCacheKey(songId: songId, quality: quality)
        guard let record = records[key] else { return nil }
        let fileURL = cacheDirectory.appendingPathComponent(record.fileName)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            records[key]?.lastAccessedAt = Date()
            scheduleSaveIndex()
            return (fileURL, record.audioSpec)
        } else {
            records.removeValue(forKey: key)
            scheduleSaveIndex()
            return nil
        }
    }

    /// 查询本地是否已缓存指定音质的在线音频 URL
    func cachedAudioURL(for songId: Int, quality: String) -> URL? {
        cachedAudio(for: songId, quality: quality)?.url
    }

    /// 取消指定歌曲的所有后台缓存任务
    func cancelCaching(for songId: Int) {
        let keysToCancel = activeCachingTasks.filter { $0.value.task.isCancelled == false && $0.key.hasPrefix("\(songId)_") }.map(\.key)
        for key in keysToCancel {
            if let entry = activeCachingTasks.removeValue(forKey: key) {
                entry.task.cancel()
            }
        }
    }

    /// 取消所有正在进行的后台缓存任务（可选择保留当前正在播放的歌曲）
    func cancelAllCaching(except keepingSongId: Int? = nil) {
        let keepPrefix = keepingSongId.map { "\($0)_" }
        for (key, entry) in activeCachingTasks {
            if let keepPrefix, key.hasPrefix(keepPrefix) {
                continue
            }
            entry.task.cancel()
            activeCachingTasks.removeValue(forKey: key)
        }
    }

    /// 触发后台异步缓存任务 (支持按音质隔离、结构化 Task 生命周期与协作式取消)
    func cacheSongIfNeeded(
        songId: Int,
        quality: String,
        remoteURL: URL,
        audioSpec: AudioQualitySpec? = nil
    ) {
        guard songId > 0 else { return }
        guard let scheme = remoteURL.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return }

        let key = Self.makeCacheKey(songId: songId, quality: quality)
        if records[key] != nil || activeCachingTasks[key] != nil { return }

        let taskId = UUID()
        let task = Task<Void, Never>(priority: .utility) { [weak self] in
            guard let self = self else { return }
            await self.downloadAndStore(
                songId: songId,
                quality: quality,
                cacheKey: key,
                taskId: taskId,
                remoteURL: remoteURL,
                audioSpec: audioSpec
            )
        }
        activeCachingTasks[key] = (taskId, task)
    }

    private func downloadAndStore(
        songId: Int,
        quality: String,
        cacheKey: String,
        taskId: UUID,
        remoteURL: URL,
        audioSpec: AudioQualitySpec?
    ) async {
        defer {
            if activeCachingTasks[cacheKey]?.id == taskId {
                activeCachingTasks.removeValue(forKey: cacheKey)
            }
        }

        guard !Task.isCancelled else { return }

        do {
            let (tempURL, response) = try await URLSession.shared.download(from: remoteURL)

            // 若任务在下载期间被取消（如切歌），立即删除临时文件并退出，释放 I/O
            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: tempURL)
                return
            }

            guard let httpResp = response as? HTTPURLResponse, (200...299).contains(httpResp.statusCode) else {
                try? FileManager.default.removeItem(at: tempURL)
                return
            }

            guard Self.isValidDownloadedAudioFile(at: tempURL, minBytes: minValidAudioBytes) else {
                try? FileManager.default.removeItem(at: tempURL)
                return
            }

            let sanitizedQuality = quality.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "_" }
            let ext = remoteURL.pathExtension.isEmpty ? "mp3" : remoteURL.pathExtension
            let fileName = "cache_\(songId)_\(sanitizedQuality).\(ext)"
            let destinationURL = cacheDirectory.appendingPathComponent(fileName)

            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try? FileManager.default.removeItem(at: destinationURL)
            }

            try FileManager.default.moveItem(at: tempURL, to: destinationURL)

            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: destinationURL)
                return
            }

            let attrs = try? FileManager.default.attributesOfItem(atPath: destinationURL.path)
            let fileSize = (attrs?[.size] as? Int64) ?? 0

            records[cacheKey] = CacheRecord(
                songId: songId,
                quality: quality.lowercased(),
                audioSpec: audioSpec,
                fileName: fileName,
                fileSize: fileSize,
                lastAccessedAt: Date()
            )

            let formattedSize = ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
            AppLogger.cache.debug("在线音频流已完成磁盘缓存: songId=\(songId) quality=\(quality, privacy: .public) size=\(formattedSize, privacy: .public)")

            pruneIfNeeded()
            scheduleSaveIndex()
        } catch {
            if !Task.isCancelled {
                AppLogger.cache.warning("在线音频后台缓存失败 (songId=\(songId)): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private nonisolated static func isValidDownloadedAudioFile(at fileURL: URL, minBytes: Int64) -> Bool {
        let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        let size = (attrs?[.size] as? Int64) ?? 0
        guard size >= minBytes else { return false }

        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return false }
        defer { try? handle.close() }
        let head = handle.readData(ofLength: 512)
        if let prefix = String(data: head, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
           prefix.hasPrefix("<!doctype") || prefix.hasPrefix("<html") || prefix.hasPrefix("{\"code\"") {
            return false
        }
        return true
    }

    /// LRU 自动清理淘汰超限旧数据
    private func pruneIfNeeded() {
        var totalSize = records.values.reduce(Int64(0)) { $0 + $1.fileSize }
        guard totalSize > maxCacheSizeBytes else { return }

        // 按最近访问时间升序排序（最旧的排在前面）
        let sorted = records.values.sorted { $0.lastAccessedAt < $1.lastAccessedAt }
        for record in sorted {
            let fileURL = cacheDirectory.appendingPathComponent(record.fileName)
            try? FileManager.default.removeItem(at: fileURL)
            records.removeValue(forKey: record.cacheKey)
            totalSize -= record.fileSize

            if totalSize <= Int64(Double(maxCacheSizeBytes) * 0.8) { // 清理至 80%
                break
            }
        }
    }

    /// 获取当前磁盘缓存占用
    func currentCacheSizeFormatted() -> String {
        let total = records.values.reduce(Int64(0)) { $0 + $1.fileSize }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }

    /// 清空所有流媒体缓存
    func clearAll() {
        cancelAllCaching()
        saveIndexTask?.cancel()
        for record in records.values {
            let fileURL = cacheDirectory.appendingPathComponent(record.fileName)
            try? FileManager.default.removeItem(at: fileURL)
        }
        records.removeAll()
        saveIndex()
    }

    private func scheduleSaveIndex() {
        saveIndexTask?.cancel()
        saveIndexTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000) // 1 秒防抖合并落盘
            guard !Task.isCancelled, let self = self else { return }
            await self.saveIndex()
        }
    }

    private nonisolated static func loadIndex(
        from indexFileURL: URL,
        directory: URL
    ) -> (records: [String: CacheRecord], migratedLegacy: Bool) {
        guard FileManager.default.fileExists(atPath: indexFileURL.path),
              let data = try? Data(contentsOf: indexFileURL) else {
            return ([:], false)
        }
        if let list = try? JSONDecoder().decode([CacheRecord].self, from: data) {
            var loaded: [String: CacheRecord] = [:]
            for item in list {
                loaded[item.cacheKey] = item
            }
            return (loaded, false)
        }
        // 清理旧版仅按 songId 键控的遗留缓存文件，防止低音质文件误命中高音质请求
        struct LegacyRecord: Codable {
            let fileName: String
        }
        if let legacy = try? JSONDecoder().decode([LegacyRecord].self, from: data) {
            for item in legacy {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(item.fileName))
            }
            return ([:], true)
        }
        return ([:], false)
    }

    private func saveIndex() {
        let list = Array(records.values)
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: indexFileURL, options: .atomic)
        }
    }
}
