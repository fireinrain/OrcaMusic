//
//  RadioProgramRow.swift
//  OrcaMusic
//
//  Created by go love on 10/31/26.
//

import SwiftUI

struct RadioProgramRow: View {
    let program: APIDJProgram
    let index: Int
    let isPlaying: Bool
    var onPlay: (() -> Void)?

    @Environment(PlayerManager.self) private var player
    @State private var isHovered = false

    var body: some View {
        let song = program.asAPISong

        HStack(spacing: 0) {
            ZStack {
                if isPlaying {
                    Image(systemName: "speaker.wave.3.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.pink)
                } else if isHovered {
                    Button { onPlay?() } label: {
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

            Text(program.displayListenerCount)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 120, alignment: .leading)

            Text(program.durationText)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 70, alignment: .trailing)

            HStack(spacing: 10) {
                if let song {
                    let isDownloadActive = DownloadManager.shared.isDownloaded(song.id)
                        || DownloadManager.shared.isDownloading(song.id)
                    DownloadButton(song: song)
                        .opacity(isHovered || isDownloadActive ? 1.0 : 0.0)

                    let liked = player.isLiked(song.id)
                    Button { player.toggleLike(for: song) } label: {
                        Image(systemName: liked ? "heart.fill" : "heart")
                            .font(.system(size: 13))
                            .foregroundStyle(liked ? .pink : .secondary)
                    }
                    .buttonStyle(.plain)
                    .opacity(isHovered || liked ? 1.0 : 0.0)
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
        .onHover { if isHovered != $0 { isHovered = $0 } }
        .contextMenu {
            if let song {
                SongContextMenuContent(
                    song: song,
                    includeAddToPlaylist: false,
                    addToQueueLabel: "添加到待播列表",
                    downloadLabel: "下载节目",
                    likeLabel: "喜欢此节目"
                )
            }
        }
    }
}
