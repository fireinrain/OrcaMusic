import SwiftUI
import os

// MARK: - Playlist Card

struct PlaylistCard: View {
    let playlist: APIPlaylist
    var isFocused: Bool = false
    var onSelect: (() -> Void)?
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @State private var isHovering = false
    @State private var hoverDebounceTask: Task<Void, Never>?
    @State private var isPlayHovering = false
    @State private var isLoadingSongs = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                // 封面底层：点击进入歌单详情
                Button {
                    onSelect?()
                } label: {
                    CachedAsyncCoverView(
                        urlString: playlist.displayCover,
                        placeholderIcon: "music.note.list",
                        targetSize: 170,
                        cornerRadius: 10
                    )
                    .frame(width: 170, height: 170)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(themeManager.accentColor, lineWidth: isFocused ? 2.5 : 0)
                    )
                }
                .buttonStyle(.plain)
                .shadow(
                    color: isFocused ? themeManager.accentColor.opacity(0.4) : .black.opacity(isHovering ? 0.20 : 0.08),
                    radius: isFocused ? 10 : 6,
                    y: isFocused ? 2 : 4
                )
                .scaleEffect((isHovering || isFocused) ? 1.03 : 1.0)

                // 悬停时或获得焦点时显示快捷播放按钮 (顶层独立 Button，点击仅播放歌曲)
                Button {
                    loadAndPlay()
                } label: {
                    ZStack {
                        Circle()
                            .fill(themeManager.accentColor)
                            .frame(width: 38, height: 38)
                            .shadow(color: .black.opacity(0.35), radius: 6, y: 3)

                        if isLoadingSongs {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Image(systemName: "play.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .offset(x: 1.5)
                        }
                    }
                    .scaleEffect(isPlayHovering ? 1.08 : 1.0)
                }
                .buttonStyle(.plain)
                .onHover { isHovered in
                    withAnimation(.easeInOut(duration: 0.1)) {
                        isPlayHovering = isHovered
                    }
                }
                .padding(10)
                .opacity((isHovering || isFocused) ? 1 : 0)
                .allowsHitTesting(isHovering || isFocused)
            }
            .animation(.easeInOut(duration: 0.15), value: isHovering)
            .onHover { hovering in
                hoverDebounceTask?.cancel()
                if hovering {
                    hoverDebounceTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 45_000_000) // 45ms
                        guard !Task.isCancelled else { return }
                        withAnimation(.easeInOut(duration: 0.15)) {
                            isHovering = true
                        }
                    }
                } else {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isHovering = false
                    }
                }
            }

            // 歌单标题与播放量：点击进入歌单详情
            Button {
                onSelect?()
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(playlist.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let count = playlist.playCount {
                        Text(formatCount(count) + " " + "次播放".localized)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .frame(width: 170)
    }

    private func loadAndPlay() {
        guard !isLoadingSongs else { return }
        isLoadingSongs = true
        Task {
            do {
                let songs = try await NetworkManager.shared.playlistTracks(id: playlist.id, limit: 50)
                if !songs.isEmpty {
                    player.playAll(songs)
                }
            } catch {
                AppLogger.ui.error("加载歌单失败: \(error.localizedDescription, privacy: .public)")
            }
            isLoadingSongs = false
        }
    }

    private func formatCount(_ count: Int) -> String {
        if count >= 100_000_000 { return String(format: "%.1f亿", Double(count) / 100_000_000) }
        if count >= 10_000 { return String(format: "%.1f万", Double(count) / 10_000) }
        return "\(count)"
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
            // Index / Play Icon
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

            // Cover
            SongCoverThumbnailView(song: song, size: 44)
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .padding(.trailing, 10)

            // Title & Artist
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

            if isHovered || player.isLiked(song.id) {
                Button {
                    player.toggleLike(for: song)
                } label: {
                    Image(systemName: player.isLiked(song.id) ? "heart.fill" : "heart")
                        .font(.system(size: 12))
                        .foregroundStyle(player.isLiked(song.id) ? themeManager.accentColor : .secondary)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 10)
            }

            Text(song.durationText)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.trailing, 4)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(
                    isFocused
                        ? themeManager.accentColor.opacity(0.14)
                        : (isHovered ? Color.primary.opacity(0.05) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(themeManager.accentColor, lineWidth: isFocused ? 1.5 : 0)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}

#Preview {
    HomeView()
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
}

// MARK: - 首页数据常驻内存缓存 (避免切出切进页面时重复发起网络请求与数据重绘)

@MainActor
final class HomeDataCache {
    static let shared = HomeDataCache()
    struct CachePayload {
        let banners: [APIBanner]
        let playlists: [APIPlaylist]
        let newSongs: [APISong]
        let timestamp: Date
    }
    private(set) var cachedData: CachePayload?

    var isFresh: Bool {
        guard let data = cachedData else { return false }
        return Date().timeIntervalSince(data.timestamp) < 300 // 5分钟新鲜期
    }

    func save(banners: [APIBanner], playlists: [APIPlaylist], newSongs: [APISong]) {
        cachedData = CachePayload(banners: banners, playlists: playlists, newSongs: newSongs, timestamp: Date())
    }
}
