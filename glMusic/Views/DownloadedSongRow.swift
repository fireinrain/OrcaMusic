//
//  DownloadedSongRow.swift
//  glMusic
//

import SwiftUI

struct DownloadedSongRow: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @Environment(DownloadManager.self) private var downloadManager

    let song: DownloadedSong
    let index: Int
    let onPlay: () -> Void

    @State private var isHovered = false

    var body: some View {
        let isPlaying = player.currentSong?.id == song.id

        HStack(spacing: 0) {
            // Index or Play indicator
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

            // Cover + Title
            HStack(spacing: 10) {
                SongCoverThumbnailView(songId: song.id, coverUrl: song.coverUrl, size: 36)
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 5))

                HStack(spacing: 8) {
                    Text(song.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isPlaying ? themeManager.accentColor : .primary)
                        .lineLimit(1)

                    if isHovered || player.isLiked(song.id) {
                        Button {
                            player.toggleLike(for: song.asAPISong)
                        } label: {
                            Image(systemName: player.isLiked(song.id) ? "heart.fill" : "heart")
                                .font(.system(size: 11))
                                .foregroundStyle(player.isLiked(song.id) ? themeManager.accentColor : .secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    // 本地或已下载标记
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
            .frame(maxWidth: .infinity, alignment: .leading)

            // Artist
            Text(song.artist)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 150, alignment: .leading)

            // Album
            Text(song.album)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 150, alignment: .leading)

            // File size
            Text(song.fileSizeText)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)

            // Duration
            Text(song.durationText)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)

            // Actions on Hover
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
        .onHover { hovering in
            if isHovered != hovering {
                isHovered = hovering
            }
        }
        .contextMenu {
            Button {
                onPlay()
            } label: {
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
    }
}
