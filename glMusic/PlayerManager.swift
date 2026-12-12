//
//  PlayerManager.swift
//  glMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import AVFoundation
import MediaPlayer
import CoreImage
import os
import NeteaseCloudMusicAPI

@MainActor
@Observable
final class PlayerManager {

    // MARK: - Global Shared Access (AppIntents & System Services)

    static weak var shared: PlayerManager?

    // MARK: - Audiophile Audio Specification

    var currentAudioSpec: AudioQualitySpec?

    // MARK: - Playback State

    var currentSong: APISong?
    var currentArtwork: NSImage?
    var currentBlurredArtwork: NSImage?
    var isPlaying: Bool = false {
        didSet {
            MenuBarIconManager.shared.updatePlaybackState(isPlaying: isPlaying)
        }
    }
    var currentTime: TimeInterval = 0
    /// 独立 1Hz 秒级更新状态：专供界面时间文本（currentTimeText / remainingTimeText）绑定，消除 10Hz 无效文本重排
    var currentSecond: Int = 0
    /// 独立 4Hz 进度条平滑状态：专供所有进度滑块绑定，消除 20Hz/30Hz 高频重绘所有进度滑块
    var sliderProgress: Double = 0.0
    var duration: TimeInterval = 0
    var volume: Double = 0.7 {
        didSet {
            userDefaults.set(volume, forKey: "player_volume")
            if !isCrossfading {
                player.volume = Float(volume * sleepFadeGain)
            }
        }
    }
    /// 睡眠定时器渐弱临时乘数（仅作用于 AVPlayer 输出，绝不覆盖 UserDefaults 中的用户音量设置）
    var sleepFadeGain: Double = 1.0 {
        didSet {
            if !isCrossfading {
                player.volume = Float(volume * sleepFadeGain)
            }
        }
    }
    var soundQuality: SoundQualityType = .exhigh {
        didSet {
            userDefaults.set(soundQuality.rawValue, forKey: "player_sound_quality")
            if currentSong != nil, isPlaying {
                qualityReloadTask?.cancel()
                qualityReloadTask = Task { [weak self] in
                    await self?.reloadCurrentSongWithNewQuality()
                }
            }
        }
    }
    var isShuffled: Bool = false
    var repeatMode: RepeatMode = .off
    var isLoading: Bool = false

    // MARK: - Crossfade Engine (音频平滑交叉渐变)

    // 默认关闭交叉渐变，让每首歌曲完整播放至最后一秒并自然换轨；如需 DJ 无缝混音，可在状态栏开启。
    var isCrossfadeEnabled: Bool = false {
        didSet {
            userDefaults.set(isCrossfadeEnabled, forKey: "player_crossfade_enabled_v2")
        }
    }
    var crossfadeDuration: Double = 3.0 {
        didSet {
            userDefaults.set(crossfadeDuration, forKey: "player_crossfade_duration")
        }
    }
    var fadePlayer = AVPlayer()
    var isCrossfading: Bool = false
    var crossfadeTask: Task<Void, Never>?
    var crossfadingTargetSong: APISong?
    var crossfadingTargetItem: AVPlayerItem?

    // MARK: - UI States

    var isShowingLyrics: Bool = false {
        didSet {
            if oldValue != isShowingLyrics {
                updateTimeObserverFrequencyIfNeeded()
            }
        }
    }
    var isPersonalFMViewVisible: Bool = false {
        didSet {
            if oldValue != isPersonalFMViewVisible {
                updateTimeObserverFrequencyIfNeeded()
            }
        }
    }
    var isMainWindowVisible: Bool = true {
        didSet {
            if oldValue != isMainWindowVisible {
                updateTimeObserverFrequencyIfNeeded()
            }
        }
    }
    var isShowingQueue: Bool = false

    // MARK: - Lyrics

    var lyrics: [LyricLine] = []
    var currentLyricIndex: Int = 0
    var isLoadingLyrics: Bool = false

    // MARK: - Likes

    var likedSongIds: Set<Int> = []

    // MARK: - Playlist

    var playlist: [APISong] = []
    var currentIndex: Int = -1

    // MARK: - Infinite Roaming & Personal FM (心动模式与私人 FM)

    var isInfiniteRoamingEnabled: Bool = true
    var isPersonalFM: Bool = false
    var currentPlaylistId: Int?

    var isFetchingRoamingSongs: Bool = false
    var isFetchingFMSongs: Bool = false
    var lastFmFetchTime: Date = .distantPast
    var lastRoamingFetchTime: Date = .distantPast

    // MARK: - AVPlayer & Session Management

    var player = AVPlayer()
    var timeObserver: Any?
    var endObserverToken: NSObjectProtocol?
    var itemStatusObserver: NSKeyValueObservation?
    var currentPlaybackTask: Task<Void, Never>?
    var volumeFadeTask: Task<Void, Never>?
    var qualityReloadTask: Task<Void, Never>?
    var nextStepTask: Task<Void, Never>?
    /// Seek 请求完成前忽略 AVPlayer 可能发出的旧时间回调，避免歌词/进度短暂跳回。
    var pendingSeekId: UUID?
    /// 播放会话代次标识：防止切歌过快时旧网络/解码任务覆盖新歌曲状态
    var currentSessionId = UUID()

    // MARK: - Preloading & Fault-Tolerance Engine

    var preloadedSongId: Int?
    var preloadedItem: AVPlayerItem?
    var preloadedLyrics: [LyricLine]?
    var preloadedAudioSpec: AudioQualitySpec?
    var nextShuffledIndex: Int?
    var preloadingTask: Task<Void, Never>?
    var preloadRequestId = UUID()
    var failureConsecutiveCount: Int = 0

    // MARK: - Observer Support

    var timeObserverTickCounter: Int = 0
    var currentTimeObserverTimescale: Int32 = 4

    // MARK: - Computed

    var progress: Double {
        get { duration > 0 ? currentTime / duration : 0 }
        set {
            seek(byProgress: newValue)
        }
    }

    func seek(byProgress fraction: Double) {
        sliderProgress = max(0, min(1, fraction))
        seek(to: fraction * duration)
    }

    var currentTimeText: String { formatTime(Double(currentSecond)) }
    var remainingTimeText: String { "-" + formatTime(max(0, duration - Double(currentSecond))) }

    // MARK: - Helpers

    enum RepeatMode {
        case off, all, one
        var systemImage: String {
            switch self {
            case .off:  return "repeat"
            case .all:  return "repeat"
            case .one:  return "repeat.1"
            }
        }
        var isActive: Bool { self != .off }
    }

    func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    // MARK: - Init & Deinit

    /// Preview 环境检测标志 (缓存避免重复读取 ProcessInfo)
    static let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    let userDefaults: UserDefaults

    init(userDefaults: UserDefaults? = nil) {
        let resolvedDefaults = userDefaults ?? (
            Self.isRunningTests
                ? (UserDefaults(suiteName: "com.golove.glMusic.tests.\(ProcessInfo.processInfo.processIdentifier)") ?? .standard)
                : .standard
        )
        self.userDefaults = resolvedDefaults
        Self.shared = self

        // Preview 环境下跳过 AVPlayer / MediaPlayer / NotificationCenter 等系统服务初始化
        guard !Self.isPreview else { return }

        if resolvedDefaults.object(forKey: "player_volume") != nil {
            let savedVol = resolvedDefaults.double(forKey: "player_volume")
            volume = max(0.0, min(1.0, savedVol))
        }
        player.volume = Float(volume)
        player.automaticallyWaitsToMinimizeStalling = true
        fadePlayer.automaticallyWaitsToMinimizeStalling = true

        if let savedQuality = resolvedDefaults.string(forKey: "player_sound_quality"),
           let quality = SoundQualityType(rawValue: savedQuality) {
            self.soundQuality = quality
        }
        self.isCrossfadeEnabled = resolvedDefaults.bool(forKey: "player_crossfade_enabled_v2")
        let savedCrossfade = resolvedDefaults.double(forKey: "player_crossfade_duration")
        if savedCrossfade > 0 {
            self.crossfadeDuration = savedCrossfade
        }
        if resolvedDefaults.object(forKey: "isInfiniteRoamingEnabled") != nil {
            self.isInfiniteRoamingEnabled = resolvedDefaults.bool(forKey: "isInfiniteRoamingEnabled")
        }

        setupTimeObserver()
        setupEndObserver()
        if !Self.isRunningTests {
            setupRemoteCommands()
        }
    }

    isolated deinit {
        if let observer = timeObserver {
            player.removeTimeObserver(observer)
        }
        if let endObserverToken {
            NotificationCenter.default.removeObserver(endObserverToken)
        }
        itemStatusObserver?.invalidate()
        currentPlaybackTask?.cancel()
        preloadingTask?.cancel()
        crossfadeTask?.cancel()
        volumeFadeTask?.cancel()
        qualityReloadTask?.cancel()
        nextStepTask?.cancel()
    }
}
