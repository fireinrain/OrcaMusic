import SwiftUI
import AppKit

// MARK: - 通用高性能缓存封面组件 (零主线程磁盘 I/O，统一内存快查 + 80ms 滚动节流 + 后台硬解)

struct CachedAsyncCoverView: View {
    let urlString: String?
    var localFileURL: URL?
    var placeholderIcon: String = "music.note.list"
    var targetSize: CGFloat = 200
    var cornerRadius: CGFloat = 10
    var cancelOnDisappear: Bool = true
    var fixedSize: Bool = false
    var customHeight: CGFloat?
    var keepAspectRatio: Bool = true

    @State private var coverImage: NSImage?
    @State private var loadTask: Task<Void, Never>?

    private var effectiveTargetSize: CGFloat { max(targetSize, customHeight ?? targetSize) }

    private var cacheKey: String {
        let keySource = localFileURL?.path ?? urlString ?? ""
        return ImagePipelineManager.cacheKey(for: keySource, targetSize: effectiveTargetSize, scale: 2.0)
    }

    private var loadIdentity: String {
        "\(localFileURL?.path ?? "")|\(urlString ?? "")|\(Int(effectiveTargetSize))"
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
                            .font(.system(size: targetSize > 100 ? 22 : max(9, targetSize * 0.38)))
                            .foregroundStyle(.tertiary)
                    )
            }
        }
    }

    var body: some View {
        Group {
            if let height = customHeight {
                baseContent.frame(width: targetSize, height: height)
            } else if fixedSize {
                baseContent.frame(width: targetSize, height: targetSize)
            } else if keepAspectRatio {
                // 使用固定 1:1 透明占位容器 + overlay 承载图片，确保图片加载前后尺寸绝对恒定，
                // 彻底避免 LazyVGrid 滚动期间因图片尺寸变化触发整行重排
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        baseContent
                    }
            } else {
                baseContent
                    .frame(
                        minWidth: targetSize > 100 ? 140 : targetSize,
                        maxWidth: targetSize > 100 ? .infinity : targetSize,
                        minHeight: targetSize > 100 ? 140 : targetSize,
                        maxHeight: targetSize > 100 ? .infinity : targetSize
                    )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .onAppear { startLoading() }
        .onDisappear {
            if cancelOnDisappear {
                loadTask?.cancel()
                loadTask = nil
            }
        }
        .onChange(of: loadIdentity) { _, _ in
            coverImage = nil
            startLoading()
        }
    }

    private func startLoading() {
        let key = cacheKey
        // 内存命中时 body 已直接同步渲染缓存图，直接返回避免触发多余的 @State 写入与二次布局
        if SongThumbnailCache.shared.image(forKey: key) != nil {
            return
        }

        let local = localFileURL
        let remote = urlString
        let size = effectiveTargetSize

        loadTask?.cancel()
        loadTask = Task { @MainActor in
            do { try await Task.sleep(nanoseconds: 100_000_000) } catch { return }
            guard !Task.isCancelled else { return }

            if let local {
                let targetPixelSize = max(32, size * 2)
                let cgThumb = await Task.detached(priority: .userInitiated) {
                    downsample(url: local, maxPixelSize: targetPixelSize)
                }.value
                guard !Task.isCancelled, let cgThumb else { return }
                let img = NSImage(cgImage: cgThumb, size: CGSize(width: size, height: size))
                SongThumbnailCache.shared.setImage(img, forKey: key)
                self.coverImage = img
                return
            }

            if let remote, !remote.isEmpty,
               let img = await ImagePipelineManager.shared.loadImage(for: remote, targetSize: size, scale: 2.0),
               !Task.isCancelled {
                self.coverImage = img
            }
        }
    }
}

// MARK: - 高性能歌曲封面缩略图组件（薄包装复用 CachedAsyncCoverView，O(1) 无锁/无 I/O 查本地封面）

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

    var body: some View {
        CachedAsyncCoverView(
            urlString: coverUrl,
            localFileURL: DownloadManager.shared.localCoverURL(for: songId),
            placeholderIcon: "music.note",
            targetSize: size,
            cornerRadius: 4,
            cancelOnDisappear: cancelOnDisappear,
            fixedSize: true
        )
    }
}
