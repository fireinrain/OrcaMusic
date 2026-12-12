//
//  SleepTimerManager.swift
//  glMusic
//
//  Created by go love on 11/14/26.
//

import SwiftUI
import Foundation

enum SleepTimerOption: Equatable, Hashable, Identifiable {
    case off
    case minutes(Int)
    case endOfSong

    var id: String {
        switch self {
        case .off: return "off"
        case .minutes(let mins): return "min_\(mins)"
        case .endOfSong: return "end_of_song"
        }
    }

    var title: String {
        switch self {
        case .off:
            return "关闭".localized
        case .minutes(let mins):
            return String(format: "%d 分钟".localized, mins)
        case .endOfSong:
            return "播完当前歌曲".localized
        }
    }
}

/// 睡眠定时器管理器：支持 15/30/45/60 分钟与播完本曲自动停止，
/// 附带 10 秒自然柔和微淡出 (Night Smooth Fadeout)，0 CPU 极简耗能。
@MainActor
@Observable
final class SleepTimerManager {
    static let shared = SleepTimerManager()

    private(set) var activeOption: SleepTimerOption = .off
    private(set) var remainingSeconds: Int = 0

    var isActive: Bool {
        activeOption != .off
    }

    /// 剩余时间格式化（例如 "24:18" 或 "播完即停"）
    var remainingFormatted: String {
        switch activeOption {
        case .off:
            return ""
        case .endOfSong:
            return "播完即停".localized
        case .minutes:
            let minutes = remainingSeconds / 60
            let seconds = remainingSeconds % 60
            return String(format: "%02d:%02d", minutes, seconds)
        }
    }

    /// 短标签用于图标旁显示（如 "24m" 或 "1曲"）
    var shortBadgeText: String {
        switch activeOption {
        case .off:
            return ""
        case .endOfSong:
            return "1曲".localized
        case .minutes:
            let minutes = max(1, Int(ceil(Double(remainingSeconds) / 60.0)))
            return "\(minutes)m"
        }
    }

    private var timer: Timer?
    private var fadeTimer: Timer?
    private var targetEndDate: Date?
    private var isFadingOut: Bool = false
    private var sessionGeneration: UInt64 = 0
    private weak var player: PlayerManager?

    init() {}

    /// 开启定时器
    func start(option: SleepTimerOption, player: PlayerManager) {
        cancel()
        self.player = player
        self.activeOption = option
        self.sessionGeneration &+= 1
        let generation = self.sessionGeneration

        switch option {
        case .off:
            break
        case .endOfSong:
            self.targetEndDate = nil
            self.remainingSeconds = 0
        case .minutes(let mins):
            let totalSeconds = max(1, mins * 60)
            let endDate = Date().addingTimeInterval(TimeInterval(totalSeconds))
            self.targetEndDate = endDate
            self.remainingSeconds = totalSeconds
            let scheduled = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.tick(expectedGeneration: generation)
                }
            }
            self.timer = scheduled
            RunLoop.main.add(scheduled, forMode: .common)
        }
    }

    /// 取消定时器
    func cancel() {
        sessionGeneration &+= 1
        timer?.invalidate()
        timer = nil
        fadeTimer?.invalidate()
        fadeTimer = nil
        targetEndDate = nil
        isFadingOut = false

        player?.sleepFadeGain = 1.0
        activeOption = .off
        remainingSeconds = 0
    }

    /// 歌曲播放结束时调用（用于「播完当前歌曲」选项）
    func handleSongEnded() {
        guard activeOption == .endOfSong, let playerInstance = player else { return }
        playerInstance.pause()
        cancel()
    }

    private func tick(expectedGeneration: UInt64) {
        guard isActive,
              sessionGeneration == expectedGeneration,
              case .minutes = activeOption,
              let endDate = targetEndDate else {
            return
        }

        let remaining = max(0, Int(ceil(endDate.timeIntervalSinceNow)))
        remainingSeconds = remaining

        // 剩余最后 10 秒时启动平滑淡出，使用独立 sleepFadeGain 避免污染 UserDefaults
        if remaining <= 10 && remaining > 0 && !isFadingOut {
            startSmoothFadeOut(totalFadeSeconds: TimeInterval(remaining), expectedGeneration: expectedGeneration)
        }

        if remaining <= 0 {
            finishTimer(expectedGeneration: expectedGeneration)
        }
    }

    /// 专供测试验证在取消后若仍有迟到 tick 也不会错误暂停播放
    func simulateTickForTesting() {
        tick(expectedGeneration: sessionGeneration)
    }

    /// 专供测试验证淡出过程仅调节临时输出增益而保留用户音量与 UserDefaults
    func startFadeOutForTesting(duration: TimeInterval = 0.25, stepInterval: TimeInterval = 0.05) {
        sessionGeneration &+= 1
        activeOption = .minutes(1)
        startSmoothFadeOut(
            totalFadeSeconds: duration,
            stepInterval: stepInterval,
            expectedGeneration: sessionGeneration
        )
    }

    private func startSmoothFadeOut(
        totalFadeSeconds: TimeInterval,
        stepInterval: TimeInterval = 0.5,
        expectedGeneration: UInt64
    ) {
        guard player != nil, !isFadingOut else { return }
        isFadingOut = true

        let interval = max(0.02, stepInterval)
        let totalSteps = max(1, Int(round(totalFadeSeconds / interval)))
        var step = 0
        fadeTimer?.invalidate()
        let scheduled = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self,
                      self.isActive,
                      self.sessionGeneration == expectedGeneration,
                      let pInstance = self.player else {
                    self?.fadeTimer?.invalidate()
                    self?.fadeTimer = nil
                    return
                }
                step += 1
                let progress = min(1.0, Double(step) / Double(totalSteps))
                pInstance.sleepFadeGain = max(0.0, 1.0 - progress)

                if step >= totalSteps {
                    self.fadeTimer?.invalidate()
                    self.fadeTimer = nil
                }
            }
        }
        fadeTimer = scheduled
        RunLoop.main.add(scheduled, forMode: .common)
    }

    private func finishTimer(expectedGeneration: UInt64) {
        guard isActive, sessionGeneration == expectedGeneration else { return }
        sessionGeneration &+= 1
        timer?.invalidate()
        timer = nil
        fadeTimer?.invalidate()
        fadeTimer = nil
        targetEndDate = nil
        isFadingOut = false

        if let playerInstance = player {
            playerInstance.pause()
            playerInstance.sleepFadeGain = 1.0
        }

        activeOption = .off
        remainingSeconds = 0
    }
}
