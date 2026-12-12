import SwiftUI
import os

extension HomeView {
    // MARK: - Keyboard Navigation (方向键与回车流畅切换与滚动)

    enum FocusDirection {
        case left, right, upward, down
    }

    func moveFocus(direction: FocusDirection) -> KeyPress.Result {
        guard let current = focusedId else {
            if !banners.isEmpty {
                focusedId = "banner_0"
                return .handled
            } else if !playlists.isEmpty {
                focusedId = "playlist_0"
                return .handled
            } else if !newSongs.isEmpty {
                focusedId = "song_0"
                return .handled
            }
            return .ignored
        }

        if current.hasPrefix("banner_") {
            guard let idx = Int(current.replacingOccurrences(of: "banner_", with: "")) else { return .ignored }
            return moveFocusFromBanner(idx, direction: direction)
        } else if current.hasPrefix("playlist_") {
            guard let idx = Int(current.replacingOccurrences(of: "playlist_", with: "")) else { return .ignored }
            return moveFocusFromPlaylist(idx, direction: direction)
        } else if current.hasPrefix("song_") {
            guard let idx = Int(current.replacingOccurrences(of: "song_", with: "")) else { return .ignored }
            return moveFocusFromSong(idx, direction: direction)
        }

        return .ignored
    }

    private func moveFocusFromBanner(_ idx: Int, direction: FocusDirection) -> KeyPress.Result {
        switch direction {
        case .right:
            if idx + 1 < banners.count {
                focusedId = "banner_\(idx + 1)"
                return .handled
            }
        case .left:
            if idx - 1 >= 0 {
                focusedId = "banner_\(idx - 1)"
                return .handled
            }
        case .down:
            if !playlists.isEmpty {
                let targetIdx = min(idx, playlists.count - 1)
                focusedId = "playlist_\(targetIdx)"
                return .handled
            } else if !newSongs.isEmpty {
                focusedId = "song_0"
                return .handled
            }
        case .upward:
            return .ignored
        }
        return .ignored
    }

    private func moveFocusFromPlaylist(_ idx: Int, direction: FocusDirection) -> KeyPress.Result {
        switch direction {
        case .right:
            if idx + 1 < playlists.count {
                focusedId = "playlist_\(idx + 1)"
                return .handled
            }
        case .left:
            if idx - 1 >= 0 {
                focusedId = "playlist_\(idx - 1)"
                return .handled
            }
        case .upward:
            if !banners.isEmpty {
                let targetIdx = min(idx, banners.count - 1)
                focusedId = "banner_\(targetIdx)"
                return .handled
            }
        case .down:
            if !newSongs.isEmpty {
                let targetIdx = min(idx % 2, min(newSongs.count - 1, 11))
                focusedId = "song_\(targetIdx)"
                return .handled
            }
        }
        return .ignored
    }

    private func moveFocusFromSong(_ idx: Int, direction: FocusDirection) -> KeyPress.Result {
        let maxSongs = min(newSongs.count, 12)
        switch direction {
        case .right:
            if idx % 2 == 0 && idx + 1 < maxSongs {
                focusedId = "song_\(idx + 1)"
                return .handled
            }
        case .left:
            if idx % 2 == 1 {
                focusedId = "song_\(idx - 1)"
                return .handled
            }
        case .upward:
            if idx - 2 >= 0 {
                focusedId = "song_\(idx - 2)"
                return .handled
            } else if !playlists.isEmpty {
                focusedId = "playlist_0"
                return .handled
            }
        case .down:
            if idx + 2 < maxSongs {
                focusedId = "song_\(idx + 2)"
                return .handled
            }
        }
        return .ignored
    }

    func activateFocusedItem(playOnly: Bool) -> KeyPress.Result {
        guard let current = focusedId else { return .ignored }

        if current.hasPrefix("banner_") {
            if let idx = Int(current.replacingOccurrences(of: "banner_", with: "")),
               idx >= 0 && idx < banners.count {
                handleBannerClick(banners[idx])
                return .handled
            }
        } else if current.hasPrefix("playlist_") {
            if let idx = Int(current.replacingOccurrences(of: "playlist_", with: "")),
               idx >= 0 && idx < playlists.count {
                let playlist = playlists[idx]
                if playOnly {
                    playPlaylist(playlist)
                } else {
                    selection = "playlist_\(playlist.id)"
                }
                return .handled
            }
        } else if current.hasPrefix("song_") {
            if let idx = Int(current.replacingOccurrences(of: "song_", with: "")),
               idx >= 0 && idx < min(newSongs.count, 12) {
                let song = newSongs[idx]
                if playOnly && player.currentSong?.id == song.id {
                    player.togglePlay()
                } else {
                    player.play(song)
                }
                return .handled
            }
        }
        return .ignored
    }

    func playPlaylist(_ playlist: APIPlaylist) {
        Task {
            do {
                let songs = try await NetworkManager.shared.playlistTracks(id: playlist.id, limit: 50)
                if !songs.isEmpty {
                    await MainActor.run {
                        player.playAll(songs)
                    }
                }
            } catch {
                AppLogger.ui.error("加载歌单失败: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Banner Click Handling

    func handleBannerClick(_ banner: APIBanner) {
        if handleTargetTypeBanner(banner) { return }
        if let urlStr = banner.url, !urlStr.isEmpty, handleBannerURL(urlStr) { return }
        handleFallbackBanner(banner)
    }

    private func handleTargetTypeBanner(_ banner: APIBanner) -> Bool {
        guard let targetType = banner.targetType, let targetId = banner.targetId, targetId > 0 else {
            return false
        }

        switch targetType {
        case 1:
            Task {
                do {
                    let songs = try await NetworkManager.shared.songDetail(ids: [targetId])
                    if let song = songs.first {
                        await MainActor.run { player.play(song) }
                    }
                } catch {
                    AppLogger.ui.error("加载 Banner 单曲失败: \(error.localizedDescription, privacy: .public)")
                }
            }
            return true
        case 10:
            withAnimation(.easeInOut(duration: 0.22)) { selection = "album_\(targetId)" }
            return true
        case 1000:
            withAnimation(.easeInOut(duration: 0.22)) { selection = "playlist_\(targetId)" }
            return true
        case 100:
            withAnimation(.easeInOut(duration: 0.22)) { selection = "artist_\(targetId)" }
            return true
        default:
            return false
        }
    }

    private func handleBannerURL(_ urlStr: String) -> Bool {
        if urlStr.hasPrefix("http://") || urlStr.hasPrefix("https://") {
            if let webURL = URL(string: urlStr) {
                NSWorkspace.shared.open(webURL)
            }
            return true
        }

        if urlStr.hasPrefix("orpheus://") {
            let stripped = urlStr.replacingOccurrences(of: "orpheus://", with: "")
            let parts = stripped.split(separator: "/")
            if parts.count >= 2, let targetId = Int(parts[1]) {
                let type = String(parts[0])
                switch type {
                case "song":
                    Task {
                        if let song = (try? await NetworkManager.shared.songDetail(ids: [targetId]))?.first {
                            await MainActor.run { player.play(song) }
                        }
                    }
                    return true
                case "album":
                    withAnimation(.easeInOut(duration: 0.22)) { selection = "album_\(targetId)" }
                    return true
                case "playlist":
                    withAnimation(.easeInOut(duration: 0.22)) { selection = "playlist_\(targetId)" }
                    return true
                case "artist":
                    withAnimation(.easeInOut(duration: 0.22)) { selection = "artist_\(targetId)" }
                    return true
                default:
                    break
                }
            }
        }
        return false
    }

    private func handleFallbackBanner(_ banner: APIBanner) {
        guard let targetId = banner.targetId, targetId > 0 else { return }
        let title = banner.typeTitle ?? ""
        if title.contains("歌") || title.contains("单曲") {
            Task {
                if let song = (try? await NetworkManager.shared.songDetail(ids: [targetId]))?.first {
                    await MainActor.run { player.play(song) }
                }
            }
        } else if title.contains("碟") || title.contains("专辑") {
            withAnimation(.easeInOut(duration: 0.22)) { selection = "album_\(targetId)" }
        } else if title.contains("歌单") {
            withAnimation(.easeInOut(duration: 0.22)) { selection = "playlist_\(targetId)" }
        } else {
            AppLogger.ui.debug("未处理的 Banner: targetType=\(banner.targetType ?? -1), targetId=\(targetId), title=\(title, privacy: .private)")
        }
    }
}
