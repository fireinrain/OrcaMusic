//
//  DesktopLyricsDisplayArea.swift
//  OrcaMusic
//

import SwiftUI

// MARK: - 独立歌词渲染展示区 (彻底隔离播放进度刷新，保护毛玻璃与窗口背景 0 重绘)

struct DesktopLyricsDisplayArea: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    var manager: DesktopLyricsManager

    init(manager: DesktopLyricsManager) {
        self.manager = manager
    }

    private var currentLyric: LyricLine? {
        player.lyrics.indices.contains(player.currentLyricIndex) ? player.lyrics[player.currentLyricIndex] : nil
    }

    private var nextLyric: LyricLine? {
        let nextIndex = player.currentLyricIndex + 1
        return player.lyrics.indices.contains(nextIndex) ? player.lyrics[nextIndex] : nil
    }

    private var subFontSize: CGFloat { max(12, manager.fontSize * 0.65) }

    var body: some View {
        VStack(spacing: 3) {
            if let current = currentLyric {
                DesktopKaraokeLine(
                    line: current,
                    fontSize: manager.fontSize
                )
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .center)

                if manager.showTranslation, let trans = current.translation, !trans.isEmpty {
                    secondaryLine(trans, opacity: 0.85)
                } else if let next = nextLyric {
                    secondaryLine(next.text, opacity: 0.65)
                }
            } else if let song = player.currentSong {
                Text(song.name + " - " + song.displayArtist)
                    .font(.system(size: manager.fontSize, weight: .bold))
                    .foregroundStyle(Color.white)
                    .shadow(color: .black.opacity(0.8), radius: 3, x: 0, y: 1)
                    .lineLimit(1)
                secondaryLine("正在准备歌词...".localized, opacity: 0.6, withShadow: false)
            } else {
                Text("OrcaMusic")
                    .font(.system(size: manager.fontSize, weight: .bold))
                    .foregroundStyle(themeManager.accentColor)
                    .shadow(color: .black.opacity(0.8), radius: 3, x: 0, y: 1)
                secondaryLine("优雅的原生音乐播放器".localized, opacity: 0.6, withShadow: false)
            }
        }
    }

    @ViewBuilder
    private func secondaryLine(
        _ text: String,
        opacity: Double,
        withShadow: Bool = true
    ) -> some View {
        Text(text)
            .font(.system(size: subFontSize, weight: .medium))
            .foregroundStyle(Color.white.opacity(opacity))
            .lineLimit(1)
            .shadow(color: withShadow ? .black.opacity(0.85) : .clear, radius: 2, x: 0, y: 1)
    }
}

// MARK: - 单行桌面卡拉OK文字（复用 KaraokeLyricLineView，消除双层阴影离屏卷积开销）

private struct DesktopKaraokeLine: View {
    @Environment(PlayerManager.self) private var player
    let line: LyricLine
    let fontSize: CGFloat

    var body: some View {
        let rawProgress = line.progress(at: player.currentTime)
        // 量化至 0.5% 步进，减少微小抖动引起的无效重排
        let progress = (rawProgress > 0 && rawProgress < 1) ? (rawProgress * 200).rounded() / 200 : rawProgress

        KaraokeLyricLineView(
            text: line.text,
            isActive: true,
            progress: progress,
            font: .system(size: fontSize, weight: .heavy),
            textAlignment: .center,
            // 底色保持灰色，唱到的部分变白；行级歌词整行变白
            inactiveColor: Color.white.opacity(0.45),
            customGradient: [.white, .white],
            wraps: false
        )
        // 仅在底层施加一次投影，避免 30Hz 遮罩层重复高斯模糊卷积
        .shadow(color: .black.opacity(0.95), radius: 3, x: 0, y: 1)
    }
}
