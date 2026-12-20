//
//  PlayerManager+Crossfade.swift
//  OrcaMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import AVFoundation
import os
import NeteaseCloudMusicAPI

extension PlayerManager {

    func triggerNaturalCrossfade() {
        guard let nextSong = getNextSong(), nextSong.id != currentSong?.id else { return }
        isCrossfading = true
        crossfadingTargetSong = nextSong
        AppLogger.playback.debug(
            "触发歌曲末尾交叉渐变: \(self.currentSong?.name ?? "", privacy: .private) -> \(nextSong.name, privacy: .private) (\(self.crossfadeDuration)s)"
        )

        crossfadeTask = Task { @MainActor [weak self] in
            guard let self else { return }

            var nextItem: AVPlayerItem?
            var nextSpec: AudioQualitySpec?
            let preloadedHitLyrics: [LyricLine]? = (self.preloadedSongId == nextSong.id) ? self.preloadedLyrics : nil

            if self.preloadedSongId == nextSong.id, let item = self.preloadedItem {
                nextItem = item
                nextSpec = self.preloadedAudioSpec
                self.preloadedItem = nil
                self.preloadedSongId = nil
                self.preloadedLyrics = nil
                self.preloadedAudioSpec = nil
            } else if let source = try? await self.resolveAudioSource(
                songId: nextSong.id,
                title: nextSong.name,
                artist: nextSong.displayArtist,
                quality: self.soundQuality.rawValue
            ) {
                nextItem = Self.makePlayerItem(url: source.url)
                nextSpec = source.spec
            }

            guard let incomingItem = nextItem, self.isCrossfading, !Task.isCancelled else {
                self.isCrossfading = false
                self.crossfadingTargetSong = nil
                self.crossfadingTargetItem = nil
                return
            }

            if MenuBarIconManager.shared.isAnimationEnabled {
                await AudioSpectrumManager.shared.attachTap(to: incomingItem, activateImmediately: false)
                guard self.isCrossfading, !Task.isCancelled else { return }
            }

            self.fadePlayer.replaceCurrentItem(with: incomingItem)
            self.fadePlayer.volume = 0.0

            let isReady = await self.waitUntilReadyToPlay(incomingItem)
            guard isReady, self.isCrossfading, !Task.isCancelled else {
                if !isReady { self.cancelCrossfade() }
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
                let targetVol = self.volume * self.sleepFadeGain
                self.player.volume = Float(max(0, (1.0 - progress) * targetVol))
                self.fadePlayer.volume = Float(min(targetVol, progress * targetVol))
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
        fadePlayer.volume = Float(volume * sleepFadeGain)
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

        player.pause()
        if let currentObs = timeObserver {
            player.removeTimeObserver(currentObs)
            timeObserver = nil
        }

        swap(&player, &fadePlayer)
        fadePlayer.replaceCurrentItem(with: nil)
        fadePlayer.volume = 0.0
        player.volume = Float(volume * sleepFadeGain)
        if player.timeControlStatus != .playing { player.play() }

        setupTimeObserver()
        setupItemStatusObserver(for: item, songId: nextSong.id)
        AudioSpectrumManager.shared.activateTap(for: item)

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

        currentLyricIndex = 0
        Task { await loadLyrics(for: nextSong.id, sessionId: sessionId, initialLyrics: hitLyrics) }

        isCrossfading = false
        crossfadeTask = nil
        crossfadingTargetSong = nil
        crossfadingTargetItem = nil
        AppLogger.playback.debug("交叉渐变平滑完成: \(nextSong.name, privacy: .private)")
    }

    func cancelCrossfade() {
        guard isCrossfading else { return }
        crossfadeTask?.cancel()
        crossfadeTask = nil
        crossfadingTargetSong = nil
        crossfadingTargetItem = nil
        fadePlayer.pause()
        fadePlayer.replaceCurrentItem(with: nil)
        fadePlayer.volume = 0.0
        player.volume = Float(volume * sleepFadeGain)
        AudioSpectrumManager.shared.activateTap(for: player.currentItem)
        isCrossfading = false
    }

    func toggleCrossfade() {
        isCrossfadeEnabled.toggle()
    }
}
