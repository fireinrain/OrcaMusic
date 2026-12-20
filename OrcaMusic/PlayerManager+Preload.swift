//
//  PlayerManager+Preload.swift
//  OrcaMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import AVFoundation
import os
import NeteaseCloudMusicAPI

extension PlayerManager {

    func resolveNextIndex() -> Int? {
        guard !playlist.isEmpty else { return nil }
        if repeatMode == .one {
            return playlist.indices.contains(currentIndex) ? currentIndex : 0
        }
        if isPersonalFM {
            let nextIdx = currentIndex + 1
            return nextIdx < playlist.count ? nextIdx : nil
        }
        if isShuffled {
            if playlist.count == 1 { return 0 }
            if let cached = nextShuffledIndex, playlist.indices.contains(cached), cached != currentIndex {
                return cached
            }
            let picked = pickRandomOtherIndex()
            nextShuffledIndex = picked
            return picked
        }
        return (currentIndex + 1) % playlist.count
    }

    func getNextSong() -> APISong? {
        guard let nextIdx = resolveNextIndex(), playlist.indices.contains(nextIdx) else { return nil }
        return playlist[nextIdx]
    }

    func triggerPreloadNextSongIfNeeded() {
        if isPersonalFM {
            fetchMoreFMSongsIfNeeded()
        } else if isInfiniteRoamingEnabled {
            checkAndPrefetchInfiniteRoaming()
        }

        guard let nextSong = getNextSong(), nextSong.id != currentSong?.id else { return }
        if preloadedSongId == nextSong.id || preloadingTask != nil { return }

        let requestId = UUID()
        preloadRequestId = requestId
        preloadingTask = Task { [weak self] in
            await self?.preloadSong(nextSong, requestId: requestId)
        }
    }

    func preloadSong(_ song: APISong, requestId: UUID) async {
        async let sourceTask = try? resolveAudioSource(
            songId: song.id,
            title: song.name,
            artist: song.displayArtist,
            quality: soundQuality.rawValue
        )
        async let lyricsTask = LyricsService.shared.fetchLyrics(for: song.id)

        let (source, fetchedLyrics) = await (sourceTask, lyricsTask)
        let targetItem = source.map { Self.makePlayerItem(url: $0.url) }

        // 预加载阶段提前挂载频谱探针（不抢占当前活跃源），彻底消除切歌时的轨道加载延迟
        if let item = targetItem, MenuBarIconManager.shared.isAnimationEnabled {
            await AudioSpectrumManager.shared.attachTap(to: item, activateImmediately: false)
        }

        guard let item = targetItem else {
            if self.preloadRequestId == requestId {
                self.preloadedSongId = song.id
                self.preloadingTask = nil
            }
            return
        }

        if !Task.isCancelled,
           self.preloadRequestId == requestId,
           self.getNextSong()?.id == song.id,
           self.currentSong?.id != song.id {
            self.preloadedSongId = song.id
            self.preloadedItem = item
            self.preloadedLyrics = fetchedLyrics
            self.preloadedAudioSpec = source?.spec
            AppLogger.playback.debug("下一首音频与歌词预加载就绪: songId=\(song.id) title=\(song.name, privacy: .private)")
        }
        if self.preloadRequestId == requestId {
            self.preloadingTask = nil
        }
    }

    func invalidatePreload() {
        if isCrossfading { cancelCrossfade() }
        preloadRequestId = UUID()
        preloadingTask?.cancel()
        preloadingTask = nil
        preloadedSongId = nil
        preloadedItem = nil
        preloadedLyrics = nil
        preloadedAudioSpec = nil
        nextShuffledIndex = nil
    }
}
