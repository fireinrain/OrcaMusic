//
//  PlayerBar.swift
//  OrcaMusic
//
//  Created by go love on 10/7/26.
//

import SwiftUI

struct PlayerBar: View {
    @Binding var selection: String?
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    init(selection: Binding<String?>? = nil) {
        self._selection = selection ?? .constant(nil)
    }

    var body: some View {
        HStack(spacing: 0) {
            songInfoSection
                .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 16)

            controlsSection
                .frame(minWidth: 260, maxWidth: 520)

            Spacer(minLength: 16)

            extrasSection
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(height: 44)
        .padding(.horizontal, 18)
        .padding(.vertical, 5)
        .playerBarCapsuleStyle()
    }

    // MARK: - Playback Transport (Left)

    private var songInfoSection: some View {
        HStack(spacing: 12) {
            AppleMusicPlaybackButton(
                systemName: "shuffle",
                fontSize: 13,
                foregroundStyle: player.isShuffled ? themeManager.accentColor : .secondary,
                direction: .center
            ) {
                player.toggleShuffle()
            }

            AppleMusicPlaybackButton(
                systemName: "backward.fill",
                fontSize: 20,
                foregroundStyle: .primary,
                direction: .backward
            ) {
                player.previous()
            }

            AppleMusicPlaybackButton(
                systemName: player.isPlaying ? "pause.fill" : "play.fill",
                fontSize: 24,
                foregroundStyle: .primary,
                direction: .center,
                isMorphing: true
            ) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    player.togglePlay()
                }
            }

            AppleMusicPlaybackButton(
                systemName: "forward.fill",
                fontSize: 20,
                foregroundStyle: .primary,
                direction: .forward
            ) {
                player.next()
            }

            AppleMusicPlaybackButton(
                systemName: player.repeatMode.systemImage,
                fontSize: 13,
                foregroundStyle: player.repeatMode.isActive ? themeManager.accentColor : .secondary,
                direction: .center
            ) {
                player.cycleRepeat()
            }
        }
    }

    // MARK: - Track Info + Progress (Center)

    private var controlsSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            songHeaderView
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 33)

            PlaybackProgressView(interactiveHeight: 7, showTimeLabels: false)
                .frame(height: 7)
        }
        .frame(height: 42)
    }

    private var songHeaderView: some View {
        HStack(spacing: 8) {
            if let song = player.currentSong {
                PlayerBarCoverButton(song: song) {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        player.isShowingLyrics.toggle()
                    }
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(song.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    ArtistLinksView(
                        artists: song.artists,
                        fallbackText: song.displayArtist,
                        fontSize: 10.5,
                        weight: .regular,
                        normalColor: .secondary,
                        hoverColor: .primary
                    ) { artistId in
                        navigateToArtist(id: artistId)
                    }
                }
                .layoutPriority(1)

                if player.isLoading {
                    ProgressView().controlSize(.small)
                }

                AudioQualityBadgeView(compact: true)

                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        player.toggleInfiniteRoaming()
                    }
                } label: {
                    HeartbeatModeIcon(isActive: player.isInfiniteRoamingEnabled, size: 15)
                        .foregroundStyle(player.isInfiniteRoamingEnabled ? themeManager.accentColor : .secondary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(
                    player.isInfiniteRoamingEnabled
                        ? "心动模式 / 无限漫游已开启 (播完后自动根据当前风格接入相似歌曲)".localized
                        : "开启心动模式 / 相似歌曲无限漫游".localized
                )

                Button {
                    player.toggleLike(for: song)
                } label: {
                    Image(systemName: player.isLiked(song.id) ? "heart.fill" : "heart")
                        .font(.system(size: 15))
                        .foregroundStyle(player.isLiked(song.id) ? themeManager.accentColor : .secondary)
                }
                .frame(width: 18, height: 18)
                .buttonStyle(.plain)
                .help((player.isLiked(song.id) ? "取消喜欢" : "喜欢这首歌").localized)

                DownloadButton(song: song, iconSize: 15)
                    .frame(width: 18, height: 18)
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .fill(.quaternary)
                    .frame(width: 34, height: 34)
                    .overlay(
                        Image(systemName: "music.note")
                            .font(.system(size: 18))
                            .foregroundStyle(.tertiary)
                    )

                Text("未在播放".localized)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Extras (Right)

    private var extrasSection: some View {
        @Bindable var boundPlayer = player
        let desktopLyrics = DesktopLyricsManager.shared

        return HStack(spacing: 10) {
            Button {
                if desktopLyrics.isShowing && desktopLyrics.isLocked {
                    desktopLyrics.unlock()
                } else {
                    desktopLyrics.toggle()
                }
            } label: {
                Image(systemName: desktopLyrics.isShowing
                      ? (desktopLyrics.isLocked ? "lock.fill" : "text.bubble.fill")
                      : "text.bubble")
                    .font(.system(size: 16))
                    .foregroundStyle(desktopLyrics.isShowing
                                     ? (desktopLyrics.isLocked ? .orange : themeManager.accentColor)
                                     : .secondary)
            }
            .buttonStyle(.plain)
            .help(desktopLyrics.isLocked ? "桌面歌词已锁定，点击直接解锁 (⇧⌘L)".localized : "桌面悬浮歌词 (⇧⌘D)".localized)
            .contextMenu {
                Button { desktopLyrics.toggle() } label: {
                    Label(desktopLyrics.isShowing ? "隐藏桌面歌词".localized : "显示桌面歌词".localized,
                          systemImage: desktopLyrics.isShowing ? "eye.slash" : "eye")
                }
                Button { desktopLyrics.toggleSettings() } label: {
                    Label("桌面歌词外观设置".localized, systemImage: "paintpalette")
                }
                Button { desktopLyrics.toggleLock() } label: {
                    Label(desktopLyrics.isLocked ? "解锁桌面歌词".localized : "锁定桌面歌词".localized,
                          systemImage: desktopLyrics.isLocked ? "lock.open" : "lock")
                }
            }

            Button {
                player.isShowingQueue.toggle()
            } label: {
                Image(systemName: player.isShowingQueue ? "list.bullet.rectangle.fill" : "list.bullet")
                    .font(.system(size: 18))
                    .foregroundStyle(player.isShowingQueue ? themeManager.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help("待播清单与播放历史".localized)
            .popover(isPresented: $boundPlayer.isShowingQueue, arrowEdge: .top) {
                QueueView(selection: $selection)
            }

            SleepTimerMenuButton()
            AudioDevicePickerButton(style: .playerBar)
            VolumeControlView()
        }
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

private struct PlayerBarCoverButton: View {
    let song: APISong
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            SongCoverThumbnailView(song: song, size: 34)
                .overlay {
                    if isHovering {
                        Image(systemName: "arrow.down.left.and.arrow.up.right")
                            .font(.system(size: 16))
                            .foregroundStyle(.white)
                            .shadow(radius: 2)
                    }
                }
        }
        .onHover { isHovered in withAnimation(.easeInOut(duration: 0.15)) { isHovering = isHovered } }
        .buttonStyle(.plain)
    }
}

private extension View {
    @ViewBuilder
    func playerBarCapsuleStyle() -> some View {
        if #available(macOS 26.0, *) {
            #if compiler(>=6.2)
            self
                .overlay(Capsule().stroke(.white.opacity(0.15), lineWidth: 1))
                .shadow(color: .black.opacity(0.2), radius: 16, y: 6)
                .focusEffectDisabled()
                .glassEffect(.clear, in: Capsule())
            #else
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.15), lineWidth: 1))
                .shadow(color: .black.opacity(0.2), radius: 16, y: 6)
                .focusEffectDisabled()
            #endif
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.15), lineWidth: 1))
                .shadow(color: .black.opacity(0.2), radius: 16, y: 6)
                .focusEffectDisabled()
        }
    }
}

#Preview {
    PlayerBar()
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
        .frame(width: 800)
}
