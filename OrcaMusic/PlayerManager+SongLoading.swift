//
//  PlayerManager+SongLoading.swift
//  OrcaMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import AVFoundation
import os
import NeteaseCloudMusicAPI

extension PlayerManager {

    struct ResolvedAudioSource {
        let url: URL
        let spec: AudioQualitySpec?
        let shouldCacheRemote: Bool
    }

    /// 统一音频源解析：本地已下载 -> 流媒体磁盘缓存 -> 网络直链（含 standard 回退与试听隔离）
    func resolveAudioSource(
        songId: Int,
        title: String? = nil,
        artist: String? = nil,
        quality: String,
        allowLocalDownload: Bool = true
    ) async throws -> ResolvedAudioSource? {
        if allowLocalDownload, let localURL = DownloadManager.shared.localAudioURL(for: songId) {
            return ResolvedAudioSource(url: localURL, spec: nil, shouldCacheRemote: false)
        }
        if let cached = await StreamingCacheManager.shared.cachedAudio(for: songId, quality: quality) {
            return ResolvedAudioSource(url: cached.url, spec: cached.spec, shouldCacheRemote: false)
        }
        guard songId > 0 else { return nil }

        var (urlStr, audioSpec) = try await NetworkManager.shared.songURLWithSpec(
            id: songId,
            level: quality,
            title: title,
            artist: artist
        )
        if (urlStr == nil || urlStr?.isEmpty == true || audioSpec.isTrial), quality != "standard" {
            let trialUrl = urlStr
            let trialSpec = audioSpec
            (urlStr, audioSpec) = try await NetworkManager.shared.songURLWithSpec(
                id: songId,
                level: "standard",
                title: title,
                artist: artist
            )
            // standard 也没拿到完整版时，保留原来的试听链接兜底
            if (urlStr == nil || urlStr?.isEmpty == true), let trialUrl, !trialUrl.isEmpty {
                urlStr = trialUrl
                audioSpec = trialSpec
            }
        }
        guard let finalUrl = urlStr, !finalUrl.isEmpty, let url = URL(string: finalUrl) else {
            return nil
        }
        // 30s 试听片段禁止写入磁盘缓存，防止登录后或换源后继续命中旧试听文件
        return ResolvedAudioSource(url: url, spec: audioSpec, shouldCacheRemote: !audioSpec.isTrial)
    }

    // MARK: - Play Song

    func play(_ song: APISong) {
        cancelCrossfade()
        qualityReloadTask?.cancel()
        volumeFadeTask?.cancel()
        failureSkipTask?.cancel()
        pendingSeekId = nil
        let sessionId = UUID()
        self.currentSessionId = sessionId

        currentSong = song
        currentAudioSpec = nil
        duration = Double(song.durationMs) / 1000.0
        resetPlaybackPosition()
        isLoading = true
        nextShuffledIndex = nil

        let initialPreloadedLyrics: [LyricLine]? = (preloadedSongId == song.id) ? preloadedLyrics : nil
        if preloadedSongId == song.id { preloadedLyrics = nil }

        if let idx = playlist.firstIndex(where: { $0.id == song.id }) {
            currentIndex = idx
        } else {
            isPersonalFM = false
            currentPlaylistId = nil
            playlist.append(song)
            currentIndex = playlist.count - 1
        }

        HistoryManager.shared.record(song: song)
        userDefaults.set(song.id, forKey: "last_played_song_id")

        Task { await StreamingCacheManager.shared.cancelAllCaching(except: song.id) }

        updateNowPlaying()
        fetchArtwork(for: song, sessionId: sessionId)

        currentPlaybackTask?.cancel()
        currentPlaybackTask = Task {
            async let playTask: Void = loadAndPlay(songId: song.id, sessionId: sessionId)
            async let lyricTask: Void = loadLyrics(
                for: song.id,
                sessionId: sessionId,
                initialLyrics: initialPreloadedLyrics
            )
            _ = await (playTask, lyricTask)
        }
    }

    static func makePlayerItem(url: URL) -> AVPlayerItem {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 2.0
        item.canUseNetworkResourcesForLiveStreamingWhilePaused = true
        return item
    }

    func playAll(_ songs: [APISong], from index: Int = 0, playlistId: Int? = nil) {
        isPersonalFM = false
        currentPlaylistId = playlistId
        guard !songs.isEmpty else { return }
        playlist = songs
        let targetIndex = songs.indices.contains(index) ? index : 0
        currentIndex = targetIndex
        play(songs[targetIndex])
    }

    func seek(to time: TimeInterval) {
        cancelCrossfade()
        let clampedTime = min(max(time, 0), duration)
        currentTime = clampedTime
        currentSecond = Int(clampedTime)
        sliderProgress = duration > 0 ? clampedTime / duration : 0
        synchronizeLyricPosition(at: clampedTime)

        let seekId = UUID()
        pendingSeekId = seekId
        let targetTime = CMTime(seconds: clampedTime, preferredTimescale: 44100)
        let tolerance = CMTime(value: 20, timescale: 1000)
        player.seek(to: targetTime, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] finished in
            Task { @MainActor [weak self] in
                guard let self, self.pendingSeekId == seekId else { return }
                self.pendingSeekId = nil
                guard finished else { return }
                let actualTime = self.player.currentTime().seconds
                guard actualTime.isFinite else { return }
                self.currentTime = actualTime
                self.currentSecond = Int(actualTime)
                self.synchronizeLyricPosition(at: actualTime)
            }
        }
        updateNowPlaying()
        if duration > 15 && (duration - currentTime) > 15 {
            invalidatePreload()
        }
    }

    func synchronizeLyricPosition(at time: TimeInterval) {
        guard !lyrics.isEmpty else {
            currentLyricIndex = 0
            return
        }
        currentLyricIndex = LyricsService.shared.findLyricIndex(at: time, in: lyrics, currentIndex: currentLyricIndex)
    }

    func setupItemStatusObserver(for item: AVPlayerItem, songId: Int) {
        itemStatusObserver?.invalidate()
        removeItemNotificationObservers()
        itemStatusObserver = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if observedItem.status == .readyToPlay {
                    let actualDuration = observedItem.duration.seconds
                    if actualDuration.isFinite && actualDuration > 0 {
                        self.duration = actualDuration
                        self.updateNowPlaying()
                    }
                } else if observedItem.status == .failed {
                    let errMsg = observedItem.error?.localizedDescription ?? "未知错误"
                    AppLogger.playback.error("音频加载失败 (songId: \(songId)): \(errMsg, privacy: .private)")
                    self.isPlaying = false
                    self.isLoading = false
                    self.updateNowPlaying()
                    self.handlePlaybackFailure(for: songId)
                }
            }
        }

        let failedToken = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification,
            object: item,
            queue: .main
        ) { [weak self, weak item] notification in
            Task { @MainActor [weak self] in
                guard let self, let item, self.player.currentItem === item, self.currentSong?.id == songId else { return }
                let errMsg = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
                    ?? item.error?.localizedDescription
                    ?? "未知错误"
                AppLogger.playback.error("音频播放中断 (songId: \(songId)): \(errMsg, privacy: .private)")
                self.isPlaying = false
                self.isLoading = false
                self.updateNowPlaying()
                self.handlePlaybackFailure(for: songId)
            }
        }
        let stalledToken = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.playbackStalledNotification,
            object: item,
            queue: .main
        ) { [weak self, weak item] _ in
            Task { @MainActor [weak self] in
                guard let self, let item, self.player.currentItem === item, self.currentSong?.id == songId else { return }
                AppLogger.playback.warning("音频缓冲不足，播放暂时卡顿，等待自动恢复 (songId: \(songId))")
            }
        }
        itemNotificationTokens = [failedToken, stalledToken]
    }

    func handlePlaybackFailure(for songId: Int) {
        let now = Date()
        if now.timeIntervalSince(lastFailureHandledAt) < 1.0 {
            return
        }
        lastFailureHandledAt = now
        failureConsecutiveCount += 1
        guard failureConsecutiveCount <= 3, playlist.count > 1 else {
            failureConsecutiveCount = 0
            return
        }
        failureSkipTask?.cancel()
        failureSkipTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard let self, !Task.isCancelled, self.currentSong?.id == songId, !self.isPlaying else { return }
            AppLogger.playback.warning("歌曲播放异常，自动跳至下一首 (songId: \(songId))")
            self.next()
        }
    }

    /// 异步等待音频项达到可播放就绪状态（基于 OSAllocatedUnfairLock + KVO，安全无 UB）
    func waitUntilReadyToPlay(_ item: AVPlayerItem) async -> Bool {
        if item.status == .readyToPlay { return true }
        if item.status == .failed { return false }

        struct WaiterState: @unchecked Sendable {
            var observation: NSKeyValueObservation?
            var continuation: CheckedContinuation<Bool, Never>?
            var isDone = false
            var result = false
        }
        let state = OSAllocatedUnfairLock(initialState: WaiterState())

        let finish: @Sendable (Bool) -> Void = { value in
            let cont: CheckedContinuation<Bool, Never>? = state.withLock { st in
                guard !st.isDone else { return nil }
                st.isDone = true
                st.result = value
                st.observation?.invalidate()
                st.observation = nil
                let c = st.continuation
                st.continuation = nil
                return c
            }
            cont?.resume(returning: value)
        }

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let earlyResult: Bool? = state.withLock { st in
                    if st.isDone { return st.result }
                    st.continuation = continuation
                    return nil
                }
                if let earlyResult {
                    continuation.resume(returning: earlyResult)
                    return
                }
                let obs = item.observe(\.status, options: [.new]) { observedItem, _ in
                    if observedItem.status == .readyToPlay { finish(true) }
                    else if observedItem.status == .failed { finish(false) }
                }
                state.withLock { st in
                    if st.isDone { obs.invalidate() } else { st.observation = obs }
                }
                if item.status == .readyToPlay { finish(true) }
                else if item.status == .failed { finish(false) }
            }
        } onCancel: {
            finish(false)
        }
    }

    /// 平滑切换音频项目：微淡出后立即换轨起播；音频探针在换轨前挂载，避免播放中异步修改 audioMix
    func smoothlyTransitionToItem(
        _ item: AVPlayerItem,
        forSongId songId: Int,
        sessionId: UUID? = nil
    ) async {
        let activeSession = sessionId ?? currentSessionId
        let targetVol = Float(volume * sleepFadeGain)
        guard currentSessionId == activeSession, currentSong?.id == songId, !Task.isCancelled else { return }

        if (player.timeControlStatus == .playing || player.rate > 0) && player.volume > 0.02 {
            let startVol = player.volume
            for step in 1...5 {
                player.volume = startVol * Float(5 - step) / 5.0
                try? await Task.sleep(for: .milliseconds(4))
                guard !Task.isCancelled, currentSessionId == activeSession, currentSong?.id == songId else {
                    restorePlayerVolumeIfActive(sessionId: activeSession, songId: songId)
                    return
                }
            }
        }

        player.volume = 0
        player.pause()
        guard currentSessionId == activeSession, currentSong?.id == songId, !Task.isCancelled else {
            restorePlayerVolumeIfActive(sessionId: activeSession, songId: songId)
            return
        }

        setupItemStatusObserver(for: item, songId: songId)

        // 先挂载音频探针，再替换当前项，避免播放开始后才异步写入 audioMix 导致偶发无声
        if MenuBarIconManager.shared.isAnimationEnabled {
            await AudioSpectrumManager.shared.attachTap(to: item)
        }
        guard currentSessionId == activeSession, currentSong?.id == songId, !Task.isCancelled else {
            restorePlayerVolumeIfActive(sessionId: activeSession, songId: songId)
            return
        }

        player.replaceCurrentItem(with: item)

        let isReady = await waitUntilReadyToPlay(item)
        guard isReady, currentSessionId == activeSession, currentSong?.id == songId, !Task.isCancelled else {
            if currentSessionId == activeSession && currentSong?.id == songId {
                if !isReady { isLoading = false }
                restorePlayerVolumeIfActive(sessionId: activeSession, songId: songId, targetVol: targetVol)
            }
            return
        }

        player.volume = targetVol
        player.play()
        isPlaying = true
        isLoading = false
        failureConsecutiveCount = 0
        updateNowPlaying()
    }

    func loadAndPlay(songId: Int, sessionId: UUID) async {
        // 0. 优先命中预加载缓冲池
        if preloadedSongId == songId, let item = preloadedItem {
            AppLogger.playback.debug("命中预加载缓冲池: \(self.currentSong?.name ?? "", privacy: .private) (ID: \(songId))")
            self.currentAudioSpec = self.preloadedAudioSpec
            self.preloadedSongId = nil
            self.preloadedItem = nil
            self.preloadedAudioSpec = nil
            guard self.currentSessionId == sessionId else { return }
            await smoothlyTransitionToItem(item, forSongId: songId, sessionId: sessionId)
            return
        }

        let targetQuality = soundQuality.rawValue
        let songTitle = currentSong?.id == songId ? currentSong?.name : nil
        let songArtist = currentSong?.id == songId ? currentSong?.displayArtist : nil
        do {
            guard let source = try await resolveAudioSource(
                songId: songId,
                title: songTitle,
                artist: songArtist,
                quality: targetQuality
            ) else {
                guard self.currentSessionId == sessionId else { return }
                isPlaying = false
                isLoading = false
                updateNowPlaying()
                handlePlaybackFailure(for: songId)
                return
            }

            guard self.currentSessionId == sessionId && currentSong?.id == songId else { return }
            self.currentAudioSpec = source.spec

            let item = Self.makePlayerItem(url: source.url)
            await smoothlyTransitionToItem(item, forSongId: songId, sessionId: sessionId)

            if source.shouldCacheRemote {
                let specToCache = source.spec
                Task {
                    await StreamingCacheManager.shared.cacheSongIfNeeded(
                        songId: songId,
                        quality: targetQuality,
                        remoteURL: source.url,
                        audioSpec: specToCache
                    )
                }
            }
        } catch {
            guard self.currentSessionId == sessionId else { return }
            AppLogger.playback.error("播放失败 (songId=\(songId)): \(error.localizedDescription, privacy: .public)")
            isLoading = false
            updateNowPlaying()
            handlePlaybackFailure(for: songId)
        }
    }

    // MARK: - Lyrics Loading

    func loadLyrics(for songId: Int, sessionId: UUID? = nil, initialLyrics: [LyricLine]? = nil) async {
        if let initialLyrics, !initialLyrics.isEmpty {
            if let sessionId, self.currentSessionId != sessionId { return }
            self.lyrics = initialLyrics
            self.synchronizeLyricPosition(at: self.currentTime)
            self.isLoadingLyrics = false
            return
        }

        isLoadingLyrics = true
        lyrics = []
        currentLyricIndex = 0

        let fetched = await LyricsService.shared.fetchLyrics(for: songId)
        if let sessionId, self.currentSessionId != sessionId { return }
        self.lyrics = fetched
        self.synchronizeLyricPosition(at: self.currentTime)
        self.isLoadingLyrics = false
    }
}
