//
//  NetworkCache.swift
//  glMusic
//
//  Created by go love on 10/23/26.
//

import Foundation
import CryptoKit
import os

// MARK: - API Cache Layer (L1 内存 + L2 磁盘二级缓存体系，支持 SHA-256 防冲突与容量限制)

private nonisolated struct APICacheDiskEntry: Codable, Sendable {
    let rawData: Data
    let expiration: Date
}

nonisolated final class APICacheDiskStore: @unchecked Sendable {
    let diskCacheDirectory: URL
    let maxDiskBytes: Int64
    private let diskQueue = DispatchQueue(label: "com.glmusic.apicache.disk", qos: .utility)

    init(diskCacheDirectory: URL, maxDiskBytes: Int64) {
        self.diskCacheDirectory = diskCacheDirectory
        self.maxDiskBytes = maxDiskBytes
        diskQueue.sync {
            let fm = FileManager()
            if !fm.fileExists(atPath: diskCacheDirectory.path) {
                try? fm.createDirectory(at: diskCacheDirectory, withIntermediateDirectories: true)
            }
        }
    }

    func fileURL(for key: String) -> URL {
        let hash = SHA256.hash(data: Data(key.utf8))
        let hex = hash.map { String(format: "%02x", $0) }.joined()
        return diskCacheDirectory.appendingPathComponent("\(hex).cache")
    }

    func readEntry(forKey key: String) async -> (rawData: Data, expiration: Date)? {
        let targetURL = fileURL(for: key)
        return await withCheckedContinuation { continuation in
            diskQueue.async {
                let fm = FileManager()
                guard fm.fileExists(atPath: targetURL.path),
                      let fileData = try? Data(contentsOf: targetURL),
                      let entry = try? JSONDecoder().decode(APICacheDiskEntry.self, from: fileData) else {
                    continuation.resume(returning: nil)
                    return
                }
                if Date() < entry.expiration {
                    try? fm.setAttributes(
                        [.modificationDate: Date()],
                        ofItemAtPath: targetURL.path
                    )
                    continuation.resume(returning: (entry.rawData, entry.expiration))
                } else {
                    try? fm.removeItem(at: targetURL)
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    func writeEntry(rawData: Data, expiration: Date, forKey key: String) {
        let targetURL = fileURL(for: key)
        diskQueue.async {
            do {
                let entryData = try JSONEncoder().encode(APICacheDiskEntry(rawData: rawData, expiration: expiration))
                try entryData.write(to: targetURL, options: .atomic)
            } catch {
                AppLogger.cache.error("APICache 磁盘写入失败 (key=\(key, privacy: .private)): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func removeEntry(forKey key: String) {
        let targetURL = fileURL(for: key)
        diskQueue.async {
            try? FileManager().removeItem(at: targetURL)
        }
    }

    func removeAllEntries() {
        let dir = diskCacheDirectory
        diskQueue.async {
            let fm = FileManager()
            if let files = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil
            ) {
                for fileURL in files {
                    try? fm.removeItem(at: fileURL)
                }
            }
        }
    }

    func waitForPendingOperations() async {
        await withCheckedContinuation { continuation in
            diskQueue.async {
                continuation.resume()
            }
        }
    }

    func trimIfNeeded() {
        let dir = diskCacheDirectory
        let maxBytes = maxDiskBytes
        diskQueue.async {
            let fm = FileManager()
            guard let files = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
            ) else { return }

            var totalSize: Int64 = 0
            var fileItems: [(url: URL, size: Int64, date: Date)] = []

            for file in files {
                guard file.pathExtension == "cache",
                      let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else {
                    continue
                }
                let size = Int64(values.fileSize ?? 0)
                let date = values.contentModificationDate ?? Date.distantPast
                totalSize += size
                fileItems.append((file, size, date))
            }

            if totalSize > maxBytes {
                let sorted = fileItems.sorted(by: { $0.date < $1.date })
                var currentSize = totalSize
                let targetSize = Int64(Double(maxBytes) * 0.75)

                for item in sorted {
                    if currentSize <= targetSize { break }
                    try? fm.removeItem(at: item.url)
                    currentSize -= item.size
                }
            }
        }
    }
}

actor APICache {
    static let shared = APICache()

    private final class CacheEntryBox: @unchecked Sendable {
        let data: Any
        let expiration: Date
        init(data: Any, expiration: Date) {
            self.data = data
            self.expiration = expiration
        }
    }

    /// L1 内存缓存：使用带容量限制与系统内存压力自动释放机制的 NSCache
    private let memoryCache: NSCache<NSString, CacheEntryBox> = {
        let cache = NSCache<NSString, CacheEntryBox>()
        cache.countLimit = 500 // 限制最大缓存条目数，防止无上限膨胀
        return cache
    }()

    private let diskStore: APICacheDiskStore
    private var lastTrimTime: Date = .distantPast
    private var clearGeneration: UInt64 = 0
    private var keyGenerations: [String: UInt64] = [:]
    private var inFlightFetches: [String: (id: UUID, task: Task<CacheEntryBox, any Error>)] = [:]

    private init() {
        let dir: URL
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("glMusic_tests_\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
                .appendingPathComponent("APICache", isDirectory: true)
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            dir = caches.appendingPathComponent("APICache", isDirectory: true)
        }
        self.diskStore = APICacheDiskStore(diskCacheDirectory: dir, maxDiskBytes: 150 * 1024 * 1024)
    }

    /// 仅供隔离单元测试使用的自定义目录构造器
    init(diskCacheDirectory: URL, maxDiskBytes: Int64 = 150 * 1024 * 1024) {
        self.diskStore = APICacheDiskStore(diskCacheDirectory: diskCacheDirectory, maxDiskBytes: maxDiskBytes)
    }

    func get<T: Decodable>(_ key: String) async -> T? {
        let nsKey = key as NSString

        // 1. 优先从 L1 内存缓存命中
        if let entry = memoryCache.object(forKey: nsKey) {
            if Date() < entry.expiration {
                return entry.data as? T
            } else {
                memoryCache.removeObject(forKey: nsKey)
                keyGenerations[key] = (keyGenerations[key] ?? 0) &+ 1
                diskStore.removeEntry(forKey: key)
                return nil
            }
        }

        // 2. 脱离 actor 在串行后台 diskStore 查询 L2 磁盘缓存，防止阻塞并发调用方
        let capturedClearGen = clearGeneration
        let capturedKeyGen = keyGenerations[key] ?? 0

        guard let diskEntry = await diskStore.readEntry(forKey: key) else {
            return nil
        }

        // 若磁盘读取期间发生了 clearAll / remove / 新写入，拒绝回填陈旧磁盘数据
        guard clearGeneration == capturedClearGen,
              (keyGenerations[key] ?? 0) == capturedKeyGen,
              Date() < diskEntry.expiration,
              let decoded = try? JSONDecoder().decode(T.self, from: diskEntry.rawData) else {
            return nil
        }

        memoryCache.setObject(
            CacheEntryBox(data: decoded, expiration: diskEntry.expiration),
            forKey: nsKey
        )
        return decoded
    }

    func set<T: Encodable>(_ key: String, value: T, ttl: TimeInterval) {
        let expiration = Date().addingTimeInterval(ttl)
        let nsKey = key as NSString

        // 1. 写入 L1 内存
        memoryCache.setObject(CacheEntryBox(data: value, expiration: expiration), forKey: nsKey)

        // 2. 序列化数据并在串行 diskStore 顺序写入 L2 磁盘（确保与 remove / clearAll 严格保序）
        keyGenerations[key] = (keyGenerations[key] ?? 0) &+ 1
        if let rawData = try? JSONEncoder().encode(value) {
            diskStore.writeEntry(rawData: rawData, expiration: expiration, forKey: key)
        }

        trimDiskCacheIfNeeded()
    }

    /// 合并并发同 key 请求的单飞缓存读取/拉取入口
    func getOrFetch<T: Codable & Sendable>(
        _ key: String,
        ttl: TimeInterval,
        forceRefresh: Bool = false,
        shouldCache: (@Sendable (T) -> Bool)? = nil,
        fetch: @Sendable @escaping () async throws -> T
    ) async throws -> T {
        if !forceRefresh, let cached: T = await get(key) {
            return cached
        }

        if !forceRefresh, let existing = inFlightFetches[key] {
            let box = try await existing.task.value
            if let typed = box.data as? T {
                return typed
            }
        }

        let requestId = UUID()
        let task = Task<CacheEntryBox, any Error> {
            let fetched = try await fetch()
            return CacheEntryBox(data: fetched, expiration: .distantFuture)
        }
        inFlightFetches[key] = (id: requestId, task: task)

        do {
            let resultBox = try await task.value
            if inFlightFetches[key]?.id == requestId {
                inFlightFetches.removeValue(forKey: key)
            }
            guard let typed = resultBox.data as? T else {
                throw NetworkManager.APIError.noData
            }
            if shouldCache?(typed) ?? true {
                set(key, value: typed, ttl: ttl)
            }
            return typed
        } catch {
            if inFlightFetches[key]?.id == requestId {
                inFlightFetches.removeValue(forKey: key)
            }
            throw error
        }
    }

    func remove(_ key: String) {
        keyGenerations[key] = (keyGenerations[key] ?? 0) &+ 1
        memoryCache.removeObject(forKey: key as NSString)
        diskStore.removeEntry(forKey: key)
    }

    func clearAll() {
        clearGeneration &+= 1
        keyGenerations.removeAll()
        inFlightFetches.removeAll()
        memoryCache.removeAllObjects()
        diskStore.removeAllEntries()
    }

    /// 清除 L1 内存缓存以验证冷启动时的 L2 磁盘恢复能力
    func clearMemoryCacheOnly() {
        memoryCache.removeAllObjects()
    }

    func waitForPendingDiskOperations() async {
        await diskStore.waitForPendingOperations()
    }

    /// 定期 LRU 淘汰：超过配额时，在串行 diskQueue 上自动清理最早修改的缓存文件至安全水位
    func trimDiskCacheIfNeeded(force: Bool = false) {
        let now = Date()
        if !force {
            guard now.timeIntervalSince(lastTrimTime) > 300 else { return } // 最多每 5 分钟触发一次
        }
        lastTrimTime = now
        diskStore.trimIfNeeded()
    }
}
