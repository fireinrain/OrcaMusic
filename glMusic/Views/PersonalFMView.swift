//
//  PersonalFMView.swift
//  glMusic
//
//  Created by go love on 11/14/26.
//

import SwiftUI
import AppKit

struct PersonalFMView: View {
    @Binding var selection: String?
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    @State private var showTrashToast = false
    @State private var trashToastText = ""

    var body: some View {
        ZStack {
            // 背景沉浸渐变
            LinearGradient(
                colors: [
                    themeManager.accentColor.opacity(0.18),
                    Color.purple.opacity(0.12),
                    Color.clear
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 32) {
                // 顶部标题栏
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("私人 FM".localized)
                                .font(.system(size: 28, weight: .bold))

                            FMHeaderWavesView()
                        }

                        Text("根据你的喜好持续探索无限音乐流 · 永不停止".localized)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }
                .padding(.horizontal, 40)
                .padding(.top, 24)

                Spacer()

                if let current = player.currentSong {
                    // 唱片与封面主体 (纯 GPU 硬件渲染动效，0% CPU 开销)
                    HStack(spacing: 48) {
                        FMVinylRecordView(song: current)

                        // 歌曲详情与自包含控制 (高度严格固定锁定，切歌控件 0 移位 0 跳动)
                        VStack(alignment: .leading, spacing: 14) {
                            // 1. 歌曲标题与歌手专辑 (固定 56pt 高度)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(current.name)
                                    .font(.system(size: 26, weight: .bold))
                                    .lineLimit(1)

                                HStack(spacing: 8) {
                                    ArtistLinksView(
                                        artists: current.artists,
                                        fallbackText: current.displayArtist,
                                        fontSize: 14,
                                        weight: .medium,
                                        normalColor: .secondary,
                                        hoverColor: .primary
                                    ) { artistId in
                                        selection = "artist_\(artistId)"
                                    }

                                    if !current.displayAlbum.isEmpty {
                                        Text("·")
                                            .foregroundStyle(.tertiary)
                                        Text(current.displayAlbum)
                                            .font(.system(size: 13))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .frame(height: 56, alignment: .leading)

                            // 2. 音质规格徽标 (固定 24pt 高度)
                            AudioQualityBadgeView(compact: false)
                                .frame(height: 24, alignment: .leading)

                            // 3. 歌词预览片段 (固定 24pt 高度，占位保高，杜绝切歌塌陷导致跳动)
                            FMLyricsPreviewView()

                            // 4. 播放进度滑块与时间 (缩减十分之一至 360pt)
                            FMProgressSectionView()
                                .frame(width: 360, height: 34, alignment: .leading)

                            // 5. 核心播放控制栏 (严格 360pt 宽度与上方进度条完全对齐，居中播放三键，两端对齐垃圾桶与红心)
                            HStack(spacing: 0) {
                                // 垃圾桶（不再推荐，与进度条左端严格对齐）
                                Button {
                                    handleTrash()
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 16))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 44, height: 44)
                                        .background(.ultraThinMaterial, in: Circle())
                                        .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .help("不喜欢并从私人 FM 移除（不再推荐）".localized)

                                Spacer()

                                // 中间播放控制（上一首、播放/暂停、下一首，居于进度条正中央）
                                HStack(spacing: 16) {
                                    // 上一首 (或回到开头)
                                    AppleMusicPlaybackButton(
                                        systemName: "backward.fill",
                                        fontSize: 18,
                                        foregroundStyle: .primary,
                                        direction: .backward,
                                        isCircular: true,
                                        circleSize: 44
                                    ) {
                                        player.previous()
                                    }
                                    .help("上一首 / 重新播放".localized)

                                    // 播放 / 暂停 (独立微视图)
                                    FMPlayPauseButtonView()

                                    // 下一首
                                    AppleMusicPlaybackButton(
                                        systemName: "forward.fill",
                                        fontSize: 18,
                                        foregroundStyle: .primary,
                                        direction: .forward,
                                        isCircular: true,
                                        circleSize: 44
                                    ) {
                                        player.next()
                                    }
                                    .help("下一首".localized)
                                }

                                Spacer()

                                // 红心喜欢 (与进度条右端严格对齐)
                                FMLikeButtonView(song: current)
                            }
                            .frame(width: 360, height: 52, alignment: .leading)
                        }
                        .frame(width: 360, height: 260, alignment: .leading)
                    }
                    .frame(height: 260)
                    .padding(.horizontal, 40)
                } else {
                    VStack(spacing: 20) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 56))
                            .foregroundStyle(themeManager.accentColor)

                        Text("私人 FM".localized)
                            .font(.system(size: 24, weight: .bold))

                        Text("随时随地根据你的音乐口味，为你探索下一首心动旋律".localized)
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)

                        Button {
                            player.startPersonalFM()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "play.fill")
                                Text("立即开启私人 FM".localized)
                            }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 10)
                            .background(themeManager.accentColor, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 8)
                    }
                }

                Spacer()
                Spacer()
            }
        }
        .overlay(alignment: .top) {
            if showTrashToast {
                Text(trashToastText)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.85), in: Capsule())
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .padding(.top, 20)
            }
        }
        .onAppear {
            player.isPersonalFMViewVisible = true
            if !player.isPersonalFM {
                player.startPersonalFM()
            }
        }
        .onDisappear {
            player.isPersonalFMViewVisible = false
        }
    }

    private func handleTrash() {
        if let current = player.currentSong {
            trashToastText = String(format: "已移至垃圾桶，将减少此类推荐".localized, current.name)
        } else {
            trashToastText = "已移至垃圾桶，将减少此类推荐".localized
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            showTrashToast = true
        }
        player.trashCurrentFMSong()

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            withAnimation(.easeInOut(duration: 0.25)) {
                showTrashToast = false
            }
        }
    }
}

// MARK: - Isolated Subviews for Zero-Invalidation Playback (隔离高频刷新，主视图 0 重排)

private struct FMHeaderWavesView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        if player.isPersonalFM && player.isPlaying {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(themeManager.accentColor)
        }
    }
}

private struct FMLyricsPreviewView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @State private var isHovering = false

    var body: some View {
        Group {
            if !player.lyrics.isEmpty && player.currentLyricIndex < player.lyrics.count {
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        player.isShowingLyrics = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "quote.bubble.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(themeManager.accentColor.opacity(0.85))

                        Text(player.lyrics[player.currentLyricIndex].text)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(themeManager.accentColor)
                            .lineLimit(1)
                            .underline(isHovering)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hov in
                    isHovering = hov
                }
                .help("点击打开歌词页面".localized)
                .animation(.smooth(duration: 0.25), value: player.currentLyricIndex)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary.opacity(0.35))

                    Text(player.isLoading ? "歌词载入中...".localized : "私人 FM · 随心探索".localized)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary.opacity(0.55))
                        .lineLimit(1)
                }
            }
        }
        .frame(height: 24, alignment: .leading)
        .frame(maxWidth: 360, alignment: .leading)
    }
}

private struct FMProgressSectionView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        @Bindable var player = player
        VStack(spacing: 6) {
            ProgressSlider(
                value: $player.sliderProgress,
                trackHeight: 4,
                activeColor: themeManager.accentColor,
                commitsOnDragEnd: true,
                onCommit: { fraction in
                    player.seek(byProgress: fraction)
                }
            )

            HStack {
                Text(player.currentTimeText)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(player.remainingTimeText)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 360)
    }
}

private struct FMPlayPauseButtonView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        Button {
            if player.isPersonalFM {
                player.togglePlay()
            } else {
                player.startPersonalFM()
            }
        } label: {
            Image(systemName: (player.isPersonalFM && player.isPlaying) ? "pause.fill" : "play.fill")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(themeManager.accentColor, in: Circle())
                .shadow(color: themeManager.accentColor.opacity(0.4), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .help((player.isPlaying ? "暂停" : "播放").localized)
    }
}

private struct FMLikeButtonView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    let song: APISong

    var body: some View {
        let isLiked = player.isLiked(song.id)
        Button {
            player.toggleLike(for: song)
        } label: {
            Image(systemName: isLiked ? "heart.fill" : "heart")
                .font(.system(size: 18))
                .foregroundStyle(isLiked ? themeManager.accentColor : .secondary)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help((isLiked ? "取消喜欢" : "喜欢这首歌").localized)
    }
}
