//
//  PlayerManager+Observers.swift
//  glMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import AVFoundation
import MediaPlayer
import NeteaseCloudMusicAPI

extension PlayerManager {

    // MARK: - Media Center & Now Playing Integration (Delegated to NowPlayingService)

    func updateNowPlaying() {
        NowPlayingService.shared.update(
            song: currentSong,
            duration: duration,
            currentTime: currentTime,
            isPlaying: isPlaying
        )
    }

    func fetchArtwork(for song: APISong, sessionId: UUID) {
        // 1. 优先检查本地封面 (后台线程解码 Sendable CGImage + 模糊缩略图，零主线程同步解码)
        if let localCoverURL = DownloadManager.shared.localCoverURL(for: song.id) {
            Task.detached(priority: .userInitiated) { [weak self] in
                guard let cgImage = downsample(url: localCoverURL, maxPixelSize: 1024) else {
                    await MainActor.run { [weak self] in
                        guard let self, self.currentSessionId == sessionId else { return }
                        self.fetchRemoteArtwork(for: song, sessionId: sessionId)
                    }
                    return
                }
                let blurredCG = NowPlayingService.generateBlurredCGImage(from: cgImage)
                await MainActor.run { [weak self] in
                    guard let self, self.currentSessionId == sessionId else { return }
                    self.applyArtwork(cgImage: cgImage, blurredCG: blurredCG, sessionId: sessionId)
                }
            }
            return
        }

        fetchRemoteArtwork(for: song, sessionId: sessionId)
    }

    private func fetchRemoteArtwork(for song: APISong, sessionId: UUID) {
        guard let coverUrl = song.coverUrl, let url = URL(string: coverUrl) else {
            if self.currentSessionId == sessionId {
                self.currentArtwork = nil
                self.currentBlurredArtwork = nil
                NowPlayingService.shared.clearArtwork()
            }
            return
        }
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let cgImage = downsample(data: data, maxPixelSize: 1024) else { return }
            let blurredCG = NowPlayingService.generateBlurredCGImage(from: cgImage)
            await MainActor.run { [weak self] in
                guard let self, self.currentSessionId == sessionId else { return }
                self.applyArtwork(cgImage: cgImage, blurredCG: blurredCG, sessionId: sessionId)
            }
        }
    }

    func applyArtwork(cgImage: CGImage, blurredCG: CGImage?, sessionId: UUID) {
        guard self.currentSessionId == sessionId else { return }
        let nsImage = NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
        )
        self.currentArtwork = nsImage
        NowPlayingService.shared.setArtwork(nsImage)
        if let blurredCG {
            self.currentBlurredArtwork = NSImage(
                cgImage: blurredCG,
                size: NSSize(width: 140.0, height: 140.0)
            )
        } else {
            self.currentBlurredArtwork = nil
        }
    }

    func setupRemoteCommands() {
        NowPlayingService.shared.setupRemoteCommands(
            onPlay: { [weak self] in self?.resume() },
            onPause: { [weak self] in self?.pause() },
            onToggle: { [weak self] in self?.togglePlay() },
            onNext: { [weak self] in self?.next() },
            onPrevious: { [weak self] in self?.previous() },
            onSeek: { [weak self] time in self?.seek(to: time) }
        )
    }

    // MARK: - Observers

    private var isLyricsTimingActive: Bool {
        let isMainContentVisible = isMainWindowVisible && (isShowingLyrics || isPersonalFMViewVisible)
        return isMainContentVisible || DesktopLyricsManager.shared.isShowing
    }

    /// 动态调节时间监听器刷新率：主窗口可见且展示全屏歌词/私人FM，或桌面歌词悬浮窗显示时使用 30Hz (~33ms)，
    /// 切走页面、最小化/遮挡或后台静置播放时自动降频为 4Hz (250ms)，显著降低空闲能耗
    func updateTimeObserverFrequencyIfNeeded() {
        let isLyricsActive = isLyricsTimingActive
        let targetTimescale: Int32 = isLyricsActive ? 30 : 4
        if currentTimeObserverTimescale != targetTimescale || timeObserver == nil {
            currentTimeObserverTimescale = targetTimescale
            setupTimeObserver()
        }
    }

    func setupTimeObserver() {
        if let existing = timeObserver {
            player.removeTimeObserver(existing)
            timeObserver = nil
        }

        let isLyricsActive = isLyricsTimingActive
        let targetTimescale: Int32 = isLyricsActive ? 30 : 4
        currentTimeObserverTimescale = targetTimescale

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: targetTimescale),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                let currentSeconds = time.seconds
                guard currentSeconds.isFinite else { return }

                // 拖动进度条寻道期间，校验 AVPlayer 是否已到达目标时间附近；若已到达立即释放，避免时钟冻结
                if self.pendingSeekId != nil {
                    if abs(currentSeconds - self.currentTime) < 0.35 {
                        self.pendingSeekId = nil
                    } else {
                        // 依然为 Seek 前的陈旧时间帧，跳过以防进度条与歌词短暂回跳
                        return
                    }
                }

                self.timeObserverTickCounter &+= 1

                self.currentTime = currentSeconds
                let sec = Int(currentSeconds)
                if self.currentSecond != sec {
                    self.currentSecond = sec
                }

                // 4Hz 进度条平滑状态更新 (当以 30Hz 驱动歌词时，每 7 个 tick 更新一次，消除 30Hz 高频重绘所有进度滑块)
                if !isLyricsActive || (self.timeObserverTickCounter % 7 == 0) {
                    let currentProgress = self.duration > 0 ? currentSeconds / self.duration : 0
                    if abs(self.sliderProgress - currentProgress) > 0.0005 {
                        self.sliderProgress = currentProgress
                    }
                }

                if !self.lyrics.isEmpty {
                    let offsetSec = LyricsStyleManager.shared.lyricOffsetMs / 1000.0
                    let effectiveT = max(0, currentSeconds - offsetSec)
                    let newIdx = LyricsService.shared.findLyricIndex(
                        at: effectiveT,
                        in: self.lyrics,
                        currentIndex: self.currentLyricIndex
                    )
                    if self.currentLyricIndex != newIdx {
                        self.currentLyricIndex = newIdx
                    }
                }

                // 距离当前曲目播完最后 15 秒以内（或已播放超过 80%）时，自动在后台静默预加载下一首歌曲直链与歌词
                let isNearEnd = self.duration > 15 && (self.duration - currentSeconds) <= 15
                let isNearEightyPercent = self.duration > 0 && (currentSeconds / self.duration) >= 0.8
                if isNearEnd || isNearEightyPercent {
                    self.triggerPreloadNextSongIfNeeded()
                }

                // 检查是否触发歌曲末尾音频平滑交叉渐变 (Crossfade)
                if self.isCrossfadeEnabled && !self.isCrossfading && self.duration > 8 && self.repeatMode != .one {
                    let remaining = self.duration - currentSeconds
                    if remaining <= self.crossfadeDuration && remaining >= 0.5 {
                        self.triggerNaturalCrossfade()
                    }
                }
            }
        }
    }

    func setupEndObserver() {
        if let existing = endObserverToken {
            NotificationCenter.default.removeObserver(existing)
            endObserverToken = nil
        }

        endObserverToken = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let endedItemID = (notification.object as? AVPlayerItem).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self else { return }

                // 1. 若当前正在进行歌曲末尾平滑交叉渐变 (Crossfade)，下一首已在淡入播放中！
                // 绝不能触发 self.next() 导致下一曲被打断并重新从 0 秒起播！应立即无缝加速完成交接。
                if self.isCrossfading {
                    if self.crossfadingTargetItem != nil {
                        self.completeCrossfadeImmediately()
                        return
                    } else {
                        self.cancelCrossfade()
                    }
                }

                // 2. 仅响应当前正在播放的 item 的结束通知
                if let endedItemID,
                   let currentItem = self.player.currentItem,
                   endedItemID != ObjectIdentifier(currentItem) {
                    return
                }

                // 3. 检查睡眠定时器是否设置了「播完当前歌曲后停止」
                if SleepTimerManager.shared.activeOption == .endOfSong {
                    SleepTimerManager.shared.handleSongEnded()
                    return
                }

                switch self.repeatMode {
                case .one:
                    self.currentTime = 0
                    self.currentSecond = 0
                    self.sliderProgress = 0
                    self.currentLyricIndex = 0
                    self.player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                        Task { @MainActor [weak self] in
                            self?.player.play()
                            self?.isPlaying = true
                            self?.updateNowPlaying()
                        }
                    }
                case .all:
                    self.next()
                case .off:
                    if self.currentIndex < self.playlist.count - 1 {
                        self.next()
                    } else if self.isPersonalFM {
                        self.next()
                    } else if self.isInfiniteRoamingEnabled {
                        self.next()
                    } else {
                        self.isPlaying = false
                        self.currentTime = 0
                        self.currentSecond = 0
                        self.sliderProgress = 0
                        self.currentLyricIndex = 0
                        self.player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
                        self.updateNowPlaying()
                    }
                }
            }
        }
    }
}

// MARK: - SoundQualityType 扩展展示

extension SoundQualityType {
    public var displayName: String {
        switch self {
        case .standard: return "标准 (128K)".localized
        case .exhigh:   return "极高 (320K)".localized
        case .lossless: return "无损 (FLAC)".localized
        case .hires:    return "Hi-Res".localized
        case .jyeffect: return "高清环绕声".localized
        case .sky:      return "沉浸环绕声".localized
        case .jymaster: return "超清母带".localized
        }
    }

    public var shortBadge: String {
        switch self {
        case .standard: return "标准"
        case .exhigh:   return "极高"
        case .lossless: return "无损"
        case .hires:    return "Hi-Res"
        case .jyeffect: return "环绕声"
        case .sky:      return "沉浸声"
        case .jymaster: return "母带"
        }
    }
}
