//
//  PlayerManager+Queue.swift
//  glMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import AVFoundation
import os
import NeteaseCloudMusicAPI

extension PlayerManager {

    // MARK: - Likes

    func isLiked(_ songId: Int) -> Bool {
        likedSongIds.contains(songId)
    }

    func toggleLike(for song: APISong) {
        let currentlyLiked = isLiked(song.id)
        if currentlyLiked {
            likedSongIds.remove(song.id)
        } else {
            likedSongIds.insert(song.id)
        }

        Task {
            do {
                let success = try await NetworkManager.shared.likeSong(id: song.id, like: !currentlyLiked)
                if !success {
                    // 回滚
                    await MainActor.run {
                        if currentlyLiked {
                            self.likedSongIds.insert(song.id)
                        } else {
                            self.likedSongIds.remove(song.id)
                        }
                    }
                }
            } catch {
                AppLogger.playback.error("点赞操作失败 (songId=\(song.id)): \(error.localizedDescription, privacy: .public)")
                await MainActor.run {
                    if currentlyLiked {
                        self.likedSongIds.insert(song.id)
                    } else {
                        self.likedSongIds.remove(song.id)
                    }
                }
            }
        }
    }

    func loadLikedSongs(uid: Int) async {
        do {
            let ids = try await NetworkManager.shared.likeList(uid: uid)
            likedSongIds = Set(ids)
        } catch {
            AppLogger.playback.error("加载喜欢列表失败: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Queue Management

    func addToPlaylist(_ song: APISong) {
        if !playlist.contains(where: { $0.id == song.id }) {
            let wasEmptyOrSingle = playlist.count <= 1
            playlist.append(song)
            // 保护机制：若列表已有 >=2 首歌，追加至末尾绝不影响当前播放曲目与紧邻的下一首，无需中断预加载与淡变
            if wasEmptyOrSingle {
                invalidatePreload()
            }
        }
    }

    func playNext(_ song: APISong) {
        if let idx = playlist.firstIndex(where: { $0.id == song.id }) {
            if idx == currentIndex {
                return
            }
            playlist.remove(at: idx)
            if idx < currentIndex {
                currentIndex -= 1
            }
        }
        let insertIdx = min(max(0, currentIndex + 1), playlist.count)
        playlist.insert(song, at: insertIdx)
        invalidatePreload()
    }

    func removeFromPlaylist(at index: Int) {
        guard index >= 0 && index < playlist.count else { return }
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
        guard fromIndex >= 0 && fromIndex < playlist.count,
              toIndex >= 0 && toIndex < playlist.count,
              fromIndex != toIndex else { return }
        let song = playlist.remove(at: fromIndex)
        playlist.insert(song, at: toIndex)
        if let current = currentSong, let newIdx = playlist.firstIndex(where: { $0.id == current.id }) {
            currentIndex = newIdx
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

    func clearQueue() {
        if let current = currentSong {
            playlist = [current]
            currentIndex = 0
        } else {
            playlist.removeAll()
            currentIndex = -1
        }
        invalidatePreload()
    }

    func clearPlaylist() {
        currentSessionId = UUID()
        playlist.removeAll()
        currentIndex = -1
        pause()
        player.replaceCurrentItem(with: nil)
        currentSong = nil
        currentArtwork = nil
        currentBlurredArtwork = nil
        currentAudioSpec = nil
        lyrics = []
        currentLyricIndex = 0
        currentTime = 0
        currentSecond = 0
        sliderProgress = 0
        duration = 0
        invalidatePreload()
        updateNowPlaying()
    }

    // MARK: - Infinite Roaming & Personal FM Operations (心动模式与私人 FM 操作)

    func toggleInfiniteRoaming() {
        isInfiniteRoamingEnabled.toggle()
        userDefaults.set(isInfiniteRoamingEnabled, forKey: "isInfiniteRoamingEnabled")
        if isInfiniteRoamingEnabled && !isPersonalFM {
            checkAndPrefetchInfiniteRoaming()
        }
    }

    func startPersonalFM() {
        isPersonalFM = true
        currentPlaylistId = nil
        repeatMode = .off
        isShuffled = false
        isLoading = true

        Task { @MainActor [weak self] in
            guard let self = self else { return }
            do {
                let fmSongs = try await NetworkManager.shared.personalFm()
                guard self.isPersonalFM else { return }
                guard !fmSongs.isEmpty else {
                    self.isLoading = false
                    return
                }
                self.playlist = fmSongs
                self.currentIndex = 0
                self.play(fmSongs[0])
            } catch {
                AppLogger.playback.error("加载私人 FM 失败: \(error.localizedDescription, privacy: .public)")
                self.isLoading = false
            }
        }
    }

    func togglePersonalFM() {
        if isPersonalFM {
            togglePlay()
        } else {
            startPersonalFM()
        }
    }

    func trashCurrentFMSong() {
        guard let song = currentSong else { return }
        Task {
            _ = try? await NetworkManager.shared.fmTrash(id: song.id)
        }
        next()
    }

    func fetchMoreFMSongsIfNeeded() {
        guard isPersonalFM, !isFetchingFMSongs else { return }
        // 关键防线：至少间隔 15 秒冷却时间，彻底杜绝重复网络请求风暴与 CPU 飙高
        guard Date().timeIntervalSince(lastFmFetchTime) >= 15 else { return }

        let remaining = playlist.count - (currentIndex + 1)
        if remaining <= 1 {
            lastFmFetchTime = Date()
            isFetchingFMSongs = true
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                defer { self.isFetchingFMSongs = false }
                do {
                    let newSongs = try await NetworkManager.shared.personalFm()
                    guard self.isPersonalFM else { return }
                    let existingIds = Set(self.playlist.map(\.id))
                    let uniqueNew = newSongs.filter { !existingIds.contains($0.id) }
                    if !uniqueNew.isEmpty {
                        self.playlist.append(contentsOf: uniqueNew)
                    }
                } catch {
                    AppLogger.playback.warning("预加载私人 FM 失败: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    func checkAndPrefetchInfiniteRoaming() {
        guard isInfiniteRoamingEnabled, !isPersonalFM, !isFetchingRoamingSongs else { return }
        guard Date().timeIntervalSince(lastRoamingFetchTime) >= 15 else { return }
        guard let current = currentSong else { return }

        let remaining = playlist.count - (currentIndex + 1)
        if remaining <= 1 {
            lastRoamingFetchTime = Date()
            isFetchingRoamingSongs = true
            let queueIds = Set(playlist.map(\.id))
            let playlistId = currentPlaylistId
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                defer { self.isFetchingRoamingSongs = false }
                let roamingSongs = await NetworkManager.shared.fetchInfiniteRoamingSongs(
                    seedSong: current,
                    playlistId: playlistId,
                    excludeSongIds: queueIds
                )
                guard self.isInfiniteRoamingEnabled, !self.isPersonalFM else { return }
                if !roamingSongs.isEmpty {
                    let existing = Set(self.playlist.map(\.id))
                    let toAdd = roamingSongs.filter { !existing.contains($0.id) }
                    if !toAdd.isEmpty {
                        self.playlist.append(contentsOf: toAdd)
                    }
                }
            }
        }
    }
}
