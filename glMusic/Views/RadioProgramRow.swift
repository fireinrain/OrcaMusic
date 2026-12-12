//
//  RadioProgramRow.swift
//  glMusic
//
//  Created by go love on 10/31/26.
//

import SwiftUI

// MARK: - Radio Program Row

struct RadioProgramRow: View {
    let program: APIDJProgram
    let index: Int
    let isPlaying: Bool
    var onPlay: (() -> Void)?

    @Environment(PlayerManager.self) private var player
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 0) {
            // 序号 / 播放动效
            ZStack {
                if isPlaying {
                    Image(systemName: "speaker.wave.3.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.pink)
                } else if isHovered {
                    Button {
                        onPlay?()
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.pink)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("\(index)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 36, alignment: .center)

            // 节目封面与名称
            HStack(spacing: 12) {
                CachedAsyncCoverView(
                    urlString: program.displayCover ?? program.coverUrl?.httpsURL,
                    placeholderIcon: "music.note",
                    targetSize: 38,
                    cornerRadius: 6,
                    cancelOnDisappear: true,
                    fixedSize: true
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(program.name)
                        .font(.system(size: 13, weight: isPlaying ? .semibold : .regular))
                        .foregroundStyle(isPlaying ? .pink : .primary)
                        .lineLimit(1)

                    if let host = program.djHost?.nickname {
                        Text(host)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 16)

            // 收听量
            Text(program.displayListenerCount)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 120, alignment: .leading)

            // 时长
            Text(program.durationText)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 70, alignment: .trailing)

            // 快捷操作 (下载 + 喜欢)
            HStack(spacing: 10) {
                if let song = program.asAPISong {
                    let isDownloadActive = DownloadManager.shared.isDownloaded(song.id)
                        || DownloadManager.shared.isDownloading(song.id)
                    DownloadButton(song: song)
                        .opacity(isHovered || isDownloadActive ? 1.0 : 0.0)

                    Button {
                        player.toggleLike(for: song)
                    } label: {
                        Image(systemName: player.isLiked(song.id) ? "heart.fill" : "heart")
                            .font(.system(size: 13))
                            .foregroundStyle(player.isLiked(song.id) ? .pink : .secondary)
                    }
                    .buttonStyle(.plain)
                    .opacity(isHovered || player.isLiked(song.id) ? 1.0 : 0.0)
                }
            }
            .frame(width: 60, alignment: .trailing)
        }
        .padding(.horizontal, 24)
        .frame(height: 52)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isHovered ? Color.primary.opacity(0.04) : (isPlaying ? Color.pink.opacity(0.06) : Color.clear))
                .padding(.horizontal, 16)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            if isHovered != hovering {
                isHovered = hovering
            }
        }
        .contextMenu {
            if let song = program.asAPISong {
                Button {
                    player.play(song)
                } label: {
                    Label("立即播放".localized, systemImage: "play.fill")
                }

                Button {
                    player.playNext(song)
                } label: {
                    Label("下一首播放".localized, systemImage: "text.insert")
                }

                Button {
                    player.addToPlaylist(song)
                } label: {
                    Label("添加到待播列表".localized, systemImage: "text.badge.plus")
                }

                Divider()

                if DownloadManager.shared.isDownloaded(song.id) {
                    Button {
                        DownloadManager.shared.revealInFinder(song.id)
                    } label: {
                        Label("在访达中显示".localized, systemImage: "folder")
                    }

                    Button(role: .destructive) {
                        DownloadManager.shared.deleteDownload(song.id)
                    } label: {
                        Label("删除已下载文件".localized, systemImage: "trash")
                    }
                } else {
                    Button {
                        DownloadManager.shared.downloadSong(song)
                    } label: {
                        Label("下载节目".localized, systemImage: "arrow.down.circle")
                    }
                }

                Divider()

                Button {
                    player.toggleLike(for: song)
                } label: {
                    Label((player.isLiked(song.id) ? "取消喜欢" : "喜欢此节目").localized,
                          systemImage: player.isLiked(song.id) ? "heart.slash" : "heart")
                }
            }
        }
    }
}
