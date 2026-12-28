import Foundation
import AppKit
import ImageIO

// MARK: - CDN 端云协同参数处理 (网易云音乐 CDN 原生动态缩略图注入)

nonisolated func appendingCDNThumbnailParam(to urlStr: String, pixelSize: Int) -> String {
    guard urlStr.contains("126.net"), !urlStr.contains("param=") else {
        return urlStr
    }
    let sep = urlStr.contains("?") ? "&" : "?"
    return "\(urlStr)\(sep)param=\(pixelSize)y\(pixelSize)"
}

// MARK: - 磁盘二级轻量缓存 (仅存储 Downsample 后的微缩图数据，秒开且极省磁盘)

final class ThumbnailDiskCache: @unchecked Sendable {
    static let shared = ThumbnailDiskCache()
    private static let defaultMaxDiskBytes: UInt64 = 200 * 1024 * 1024 // 200 MB LRU 磁盘上限

    private let diskURL: URL
    private let maxDiskBytes: UInt64
    private let trimTriggerBytes: UInt64
    private let fileManager = FileManager()
    private let ioQueue = DispatchQueue(label: "com.orcamusic.thumbnaildiskcache", qos: .utility)
    private var untrimmedWrittenBytes: UInt64 = 0

    convenience init() {
        self.init(
            diskURL: AppPaths.cacheSubdirectory("orcamusic_thumbnails"),
            maxDiskBytes: Self.defaultMaxDiskBytes
        )
    }

    init(diskURL: URL, maxDiskBytes: UInt64 = ThumbnailDiskCache.defaultMaxDiskBytes) {
        self.diskURL = diskURL
        self.maxDiskBytes = maxDiskBytes
        self.trimTriggerBytes = max(1, maxDiskBytes / 10)
        ioQueue.sync {
            try? fileManager.createDirectory(at: diskURL, withIntermediateDirectories: true)
        }
    }

    private func filePath(for key: String) -> URL {
        diskURL.appendingPathComponent(FastHash.sha256Hex(of: key))
    }

    nonisolated func data(forKey key: String) -> Data? {
        let file = filePath(for: key)
        // 无锁直接读取（写入使用 .atomic 保证读到的要么是完整文件要么不存在），不阻塞在写/淘汰队列后
        guard let data = try? Data(contentsOf: file) else {
            return nil
        }
        // 异步排队更新 LRU 时间戳，保证先于后续 trimToLimitNow 生效且零阻塞读取热路径
        let now = Date()
        ioQueue.async { [weak self] in
            try? self?.fileManager.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        }
        return data
    }

    nonisolated func setData(_ data: Data, forKey key: String) {
        let file = filePath(for: key)
        ioQueue.async { [weak self] in
            guard let self else { return }
            try? data.write(to: file, options: .atomic)
            self.untrimmedWrittenBytes += UInt64(data.count)
            if self.untrimmedWrittenBytes >= self.trimTriggerBytes {
                self.untrimmedWrittenBytes = 0
                self.trimToLimitIfNeededOnQueue()
            }
        }
    }

    nonisolated func waitForPendingWrites() {
        ioQueue.sync {}
    }

    nonisolated func trimToLimitNow() {
        ioQueue.sync {
            untrimmedWrittenBytes = 0
            trimToLimitIfNeededOnQueue()
        }
    }

    private func trimToLimitIfNeededOnQueue() {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        let keySet = Set(keys)
        guard let urls = try? fileManager.contentsOfDirectory(
            at: diskURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else { return }

        var entries: [(url: URL, size: UInt64, modDate: Date)] = []
        entries.reserveCapacity(urls.count)
        var totalSize: UInt64 = 0

        for url in urls {
            guard let values = try? url.resourceValues(forKeys: keySet),
                  values.isRegularFile == true else { continue }
            let size = UInt64(max(0, values.fileSize ?? 0))
            entries.append((url, size, values.contentModificationDate ?? .distantPast))
            totalSize += size
        }

        guard totalSize > maxDiskBytes else { return }

        let targetBytes = UInt64(Double(maxDiskBytes) * 0.8)
        entries.sort { $0.modDate < $1.modDate }

        for entry in entries {
            guard totalSize > targetBytes else { break }
            if (try? fileManager.removeItem(at: entry.url)) != nil {
                totalSize = totalSize > entry.size ? (totalSize - entry.size) : 0
            }
        }
    }

    nonisolated func removeAll() {
        ioQueue.async { [weak self] in
            guard let self else { return }
            self.untrimmedWrittenBytes = 0
            try? self.fileManager.removeItem(at: self.diskURL)
            try? self.fileManager.createDirectory(at: self.diskURL, withIntermediateDirectories: true)
        }
    }
}

// MARK: - 极速内存图片缓存 (NSCache 原生线程安全，零外层锁竞争)

final class SongThumbnailCache: @unchecked Sendable {
    static let shared = SongThumbnailCache()
    static let activeCostLimitBytes = 96 * 1024 * 1024
    static let backgroundCostLimitBytes = 48 * 1024 * 1024

    private let cache = NSCache<NSString, NSImage>()

    var currentCostLimit: Int {
        cache.totalCostLimit
    }

    private init() {
        cache.countLimit = 1200
        cache.totalCostLimit = Self.activeCostLimitBytes

        NotificationCenter.default.addObserver(
            forName: NSApplication.willResignActiveNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.cache.totalCostLimit = Self.backgroundCostLimitBytes
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.cache.totalCostLimit = Self.activeCostLimitBytes
        }
    }

    nonisolated func image(forKey key: String) -> NSImage? {
        cache.object(forKey: key as NSString)
    }

    nonisolated func setImage(_ image: NSImage, forKey key: String) {
        let cost: Int
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            cost = max(1, cgImage.bytesPerRow * cgImage.height)
        } else {
            cost = max(1, Int(image.size.width * image.size.height * 4 * 4))
        }
        cache.setObject(image, forKey: key as NSString, cost: cost)
    }

    nonisolated func removeImage(forKey key: String) {
        cache.removeObject(forKey: key as NSString)
    }

    nonisolated func removeAll() {
        cache.removeAllObjects()
    }
}

// MARK: - ImagePipelineManager (全链路请求去重、真取消传播、并发限流、后台硬解与零阻塞磁盘回写)

actor ImagePipelineManager {
    static let shared = ImagePipelineManager()

    private var inFlightTasks: [String: (generation: UInt64, task: Task<CGImage?, Never>)] = [:]
    private var taskSubscribers: [String: Set<UUID>] = [:]
    private var taskGenerationCounter: UInt64 = 0

    private let maxConcurrent: Int = 4
    private var runningCount: Int = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    private func acquireSlot() async {
        if runningCount < maxConcurrent {
            runningCount += 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    private func releaseSlot() {
        if !waiters.isEmpty {
            waiters.removeFirst().resume()
        } else {
            runningCount = max(0, runningCount - 1)
        }
    }

    func removeSubscriber(_ subscriberID: UUID, forKey cacheKey: String, generation: UInt64) {
        guard var subscribers = taskSubscribers[cacheKey] else { return }
        subscribers.remove(subscriberID)
        if subscribers.isEmpty {
            taskSubscribers.removeValue(forKey: cacheKey)
            if let entry = inFlightTasks[cacheKey], entry.generation == generation {
                inFlightTasks.removeValue(forKey: cacheKey)
                entry.task.cancel()
            }
        } else {
            taskSubscribers[cacheKey] = subscribers
        }
    }

    private enum ImageSource: Sendable {
        case remote(String)
        case local(URL)
    }

    /// 内存快查不跳 actor；未命中时统一进入去重管线（磁盘读+网络下载+下采样全链路去重并真正传播取消）
    nonisolated func loadImage(for urlString: String?, targetSize: CGFloat, scale: CGFloat = 2.0) async -> NSImage? {
        guard let urlStr = urlString, !urlStr.isEmpty else { return nil }
        return await loadImage(
            source: .remote(urlStr),
            cacheKeySource: urlStr,
            targetSize: targetSize,
            scale: scale
        )
    }

    /// 本地封面与远程封面共用同一内存缓存、并发限流与取消传播管线，避免列表中的本地解码绕过限流
    nonisolated func loadImage(forFileURL url: URL, targetSize: CGFloat, scale: CGFloat = 2.0) async -> NSImage? {
        await loadImage(
            source: .local(url),
            cacheKeySource: url.path,
            targetSize: targetSize,
            scale: scale
        )
    }

    private nonisolated func loadImage(
        source: ImageSource,
        cacheKeySource: String,
        targetSize: CGFloat,
        scale: CGFloat
    ) async -> NSImage? {
        let targetPixelSize = max(32, targetSize * scale)
        let cacheKey = Self.cacheKey(for: cacheKeySource, targetSize: targetSize, scale: scale)

        // 1. 零 actor 跳变直查内存缓存
        if let cached = SongThumbnailCache.shared.image(forKey: cacheKey) {
            return cached
        }

        return await loadUncachedImage(
            source: source,
            targetSize: targetSize,
            targetPixelSize: targetPixelSize,
            cacheKey: cacheKey
        )
    }

    private func loadUncachedImage(
        source: ImageSource,
        targetSize: CGFloat,
        targetPixelSize: CGFloat,
        cacheKey: String
    ) async -> NSImage? {
        if let cached = SongThumbnailCache.shared.image(forKey: cacheKey) {
            return cached
        }
        guard !Task.isCancelled else { return nil }

        let subscriberID = UUID()
        let taskGeneration: UInt64
        let sharedTask: Task<CGImage?, Never>

        if let existing = inFlightTasks[cacheKey] {
            taskGeneration = existing.generation
            sharedTask = existing.task
            taskSubscribers[cacheKey, default: []].insert(subscriberID)
        } else {
            taskGenerationCounter &+= 1
            let generation = taskGenerationCounter
            taskGeneration = generation

            // 使用 Task.detached 彻底脱离 ImagePipelineManager actor 执行器，避免磁盘 I/O 与解码阻塞取消回调；
            // 同时将磁盘解码、本地解码与网络下载统一纳入并发限流，防止快速滚动时多核同时解码导致 CPU 飙升
            let task = Task.detached(priority: .utility) { [weak self] () -> CGImage? in
                guard let self, !Task.isCancelled else { return nil }
                await self.acquireSlot()
                let result: CGImage?
                if Task.isCancelled {
                    result = nil
                } else {
                    var diskCG: CGImage?
                    if case .remote = source {
                        diskCG = Self.loadFromDisk(cacheKey: cacheKey, targetPixelSize: targetPixelSize)
                    }
                    if let diskCG {
                        Self.storeMemoryCache(cgImage: diskCG, targetSize: targetSize, cacheKey: cacheKey)
                        result = diskCG
                    } else if let cgThumb = await Self.fetchAndDecodeCGImage(
                        source: source,
                        targetPixelSize: targetPixelSize,
                        cacheKey: cacheKey
                    ) {
                        Self.storeMemoryCache(cgImage: cgThumb, targetSize: targetSize, cacheKey: cacheKey)
                        result = cgThumb
                    } else {
                        result = nil
                    }
                }
                await self.releaseSlot()
                return result
            }

            sharedTask = task
            inFlightTasks[cacheKey] = (generation: generation, task: task)
            taskSubscribers[cacheKey] = [subscriberID]
        }

        let finalCG = await withTaskCancellationHandler {
            await sharedTask.value
        } onCancel: {
            Task { [cacheKey, subscriberID, taskGeneration] in
                await ImagePipelineManager.shared.removeSubscriber(
                    subscriberID,
                    forKey: cacheKey,
                    generation: taskGeneration
                )
            }
        }

        removeSubscriber(subscriberID, forKey: cacheKey, generation: taskGeneration)
        if let entry = inFlightTasks[cacheKey], entry.generation == taskGeneration, (taskSubscribers[cacheKey]?.isEmpty ?? true) {
            inFlightTasks.removeValue(forKey: cacheKey)
            taskSubscribers.removeValue(forKey: cacheKey)
        }

        if let cached = SongThumbnailCache.shared.image(forKey: cacheKey) {
            return cached
        }
        guard let finalCG else { return nil }
        return NSImage(cgImage: finalCG, size: CGSize(width: targetSize, height: targetSize))
    }

    nonisolated static func cacheKey(for urlStr: String, targetSize: CGFloat, scale: CGFloat = 2.0) -> String {
        let targetPixelSize = max(32, targetSize * scale)
        return "cover_\(urlStr)_\(Int(targetPixelSize))"
    }

    private nonisolated static func storeMemoryCache(cgImage: CGImage, targetSize: CGFloat, cacheKey: String) {
        let img = NSImage(cgImage: cgImage, size: CGSize(width: targetSize, height: targetSize))
        SongThumbnailCache.shared.setImage(img, forKey: cacheKey)
    }

    private nonisolated static func loadFromDisk(cacheKey: String, targetPixelSize: CGFloat) -> CGImage? {
        guard !Task.isCancelled,
              let diskData = ThumbnailDiskCache.shared.data(forKey: cacheKey) else { return nil }
        return downsample(data: diskData, maxPixelSize: targetPixelSize)
    }

    private nonisolated static func fetchAndDecodeCGImage(
        source: ImageSource,
        targetPixelSize: CGFloat,
        cacheKey: String
    ) async -> CGImage? {
        switch source {
        case .local(let url):
            guard !Task.isCancelled else { return nil }
            let cgThumb = downsample(url: url, maxPixelSize: targetPixelSize)
            guard !Task.isCancelled else { return nil }
            return cgThumb

        case .remote(let urlStr):
            let fetchUrlStr = appendingCDNThumbnailParam(to: urlStr, pixelSize: Int(targetPixelSize))
            guard let url = URL(string: fetchUrlStr) else { return nil }

            if url.isFileURL {
                guard !Task.isCancelled else { return nil }
                return downsample(url: url, maxPixelSize: targetPixelSize)
            }

            guard let (data, response) = try? await NetworkResilience.fetchData(
                      from: url,
                      session: NetworkResilience.imageSession
                  ),
                  response.statusCode == 200,
                  !Task.isCancelled else {
                return nil
            }

            guard !Task.isCancelled,
                  let cgThumb = downsample(data: data, maxPixelSize: targetPixelSize) else {
                return nil
            }

            // 若 CDN 已返回压缩后的缩略图（<= 120KB，例如 ?param=400y400），直接落盘，彻底省去 CPU JPEG 重编码开销
            if data.count <= 120_000 {
                ThumbnailDiskCache.shared.setData(data, forKey: cacheKey)
            } else {
                Task.detached(priority: .utility) {
                    if let jpegData = encodeCGImageToJPEG(image: cgThumb) {
                        ThumbnailDiskCache.shared.setData(jpegData, forKey: cacheKey)
                    }
                }
            }

            return cgThumb
        }
    }

}

// MARK: - ImageIO 纯底层高质量硬解与下采样引擎

private nonisolated func downsample(source: CGImageSource, maxPixelSize: CGFloat) -> CGImage? {
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}

nonisolated func downsample(data: Data, maxPixelSize: CGFloat) -> CGImage? {
    guard !Task.isCancelled else { return nil }
    let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else {
        return nil
    }
    return downsample(source: source, maxPixelSize: maxPixelSize)
}

nonisolated func downsample(url: URL, maxPixelSize: CGFloat) -> CGImage? {
    guard !Task.isCancelled else { return nil }
    let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else {
        return nil
    }
    return downsample(source: source, maxPixelSize: maxPixelSize)
}

nonisolated func encodeCGImageToJPEG(image: CGImage, quality: CGFloat = 0.82) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        data as CFMutableData,
        "public.jpeg" as CFString,
        1,
        nil
    ) else { return nil }
    let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
    CGImageDestinationAddImage(destination, image, options as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return data as Data
}
