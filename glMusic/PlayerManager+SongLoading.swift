//
//  PlayerManager+SongLoading.swift
//  glMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import AVFoundation
import os
import NeteaseCloudMusicAPI

extension PlayerManager {

    // MARK: - Play Song

    func play(_ song: APISong) {
        cancelCrossfade()
        qualityReloadTask?.cancel()
        volumeFadeTask?.cancel()
        pendingSeekId = nil
        let sessionId = UUID()
        self.currentSessionId = sessionId

        currentSong = song
        currentAudioSpec = nil
        duration = Double(song.durationMs) / 1000.0
        currentTime = 0
        currentSecond = 0
        sliderProgress = 0
        currentLyricIndex = 0
        isLoading = true
        nextShuffledIndex = nil

        // 在 loadAndPlay 清空预加载槽位前先提取预加载歌词，确保命中预加载时无需重拉网络
        let initialPreloadedLyrics: [LyricLine]? = (preloadedSongId == song.id) ? preloadedLyrics : nil
        if preloadedSongId == song.id {
            preloadedLyrics = nil
        }

        // Update playlist
        if let idx = playlist.firstIndex(where: { $0.id == song.id }) {
            currentIndex = idx
        } else {
            // 点播外部新歌曲时退出私人 FM 模式与单歌单绑定
            isPersonalFM = false
            currentPlaylistId = nil
            playlist.append(song)
            currentIndex = playlist.count - 1
        }

        // 自动记录到播放历史
        HistoryManager.shared.record(song: song)

        // Save last played
        userDefaults.set(song.id, forKey: "last_played_song_id")

        // 切歌时，取消旧歌曲的流媒体后台缓存任务，释放全部带宽与 I/O 给当前起播歌曲
        Task {
            await StreamingCacheManager.shared.cancelAllCaching(except: song.id)
        }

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
        let asset = AVURLAsset(
            url: url,
            options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]
        )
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
        if songs.indices.contains(targetIndex) {
            play(songs[targetIndex])
        }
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
        let requestedTime = clampedTime
        let targetTime = CMTime(seconds: requestedTime, preferredTimescale: 44100)
        let tolerance = CMTime(value: 20, timescale: 1000)
        player.seek(
            to: targetTime,
            toleranceBefore: tolerance,
            toleranceAfter: tolerance
        ) { [weak self] finished in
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
        currentLyricIndex = LyricsService.shared.findLyricIndex(
            at: time,
            in: lyrics,
            currentIndex: currentLyricIndex
        )
    }

    func setupItemStatusObserver(for item: AVPlayerItem, songId: Int) {
        itemStatusObserver = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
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
    }

    func handlePlaybackFailure(for songId: Int) {
        failureConsecutiveCount += 1
        guard failureConsecutiveCount <= 3, playlist.count > 1 else {
            failureConsecutiveCount = 0
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            if self.currentSong?.id == songId && !self.isPlaying {
                AppLogger.playback.warning("歌曲播放异常，自动跳至下一首 (songId: \(songId))")
                self.next()
            }
        }
    }

    /// 异步等待音频项达到可播放就绪状态（基于 KVO 异步挂起响应，0ms 盲等，0 CPU 唤醒）
    func waitUntilReadyToPlay(_ item: AVPlayerItem) async -> Bool {
        if item.status == .readyToPlay { return true }
        if item.status == .failed { return false }

        nonisolated final class WaiterBox: @unchecked Sendable {
            var observation: NSKeyValueObservation?
            var continuation: CheckedContinuation<Bool, Never>?
            var isDone = false
            var resultValue = false
            var lock = os_unfair_lock()

            nonisolated func setContinuation(_ cont: CheckedContinuation<Bool, Never>) {
                os_unfair_lock_lock(&lock)
                if isDone {
                    let result = resultValue
                    os_unfair_lock_unlock(&lock)
                    cont.resume(returning: result)
                    return
                }
                continuation = cont
                os_unfair_lock_unlock(&lock)
            }

            nonisolated func finish(with result: Bool) {
                os_unfair_lock_lock(&lock)
                guard !isDone else {
                    os_unfair_lock_unlock(&lock)
                    return
                }
                isDone = true
                resultValue = result
                observation?.invalidate()
                observation = nil
                let cont = continuation
                continuation = nil
                os_unfair_lock_unlock(&lock)
                cont?.resume(returning: result)
            }
        }

        let box = WaiterBox()

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                box.setContinuation(continuation)
                box.observation = item.observe(\.status, options: [.new]) { observedItem, _ in
                    if observedItem.status == .readyToPlay {
                        box.finish(with: true)
                    } else if observedItem.status == .failed {
                        box.finish(with: false)
                    }
                }

                // 注册监听后的二次状态快速检查，杜绝竞态条件
                if item.status == .readyToPlay {
                    box.finish(with: true)
                } else if item.status == .failed {
                    box.finish(with: false)
                }
            }
        } onCancel: {
            box.finish(with: false)
        }
    }

    /// 平滑切换音频项目：切轨前微淡出，挂载频谱探针与监听后换轨起播
    func smoothlyTransitionToItem(
        _ item: AVPlayerItem,
        forSongId songId: Int,
        sessionId: UUID? = nil
    ) async {
        let activeSession = sessionId ?? currentSessionId
        guard currentSessionId == activeSession, currentSong?.id == songId, !Task.isCancelled else { return }

        // 1. 若当前正在发声，在 20ms 内快速平滑降至 0 音量并暂停旧音频
        if (player.timeControlStatus == .playing || player.rate > 0) && player.volume > 0.02 {
            let startVol = player.volume
            let fadeOutSteps = 5
            for step in 1...fadeOutSteps {
                let factor = Float(fadeOutSteps - step) / Float(fadeOutSteps)
                player.volume = startVol * factor
                try? await Task.sleep(for: .milliseconds(4))
                guard !Task.isCancelled, currentSessionId == activeSession else {
                    player.volume = Float(volume)
                    return
                }
            }
        }

        // 确保无论先前处于何种播放状态，切轨前必须保证处于 0 音量静音与暂停状态
        player.volume = 0
        player.pause()

        guard currentSessionId == activeSession, currentSong?.id == songId, !Task.isCancelled else { return }

        // 2. 挂载新项目状态监听与音频频谱探针，并载入播放器
        setupItemStatusObserver(for: item, songId: songId)
        await AudioSpectrumManager.shared.attachTap(to: item)
        guard currentSessionId == activeSession, currentSong?.id == songId, !Task.isCancelled else { return }
        player.replaceCurrentItem(with: item)

        // 4. 等待新音频准备就绪 (基于 KVO 异步挂起响应，0ms 盲等，0 CPU 占用)
        let isReady = await waitUntilReadyToPlay(item)
        guard isReady, currentSessionId == activeSession, currentSong?.id == songId, !Task.isCancelled else {
            if !isReady && currentSessionId == activeSession && currentSong?.id == songId {
                isLoading = false
            }
            return
        }

        // 5. 设置音量并起播 (0 爆音、0 杂波冲击声卡 DAC)
        player.volume = Float(volume)
        player.play()
        isPlaying = true
        isLoading = false
        failureConsecutiveCount = 0
        updateNowPlaying()
    }

    func loadAndPlay(songId: Int, sessionId: UUID) async {
        // 0. 优先命中预加载缓冲池：达成 0ms 瞬间换轨与无缝起播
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

        // 1. 优先检查本地是否已下载：支持完全离线播放、0 秒缓冲与无损本地解码
        if let localURL = DownloadManager.shared.localAudioURL(for: songId) {
            AppLogger.playback.debug("播放本地已下载音频: \(self.currentSong?.name ?? "", privacy: .private) -> \(localURL.lastPathComponent, privacy: .private)")
            guard self.currentSessionId == sessionId && currentSong?.id == songId else { return }
            let item = Self.makePlayerItem(url: localURL)
            await smoothlyTransitionToItem(item, forSongId: songId, sessionId: sessionId)
            return
        }

        // 2. 检查本地在线流媒体磁盘缓存（按当前音质匹配，二次收听 0 缓冲、0 流量、秒起播）
        let targetQuality = soundQuality.rawValue
        if let cached = await StreamingCacheManager.shared.cachedAudio(for: songId, quality: targetQuality) {
            AppLogger.playback.debug("播放本地流媒体缓存音频: \(self.currentSong?.name ?? "", privacy: .private) -> \(cached.url.lastPathComponent, privacy: .private)")
            guard self.currentSessionId == sessionId && currentSong?.id == songId else { return }
            self.currentAudioSpec = cached.spec
            let item = Self.makePlayerItem(url: cached.url)
            await smoothlyTransitionToItem(item, forSongId: songId, sessionId: sessionId)
            return
        }

        // 3. 本地未下载且未缓存：若为本地导入歌曲 (songId < 0) 且本地文件不存在，直接提示错误，不请求网络
        if songId < 0 {
            guard self.currentSessionId == sessionId else { return }
            isPlaying = false
            isLoading = false
            updateNowPlaying()
            handlePlaybackFailure(for: songId)
            return
        }

        // 4. 走网络流媒体加载
        do {
            // 尝试当前设定的音质（songURLWithSpec 内部已含 VIP 换源与 320K 回退）
            var (urlStr, audioSpec) = try await NetworkManager.shared.songURLWithSpec(
                id: songId,
                level: targetQuality
            )
            if (urlStr == nil || urlStr?.isEmpty == true), targetQuality != "standard" {
                (urlStr, audioSpec) = try await NetworkManager.shared.songURLWithSpec(
                    id: songId,
                    level: "standard"
                )
            }

            guard let finalUrl = urlStr, !finalUrl.isEmpty,
                  let url = URL(string: finalUrl) else {
                guard self.currentSessionId == sessionId else { return }
                isLoading = false
                handlePlaybackFailure(for: songId)
                return
            }

            // 确保切歌时旧的网络请求不会覆盖当前最新的歌曲
            guard self.currentSessionId == sessionId && currentSong?.id == songId else { return }

            self.currentAudioSpec = audioSpec

            AppLogger.playback.info(
                "开始播放在线音频: songId=\(songId) title=\(self.currentSong?.name ?? "", privacy: .private) url=\(finalUrl, privacy: .private) spec=\(audioSpec.technicalSummary, privacy: .public)"
            )
            let item = Self.makePlayerItem(url: url)
            await smoothlyTransitionToItem(item, forSongId: songId, sessionId: sessionId)

            // 启动流媒体边播边存后台静默缓存
            let specToCache = audioSpec
            Task {
                await StreamingCacheManager.shared.cacheSongIfNeeded(
                    songId: songId,
                    quality: targetQuality,
                    remoteURL: url,
                    audioSpec: specToCache
                )
            }
        } catch {
            guard self.currentSessionId == sessionId else { return }
            AppLogger.playback.error("播放失败 (songId=\(songId)): \(error.localizedDescription, privacy: .public)")
            isLoading = false
            updateNowPlaying()
            handlePlaybackFailure(for: songId)
        }
    }

    // MARK: - Lyrics Loading (Delegated to LyricsService)

    func loadLyrics(for songId: Int, sessionId: UUID? = nil, initialLyrics: [LyricLine]? = nil) async {
        // 0. 优先命中传入或预加载歌词
        if let initialLyrics, !initialLyrics.isEmpty {
            if let sessionId = sessionId, self.currentSessionId != sessionId { return }
            self.lyrics = initialLyrics
            self.synchronizeLyricPosition(at: self.currentTime)
            self.isLoadingLyrics = false
            return
        }
        if preloadedSongId == songId, let lyrics = preloadedLyrics, !lyrics.isEmpty {
            if let sessionId = sessionId, self.currentSessionId != sessionId { return }
            self.lyrics = lyrics
            self.synchronizeLyricPosition(at: self.currentTime)
            self.isLoadingLyrics = false
            self.preloadedLyrics = nil
            return
        }

        isLoadingLyrics = true
        lyrics = []
        currentLyricIndex = 0

        let fetched = await LyricsService.shared.fetchLyrics(for: songId)
        if let sessionId = sessionId, self.currentSessionId != sessionId { return }
        self.lyrics = fetched
        self.synchronizeLyricPosition(at: self.currentTime)
        self.isLoadingLyrics = false
    }
}
