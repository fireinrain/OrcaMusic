//
//  DesktopLyricsDisplayArea.swift
//  OrcaMusic
//

import SwiftUI

// MARK: - 独立歌词渲染展示区 (彻底隔离播放进度刷新，保护毛玻璃与窗口背景 0 重绘)

struct DesktopLyricsDisplayArea: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    private var styleManager = LyricsStyleManager.shared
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

    private var isLightBg: Bool { manager.backgroundStyle == .light }
    private var primaryShadowColor: Color { isLightBg ? .clear : .black.opacity(0.95) }
    private var subFontSize: CGFloat { max(12, manager.fontSize * 0.65) }

    var body: some View {
        VStack(spacing: 3) {
            if let current = currentLyric {
                if styleManager.animationMode == .karaoke {
                    DesktopKaraokeLine(
                        line: current,
                        fontSize: manager.fontSize,
                        isLightBg: isLightBg
                    )
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    Text(current.text)
                        .font(.system(size: manager.fontSize, weight: .heavy))
                        .foregroundStyle(themeManager.accentColor)
                        .shadow(color: primaryShadowColor, radius: 3, x: 0, y: 1)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .center)
                }

                if manager.showTranslation, let trans = current.translation, !trans.isEmpty {
                    secondaryLine(trans, opacityLight: 0.85, opacityDark: 0.85)
                } else if let next = nextLyric {
                    secondaryLine(next.text, opacityLight: 0.6, opacityDark: 0.65)
                }
            } else if let song = player.currentSong {
                Text(song.name + " - " + song.displayArtist)
                    .font(.system(size: manager.fontSize, weight: .bold))
                    .foregroundStyle(isLightBg ? Color.black : Color.white)
                    .shadow(color: isLightBg ? .clear : .black.opacity(0.8), radius: 3, x: 0, y: 1)
                    .lineLimit(1)
                secondaryLine("正在准备歌词...".localized, opacityLight: 0.6, opacityDark: 0.6, withShadow: false)
            } else {
                Text("OrcaMusic")
                    .font(.system(size: manager.fontSize, weight: .bold))
                    .foregroundStyle(themeManager.accentColor)
                    .shadow(color: isLightBg ? .clear : .black.opacity(0.8), radius: 3, x: 0, y: 1)
                secondaryLine("优雅的原生音乐播放器".localized, opacityLight: 0.6, opacityDark: 0.6, withShadow: false)
            }
        }
    }

    @ViewBuilder
    private func secondaryLine(
        _ text: String,
        opacityLight: Double,
        opacityDark: Double,
        withShadow: Bool = true
    ) -> some View {
        Text(text)
            .font(.system(size: subFontSize, weight: .medium))
            .foregroundStyle(isLightBg ? Color.black.opacity(opacityLight) : Color.white.opacity(opacityDark))
            .lineLimit(1)
            .shadow(color: (withShadow && !isLightBg) ? .black.opacity(0.85) : .clear, radius: 2, x: 0, y: 1)
    }
}

// MARK: - 单行桌面卡拉OK文字（复用 KaraokeLyricLineView，消除双层阴影离屏卷积开销）

private struct DesktopKaraokeLine: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    let line: LyricLine
    let fontSize: CGFloat
    let isLightBg: Bool

    var body: some View {
        let offsetSec = LyricsStyleManager.shared.lyricOffsetMs / 1000.0
        let rawProgress = line.progress(at: max(0, player.currentTime - offsetSec))
        // 量化至 0.5% 步进，减少微小抖动引起的无效重排
        let progress = (rawProgress > 0 && rawProgress < 1) ? (rawProgress * 200).rounded() / 200 : rawProgress

        KaraokeLyricLineView(
            text: line.text,
            isActive: true,
            progress: progress,
            font: .system(size: fontSize, weight: .heavy),
            textAlignment: .center,
            inactiveColor: isLightBg ? Color.black.opacity(0.8) : Color.white.opacity(0.85),
            customGradient: [themeManager.accentColor, themeManager.accentColor]
        )
        // 仅在底层施加一次投影，避免 30Hz 遮罩层重复高斯模糊卷积
        .shadow(color: isLightBg ? .clear : .black.opacity(0.95), radius: 3, x: 0, y: 1)
    }
}
