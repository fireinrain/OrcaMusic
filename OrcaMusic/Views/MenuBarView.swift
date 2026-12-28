//
//  MenuBarView.swift
//  OrcaMusic
//
//  Created by go love on 11/10/26.
//

import SwiftUI

struct MenuBarView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let desktopLyrics = DesktopLyricsManager.shared

        VStack(spacing: 12) {
            // MARK: - Header
            HStack {
                HStack(spacing: 6) {
                    Image("MenuBarIcon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)

                    Text("OrcaMusic")
                        .font(.system(size: 12, weight: .bold))
                }

                Spacer()

                HStack(spacing: 8) {
                    if desktopLyrics.isShowing {
                        Button { desktopLyrics.toggleSettings() } label: {
                            Image(systemName: "paintpalette.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(desktopLyrics.isShowingSettings ? themeManager.accentColor : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help("桌面歌词外观设置".localized)

                        Button { desktopLyrics.toggleLock() } label: {
                            Image(systemName: desktopLyrics.isLocked ? "lock.fill" : "lock.open.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(desktopLyrics.isLocked ? .orange : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help(desktopLyrics.isLocked ? "解锁桌面歌词 (⇧⌘L)".localized : "锁定桌面歌词 (⇧⌘L)".localized)
                    }

                    Button { desktopLyrics.toggle() } label: {
                        Image(systemName: desktopLyrics.isShowing ? "text.bubble.fill" : "text.bubble")
                            .font(.system(size: 11))
                            .foregroundStyle(desktopLyrics.isShowing ? themeManager.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("桌面悬浮歌词 (⇧⌘D)".localized)

                    // 睡眠定时器
                    SleepTimerMenuButton()

                    // 打开主界面
                    Button {
                        openMainWindow()
                    } label: {
                        Image(systemName: "macwindow")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("打开 OrcaMusic 主界面".localized)

                    // 退出
                    Button {
                        NSApplication.shared.terminate(nil)
                    } label: {
                        Image(systemName: "power")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("退出应用".localized)
                }
            }
            .padding(.horizontal, 4)

            Divider()
                .opacity(0.4)

            // MARK: - Song Info
            if let song = player.currentSong {
                HStack(spacing: 10) {
                    SongCoverThumbnailView(song: song, size: 44)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(song.name)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .foregroundStyle(.primary)

                        Text(song.displayArtist)
                            .font(.system(size: 11))
                            .lineLimit(1)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    // 喜欢按钮
                    Button {
                        player.toggleLike(for: song)
                    } label: {
                        Image(systemName: player.isLiked(song.id) ? "heart.fill" : "heart")
                            .font(.system(size: 13))
                            .foregroundStyle(player.isLiked(song.id) ? themeManager.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(player.isLiked(song.id) ? "取消喜欢".localized : "喜欢这首歌".localized)
                }
                .padding(.horizontal, 4)

                PlaybackProgressView(labelFontSize: 9, spacing: 3)
                    .padding(.horizontal, 4)
            } else {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.primary.opacity(0.06))
                        .frame(width: 44, height: 44)
                        .overlay(
                            Image(systemName: "music.note")
                                .font(.system(size: 16))
                                .foregroundStyle(.tertiary)
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("未在播放".localized)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)

                        Text("点击打开主界面探索音乐".localized)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }
                .padding(.horizontal, 4)
            }

            // MARK: - Playback Controls
            HStack(spacing: 16) {
                AppleMusicPlaybackButton(
                    systemName: "shuffle",
                    fontSize: 11,
                    foregroundStyle: player.isShuffled ? themeManager.accentColor : .secondary,
                    direction: .center
                ) {
                    player.toggleShuffle()
                }
                .help("随机播放".localized)

                AppleMusicPlaybackButton(
                    systemName: "backward.fill",
                    fontSize: 16,
                    foregroundStyle: .primary,
                    direction: .backward
                ) {
                    player.previous()
                }
                .help("上一首 (⌘←)".localized)

                AppleMusicPlaybackButton(
                    systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill",
                    fontSize: 28,
                    foregroundStyle: themeManager.accentColor,
                    direction: .center,
                    isMorphing: true
                ) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        player.togglePlay()
                    }
                }
                .help("播放/暂停 (空格)".localized)

                AppleMusicPlaybackButton(
                    systemName: "forward.fill",
                    fontSize: 16,
                    foregroundStyle: .primary,
                    direction: .forward
                ) {
                    player.next()
                }
                .help("下一首 (⌘→)".localized)

                AppleMusicPlaybackButton(
                    systemName: player.repeatMode.systemImage,
                    fontSize: 11,
                    foregroundStyle: player.repeatMode.isActive ? themeManager.accentColor : .secondary,
                    direction: .center
                ) {
                    player.cycleRepeat()
                }
                .help("循环模式".localized)
            }
            .padding(.vertical, 2)

            MenuBarVolumeBar()
                .padding(.horizontal, 4)
        }
        .padding(12)
        .frame(width: 270)
    }

    private func openMainWindow() {
        // 先关状态栏弹窗，否则它会挡住 App 激活与窗口还原
        MenuBarIconManager.shared.popover?.close()

        let app = NSApplication.shared
        if app.isHidden {
            app.unhide(nil)
        }

        // 主路径：SwiftUI openWindow 唤醒单窗口场景，
        // 窗口被最小化时由系统还原（deminiaturize 在 App 非前台时常被吞掉）
        openWindow(id: "main")

        // 兜底：把仍处于最小化的主窗口逐个还原并置前
        let candidates = app.windows.filter {
            !($0 is NSPanel) && $0.canBecomeMain && $0.styleMask.contains(.titled)
        }
        for window in candidates where window.isMiniaturized {
            window.deminiaturize(nil)
        }
        if let window = candidates.first(where: { $0.isVisible }) ?? candidates.first {
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
        app.activate(ignoringOtherApps: true)
    }
}

private struct MenuBarVolumeBar: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        @Bindable var boundPlayer = player
        HStack(spacing: 8) {
            Image(systemName: player.volume > 0 ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .frame(width: 14)

            Slider(value: $boundPlayer.volume, in: 0...1)
                .controlSize(.mini)
                .tint(themeManager.accentColor)
        }
    }
}
