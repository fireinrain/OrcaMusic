import SwiftUI
import AppKit
import CoreImage

/// 封面预模糊：缩小到 256 后一次性高斯模糊并缓存，漂移动画只动图层，不再逐帧整屏算 blur 120
enum ArtworkBlurCache {
    private static var cache: [String: NSImage] = [:]
    private static let context = CIContext()

    static func blurred(_ artwork: NSImage, songId: Int) -> NSImage? {
        let key = "\(songId)-\(ObjectIdentifier(artwork))"
        if let hit = cache[key] { return hit }
        guard let tiff = artwork.tiffRepresentation,
              let ci = CIImage(data: tiff) else { return nil }
        let scale = 256 / max(ci.extent.width, ci.extent.height)
        let small = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small.clampedToExtent()
            .applyingGaussianBlur(sigma: 40)
            .cropped(to: small.extent)
            .applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1.35,
                kCIInputBrightnessKey: -0.12
            ])
        guard let cg = context.createCGImage(blurred, from: small.extent) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: small.extent.width, height: small.extent.height))
        if cache.count > 8 { cache.removeAll() }
        cache[key] = image
        return image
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

    var body: some View {
        // 切歌时封面会先被清空，保留上一张模糊图直到新图就绪，避免黑闪
        let currentBlurred = artwork.flatMap { ArtworkBlurCache.blurred($0, songId: songId) }
        let shownBlurred = currentBlurred ?? lastBlurred
        let shownId = currentBlurred != nil ? songId : lastSongId
        ZStack {
            // 封面本身放大重模糊铺满，静态背景
            if let blurred = shownBlurred {
                Image(nsImage: blurred)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .scaleEffect(1.5)
                    .id(shownId)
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
        .animation(.easeInOut(duration: 1.2), value: shownId)
        .onChange(of: currentBlurred) { oldValue, newValue in
            if let newValue {
                lastBlurred = newValue
                lastSongId = songId
            }
        }
    }
}
