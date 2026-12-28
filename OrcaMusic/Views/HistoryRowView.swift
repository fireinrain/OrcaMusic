import SwiftUI

struct HistoryRowView: View {
    let item: PlayHistoryItem
    let index: Int
    var onPlay: () -> Void
    var onRemove: () -> Void

    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.songTableWidth) private var tableWidth
    @State private var isHovered = false
    @FocusState private var isKeyboardFocused: Bool
    @State private var hoverDebounceTask: Task<Void, Never>?

    private var song: APISong { item.song }

    var body: some View {
        let isCurrent = player.currentSong?.id == song.id
        let isLiked = player.isLiked(song.id)
        let isDownloaded = DownloadManager.shared.downloadedSongIds.contains(song.id)
        let isDownloading = DownloadManager.shared.isDownloading(song.id)
        let showActions = isHovered || isLiked || isDownloaded || isDownloading

        let cols = SongTableLayout.columns(totalWidth: tableWidth > 0 ? tableWidth : 900, horizontalPadding: 28, trailingWidth: 250)
        HStack(spacing: 0) {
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
                            .font(.system(size: 13, weight: isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? themeManager.accentColor : .primary)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .focused($isKeyboardFocused)
                    .focusEffectDisabled()

                    SongQualityBadge(song: song)

                    HStack(spacing: 6) {
                        DownloadButton(song: song, iconSize: 11, hasContextMenu: false)
                    }
                    .opacity(showActions ? 1 : 0)
                    .allowsHitTesting(showActions)
                    .focusable(false)
                }
            }
            .frame(width: cols.title, alignment: .leading)

            SongArtistCell(song: song)
                .focusable(false)
                .frame(width: cols.artist, alignment: .leading)

            SongAlbumCell(song: song)
                .focusable(false)
                .frame(width: cols.album, alignment: .leading)

            SongLikeCell(song: song)
                .focusable(false)

            HStack(spacing: 6) {
                Text(item.relativeTimeText)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                if item.playCount > 1 {
                    Text("\(item.playCount)x")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(themeManager.accentColor)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(themeManager.accentColor.opacity(0.12), in: Capsule())
                        .help(String(format: "已听过 %d 次".localized, item.playCount))
                }
            }
            .frame(width: 120, alignment: .leading)

            HStack(spacing: 8) {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help("从历史中移除".localized)
                .opacity(isHovered ? 1 : 0)
                .allowsHitTesting(isHovered)

                Text(song.durationText)
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
            .frame(width: 60, alignment: .trailing)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 6)
        .frame(height: 48)
        .background(
            isHovered ? Color.primary.opacity(0.04)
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
            onPlay()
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
        .onTapGesture(perform: onPlay)
        .contextMenu {
            SongContextMenuContent(
                song: song,
                includeDeleteDownload: false,
                destructiveActionTitle: "从历史中移除",
                onDestructiveAction: onRemove
            )
        }
        .frame(height: 48)
    }
}

#Preview {
    HistoryView()
        .frame(width: 1200)
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
}
