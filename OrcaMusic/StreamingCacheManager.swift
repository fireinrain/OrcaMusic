//
//  StreamingCacheManager.swift
//  OrcaMusic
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
    private let maxCacheSizeBytes: Int64 = 1500 * 1024 * 1024
    private let minValidAudioBytes: Int64 = 32 * 1024
    private var records: [String: CacheRecord] = [:]
    private var totalCacheBytes: Int64 = 0
    private var activeCachingTasks: [String: (id: UUID, task: Task<Void, Never>)] = [:]
    private var saveIndexTask: Task<Void, Never>?

    init(cacheDirectory: URL? = nil) {
        let dir = cacheDirectory ?? AppPaths.cacheSubdirectory("StreamingAudio")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.cacheDirectory = dir
        self.indexFileURL = dir.appendingPathComponent("streaming_cache_index.json")

        let (loaded, totalBytes, needsCleanup) = Self.loadIndex(from: indexFileURL, directory: dir)
        self.records = loaded
        self.totalCacheBytes = totalBytes
        if needsCleanup {
            if let data = try? JSONEncoder().encode(Array(loaded.values)) {
                try? data.write(to: indexFileURL, options: .atomic)
            }
        }
    }

    static func makeCacheKey(songId: Int, quality: String) -> String {
        "\(songId)_\(quality.lowercased())"
    }

    func cachedAudio(for songId: Int, quality: String) -> (url: URL, spec: AudioQualitySpec?)? {
        let key = Self.makeCacheKey(songId: songId, quality: quality)
        guard let record = records[key] else { return nil }
        let fileURL = cacheDirectory.appendingPathComponent(record.fileName)
        if record.audioSpec?.isTrial == true {
            try? FileManager.default.removeItem(at: fileURL)
            if let removed = records.removeValue(forKey: key) {
                totalCacheBytes = max(0, totalCacheBytes - removed.fileSize)
            }
            scheduleSaveIndex()
            return nil
        }
        if FileManager.default.fileExists(atPath: fileURL.path) {
            records[key]?.lastAccessedAt = Date()
            scheduleSaveIndex()
            return (fileURL, record.audioSpec)
        } else {
            if let removed = records.removeValue(forKey: key) {
                totalCacheBytes = max(0, totalCacheBytes - removed.fileSize)
            }
            scheduleSaveIndex()
            return nil
        }
    }

    func cancelAllCaching(except keepingSongId: Int? = nil) {
        let keepPrefix = keepingSongId.map { "\($0)_" }
        for (key, entry) in activeCachingTasks {
            if let keepPrefix, key.hasPrefix(keepPrefix) { continue }
            entry.task.cancel()
            activeCachingTasks.removeValue(forKey: key)
        }
    }

    func cacheSongIfNeeded(
        songId: Int,
        quality: String,
        remoteURL: URL,
        audioSpec: AudioQualitySpec? = nil
    ) {
        guard songId > 0,
              let scheme = remoteURL.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return }

        let normalizedQuality = quality.lowercased()
        let key = "\(songId)_\(normalizedQuality)"
        if records[key] != nil || activeCachingTasks[key] != nil { return }

        let taskId = UUID()
        let task = Task<Void, Never>(priority: .utility) { [weak self] in
            guard let self else { return }
            await self.downloadAndStore(
                songId: songId,
                quality: normalizedQuality,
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
            guard !Task.isCancelled,
                  let httpResp = response as? HTTPURLResponse, (200...299).contains(httpResp.statusCode),
                  Self.isValidDownloadedAudioFile(at: tempURL, minBytes: minValidAudioBytes) else {
                try? FileManager.default.removeItem(at: tempURL)
                return
            }

            let sanitizedQuality = quality.filter { $0.isLetter || $0.isNumber || $0 == "_" }
            let ext = remoteURL.pathExtension.isEmpty ? "mp3" : remoteURL.pathExtension
            let fileName = "cache_\(songId)_\(sanitizedQuality).\(ext)"
            let destinationURL = cacheDirectory.appendingPathComponent(fileName)

            try? FileManager.default.removeItem(at: destinationURL)
            try FileManager.default.moveItem(at: tempURL, to: destinationURL)

            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: destinationURL)
                return
            }

            let attrs = try? FileManager.default.attributesOfItem(atPath: destinationURL.path)
            let fileSize = (attrs?[.size] as? Int64) ?? 0

            if let previous = records[cacheKey] {
                totalCacheBytes = max(0, totalCacheBytes - previous.fileSize)
            }
            records[cacheKey] = CacheRecord(
                songId: songId,
                quality: quality,
                audioSpec: audioSpec,
                fileName: fileName,
                fileSize: fileSize,
                lastAccessedAt: Date()
            )
            totalCacheBytes += fileSize

            AppLogger.cache.debug("在线音频流已完成磁盘缓存: songId=\(songId) quality=\(quality, privacy: .public) bytes=\(fileSize)")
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
        guard ((attrs?[.size] as? Int64) ?? 0) >= minBytes,
              let handle = try? FileHandle(forReadingFrom: fileURL) else { return false }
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

    private func pruneIfNeeded() {
        guard totalCacheBytes > maxCacheSizeBytes else { return }
        let targetBytes = Int64(Double(maxCacheSizeBytes) * 0.8)
        let sorted = records.values.sorted { $0.lastAccessedAt < $1.lastAccessedAt }
        for record in sorted {
            try? FileManager.default.removeItem(at: cacheDirectory.appendingPathComponent(record.fileName))
            records.removeValue(forKey: record.cacheKey)
            totalCacheBytes = max(0, totalCacheBytes - record.fileSize)
            if totalCacheBytes <= targetBytes { break }
        }
    }

    func currentCacheSizeFormatted() -> String {
        ByteCountFormatter.string(fromByteCount: totalCacheBytes, countStyle: .file)
    }

    func clearAll() {
        cancelAllCaching()
        saveIndexTask?.cancel()
        for record in records.values {
            try? FileManager.default.removeItem(at: cacheDirectory.appendingPathComponent(record.fileName))
        }
        records.removeAll()
        totalCacheBytes = 0
        saveIndex()
    }

    private func scheduleSaveIndex() {
        saveIndexTask?.cancel()
        saveIndexTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            await self.saveIndex()
        }
    }

    private nonisolated static func loadIndex(
        from indexFileURL: URL,
        directory: URL
    ) -> (records: [String: CacheRecord], totalBytes: Int64, migratedLegacy: Bool) {
        guard let data = try? Data(contentsOf: indexFileURL) else {
            return ([:], 0, false)
        }
        if let list = try? JSONDecoder().decode([CacheRecord].self, from: data) {
            var loaded: [String: CacheRecord] = Dictionary(minimumCapacity: list.count)
            var total: Int64 = 0
            for item in list {
                loaded[item.cacheKey] = item
                total += item.fileSize
            }
            return (loaded, total, false)
        }
        struct LegacyRecord: Decodable { let fileName: String }
        if let legacy = try? JSONDecoder().decode([LegacyRecord].self, from: data) {
            for item in legacy {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(item.fileName))
            }
            return ([:], 0, true)
        }
        return ([:], 0, false)
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(Array(records.values)) {
            try? data.write(to: indexFileURL, options: .atomic)
        }
    }
}
