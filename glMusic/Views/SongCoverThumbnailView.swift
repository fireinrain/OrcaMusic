import SwiftUI
import AppKit
import NeteaseCloudMusicAPI

// MARK: - 高性能歌曲封面缩略图组件 (专为播放列表、歌曲行设计)

struct SongCoverThumbnailView: View {
    let songId: Int
    let coverUrl: String?
    var size: CGFloat = 36
    var cancelOnDisappear: Bool = true

    init(songId: Int, coverUrl: String?, size: CGFloat = 36, cancelOnDisappear: Bool = true) {
        self.songId = songId
        self.coverUrl = coverUrl
        self.size = size
        self.cancelOnDisappear = cancelOnDisappear
    }

    init(song: APISong, size: CGFloat = 36, cancelOnDisappear: Bool = true) {
        self.songId = song.id
        self.coverUrl = song.coverUrl
        self.size = size
        self.cancelOnDisappear = cancelOnDisappear
    }

    @State private var thumbnailImage: NSImage?
    @State private var currentTask: Task<Void, Never>?

    private var effectiveCacheKey: String {
        if let local = DownloadManager.shared.localCoverURL(for: songId) {
            return ImagePipelineManager.cacheKey(for: local.path, targetSize: size, scale: 2.0)
        }
        return ImagePipelineManager.cacheKey(for: coverUrl ?? "", targetSize: size, scale: 2.0)
    }

    var body: some View {
        Group {
            if let img = thumbnailImage ?? SongThumbnailCache.shared.image(forKey: effectiveCacheKey) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .overlay(
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.35))
                            .foregroundStyle(.tertiary)
                    )
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .onAppear {
            startLoading()
        }
        .onDisappear {
            if cancelOnDisappear {
                currentTask?.cancel()
                currentTask = nil
            }
        }
        .onChange(of: songId) { _, _ in
            thumbnailImage = nil
            startLoading()
        }
    }

    private func startLoading() {
        // 1. 优先内存快查 (0ms 瞬时渲染)
        let key = effectiveCacheKey
        if let cached = SongThumbnailCache.shared.image(forKey: key) {
            thumbnailImage = cached
            return
        }

        currentTask?.cancel()
        currentTask = Task { @MainActor in
            // 2. 快速滑动节流门阀 (80ms 视口停留确认)
            do {
                try await Task.sleep(nanoseconds: 80_000_000)
            } catch {
                return // 滑动掠过，直接放弃，0 网络，0 解码，0 CPU
            }

            guard !Task.isCancelled else { return }

            // 3. 检查本地封面（通过 CGImage Sendable 跨线程回传，不重复双份写入 NSCache）
            if let local = DownloadManager.shared.localCoverURL(for: songId) {
                let targetPixelSize = max(32, size * 2)
                let cgThumb = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                    downsample(url: local, maxPixelSize: targetPixelSize)
                }.value

                guard !Task.isCancelled, let cgThumb else { return }
                let finalImage = NSImage(cgImage: cgThumb, size: CGSize(width: size, height: size))
                SongThumbnailCache.shared.setImage(finalImage, forKey: key)
                self.thumbnailImage = finalImage
                return
            }

            // 4. 通过管道加载网络图片 (ImagePipelineManager 内部已统一缓存，不二次复制缓存)
            if let remote = coverUrl, !remote.isEmpty {
                let img = await ImagePipelineManager.shared.loadImage(
                    for: remote,
                    targetSize: size,
                    scale: 2.0
                )
                guard !Task.isCancelled, let finalImage = img else { return }
                self.thumbnailImage = finalImage
            }
        }
    }
}

// MARK: - 通用高性能缓存封面组件 (支持歌单大卡片、专辑封面、高频网格滚动优化)

struct CachedAsyncCoverView: View {
    let urlString: String?
    var placeholderIcon: String = "music.note.list"
    var targetSize: CGFloat = 200
    var cornerRadius: CGFloat = 10
    var cancelOnDisappear: Bool = true
    var fixedSize: Bool = false
    var customHeight: CGFloat?
    var keepAspectRatio: Bool = true

    @State private var coverImage: NSImage?
    @State private var loadTask: Task<Void, Never>?

    private var effectiveTargetSize: CGFloat {
        max(targetSize, customHeight ?? targetSize)
    }

    private var cacheKey: String {
        ImagePipelineManager.cacheKey(for: urlString ?? "", targetSize: effectiveTargetSize, scale: 2.0)
    }

    private var baseContent: some View {
        Group {
            if let img = coverImage ?? SongThumbnailCache.shared.image(forKey: cacheKey) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .overlay(
                        Image(systemName: placeholderIcon)
                            .font(.system(size: targetSize > 100 ? 22 : max(9, targetSize * 0.5)))
                            .foregroundStyle(.tertiary)
                    )
            }
        }
    }

    var body: some View {
        Group {
            if let height = customHeight {
                baseContent
                    .frame(width: targetSize, height: height)
            } else if fixedSize {
                baseContent
                    .frame(width: targetSize, height: targetSize)
            } else {
                baseContent
                    .frame(
                        minWidth: targetSize > 100 ? 140 : targetSize,
                        maxWidth: targetSize > 100 ? .infinity : targetSize,
                        minHeight: targetSize > 100 ? 140 : targetSize,
                        maxHeight: targetSize > 100 ? .infinity : targetSize
                    )
                    .aspectRatio(keepAspectRatio ? 1 : nil, contentMode: .fit)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .onAppear {
            startLoading()
        }
        .onDisappear {
            if cancelOnDisappear {
                loadTask?.cancel()
                loadTask = nil
            }
        }
        .onChange(of: urlString) { _, _ in
            coverImage = nil
            startLoading()
        }
    }

    private func startLoading() {
        if coverImage != nil { return }
        // 1. 优先内存快查 (0ms 瞬时命中)
        if let cached = SongThumbnailCache.shared.image(forKey: cacheKey) {
            coverImage = cached
            return
        }

        loadTask?.cancel()
        loadTask = Task { @MainActor in
            // 2. 快速滑动节流门阀 (80ms 视口停留确认，防止飞速滑动时产生并发排队)
            do {
                try await Task.sleep(nanoseconds: 80_000_000)
            } catch {
                return
            }

            guard !Task.isCancelled else { return }

            // 3. 通过后台 ImagePipelineManager 统一加载、下采样与后台解码（尺寸与 cacheKey 保持一致）
            let img = await ImagePipelineManager.shared.loadImage(
                for: urlString,
                targetSize: effectiveTargetSize,
                scale: 2.0
            )

            guard !Task.isCancelled, let finalImage = img else { return }
            self.coverImage = finalImage
        }
    }
}

