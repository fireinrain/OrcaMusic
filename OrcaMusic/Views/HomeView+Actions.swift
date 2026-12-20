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
        Task { await player.loadAndPlayPlaylist(id: playlist.id) }
    }

    // MARK: - Banner Click Handling

    private enum BannerTarget {
        case song(Int), album(Int), playlist(Int), artist(Int)
    }

    func handleBannerClick(_ banner: APIBanner) {
        if let target = resolveBannerTarget(banner) {
            openBannerTarget(target)
        } else if let urlStr = banner.url, urlStr.hasPrefix("http"), let webURL = URL(string: urlStr) {
            NSWorkspace.shared.open(webURL)
        } else {
            AppLogger.ui.debug("未处理的 Banner: targetType=\(banner.targetType ?? -1), targetId=\(banner.targetId ?? -1)")
        }
    }

    private func resolveBannerTarget(_ banner: APIBanner) -> BannerTarget? {
        if let targetType = banner.targetType, let id = banner.targetId, id > 0 {
            switch targetType {
            case 1:    return .song(id)
            case 10:   return .album(id)
            case 1000: return .playlist(id)
            case 100:  return .artist(id)
            default:   break
            }
        }
        if let urlStr = banner.url, urlStr.hasPrefix("orpheus://") {
            let parts = urlStr.dropFirst("orpheus://".count).split(separator: "/")
            if parts.count >= 2, let id = Int(parts[1]) {
                switch parts[0] {
                case "song":     return .song(id)
                case "album":    return .album(id)
                case "playlist": return .playlist(id)
                case "artist":   return .artist(id)
                default:         break
                }
            }
        }
        if let id = banner.targetId, id > 0 {
            let title = banner.typeTitle ?? ""
            if title.contains("歌单") { return .playlist(id) }
            if title.contains("歌") || title.contains("单曲") { return .song(id) }
            if title.contains("碟") || title.contains("专辑") { return .album(id) }
        }
        return nil
    }

    private func openBannerTarget(_ target: BannerTarget) {
        switch target {
        case .song(let id):
            Task {
                do {
                    if let song = try await NetworkManager.shared.songDetail(ids: [id]).first {
                        player.play(song)
                    }
                } catch {
                    AppLogger.ui.error("加载 Banner 单曲失败: \(error.localizedDescription, privacy: .public)")
                }
            }
        case .album(let id):
            withAnimation(.easeInOut(duration: 0.22)) { selection = "album_\(id)" }
        case .playlist(let id):
            withAnimation(.easeInOut(duration: 0.22)) { selection = "playlist_\(id)" }
        case .artist(let id):
            withAnimation(.easeInOut(duration: 0.22)) { selection = "artist_\(id)" }
        }
    }
}
