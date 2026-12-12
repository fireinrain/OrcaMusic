//
//  PlayerManager+Crossfade.swift
//  glMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import AVFoundation
import os
import NeteaseCloudMusicAPI

extension PlayerManager {

    // MARK: - Crossfade Execution (交叉渐变实现)

    func triggerNaturalCrossfade() {
        guard let nextSong = getNextSong(), nextSong.id != currentSong?.id else { return }
        isCrossfading = true
        crossfadingTargetSong = nextSong
        AppLogger.playback.debug(
            "触发歌曲末尾交叉渐变: \(self.currentSong?.name ?? "", privacy: .private) -> \(nextSong.name, privacy: .private) (\(self.crossfadeDuration)s)"
        )

        crossfadeTask = Task { @MainActor [weak self] in
            guard let self = self else { return }

            // 准备下一首歌曲的 AVPlayerItem
            var nextItem: AVPlayerItem?
            var nextSpec: AudioQualitySpec?
            let targetQuality = self.soundQuality.rawValue
            let preloadedHitLyrics: [LyricLine]? = (self.preloadedSongId == nextSong.id) ? self.preloadedLyrics : nil

            if self.preloadedSongId == nextSong.id, let item = self.preloadedItem {
                nextItem = item
                nextSpec = self.preloadedAudioSpec
                self.preloadedItem = nil
                self.preloadedSongId = nil
                self.preloadedLyrics = nil
                self.preloadedAudioSpec = nil
            } else if let localURL = DownloadManager.shared.localAudioURL(for: nextSong.id) {
                nextItem = Self.makePlayerItem(url: localURL)
            } else if let cached = await StreamingCacheManager.shared.cachedAudio(
                for: nextSong.id,
                quality: targetQuality
            ) {
                nextItem = Self.makePlayerItem(url: cached.url)
                nextSpec = cached.spec
            } else {
                var (urlStr, spec) = (try? await NetworkManager.shared.songURLWithSpec(
                    id: nextSong.id,
                    level: targetQuality
                )) ?? (nil, nil)
                if (urlStr == nil || urlStr?.isEmpty == true), targetQuality != "standard" {
                    (urlStr, spec) = (try? await NetworkManager.shared.songURLWithSpec(
                        id: nextSong.id,
                        level: "standard"
                    )) ?? (nil, nil)
                }
                if let urlStr, let url = URL(string: urlStr) {
                    nextItem = Self.makePlayerItem(url: url)
                    nextSpec = spec
                }
            }

            guard let incomingItem = nextItem, self.isCrossfading, !Task.isCancelled else {
                self.isCrossfading = false
                self.crossfadingTargetSong = nil
                self.crossfadingTargetItem = nil
                return
            }

            // 初始化淡入播放器并挂载音频频谱监听探针（待就绪起播后再切换活跃频谱源）
            await AudioSpectrumManager.shared.attachTap(to: incomingItem, activateImmediately: false)
            guard self.isCrossfading, !Task.isCancelled else { return }

            self.fadePlayer.replaceCurrentItem(with: incomingItem)
            self.fadePlayer.volume = 0.0

            // 等待淡入新曲目就绪 (KVO 异步挂起响应，0ms 盲等)
            let isReady = await self.waitUntilReadyToPlay(incomingItem)
            guard isReady, self.isCrossfading, !Task.isCancelled else {
                if !isReady {
                    self.cancelCrossfade()
                }
                return
            }

            self.crossfadingTargetItem = incomingItem
            AudioSpectrumManager.shared.activateTap(for: incomingItem)
            self.fadePlayer.play()

            let steps = max(10, Int(self.crossfadeDuration * 20))
            let sleepMs = UInt64((self.crossfadeDuration / Double(steps)) * 1000)

            for step in 1...steps {
                try? await Task.sleep(nanoseconds: sleepMs * 1_000_000)
                guard self.isCrossfading, !Task.isCancelled else { return }
                let progress = Double(step) / Double(steps)
                self.player.volume = Float(max(0, (1.0 - progress) * self.volume))
                self.fadePlayer.volume = Float(min(self.volume, progress * self.volume))
            }

            self.finishCrossfade(
                to: nextSong,
                with: incomingItem,
                audioSpec: nextSpec,
                preloadedLyrics: preloadedHitLyrics
            )
        }
    }

    func completeCrossfadeImmediately() {
        guard isCrossfading, let targetSong = crossfadingTargetSong, let targetItem = crossfadingTargetItem else {
            cancelCrossfade()
            return
        }
        crossfadeTask?.cancel()
        crossfadeTask = nil
        fadePlayer.volume = Float(volume)
        player.volume = 0.0
        let hitLyrics = (preloadedSongId == targetSong.id) ? preloadedLyrics : nil
        let hitSpec = (preloadedSongId == targetSong.id) ? preloadedAudioSpec : nil
        finishCrossfade(to: targetSong, with: targetItem, audioSpec: hitSpec, preloadedLyrics: hitLyrics)
    }

    func finishCrossfade(
        to nextSong: APISong,
        with item: AVPlayerItem,
        audioSpec: AudioQualitySpec? = nil,
        preloadedLyrics hitLyrics: [LyricLine]? = nil
    ) {
        guard isCrossfading else { return }

        if SleepTimerManager.shared.activeOption == .endOfSong {
            cancelCrossfade()
            SleepTimerManager.shared.handleSongEnded()
            return
        }

        // 停止原主播放器
        player.pause()
        if let currentObs = timeObserver {
            player.removeTimeObserver(currentObs)
            timeObserver = nil
        }

        // 交换主次播放器
        let oldPlayer = player
        player = fadePlayer
        fadePlayer = oldPlayer

        fadePlayer.replaceCurrentItem(with: nil)
        fadePlayer.volume = 0.0
        player.volume = Float(volume)
        if player.timeControlStatus != .playing {
            player.play()
        }

        // 重新挂载监听
        setupTimeObserver()
        setupItemStatusObserver(for: item, songId: nextSong.id)
        AudioSpectrumManager.shared.activateTap(for: item)

        // 更新状态
        currentSong = nextSong
        currentAudioSpec = audioSpec
        let rawSeconds = player.currentTime().seconds
        let safeSeconds = rawSeconds.isFinite ? max(0, rawSeconds) : 0
        duration = Double(nextSong.durationMs) / 1000.0
        currentTime = safeSeconds
        currentSecond = Int(safeSeconds)
        sliderProgress = duration > 0 ? min(1, safeSeconds / duration) : 0
        nextShuffledIndex = nil
        if let idx = playlist.firstIndex(where: { $0.id == nextSong.id }) {
            currentIndex = idx
        }
        HistoryManager.shared.record(song: nextSong)
        userDefaults.set(nextSong.id, forKey: "last_played_song_id")
        let sessionId = UUID()
        self.currentSessionId = sessionId
        pendingSeekId = nil
        isPlaying = true
        updateNowPlaying()
        fetchArtwork(for: nextSong, sessionId: sessionId)

        // 歌词平滑接管
        currentLyricIndex = 0
        Task {
            await loadLyrics(for: nextSong.id, sessionId: sessionId, initialLyrics: hitLyrics)
        }

        isCrossfading = false
        crossfadeTask = nil
        crossfadingTargetSong = nil
        crossfadingTargetItem = nil
        AppLogger.playback.debug("交叉渐变平滑完成: \(nextSong.name, privacy: .private)")
    }

    func cancelCrossfade() {
        guard isCrossfading else { return } // 核心防线：未处于交叉渐变期，绝不触发任何破坏性操作与音量突变
        crossfadeTask?.cancel()
        crossfadeTask = nil
        crossfadingTargetSong = nil
        crossfadingTargetItem = nil
        fadePlayer.pause()
        fadePlayer.replaceCurrentItem(with: nil)
        fadePlayer.volume = 0.0
        player.volume = Float(volume)
        AudioSpectrumManager.shared.activateTap(for: player.currentItem)
        isCrossfading = false
    }

    func toggleCrossfade() {
        isCrossfadeEnabled.toggle()
    }
}
