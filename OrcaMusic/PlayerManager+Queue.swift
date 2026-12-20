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

extension PlayerManager {

    // MARK: - Likes

    func isLiked(_ songId: Int) -> Bool {
        likedSongIds.contains(songId)
    }

    func toggleLike(for song: APISong) {
        let wasLiked = isLiked(song.id)
        if wasLiked { likedSongIds.remove(song.id) } else { likedSongIds.insert(song.id) }

        Task { @MainActor [weak self] in
            var succeeded = false
            do {
                succeeded = try await NetworkManager.shared.likeSong(id: song.id, like: !wasLiked)
            } catch {
                AppLogger.playback.error("点赞操作失败 (songId=\(song.id)): \(error.localizedDescription, privacy: .public)")
            }
            guard !succeeded, let self else { return }
            if wasLiked { self.likedSongIds.insert(song.id) } else { self.likedSongIds.remove(song.id) }
        }
    }

    func loadLikedSongs(uid: Int) async {
        do {
            likedSongIds = Set(try await NetworkManager.shared.likeList(uid: uid))
        } catch {
            AppLogger.playback.error("加载喜欢列表失败: \(error.localizedDescription, privacy: .public)")
        }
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

    // MARK: - Infinite Roaming & Personal FM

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

    func checkAndPrefetchInfiniteRoaming() {
        guard isInfiniteRoamingEnabled, !isPersonalFM, !isFetchingRoamingSongs,
              Date().timeIntervalSince(lastRoamingFetchTime) >= 15,
              let current = currentSong,
              playlist.count - (currentIndex + 1) <= 1 else { return }

        lastRoamingFetchTime = Date()
        isFetchingRoamingSongs = true
        let queueIds = Set(playlist.map(\.id))
        let playlistId = currentPlaylistId
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isFetchingRoamingSongs = false }
            let roamingSongs = await NetworkManager.shared.fetchInfiniteRoamingSongs(
                seedSong: current,
                playlistId: playlistId,
                excludeSongIds: queueIds
            )
            guard self.isInfiniteRoamingEnabled, !self.isPersonalFM else { return }
            self.appendUniqueSongs(roamingSongs)
        }
    }
}
