import Foundation
import AppKit
import ImageIO
import CryptoKit

// MARK: - CDN 端云协同参数处理 (网易云音乐 CDN 原生动态缩略图注入)

nonisolated func appendingCDNThumbnailParam(to urlStr: String, pixelSize: Int) -> String {
    guard urlStr.contains("music.126.net") || urlStr.contains("126.net") else {
        return urlStr
    }
    // 已包含尺寸参数则无需重复拼接
    if urlStr.contains("param=") {
        return urlStr
    }
    let param = "param=\(pixelSize)y\(pixelSize)"
    if urlStr.contains("?") {
        return "\(urlStr)&\(param)"
    } else {
        return "\(urlStr)?\(param)"
    }
}

// MARK: - 磁盘二级轻量缓存 (仅存储 Downsample 后的微缩图数据，秒开且极省磁盘)

nonisolated final class ThumbnailDiskCache: @unchecked Sendable {
    static let shared = ThumbnailDiskCache()
    private static let defaultMaxDiskBytes: UInt64 = 200 * 1024 * 1024 // 200 MB LRU 磁盘上限

    private let diskURL: URL
    private let maxDiskBytes: UInt64
    private let trimTriggerBytes: UInt64
    private let fileManager = FileManager()
    private let ioQueue = DispatchQueue(label: "com.glmusic.thumbnaildiskcache", qos: .utility)
    private var untrimmedWrittenBytes: UInt64 = 0

    convenience init() {
        let baseDir: URL
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            baseDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("glMusic_tests_\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        } else {
            baseDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
        }
        self.init(
            diskURL: baseDir.appendingPathComponent("glmusic_thumbnails", isDirectory: true),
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
        let hash = SHA256.hash(data: Data(key.utf8)).compactMap { String(format: "%02x", $0) }.joined()
        return diskURL.appendingPathComponent(hash)
    }

    nonisolated func data(forKey key: String) -> Data? {
        let file = filePath(for: key)
        return ioQueue.sync {
            guard fileManager.fileExists(atPath: file.path),
                  let data = try? Data(contentsOf: file) else {
                return nil
            }
            // 更新最近访问/修改时间以支持 LRU 淘汰
            try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            return data
        }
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
        guard let urls = try? fileManager.contentsOfDirectory(
            at: diskURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else { return }

        struct Entry {
            let url: URL
            let size: UInt64
            let modDate: Date
        }

        var entries: [Entry] = []
        var totalSize: UInt64 = 0

        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else { continue }
            let size = UInt64(max(0, values.fileSize ?? 0))
            let modDate = values.contentModificationDate ?? .distantPast
            entries.append(Entry(url: url, size: size, modDate: modDate))
            totalSize += size
        }

        guard totalSize > maxDiskBytes else { return }

        // 按修改时间从旧到新淘汰，裁剪至上限的 80%（避免每次写入都扫目录）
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

// MARK: - 极速内存图片缓存 (O(1) 内存直读，避免重复网络加载与主线程图片解码)

nonisolated final class SongThumbnailCache: @unchecked Sendable {
    static let shared = SongThumbnailCache()
    static let activeCostLimitBytes = 96 * 1024 * 1024
    static let backgroundCostLimitBytes = 48 * 1024 * 1024

    private let cache = NSCache<NSString, NSImage>()
    private let lock = NSLock()

    var currentCostLimit: Int {
        lock.withLock { cache.totalCostLimit }
    }

    private init() {
        cache.countLimit = 1200
        cache.totalCostLimit = Self.activeCostLimitBytes

        // 失去焦点切后台时真实收紧预算至 48MB，回到前台时恢复 96MB
        NotificationCenter.default.addObserver(
            forName: NSApplication.willResignActiveNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.lock.withLock {
                self.cache.totalCostLimit = Self.backgroundCostLimitBytes
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.lock.withLock {
                self.cache.totalCostLimit = Self.activeCostLimitBytes
            }
        }
    }

    nonisolated func image(forKey key: String) -> NSImage? {
        lock.withLock {
            cache.object(forKey: key as NSString)
        }
    }

    nonisolated func setImage(_ image: NSImage, forKey key: String) {
        let cost: Int
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            cost = max(1, cgImage.bytesPerRow * cgImage.height)
        } else {
            cost = max(1, Int(image.size.width * image.size.height * 4 * 4))
        }
        lock.withLock {
            cache.setObject(image, forKey: key as NSString, cost: cost)
        }
    }

    nonisolated func removeImage(forKey key: String) {
        lock.withLock {
            cache.removeObject(forKey: key as NSString)
        }
    }

    nonisolated func removeAll() {
        lock.withLock {
            cache.removeAllObjects()
        }
    }
}

// MARK: - ImagePipelineManager (Actor 任务去重、并发限流、后台硬解与级联取消)

actor ImagePipelineManager {
    static let shared = ImagePipelineManager()

    /// 正在进行的下载与解码任务表 (Request Coalescing: 相同 URL 与规格的请求复用同一 Task)
    private var inFlightTasks: [String: (generation: UInt64, task: Task<CGImage?, Never>)] = [:]
    /// 每个请求的活跃订阅者集合（使用唯一 UUID 幂等清理，避免重复递减）
    private var taskSubscribers: [String: Set<UUID>] = [:]
    private var taskGenerationCounter: UInt64 = 0

    /// 并发限流槽位控制 (最大 6 个并发下载/硬解任务，防止滚动瞬发数十个 Task 导致 CPU 满载)
    private let maxConcurrent: Int = 6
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
            let next = waiters.removeFirst()
            next.resume()
        } else {
            runningCount = max(0, runningCount - 1)
        }
    }

    /// 取消或注销某个订阅者的关注，仅当该任务已无任何活跃订阅者时取消底层 Task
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

    /// 加载并进行端云协同下采样 + 后台 ImageIO 硬解 + 二级缓存联动
    /// - Parameters:
    ///   - urlString: 远程或本地图片 URL 字符串
    ///   - targetSize: 显示逻辑点尺寸 (pt)
    ///   - scale: 屏幕像素倍率 (Retina 默认 2.0)
    /// - Returns: 解码好的下采样 NSImage (主线程可 0ms 直接渲染)
    func loadImage(for urlString: String?, targetSize: CGFloat, scale: CGFloat = 2.0) async -> NSImage? {
        guard let urlStr = urlString, !urlStr.isEmpty else { return nil }

        let targetPixelSize = max(32, targetSize * scale)
        let cacheKey = Self.cacheKey(for: urlStr, targetSize: targetSize, scale: scale)

        // 1. 检查内存缓存 (已是下采样后的就绪位图)
        if let cached = SongThumbnailCache.shared.image(forKey: cacheKey) {
            return cached
        }

        // 2. 检查本地磁盘二级缓存 (脱离 actor 串行执行，避免阻塞去重/取消调度)
        let diskCG: CGImage? = await Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled,
                  let diskData = ThumbnailDiskCache.shared.data(forKey: cacheKey) else { return nil }
            return downsample(data: diskData, maxPixelSize: targetPixelSize)
        }.value

        if let cgThumb = diskCG {
            let diskImage = NSImage(cgImage: cgThumb, size: CGSize(width: targetSize, height: targetSize))
            SongThumbnailCache.shared.setImage(diskImage, forKey: cacheKey)
            return diskImage
        }

        guard !Task.isCancelled else { return nil }

        let subscriberID = UUID()
        let taskGeneration: UInt64
        let sharedTask: Task<CGImage?, Never>

        // 3. 检查是否有相同的任务正在进行中 (请求去重与级联取消)
        if let existing = inFlightTasks[cacheKey] {
            taskGeneration = existing.generation
            sharedTask = existing.task
            taskSubscribers[cacheKey, default: []].insert(subscriberID)
        } else {
            taskGenerationCounter &+= 1
            let generation = taskGenerationCounter
            taskGeneration = generation

            // 4. 先申请并发槽位，再把耗时网络读取与 ImageIO 解码放到 detached 后台并发执行
            let task = Task<CGImage?, Never>(priority: .userInitiated) {
                await self.acquireSlot()
                let cgThumb = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                    guard !Task.isCancelled else { return nil }
                    return await Self.fetchAndDecodeCGImage(
                        urlStr: urlStr,
                        targetPixelSize: targetPixelSize,
                        cacheKey: cacheKey
                    )
                }.value
                self.releaseSlot()
                return cgThumb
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

        guard let finalCG else { return nil }
        let finalImage = NSImage(cgImage: finalCG, size: CGSize(width: targetSize, height: targetSize))
        SongThumbnailCache.shared.setImage(finalImage, forKey: cacheKey)
        return finalImage
    }

    nonisolated static func cacheKey(for urlStr: String, targetSize: CGFloat, scale: CGFloat = 2.0) -> String {
        let targetPixelSize = max(32, targetSize * scale)
        return "cover_\(urlStr)_\(Int(targetPixelSize))"
    }

    private nonisolated static func fetchAndDecodeCGImage(
        urlStr: String,
        targetPixelSize: CGFloat,
        cacheKey: String
    ) async -> CGImage? {
        let fetchUrlStr = appendingCDNThumbnailParam(to: urlStr, pixelSize: Int(targetPixelSize))
        guard let url = URL(string: fetchUrlStr) else { return nil }

        if url.isFileURL {
            return downsample(url: url, maxPixelSize: targetPixelSize)
        }

        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              !Task.isCancelled else {
            return nil
        }

        guard let cgThumb = downsample(data: data, maxPixelSize: targetPixelSize) else {
            return nil
        }

        if let jpegData = encodeCGImageToJPEG(image: cgThumb) {
            ThumbnailDiskCache.shared.setData(jpegData, forKey: cacheKey)
        }

        return cgThumb
    }
}


// MARK: - ImageIO 纯底层高质量硬解与下采样引擎 (Apple 官方推荐零内存暴涨方案)

/// 纯后台 ImageIO 线程安全下采样引擎 (从内存 Data 解码)
/// 强制开启 kCGImageSourceShouldCacheImmediately: true，确保 100% 后台解压位图，禁止主线程解码
nonisolated func downsample(data: Data, maxPixelSize: CGFloat) -> CGImage? {
    let sourceOptions: [CFString: Any] = [
        kCGImageSourceShouldCache: false
    ]
    guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
        return nil
    }

    let thumbnailOptions: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceShouldCacheImmediately: true, // 核心！强制在后台线程执行解压与解码
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
}

/// 纯后台 ImageIO 线程安全下采样引擎 (从本地文件 URL 解码)
/// 强制开启 kCGImageSourceShouldCacheImmediately: true，确保 100% 后台解压位图，禁止主线程解码
nonisolated func downsample(url: URL, maxPixelSize: CGFloat) -> CGImage? {
    let sourceOptions: [CFString: Any] = [
        kCGImageSourceShouldCache: false
    ]
    guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
        return nil
    }

    let thumbnailOptions: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceShouldCacheImmediately: true, // 核心！强制在后台线程执行解压与解码
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
}

/// 将 CGImage 编码为轻量 JPEG 数据，用于写入微缩图磁盘缓存 (后台执行，极低 IO 消耗)
nonisolated func encodeCGImageToJPEG(image: CGImage, quality: CGFloat = 0.82) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        data as CFMutableData,
        "public.jpeg" as CFString,
        1,
        nil
    ) else {
        return nil
    }
    let options: [CFString: Any] = [
        kCGImageDestinationLossyCompressionQuality: quality
    ]
    CGImageDestinationAddImage(destination, image, options as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return data as Data
}
