//
//  DownloadedSongRow.swift
//  OrcaMusic
//

import SwiftUI

struct DownloadedSongRow: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @Environment(DownloadManager.self) private var downloadManager
    @Environment(\.songTableWidth) private var tableWidth

    let song: DownloadedSong
    let index: Int
    let onPlay: () -> Void

    @State private var isHovered = false
    @FocusState private var isKeyboardFocused: Bool

    var body: some View {
        let isPlaying = player.currentSong?.id == song.id

        let cols = SongTableLayout.columns(totalWidth: tableWidth > 0 ? tableWidth : 900, horizontalPadding: 24, trailingWidth: 280)
        HStack(spacing: 0) {
            ZStack {
                if isPlaying {
                    Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "pause.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(themeManager.accentColor)
                } else if isHovered {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.primary)
                } else {
                    Text("\(index)")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 36)

            HStack(spacing: 10) {
                SongCoverThumbnailView(songId: song.id, coverUrl: song.coverUrl, size: 36)

                HStack(spacing: 8) {
                    Button(action: onPlay) {
                        Text(song.name)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(isPlaying ? themeManager.accentColor : .primary)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .focused($isKeyboardFocused)
                    .focusEffectDisabled()

                    SongQualityBadge(label: song.qualityLabel)

                    if song.isLocal {
                        Text("本地".localized)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(themeManager.accentColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(themeManager.tintColor, in: RoundedRectangle(cornerRadius: 3))
                            .help("本地导入音频".localized)
                    } else {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(themeManager.accentColor.opacity(0.8))
                            .help("已下载至本地".localized)
                    }
                }
            }
            .frame(width: cols.title, alignment: .leading)

            SongArtistCell(song: song.asAPISong)
                .focusable(false)
                .frame(width: cols.artist, alignment: .leading)

            SongAlbumCell(song: song.asAPISong)
                .focusable(false)
                .frame(width: cols.album, alignment: .leading)

            SongLikeCell(song: song.asAPISong)
                .focusable(false)

            Text(song.fileSizeText)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)

            Text(song.durationText)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)

            HStack(spacing: 10) {
                if isHovered {
                    Button {
                        downloadManager.revealInFinder(song.id)
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("在访达中显示".localized)

                    Button {
                        downloadManager.deleteDownload(song.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .foregroundStyle(.red.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .help((song.isLocal ? "从资料库移除" : "删除此本地文件").localized)
                }
            }
            .frame(width: 70, alignment: .center)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 6)
        .frame(height: 48)
        .background(isHovered ? Color.primary.opacity(0.04) : .clear)
        .contentShape(Rectangle())
        .overlay {
            if isKeyboardFocused {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(themeManager.accentColor, lineWidth: 2)
                    .padding(.horizontal, 8)
            }
        }
        .onKeyPress(.return) {
            onPlay()
            return .handled
        }
        .onHover { hovering in
            if isHovered != hovering { isHovered = hovering }
        }
        .contextMenu {
            Button(action: onPlay) {
                Label("立即播放".localized, systemImage: "play.fill")
            }
            Button {
                player.addToPlaylist(song.asAPISong)
            } label: {
                Label("添加到播放队列".localized, systemImage: "text.badge.plus")
            }
            Divider()
            Button {
                downloadManager.revealInFinder(song.id)
            } label: {
                Label("在访达中显示".localized, systemImage: "folder")
            }
            Button(role: .destructive) {
                downloadManager.deleteDownload(song.id)
            } label: {
                Label((song.isLocal ? "从资料库移除" : "删除已下载文件").localized, systemImage: "trash")
            }
        }
        .frame(height: 48)
    }
}
