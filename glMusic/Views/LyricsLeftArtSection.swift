import SwiftUI

// MARK: - Isolated Left Art & Playback Section (独立左侧封面与播控，彻底与右侧歌词滚动解耦)

struct LyricsLeftArtSection: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @Binding var selection: String?
    let coverSize: CGFloat
    @State private var localCoverImage: NSImage?
    @State private var loadedLocalSongId: Int?

    var body: some View {
        VStack(spacing: 16) {
            if let song = player.currentSong {
                // 1. 专辑封面 (自适应高保真圆角与阴影，随窗口尺寸平滑等比缩放)
                let coverRadius = min(28, max(16, coverSize * 0.055))
                let shadowRadius = min(32, max(18, coverSize * 0.065))
                let shadowY = min(16, max(8, coverSize * 0.035))
                let localCoverURL = DownloadManager.shared.localCoverURL(for: song.id)

                Group {
                    if let localCoverImage, loadedLocalSongId == song.id {
                        Image(nsImage: localCoverImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        CachedAsyncCoverView(
                            urlString: song.coverUrl,
                            placeholderIcon: "music.note",
                            targetSize: coverSize,
                            cornerRadius: coverRadius,
                            cancelOnDisappear: false,
                            fixedSize: true
                        )
                    }
                }
                .task(id: "\(song.id)_\(Int(coverSize))") {
                    guard let localURL = localCoverURL else {
                        localCoverImage = nil
                        loadedLocalSongId = nil
                        return
                    }
                    let targetPixelSize = max(128, coverSize * 2)
                    let cgThumb = await Task.detached(priority: .userInitiated) {
                        downsample(url: localURL, maxPixelSize: targetPixelSize)
                    }.value
                    guard !Task.isCancelled, let cgThumb else { return }
                    loadedLocalSongId = song.id
                    localCoverImage = NSImage(
                        cgImage: cgThumb,
                        size: NSSize(width: coverSize, height: coverSize)
                    )
                }
                .background(Color.clear)
                .frame(width: coverSize, height: coverSize)
                .clipShape(RoundedRectangle(cornerRadius: coverRadius))
                .shadow(color: .black.opacity(0.40), radius: shadowRadius, y: shadowY)

                // 2. 歌曲信息 (标题、艺术家、专辑) - 严格与封面等宽对齐，随封面等比自适应放缩
                let titleFontSize: CGFloat = min(max(20, coverSize * 0.065), 28)
                let artistFontSize: CGFloat = min(max(13, coverSize * 0.038), 16)
                let albumFontSize: CGFloat = min(max(11, coverSize * 0.032), 14)
                let heartIconSize: CGFloat = min(max(18, coverSize * 0.055), 24)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 8) {
                        Text(song.name)
                            .font(.system(size: titleFontSize, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer()

                        if player.isPersonalFM {
                            Button {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                    player.trashCurrentFMSong()
                                }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: heartIconSize * 0.9))
                                    .foregroundStyle(.white.opacity(0.65))
                            }
                            .buttonStyle(.plain)
                            .help("不喜欢并从私人 FM 移除（不再推荐）".localized)
                        }

                        Button {
                            player.toggleLike(for: song)
                        } label: {
                            Image(systemName: player.isLiked(song.id) ? "heart.fill" : "heart")
                                .font(.system(size: heartIconSize))
                                .foregroundStyle(
                                    player.isLiked(song.id) ? themeManager.accentColor : .white.opacity(0.6)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    ArtistLinksView(
                        artists: song.artists,
                        fallbackText: song.displayArtist,
                        fontSize: artistFontSize,
                        weight: .medium,
                        normalColor: .white.opacity(0.85),
                        hoverColor: .white,
                        separatorColor: .white.opacity(0.5)
                    ) { artistId in
                        navigateToArtist(id: artistId)
                    }

                    if !song.displayAlbum.isEmpty {
                        if let albumId = song.album?.id, albumId > 0 {
                            ArtistClickableLabel(
                                name: song.displayAlbum,
                                fontSize: albumFontSize,
                                weight: .regular,
                                normalColor: .white.opacity(0.55),
                                hoverColor: .white.opacity(0.9)
                            ) {
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    player.isShowingLyrics = false
                                }
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    selection = "album_\(albumId)"
                                }
                            }
                        } else {
                            Text(song.displayAlbum)
                                .font(.system(size: albumFontSize))
                                .foregroundStyle(.white.opacity(0.55))
                                .lineLimit(1)
                        }
                    }
                }
                .frame(width: coverSize, alignment: .leading)
                .padding(.top, 4)

                // 2.5 发烧级音质与 Hi-Res 专属徽标 及 心动模式
                HStack(spacing: 8) {
                    AudioQualityBadgeView(compact: false)

                    if player.isPersonalFM {
                        Text("私人 FM".localized)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(themeManager.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(themeManager.accentColor.opacity(0.18), in: Capsule())
                    }

                    Spacer()

                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                            player.toggleInfiniteRoaming()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            HeartbeatModeIcon(isActive: player.isInfiniteRoamingEnabled, size: 12)
                            Text("心动模式".localized)
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(
                            player.isInfiniteRoamingEnabled ? themeManager.accentColor : .white.opacity(0.65)
                        )
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.ultraThinMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(
                        player.isInfiniteRoamingEnabled
                            ? "心动模式 / 无限漫游已开启 (播完后自动接入相似歌曲流)".localized
                            : "开启心动模式 / 相似歌曲无限漫游".localized
                    )
                }
                .frame(width: coverSize, alignment: .leading)
                .padding(.top, 2)

                // 3. 进度条控制 (与封面等宽对齐)
                LyricsProgressSection()
                    .frame(width: coverSize)
                    .padding(.top, 2)

                // 4. 播放控制按键 (均匀分布在封面宽度内，随封面尺寸自适应微放)
                let controlSmallSize: CGFloat = min(max(16, coverSize * 0.046), 21)
                let controlMedSize: CGFloat = min(max(24, coverSize * 0.070), 32)
                let controlPlaySize: CGFloat = min(max(34, coverSize * 0.096), 44)

                HStack {
                    AppleMusicPlaybackButton(
                        systemName: "shuffle",
                        fontSize: controlSmallSize,
                        foregroundStyle: player.isShuffled ? themeManager.accentColor : .white.opacity(0.65),
                        direction: .center
                    ) {
                        player.toggleShuffle()
                    }

                    Spacer()

                    AppleMusicPlaybackButton(
                        systemName: "backward.fill",
                        fontSize: controlMedSize,
                        foregroundStyle: .white,
                        direction: .backward
                    ) {
                        player.previous()
                    }

                    Spacer()

                    AppleMusicPlaybackButton(
                        systemName: player.isPlaying ? "pause.fill" : "play.fill",
                        fontSize: controlPlaySize,
                        foregroundStyle: .white,
                        direction: .center,
                        isMorphing: true
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            player.togglePlay()
                        }
                    }

                    Spacer()

                    AppleMusicPlaybackButton(
                        systemName: "forward.fill",
                        fontSize: controlMedSize,
                        foregroundStyle: .white,
                        direction: .forward
                    ) {
                        player.next()
                    }

                    Spacer()

                    AppleMusicPlaybackButton(
                        systemName: player.repeatMode.systemImage,
                        fontSize: controlSmallSize,
                        foregroundStyle: player.repeatMode.isActive ? themeManager.accentColor : .white.opacity(0.65),
                        direction: .center
                    ) {
                        player.cycleRepeat()
                    }
                }
                .frame(width: coverSize)
                .padding(.top, 4)
            }
        }
        .frame(width: coverSize)
        .frame(maxHeight: .infinity, alignment: .center)
    }

    private func navigateToArtist(id: Int) {
        withAnimation(.easeInOut(duration: 0.25)) {
            player.isShowingLyrics = false
        }
        withAnimation(.easeInOut(duration: 0.22)) {
            selection = "artist_\(id)"
        }
    }
}


// MARK: - Isolated Lyrics Progress Section (拆分进度滑块与 1Hz 秒级时间文本，彻底避免高频重绘)

private struct LyricsProgressSection: View {
    var body: some View {
        VStack(spacing: 4) {
            LyricsProgressSliderView()
            LyricsTimeLabelsView()
        }
    }
}

private struct LyricsProgressSliderView: View {
    @Environment(PlayerManager.self) private var player

    var body: some View {
        @Bindable var boundPlayer = player
        ProgressSlider(
            value: $boundPlayer.sliderProgress,
            trackHeight: 5,
            activeColor: .white,
            inactiveColor: .white.opacity(0.25),
            commitsOnDragEnd: true,
            onCommit: { fraction in
                boundPlayer.seek(byProgress: fraction)
            }
        )
    }
}

private struct LyricsTimeLabelsView: View {
    @Environment(PlayerManager.self) private var player

    var body: some View {
        HStack {
            Text(player.currentTimeText)
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
            Spacer()
            Text(player.remainingTimeText)
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
        }
    }
}
