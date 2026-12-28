//
//  NetworkCache.swift
//  OrcaMusic
//
//  Created by go love on 10/23/26.
//

import Foundation
import CryptoKit
import os

// MARK: - Shared Fast SHA-256 Hex & App Storage Paths

enum FastHash {
    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    /// 零 String(format:) 查表法计算 SHA-256 十六进制字符串（比 String(format: "%02x") 快 ~25x）
    static func sha256Hex(of string: String) -> String {
        sha256Hex(of: SHA256.hash(data: Data(string.utf8)))
    }

    static func sha256Hex(of digest: SHA256Digest) -> String {
        var bytes = [UInt8](repeating: 0, count: 64)
        var i = 0
        for byte in digest {
            bytes[i] = hexDigits[Int(byte >> 4)]
            bytes[i + 1] = hexDigits[Int(byte & 0x0F)]
            i += 2
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

enum AppPaths {
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    static let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"

    static func cacheSubdirectory(_ name: String) -> URL {
        baseDirectory(for: .cachesDirectory).appendingPathComponent(name, isDirectory: true)
    }

    static func appSupportFile(_ name: String) -> URL {
        let dir: URL
        if isRunningTests {
            dir = testBaseDirectory
        } else {
            dir = baseDirectory(for: .applicationSupportDirectory)
                .appendingPathComponent("OrcaMusic", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(name)
    }

    static func baseDirectory(for directory: FileManager.SearchPathDirectory) -> URL {
        if isRunningTests { return testBaseDirectory }
        return FileManager.default.urls(for: directory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    private static var testBaseDirectory: URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OrcaMusic_tests_\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

// MARK: - API Cache Layer (L1 内存 + L2 紧凑二进制头磁盘缓存，消除双重 JSON+Base64 序列化)

private struct LegacyAPICacheDiskEntry: Decodable {
    let rawData: Data
    let expiration: Date
}

final class APICacheDiskStore: @unchecked Sendable {
    private static let binaryMagic: [UInt8] = [0x47, 0x4C, 0x43, 0x31] // "GLC1"
    private static let headerSize = 12 // 4 bytes magic + 8 bytes IEEE754 expiration timestamp

    let diskCacheDirectory: URL
    let maxDiskBytes: Int64
    private let diskQueue = DispatchQueue(label: "com.orcamusic.apicache.disk", qos: .userInitiated)
    private let fileManager = FileManager()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(diskCacheDirectory: URL, maxDiskBytes: Int64) {
        self.diskCacheDirectory = diskCacheDirectory
        self.maxDiskBytes = maxDiskBytes
        diskQueue.sync {
            if !fileManager.fileExists(atPath: diskCacheDirectory.path) {
                try? fileManager.createDirectory(at: diskCacheDirectory, withIntermediateDirectories: true)
            }
        }
    }

    func fileURL(for key: String) -> URL {
        diskCacheDirectory.appendingPathComponent("\(FastHash.sha256Hex(of: key)).cache")
    }

    func readAndDecode<T: Decodable & Sendable>(forKey key: String) async -> (value: T, expiration: Date)? {
        let targetURL = fileURL(for: key)
        return await withCheckedContinuation { continuation in
            diskQueue.async { [self] in
                guard let fileData = try? Data(contentsOf: targetURL) else {
                    continuation.resume(returning: nil)
                    return
                }

                let rawData: Data
                let expiration: Date

                if fileData.count >= Self.headerSize,
                   fileData[0] == Self.binaryMagic[0],
                   fileData[1] == Self.binaryMagic[1],
                   fileData[2] == Self.binaryMagic[2],
                   fileData[3] == Self.binaryMagic[3] {
                    var bits: UInt64 = 0
                    _ = withUnsafeMutableBytes(of: &bits) { dst in
                        fileData.copyBytes(to: dst, from: 4..<12)
                    }
                    expiration = Date(timeIntervalSinceReferenceDate: Double(bitPattern: UInt64(littleEndian: bits)))
                    rawData = fileData[Self.headerSize...]
                } else if let legacy = try? decoder.decode(LegacyAPICacheDiskEntry.self, from: fileData) {
                    expiration = legacy.expiration
                    rawData = legacy.rawData
                } else {
                    continuation.resume(returning: nil)
                    return
                }

                let now = Date()
                guard now < expiration else {
                    try? fileManager.removeItem(at: targetURL)
                    continuation.resume(returning: nil)
                    return
                }

                guard let decoded = try? decoder.decode(T.self, from: rawData) else {
                    continuation.resume(returning: nil)
                    return
                }

                // 避免每次读取都触发 utimes 磁盘元数据写系统调用，仅当文件超过 60 秒未更新时刷新 LRU 时间戳
                if let attrs = try? fileManager.attributesOfItem(atPath: targetURL.path),
                   let modDate = attrs[.modificationDate] as? Date,
                   now.timeIntervalSince(modDate) > 60 {
                    try? fileManager.setAttributes([.modificationDate: now], ofItemAtPath: targetURL.path)
                }
                continuation.resume(returning: (decoded, expiration))
            }
        }
    }

    func encodeAndWrite<T: Encodable & Sendable>(_ value: T, expiration: Date, forKey key: String) {
        let targetURL = fileURL(for: key)
        diskQueue.async { [self] in
            do {
                let payload = try encoder.encode(value)
                var blob = Data(capacity: Self.headerSize + payload.count)
                blob.append(contentsOf: Self.binaryMagic)
                var leBits = expiration.timeIntervalSinceReferenceDate.bitPattern.littleEndian
                withUnsafeBytes(of: &leBits) { blob.append(contentsOf: $0) }
                blob.append(payload)
                // 所有磁盘读写均串行执行于 diskQueue，无需 .atomic 临时文件+rename 系统调用开销
                try blob.write(to: targetURL)
            } catch {
                AppLogger.cache.error("APICache 磁盘写入失败 (key=\(key, privacy: .private)): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func removeEntry(forKey key: String) {
        let targetURL = fileURL(for: key)
        diskQueue.async { [self] in
            try? fileManager.removeItem(at: targetURL)
        }
    }

    func removeAllEntries() {
        let dir = diskCacheDirectory
        diskQueue.async { [self] in
            if let files = try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for fileURL in files {
                    try? fileManager.removeItem(at: fileURL)
                }
            }
        }
    }

    func waitForPendingOperations() async {
        await withCheckedContinuation { continuation in
            diskQueue.async { continuation.resume() }
        }
    }

    func trimIfNeeded() {
        let dir = diskCacheDirectory
        let maxBytes = maxDiskBytes
        diskQueue.async { [self] in
            let resourceKeys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
            let keySet = Set(resourceKeys)
            guard let files = try? fileManager.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: resourceKeys
            ) else { return }

            var totalSize: Int64 = 0
            var fileItems: [(url: URL, size: Int64, date: Date)] = []
            fileItems.reserveCapacity(files.count)

            for file in files where file.pathExtension == "cache" {
                guard let values = try? file.resourceValues(forKeys: keySet) else { continue }
                let size = Int64(values.fileSize ?? 0)
                totalSize += size
                fileItems.append((file, size, values.contentModificationDate ?? .distantPast))
            }

            if totalSize > maxBytes {
                fileItems.sort { $0.date < $1.date }
                var currentSize = totalSize
                let targetSize = Int64(Double(maxBytes) * 0.75)
                for item in fileItems {
                    if currentSize <= targetSize { break }
                    try? fileManager.removeItem(at: item.url)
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

    private let memoryCache: NSCache<NSString, CacheEntryBox> = {
        let cache = NSCache<NSString, CacheEntryBox>()
        cache.countLimit = 500
        return cache
    }()

    private let diskStore: APICacheDiskStore
    private var lastTrimTime: Date = .distantPast
    private var clearGeneration: UInt64 = 0
    private var keyGenerations: [String: UInt64] = [:]
    private var inFlightFetches: [String: (id: UUID, task: Task<CacheEntryBox, any Error>)] = [:]

    private init() {
        self.diskStore = APICacheDiskStore(
            diskCacheDirectory: AppPaths.cacheSubdirectory("APICache"),
            maxDiskBytes: 150 * 1024 * 1024
        )
    }

    init(diskCacheDirectory: URL, maxDiskBytes: Int64 = 150 * 1024 * 1024) {
        self.diskStore = APICacheDiskStore(diskCacheDirectory: diskCacheDirectory, maxDiskBytes: maxDiskBytes)
    }

    func get<T: Decodable & Sendable>(_ key: String) async -> T? {
        let nsKey = key as NSString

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

        let capturedClearGen = clearGeneration
        let capturedKeyGen = keyGenerations[key] ?? 0

        // 在后台串行 diskQueue 完成磁盘读与 JSON 解码，不阻塞 APICache actor
        guard let diskEntry: (value: T, expiration: Date) = await diskStore.readAndDecode(forKey: key) else {
            return nil
        }

        guard clearGeneration == capturedClearGen,
              (keyGenerations[key] ?? 0) == capturedKeyGen,
              Date() < diskEntry.expiration else {
            return nil
        }

        memoryCache.setObject(CacheEntryBox(data: diskEntry.value, expiration: diskEntry.expiration), forKey: nsKey)
        return diskEntry.value
    }

    func set<T: Encodable & Sendable>(_ key: String, value: T, ttl: TimeInterval) {
        let expiration = Date().addingTimeInterval(ttl)
        memoryCache.setObject(CacheEntryBox(data: value, expiration: expiration), forKey: key as NSString)
        keyGenerations[key] = (keyGenerations[key] ?? 0) &+ 1
        // 将 JSON 编码与写盘一并卸载到串行 diskQueue，零阻塞 actor
        diskStore.encodeAndWrite(value, expiration: expiration, forKey: key)
        trimDiskCacheIfNeeded()
    }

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
            CacheEntryBox(data: try await fetch(), expiration: .distantFuture)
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

    func clearMemoryCacheOnly() {
        memoryCache.removeAllObjects()
    }

    func waitForPendingDiskOperations() async {
        await diskStore.waitForPendingOperations()
    }

    func trimDiskCacheIfNeeded(force: Bool = false) {
        let now = Date()
        if !force {
            guard now.timeIntervalSince(lastTrimTime) > 300 else { return }
        }
        lastTrimTime = now
        diskStore.trimIfNeeded()
    }
}
