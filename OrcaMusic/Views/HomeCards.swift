import SwiftUI

// MARK: - Playlist Card (复用通用 SquareMediaCard)

struct PlaylistCard: View {
    let playlist: APIPlaylist
    var isFocused: Bool = false
    var onSelect: (() -> Void)?
    @Environment(PlayerManager.self) private var player

    var body: some View {
        SquareMediaCard(
            coverURL: playlist.displayCover,
            placeholderIcon: "music.note.list",
            targetSize: 170,
            fixedWidth: 170,
            isFocused: isFocused,
            hoverDelayMs: 150,
            onSelect: onSelect,
            onPlay: { await player.loadAndPlayPlaylist(id: playlist.id) }
        ) {
            VStack(alignment: .leading, spacing: 3) {
                Text(playlist.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let count = playlist.playCount {
                    Text(SharedFormatters.playCount(count) + " " + "次播放".localized)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - New Song Row

struct NewSongRow: View {
    let song: APISong
    let index: Int
    var isFocused: Bool = false
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @State private var isHovered = false

    var body: some View {
        let isCurrent = player.currentSong?.id == song.id

        HStack(spacing: 0) {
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
                    Text("\(index)")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 28)

            SongCoverThumbnailView(song: song, size: 44)
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .padding(.trailing, 10)

            VStack(alignment: .leading, spacing: 3) {
                Text(song.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isCurrent ? themeManager.accentColor : .primary)
                    .lineLimit(1)

                Text(song.displayArtist)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            NewSongLikeButton(song: song, isHovered: isHovered)
                .padding(.trailing, 10)

            Text(song.durationText)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.trailing, 4)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isFocused ? themeManager.accentColor.opacity(0.14) : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(themeManager.accentColor, lineWidth: isFocused ? 1.5 : 0)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}

/// 新歌行内的点赞按钮独立订阅喜欢状态，避免一次收藏导致整个新歌网格重算。
private struct NewSongLikeButton: View {
    let song: APISong
    let isHovered: Bool
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        let liked = player.isLiked(song.id)
        if isHovered || liked {
            Button { player.toggleLike(for: song) } label: {
                Image(systemName: liked ? "heart.fill" : "heart")
                    .font(.system(size: 12))
                    .foregroundStyle(liked ? themeManager.accentColor : .secondary)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - 首页数据常驻内存缓存

@MainActor
enum HomeDataCache {
    struct Payload {
        let banners: [APIBanner]
        let playlists: [APIPlaylist]
        let newSongs: [APISong]
        let artists: [APIArtistDetail]
        let albums: [APIAlbumDetail]
    }
    static let store = TimedMemoryCache<Payload>(ttl: 300)
}
