import SwiftUI

struct RadioTopProgramRow: View {
    let program: APIDJProgram
    let rank: Int
    let isPlaying: Bool
    var onPlay: (() -> Void)?

    @State private var isHovered = false

    var body: some View {
        let song = program.asAPISong

        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(rank <= 3 ? .pink : .secondary)
                .frame(width: 20, alignment: .center)

            ZStack {
                CachedAsyncCoverView(
                    urlString: program.displayCover ?? program.coverUrl?.httpsURL,
                    placeholderIcon: "music.note",
                    targetSize: 48,
                    cornerRadius: 6,
                    cancelOnDisappear: true,
                    fixedSize: true
                )

                if isHovered || isPlaying {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.black.opacity(0.45))
                        .frame(width: 48, height: 48)
                    Image(systemName: isPlaying ? "speaker.wave.3.fill" : "play.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(program.name)
                    .font(.system(size: 13, weight: isPlaying ? .semibold : .medium))
                    .foregroundStyle(isPlaying ? .pink : .primary)
                    .lineLimit(1)
                Text(program.radio?.name ?? program.djHost?.nickname ?? "广播电台".localized)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                Text(program.displayListenerCount)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text(program.durationText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }

            if let song {
                let showDownload = isHovered
                    || DownloadManager.shared.isDownloaded(song.id)
                    || DownloadManager.shared.isDownloading(song.id)
                DownloadButton(song: song)
                    .opacity(showDownload ? 1.0 : 0.0)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isHovered ? Color.primary.opacity(0.04) : (isPlaying ? Color.pink.opacity(0.06) : Color.clear))
        )
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onHover { isHovered = $0 }
        .onTapGesture { onPlay?() }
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
