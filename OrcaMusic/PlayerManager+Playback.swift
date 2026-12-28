//
//  PlayerManager+Playback.swift
//  OrcaMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import AVFoundation
import os
import NeteaseCloudMusicAPI

extension PlayerManager {

    // MARK: - Playback Controls

    func pause() {
        cancelCrossfade()
        currentPlaybackTask?.cancel()
        qualityReloadTask?.cancel()
        volumeFadeTask?.cancel()
        let targetVol = Float(volume * sleepFadeGain)
        isPlaying = false
        if player.timeControlStatus == .playing && player.volume > 0.05 {
            let startVol = player.volume
            volumeFadeTask = Task { @MainActor [weak self] in
                guard let self else { return }
                for step in 1...3 {
                    try? await Task.sleep(for: .milliseconds(5))
                    guard !Task.isCancelled, !self.isPlaying else { return }
                    self.player.volume = startVol * Float(3 - step) / 3.0
                }
                guard !Task.isCancelled, !self.isPlaying else { return }
                self.player.pause()
                self.player.volume = targetVol
            }
        } else {
            player.pause()
            player.volume = targetVol
        }
        updateNowPlaying()
    }

    func resume() {
        volumeFadeTask?.cancel()
        let targetVol = Float(volume * sleepFadeGain)
        player.volume = 0
        player.play()
        isPlaying = true
        updateNowPlaying()
        if targetVol > 0 {
            volumeFadeTask = Task { @MainActor [weak self] in
                guard let self else { return }
                for step in 1...4 {
                    try? await Task.sleep(for: .milliseconds(6))
                    guard !Task.isCancelled, self.isPlaying else { return }
                    self.player.volume = targetVol * Float(step) / 4.0
                }
                guard !Task.isCancelled, self.isPlaying else { return }
                self.player.volume = targetVol
            }
        } else {
            player.volume = 0
        }
    }

    func playOrResume() {
        if currentSong != nil {
            resume()
        } else if let first = playlist.first {
            play(first)
        }
    }

    func togglePlay() {
        if isPlaying {
            volumeFadeTask?.cancel()
            player.pause()
            player.volume = Float(volume * sleepFadeGain)
            isPlaying = false
            updateNowPlaying()
            return
        }

        if player.currentItem == nil || player.currentItem?.status == .failed, let song = currentSong {
            play(song)
            return
        }

        let atEnd: Bool = {
            if duration > 0 && currentTime >= duration - 0.5 { return true }
            if let item = player.currentItem {
                let d = item.duration.seconds
                if d.isFinite && d > 0 && item.currentTime().seconds >= d - 0.5 { return true }
            }
            return false
        }()

        if atEnd {
            resetPlaybackPosition()
            player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if !finished || self.player.currentItem?.status == .failed, let song = self.currentSong {
                        self.play(song)
                        return
                    }
                    self.resume()
                }
            }
            return
        }

        resume()
    }

    /// 播放过程中若因任务取消/切换竞态导致主播放器音量被留在 0，自动恢复实际音量
    func recoverSilentPlaybackIfNeeded() {
        guard isPlaying, !isCrossfading, sleepFadeGain > 0.05, volume > 0.001 else { return }
        let targetVol = Float(volume * sleepFadeGain)
        guard targetVol > 0.001,
              player.timeControlStatus == .playing,
              player.currentItem?.status == .readyToPlay,
              player.volume < 0.001 else { return }
        AppLogger.playback.warning("检测到播放进行中但音量为 0，自动恢复音量")
        volumeFadeTask?.cancel()
        player.volume = targetVol
    }

    /// 仅在当前会话与歌曲仍生效时恢复音量，避免旧任务覆盖新会话状态
    func restorePlayerVolumeIfActive(sessionId: UUID, songId: Int, targetVol: Float? = nil) {
        guard currentSessionId == sessionId, currentSong?.id == songId, !isCrossfading else { return }
        player.volume = targetVol ?? Float(volume * sleepFadeGain)
    }

    func next() {
        if isPersonalFM {
            fetchMoreFMSongsIfNeeded()
            let nextIndex = currentIndex + 1
            if nextIndex < playlist.count {
                currentIndex = nextIndex
                play(playlist[currentIndex])
            } else {
                nextStepTask?.cancel()
                nextStepTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let newSongs = try? await NetworkManager.shared.personalFm(),
                       !Task.isCancelled, self.isPersonalFM,
                       self.appendUniqueSongs(newSongs) > 0 {
                        let targetIdx = min(nextIndex, self.playlist.count - 1)
                        self.currentIndex = targetIdx
                        self.play(self.playlist[targetIdx])
                    }
                }
            }
            return
        }

        guard !playlist.isEmpty else { return }

        if isShuffled {
            let targetIdx: Int
            if playlist.count == 1 {
                targetIdx = 0
            } else if let cached = nextShuffledIndex, playlist.indices.contains(cached), cached != currentIndex {
                targetIdx = cached
            } else {
                targetIdx = pickRandomOtherIndex()
            }
            nextShuffledIndex = nil
            currentIndex = targetIdx
        } else {
            let nextIndex = currentIndex + 1
            currentIndex = (nextIndex >= 0 && nextIndex < playlist.count) ? nextIndex : 0
        }
        guard playlist.indices.contains(currentIndex) else { return }
        play(playlist[currentIndex])
    }

    func previous() {
        if currentTime > 3 {
            resetPlaybackPosition(seekToZero: true)
            updateNowPlaying()
            return
        }
        guard !playlist.isEmpty else { return }
        if isPersonalFM {
            if currentIndex > 0 {
                currentIndex -= 1
                play(playlist[currentIndex])
            } else {
                resetPlaybackPosition(seekToZero: true)
                updateNowPlaying()
            }
            return
        }
        let prevIndex = currentIndex - 1
        currentIndex = (prevIndex >= 0 && prevIndex < playlist.count) ? prevIndex : max(0, playlist.count - 1)
        guard playlist.indices.contains(currentIndex) else { return }
        play(playlist[currentIndex])
    }

    func toggleShuffle() {
        isShuffled.toggle()
        invalidatePreload()
    }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
        invalidatePreload()
    }

    // MARK: - 音质即时无缝切换重载

    func reloadCurrentSongWithNewQuality() async {
        guard let song = currentSong, song.id > 0 else { return }
        let sessionId = currentSessionId
        let targetQuality = soundQuality.rawValue
        invalidatePreload()
        let currentPos = currentTime
        isLoading = true

        do {
            guard let source = try await resolveAudioSource(
                songId: song.id,
                title: song.name,
                artist: song.displayArtist,
                quality: targetQuality,
                allowLocalDownload: false
            ) else {
                if currentSessionId == sessionId { isLoading = false }
                return
            }

            guard !Task.isCancelled, currentSessionId == sessionId, currentSong?.id == song.id else { return }
            self.currentAudioSpec = source.spec

            let item = Self.makePlayerItem(url: source.url)
            setupItemStatusObserver(for: item, songId: song.id)
            if MenuBarIconManager.shared.isAnimationEnabled {
                await AudioSpectrumManager.shared.attachTap(to: item)
            }
            guard !Task.isCancelled, currentSessionId == sessionId, currentSong?.id == song.id else {
                if currentSessionId == sessionId { isLoading = false }
                return
            }
            player.replaceCurrentItem(with: item)

            let isReady = await waitUntilReadyToPlay(item)
            guard isReady, !Task.isCancelled, currentSessionId == sessionId else {
                if currentSessionId == sessionId {
                    isLoading = false
                    restorePlayerVolumeIfActive(sessionId: sessionId, songId: song.id)
                }
                return
            }
            if currentPos > 0 {
                let targetTime = CMTime(seconds: currentPos, preferredTimescale: 44100)
                let tolerance = CMTime(value: 20, timescale: 1000)
                await player.seek(to: targetTime, toleranceBefore: tolerance, toleranceAfter: tolerance)
            }
            let targetVol = Float(volume * sleepFadeGain)
            if isPlaying && !Task.isCancelled && currentSessionId == sessionId {
                player.volume = targetVol
                player.play()
            } else {
                restorePlayerVolumeIfActive(sessionId: sessionId, songId: song.id, targetVol: targetVol)
            }
            isLoading = false
            updateNowPlaying()

            if source.shouldCacheRemote {
                let cachedSpec = source.spec
                Task {
                    await StreamingCacheManager.shared.cacheSongIfNeeded(
                        songId: song.id,
                        quality: targetQuality,
                        remoteURL: source.url,
                        audioSpec: cachedSpec
                    )
                }
            }
        } catch {
            AppLogger.playback.error("切换音质重新加载失败: \(error.localizedDescription, privacy: .public)")
            if currentSessionId == sessionId {
                isLoading = false
                restorePlayerVolumeIfActive(sessionId: sessionId, songId: song.id)
            }
        }
    }
}
