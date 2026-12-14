import SwiftUI

// MARK: - Official Playlist Card (独立 Equatable Cell，复用通用 SquareMediaCard)

struct OfficialPlaylistCard: View, Equatable {
    let playlist: APIPlaylist
    var onSelect: (() -> Void)?
    var onPlay: (() -> Void)?

    static func == (lhs: OfficialPlaylistCard, rhs: OfficialPlaylistCard) -> Bool {
        lhs.playlist.id == rhs.playlist.id &&
        lhs.playlist.name == rhs.playlist.name &&
        lhs.playlist.displayCover == rhs.playlist.displayCover &&
        lhs.playlist.playCount == rhs.playlist.playCount
    }

    var body: some View {
        SquareMediaCard(
            coverURL: playlist.displayCover,
            placeholderIcon: "music.note.list",
            targetSize: 200,
            fixedWidth: nil,
            playCountBadge: playlist.playCount,
            hoverDelayMs: 120,
            onSelect: onSelect,
            onPlay: onPlay.map { action in { action() } }
        ) {
            Text(playlist.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 38, maxHeight: 38, alignment: .topLeading)
        }
    }
}
