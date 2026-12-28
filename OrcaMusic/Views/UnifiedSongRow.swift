//
//  UnifiedSongRow.swift
//  OrcaMusic
//
//  Created by go love on 11/2/26.
//

import SwiftUI

/// Apple Music 风格通用歌曲行组件，统一聚合播放、悬停、喜欢、下载、右键操作菜单
struct UnifiedSongRow: View {
    let song: APISong
    var index: Int?
    var allSongs: [APISong]?
    var showCover: Bool = true
    var showArtist: Bool = true
    var showAlbum: Bool = true
    var showAlbumSubtitle: Bool = false
    var showLikeColumn: Bool = true
    var showInlineLike: Bool = false
    var artistWidth: CGFloat = 160
    var albumWidth: CGFloat = 160
    var horizontalPadding: CGFloat = 24
    var verticalPadding: CGFloat = 6
    var onTap: (() -> Void)?
    var onDeleteFromPlaylist: (() -> Void)?

    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.songTableWidth) private var tableWidth
    @State private var isHovered: Bool = false
    @FocusState private var isKeyboardFocused: Bool
    @State private var hoverDebounceTask: Task<Void, Never>?

    var body: some View {
        let isCurrent = player.currentSong?.id == song.id
        let isLiked = player.isLiked(song.id)
        let isDownloaded = DownloadManager.shared.downloadedSongIds.contains(song.id)
        let isDownloading = DownloadManager.shared.isDownloading(song.id)
        let showActions = isHovered || isLiked || isDownloaded || isDownloading

        let cols = SongTableLayout.columns(totalWidth: tableWidth > 0 ? tableWidth : 900, horizontalPadding: horizontalPadding,
                                           trailingWidth: showLikeColumn ? 130 : 60, showArtist: showArtist, showAlbum: showAlbum,
                                           fixedArtistWidth: artistWidth, fixedAlbumWidth: albumWidth)
        HStack(spacing: 0) {
            // MARK: - 序号 / 播放指示器
            if let idx = index {
                ZStack {
                    if isCurrent {
                        Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "pause.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(themeManager.accentColor)
                    } else if isHovered {
                        Image(systemName: "play.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.primary)
                    } else {
                        Text("\(idx)")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 36)
            }

            // MARK: - 封面 + 歌曲标题 + 操作徽标
            HStack(spacing: 10) {
                if showCover {
                    SongCoverThumbnailView(songId: song.id, coverUrl: song.coverUrl, size: 36)
                }

                HStack(spacing: 8) {
                    Button {
                        if let customTap = onTap { customTap() }
                        else if let songs = allSongs, let idx = index, idx - 1 >= 0, idx - 1 < songs.count { player.playAll(songs, from: idx - 1) }
                        else { player.play(song) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.name)
                                .font(.system(size: 13, weight: isCurrent ? .semibold : .regular))
                                .foregroundStyle(isCurrent ? themeManager.accentColor : .primary)
                                .lineLimit(1)
                            if showAlbumSubtitle, let albumName = song.album?.name, !albumName.isEmpty {
                                Text(albumName)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .focused($isKeyboardFocused)
                    .focusEffectDisabled()

                    SongQualityBadge(song: song)

                    // 保持固定布局占位，仅透明度切换，避免滚动过程中的文本重排与布局抖动 (Layout Thrashing)
                    HStack(spacing: 8) {
                        if showInlineLike {
                            Button {
                                player.toggleLike(for: song)
                            } label: {
                                Image(systemName: isLiked ? "heart.fill" : "heart")
                                    .font(.system(size: 13))
                                    .foregroundStyle(isLiked ? themeManager.accentColor : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        DownloadButton(song: song, iconSize: showInlineLike ? 13 : 11, hasContextMenu: false)
                    }
                    .opacity(showActions ? 1 : 0)
                    .allowsHitTesting(showActions)
                    .focusable(false)
                }
            }
            .frame(width: cols.title, alignment: .leading)

            // MARK: - 歌手名
            if showArtist {
                SongArtistCell(song: song)
                    .focusable(false)
                    .frame(width: cols.artist, alignment: .leading)
            }

            // MARK: - 专辑名
            if showAlbum {
                SongAlbumCell(song: song)
                    .focusable(false)
                    .frame(width: cols.album, alignment: .leading)
            }

            if showLikeColumn {
                SongLikeCell(song: song)
                    .focusable(false)
            }

            // MARK: - 时长
            Text(song.durationText)
                .font(.system(size: 13).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .frame(height: 48)
        .background(
            isHovered
                ? Color.primary.opacity(0.04)
                : (isCurrent ? themeManager.accentColor.opacity(0.06) : Color.clear)
        )
        .contentShape(Rectangle())
        .overlay {
            if isKeyboardFocused {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(themeManager.accentColor, lineWidth: 2)
                    .padding(.horizontal, 8)
            }
        }
        .onKeyPress(.return) {
            if let customTap = onTap { customTap() }
            else if let songs = allSongs, let idx = index, idx - 1 >= 0, idx - 1 < songs.count { player.playAll(songs, from: idx - 1) }
            else { player.play(song) }
            return .handled
        }
        .onHover { hovering in
            hoverDebounceTask?.cancel()
            if hovering {
                hoverDebounceTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 80_000_000)
                    guard !Task.isCancelled else { return }
                    isHovered = true
                }
            } else {
                isHovered = false
            }
        }
        .onDisappear {
            hoverDebounceTask?.cancel()
            hoverDebounceTask = nil
        }
        .onTapGesture {
            if let customTap = onTap {
                customTap()
            } else if let songs = allSongs, let idx = index, idx - 1 >= 0, idx - 1 < songs.count {
                player.playAll(songs, from: idx - 1)
            } else {
                player.play(song)
            }
        }
        .contextMenu {
            SongContextMenuContent(
                song: song,
                destructiveActionTitle: onDeleteFromPlaylist != nil ? "从歌单中移除" : nil,
                onDestructiveAction: onDeleteFromPlaylist
            )
        }
        .frame(height: 48)
    }
}
