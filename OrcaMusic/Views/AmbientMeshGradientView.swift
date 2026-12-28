import SwiftUI
import AppKit
import CoreImage

/// 封面预模糊：缩小到 256 后一次性高斯模糊并按 LRU 缓存，生成放在后台任务，避免切歌时阻塞主线程
enum ArtworkBlurCache {
    private static let lock = NSLock()
    private static var cache: [String: NSImage] = [:]
    private static var recentKeys: [String] = []
    private static let maxEntries = 8
    private static let context = CIContext()

    static func blurred(_ artwork: NSImage, songId: Int) -> NSImage? {
        guard !Task.isCancelled else { return nil }
        let key = "\(songId)-\(ObjectIdentifier(artwork))"

        lock.lock()
        if let hit = cache[key] {
            touch(key)
            lock.unlock()
            return hit
        }
        lock.unlock()

        guard let tiff = artwork.tiffRepresentation,
              let ci = CIImage(data: tiff) else { return nil }
        guard !Task.isCancelled else { return nil }
        let scale = 256 / max(ci.extent.width, ci.extent.height)
        let small = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small.clampedToExtent()
            .applyingGaussianBlur(sigma: 40)
            .cropped(to: small.extent)
            .applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1.35,
                kCIInputBrightnessKey: -0.12
            ])
        guard !Task.isCancelled,
              let cg = context.createCGImage(blurred, from: small.extent) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: small.extent.width, height: small.extent.height))

        lock.lock()
        if cache[key] == nil {
            cache[key] = image
            touch(key)
            while recentKeys.count > maxEntries {
                let evicted = recentKeys.removeFirst()
                cache.removeValue(forKey: evicted)
            }
        } else {
            touch(key)
        }
        lock.unlock()
        return image
    }

    /// 调用方需持有 lock
    private static func touch(_ key: String) {
        recentKeys.removeAll { $0 == key }
        recentKeys.append(key)
    }
}

// MARK: - NSViewRepresentable 桥接 (Coordinator 记忆上次提取状态，避免播/停切态重复色彩采样)

struct FluidAuraRepresentable: NSViewRepresentable {
    let artwork: NSImage?
    let songId: Int
    let isPlaying: Bool

    final class Coordinator {
        var lastSongId: Int = -1
        var lastArtworkID: ObjectIdentifier?
        var cachedPalette: ArtworkColorPalette?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> FluidAuraNSView {
        let view = FluidAuraNSView()
        sync(view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ nsView: FluidAuraNSView, context: Context) {
        sync(nsView, coordinator: context.coordinator)
    }

    private func sync(_ view: FluidAuraNSView, coordinator: Coordinator) {
        let artID = artwork.map(ObjectIdentifier.init)
        let palette: ArtworkColorPalette
        if coordinator.lastSongId == songId, coordinator.lastArtworkID == artID, let cached = coordinator.cachedPalette {
            palette = cached
        } else {
            palette = ArtworkColorExtractor.shared.extractPalette(from: artwork, forSongId: songId)
            coordinator.lastSongId = songId
            coordinator.lastArtworkID = artID
            coordinator.cachedPalette = palette
        }
        view.update(palette: palette, songId: songId, isPlaying: isPlaying)
    }
}

/// 歌词页背景（第一版）：封面放大重模糊打底 + 封面色柔光 + 上下渐深与暗角
struct AmbientMeshGradientView: View {
    @Environment(PlayerManager.self) private var player
    let artwork: NSImage?
    let songId: Int
    @State private var lastBlurred: NSImage?
    @State private var lastSongId: Int = -1

    private struct BlurRequest: Equatable {
        let songId: Int
        let artworkID: ObjectIdentifier?
    }

    var body: some View {
        // 切歌时封面会先被清空，保留上一张模糊图直到新图在后台生成完成，避免黑闪与主线程卡顿
        let request = BlurRequest(songId: songId, artworkID: artwork.map(ObjectIdentifier.init))
        ZStack {
            // 封面本身放大重模糊铺满，静态背景
            if let blurred = lastBlurred {
                Image(nsImage: blurred)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .scaleEffect(1.5)
                    .id(lastSongId)
                    .transition(.opacity)
            } else {
                Color.black
            }

            // 上下渐深 + 四周暗角，收住视线
            LinearGradient(
                colors: [Color.black.opacity(0.35), Color.clear, Color.clear, Color.black.opacity(0.45)],
                startPoint: .top, endPoint: .bottom
            )
            RadialGradient(
                colors: [Color.clear, Color.black.opacity(0.35)],
                center: .center, startRadius: 200, endRadius: 900
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .ignoresSafeArea()
        .clipped()
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 1.2), value: lastSongId)
        .task(id: request) {
            guard let artwork else { return }
            let targetSongId = songId
            let image = await Task.detached(priority: .userInitiated) {
                ArtworkBlurCache.blurred(artwork, songId: targetSongId)
            }.value
            guard !Task.isCancelled, let image else { return }
            lastBlurred = image
            lastSongId = targetSongId
        }
    }
}
