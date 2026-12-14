import SwiftUI
import AppKit

// MARK: - NSViewRepresentable 桥接 (Coordinator 记忆上次提取状态，避免播/停切态重复色彩采样)

struct FluidAuraRepresentable: NSViewRepresentable {
    let artwork: NSImage?
    let songId: Int
    let isPlaying: Bool
    let isFluidMotionEnabled: Bool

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
        view.update(
            palette: palette,
            songId: songId,
            isPlaying: isPlaying,
            isFluidMotionEnabled: isFluidMotionEnabled
        )
    }
}

struct AmbientMeshGradientView: View {
    @Environment(PlayerManager.self) private var player
    let artwork: NSImage?
    let songId: Int

    var body: some View {
        ZStack {
            FluidAuraRepresentable(
                artwork: artwork,
                songId: songId,
                isPlaying: player.isPlaying,
                isFluidMotionEnabled: LyricsStyleManager.shared.isFluidMotionEnabled
            )

            // 极轻度均匀柔光遮罩保障白色歌词清晰度，不对四角与上下边缘做暗角压暗
            Color.black.opacity(0.14)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}
