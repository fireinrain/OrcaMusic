//
//  QueueHistoryRowView.swift
//  glMusic
//

import SwiftUI

// MARK: - Subview for Queue History Row

struct QueueHistoryRowView: View {
    let item: PlayHistoryItem
    var onRemove: () -> Void

    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @State private var isHovered = false

    private var song: APISong { item.song }

    var body: some View {
        let isCurrent = player.currentSong?.id == song.id

        HStack(spacing: 10) {
            // Status / Play indicator
            ZStack {
                if isCurrent {
                    Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "pause.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(themeManager.accentColor)
                } else if isHovered {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.primary)
                } else {
                    Image(systemName: "clock")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: 22)

            // Cover
            SongCoverThumbnailView(song: song, size: 32)
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 4))

            // Title & Artist
            VStack(alignment: .leading, spacing: 2) {
                Text(song.name)
                    .font(.system(size: 12, weight: isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? themeManager.accentColor : .primary)
                    .lineLimit(1)

                Text(song.displayArtist)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if isHovered {
                HStack(spacing: 4) {
                    DownloadButton(song: song, iconSize: 12)
                        .frame(width: 22, height: 22)

                    QueueRemoveButton(
                        action: onRemove,
                        tooltip: "从历史中移除".localized
                    )
                }
                .padding(.trailing, 2)
            } else {
                Text(item.relativeTimeText)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            isHovered
                ? Color.primary.opacity(0.06)
                : (isCurrent ? themeManager.tintColor : Color.clear),
            in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            if isHovered != hovering {
                isHovered = hovering
            }
        }
        .onTapGesture {
            player.play(song)
        }
        .contextMenu {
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
                Label("添加到播放列表".localized, systemImage: "text.badge.plus")
            }

            // MARK: - 添加到自建歌单
            AddToPlaylistMenu(song: song)

            Divider()

            Button(role: .destructive, action: onRemove) {
                Label("从历史中移除".localized, systemImage: "trash")
            }
        }
    }
}
