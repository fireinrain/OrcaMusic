//
//  PlayerManager+Preload.swift
//  glMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import AVFoundation
import os
import NeteaseCloudMusicAPI

extension PlayerManager {

    // MARK: - Preloading Engine (下一首音频毫秒级预加载)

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
            if let cached = nextShuffledIndex,
               playlist.indices.contains(cached),
               cached != currentIndex {
                return cached
            }
            let otherIndices = playlist.indices.filter { $0 != currentIndex }
            let picked = otherIndices.randomElement() ?? 0
            nextShuffledIndex = picked
            return picked
        } else {
            return (currentIndex + 1) % playlist.count
        }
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
            guard let self = self else { return }
            await self.preloadSong(nextSong, requestId: requestId)
        }
    }

    func preloadSong(_ song: APISong, requestId: UUID) async {
        var targetItem: AVPlayerItem?
        var targetSpec: AudioQualitySpec?

        // 预取音频直链（依次检查：离线下载 -> 本地流媒体磁盘缓存 -> 异步直链解析）
        if let localURL = DownloadManager.shared.localAudioURL(for: song.id) {
            targetItem = Self.makePlayerItem(url: localURL)
        } else if let cached = await StreamingCacheManager.shared.cachedAudio(
            for: song.id,
            quality: soundQuality.rawValue
        ) {
            targetItem = Self.makePlayerItem(url: cached.url)
            targetSpec = cached.spec
        } else if song.id > 0 {
            do {
                var (urlStr, spec) = try await NetworkManager.shared.songURLWithSpec(
                    id: song.id,
                    level: soundQuality.rawValue
                )
                if (urlStr == nil || urlStr?.isEmpty == true), soundQuality != .standard {
                    (urlStr, spec) = try await NetworkManager.shared.songURLWithSpec(id: song.id, level: "standard")
                }
                if let finalUrl = urlStr, let url = URL(string: finalUrl) {
                    targetItem = Self.makePlayerItem(url: url)
                    targetSpec = spec
                }
            } catch {
                AppLogger.playback.debug("预解析下一首直链异常: \(error.localizedDescription, privacy: .public)")
            }
        }

        // 预取歌词并解析
        var targetLyrics: [LyricLine]?
        if let localLrc = DownloadManager.shared.localLyrics(for: song.id) {
            let localTrans = DownloadManager.shared.localTranslation(for: song.id)
            targetLyrics = LyricsService.shared.parseLyrics(yrc: nil, lrc: localLrc, translation: localTrans)
        } else if song.id > 0 {
            if let resp = try? await NetworkManager.shared.lyrics(id: song.id) {
                targetLyrics = LyricsService.shared.parseLyrics(
                    yrc: resp.yrc?.lyric,
                    lrc: resp.lrc?.lyric,
                    translation: resp.tlyric?.lyric
                )
            }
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
            self.preloadedLyrics = targetLyrics
            self.preloadedAudioSpec = targetSpec
            AppLogger.playback.debug("下一首音频与歌词预加载就绪: songId=\(song.id) title=\(song.name, privacy: .private)")
        }
        if self.preloadRequestId == requestId {
            self.preloadingTask = nil
        }
    }

    func invalidatePreload() {
        if isCrossfading {
            cancelCrossfade()
        }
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
