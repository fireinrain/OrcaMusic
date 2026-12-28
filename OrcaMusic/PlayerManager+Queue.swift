//
//  PlayerManager+Queue.swift
//  OrcaMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import AVFoundation
import os
import NeteaseCloudMusicAPI

/// 未登录红心的本地存储（整首歌存下来，喜欢页离线也能显示/播放）
enum LocalLikedSongsStore {
    static let storageKey = "local_liked_songs"

    private static var fileURL: URL {
        AppPaths.appSupportFile("local_liked_songs.json")
    }

    static func load(from defaults: UserDefaults) -> [APISong] {
        // 优先从 Application Support JSON 文件读取（与历史记录/本地歌单一致，不受 cfprefsd 异步刷新影响）
        if !AppPaths.isRunningTests,
           let data = try? Data(contentsOf: fileURL),
           let songs = try? JSONDecoder().decode([APISong].self, from: data) {
            return songs
        }
        guard let data = defaults.data(forKey: storageKey),
              let songs = try? JSONDecoder().decode([APISong].self, from: data) else { return [] }
        return songs
    }

    static func save(_ songs: [APISong], to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(songs) else { return }
        if !AppPaths.isRunningTests {
            try? data.write(to: fileURL, options: .atomic)
        } else {
            defaults.set(data, forKey: storageKey)
        }
    }
}

extension PlayerManager {

    // MARK: - Likes

    func isLiked(_ songId: Int) -> Bool {
        likedSongIds.contains(songId)
    }

    func toggleLike(for song: APISong) {
        let wasLiked = isLiked(song.id)

        // 未登录真实账号（游客 cookie 不算）：先存本地，登录后由 loadLikedSongs 同步
        guard isAccountLoggedIn else {
            if wasLiked {
                likedSongIds.remove(song.id)
                localLikedSongs.removeAll { $0.id == song.id }
            } else {
                likedSongIds.insert(song.id)
                localLikedSongs.removeAll { $0.id == song.id }
                localLikedSongs.insert(song, at: 0)
            }
            LocalLikedSongsStore.save(localLikedSongs, to: userDefaults)
            return
        }

        if wasLiked { likedSongIds.remove(song.id) } else { likedSongIds.insert(song.id) }

        Task { @MainActor [weak self] in
            var succeeded = false
            do {
                succeeded = try await NetworkManager.shared.likeSong(id: song.id, like: !wasLiked)
            } catch {
                AppLogger.playback.error("点赞操作失败 (songId=\(song.id)): \(error.localizedDescription, privacy: .public)")
            }
            guard let self else { return }
            if succeeded {
                // 云端已生效，本地待同步里就不用再留了
                if self.localLikedSongs.contains(where: { $0.id == song.id }) {
                    self.localLikedSongs.removeAll { $0.id == song.id }
                    LocalLikedSongsStore.save(self.localLikedSongs, to: self.userDefaults)
                }
            } else if wasLiked {
                self.likedSongIds.insert(song.id)
            } else {
                // 云端没成功就落本地待同步，红心不丢
                self.likedSongIds.insert(song.id)
                self.localLikedSongs.removeAll { $0.id == song.id }
                self.localLikedSongs.insert(song, at: 0)
                LocalLikedSongsStore.save(self.localLikedSongs, to: self.userDefaults)
            }
        }
    }

    func loadLikedSongs(uid: Int) async {
        isAccountLoggedIn = true
        do {
            var cloudIds = Set(try await NetworkManager.shared.likeList(uid: uid))
            // 把未登录时本地点的红心同步上去，但保留本地副本，退出登录后依然可见不丢失
            let pending = localLikedSongs.filter { !cloudIds.contains($0.id) }
            for song in pending {
                if let ok = try? await NetworkManager.shared.likeSong(id: song.id, like: true), ok {
                    cloudIds.insert(song.id)
                }
            }
            likedSongIds = cloudIds.union(localLikedSongs.map(\.id))
        } catch {
            AppLogger.playback.error("加载喜欢列表失败: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// 将已拉取到的云端「我喜欢的音乐」完整列表缓存到本地，退出登录后依然保留不归零
    func cacheSyncedLikedSongs(_ songs: [APISong]) {
        guard !songs.isEmpty else { return }
        var seen = Set<Int>()
        let deduped = songs.filter { seen.insert($0.id).inserted }
        localLikedSongs = deduped
        LocalLikedSongsStore.save(deduped, to: userDefaults)
        likedSongIds = likedSongIds.union(seen)
    }

    /// 本地存的旧歌没有音质字段，拉一次详情补上并存回，歌名后的音质标签才显示
    func backfillLocalLikedQuality() async {
        let missing = localLikedSongs.filter { $0.qualityLabel == nil }
        guard !missing.isEmpty,
              let details = try? await NetworkManager.shared.songDetail(ids: missing.map(\.id)) else { return }
        let byId = Dictionary(details.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var changed = false
        localLikedSongs = localLikedSongs.map { song in
            guard song.qualityLabel == nil, let detail = byId[song.id], detail.qualityLabel != nil else { return song }
            changed = true
            var updated = song
            updated.hiResTier = detail.hiResTier
            updated.losslessTier = detail.losslessTier
            updated.highTier = detail.highTier
            return updated
        }
        if changed { LocalLikedSongsStore.save(localLikedSongs, to: userDefaults) }
    }

    /// 退出登录后红心状态回到本地待同步的那批
    func restoreLocalLikedIds() {
        isAccountLoggedIn = false
        likedSongIds = Set(localLikedSongs.map(\.id))
    }

    // MARK: - Queue Management

    func addToPlaylist(_ song: APISong) {
        guard !playlist.contains(where: { $0.id == song.id }) else { return }
        let wasEmptyOrSingle = playlist.count <= 1
        playlist.append(song)
        if wasEmptyOrSingle { invalidatePreload() }
    }

    func playNext(_ song: APISong) {
        if let idx = playlist.firstIndex(where: { $0.id == song.id }) {
            if idx == currentIndex { return }
            playlist.remove(at: idx)
            if idx < currentIndex { currentIndex -= 1 }
        }
        let insertIdx = min(max(0, currentIndex + 1), playlist.count)
        playlist.insert(song, at: insertIdx)
        invalidatePreload()
    }

    func removeFromPlaylist(at index: Int) {
        guard playlist.indices.contains(index) else { return }
        playlist.remove(at: index)
        invalidatePreload()
        if index < currentIndex {
            currentIndex -= 1
        } else if index == currentIndex {
            if !playlist.isEmpty {
                currentIndex = min(currentIndex, playlist.count - 1)
                play(playlist[currentIndex])
            } else {
                pause()
                currentSong = nil
                currentIndex = -1
                updateNowPlaying()
            }
        }
    }

    func removeFromPlaylist(song: APISong) {
        if let idx = playlist.firstIndex(where: { $0.id == song.id }) {
            removeFromPlaylist(at: idx)
        }
    }

    func movePlaylistSong(fromIndex: Int, toIndex: Int) {
        guard playlist.indices.contains(fromIndex),
              playlist.indices.contains(toIndex),
              fromIndex != toIndex else { return }
        let song = playlist.remove(at: fromIndex)
        playlist.insert(song, at: toIndex)
        // O(1) 同步调整 currentIndex
        if currentIndex == fromIndex {
            currentIndex = toIndex
        } else if fromIndex < currentIndex && toIndex >= currentIndex {
            currentIndex -= 1
        } else if fromIndex > currentIndex && toIndex <= currentIndex {
            currentIndex += 1
        }
        invalidatePreload()
    }

    func moveSongToTop(_ song: APISong) {
        guard let idx = playlist.firstIndex(where: { $0.id == song.id }), idx > 0 else { return }
        movePlaylistSong(fromIndex: idx, toIndex: 0)
    }

    func moveSongToBottom(_ song: APISong) {
        guard let idx = playlist.firstIndex(where: { $0.id == song.id }), idx < playlist.count - 1 else { return }
        movePlaylistSong(fromIndex: idx, toIndex: playlist.count - 1)
    }

    func clearPlaylist() {
        currentSessionId = UUID()
        playlist.removeAll()
        currentIndex = -1
        pause()
        player.replaceCurrentItem(with: nil)
        currentSong = nil
        currentArtwork = nil
        currentAudioSpec = nil
        lyrics = []
        resetPlaybackPosition()
        duration = 0
        invalidatePreload()
        updateNowPlaying()
    }

    // MARK: - Personal FM

    func startPersonalFM() {
        isPersonalFM = true
        currentPlaylistId = nil
        repeatMode = .off
        isShuffled = false
        isLoading = true

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let fmSongs = try await NetworkManager.shared.personalFm()
                guard self.isPersonalFM else { return }
                guard !fmSongs.isEmpty else { self.isLoading = false; return }
                self.playlist = fmSongs
                self.currentIndex = 0
                self.play(fmSongs[0])
            } catch {
                AppLogger.playback.error("加载私人 FM 失败: \(error.localizedDescription, privacy: .public)")
                self.isLoading = false
            }
        }
    }

    func trashCurrentFMSong() {
        guard let song = currentSong else { return }
        Task { _ = try? await NetworkManager.shared.fmTrash(id: song.id) }
        next()
    }

    func fetchMoreFMSongsIfNeeded() {
        guard isPersonalFM, !isFetchingFMSongs,
              Date().timeIntervalSince(lastFmFetchTime) >= 15,
              playlist.count - (currentIndex + 1) <= 1 else { return }

        lastFmFetchTime = Date()
        isFetchingFMSongs = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isFetchingFMSongs = false }
            do {
                let newSongs = try await NetworkManager.shared.personalFm()
                guard self.isPersonalFM else { return }
                self.appendUniqueSongs(newSongs)
            } catch {
                AppLogger.playback.warning("预加载私人 FM 失败: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

}
