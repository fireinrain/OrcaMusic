//
//  SleepTimerManager.swift
//  OrcaMusic
//
//  Created by go love on 11/14/26.
//

import SwiftUI
import Foundation

enum SleepTimerOption: Equatable, Hashable, Identifiable {
    case off
    case minutes(Int)
    case endOfSong

    static let minutePresets: [Int] = [15, 30, 45, 60]

    var id: String {
        switch self {
        case .off: return "off"
        case .minutes(let mins): return "min_\(mins)"
        case .endOfSong: return "end_of_song"
        }
    }

    var title: String {
        switch self {
        case .off: return "关闭".localized
        case .minutes(let mins): return String(format: "%d 分钟".localized, mins)
        case .endOfSong: return "播完当前歌曲".localized
        }
    }
}

/// 睡眠定时器管理器：支持 15/30/45/60 分钟与播完本曲自动停止，附带 10 秒平滑淡出
@MainActor
@Observable
final class SleepTimerManager {
    static let shared = SleepTimerManager()

    private(set) var activeOption: SleepTimerOption = .off
    private(set) var remainingSeconds: Int = 0
    /// 分钟粒度徽标值（仅在分钟跳变时通知工具栏按钮重绘，替代每秒 1Hz 重绘）
    private(set) var remainingMinutesBadge: Int = 0

    var isActive: Bool { activeOption != .off }

    var remainingFormatted: String {
        switch activeOption {
        case .off: return ""
        case .endOfSong: return "播完即停".localized
        case .minutes:
            let m = remainingSeconds / 60
            let s = remainingSeconds % 60
            return "\(m < 10 ? "0" : "")\(m):\(s < 10 ? "0" : "")\(s)"
        }
    }

    var shortBadgeText: String {
        switch activeOption {
        case .off: return ""
        case .endOfSong: return "1曲".localized
        case .minutes: return "\(max(1, remainingMinutesBadge))m"
        }
    }

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var fadeTimer: Timer?
    @ObservationIgnored private var targetEndDate: Date?
    @ObservationIgnored private var isFadingOut: Bool = false
    @ObservationIgnored private var sessionGeneration: UInt64 = 0
    @ObservationIgnored private weak var player: PlayerManager?

    init() {}

    func start(option: SleepTimerOption, player: PlayerManager) {
        cancel()
        self.player = player
        self.activeOption = option
        self.sessionGeneration &+= 1
        let generation = self.sessionGeneration

        switch option {
        case .off, .endOfSong:
            targetEndDate = nil
            remainingSeconds = 0
            remainingMinutesBadge = 0
        case .minutes(let mins):
            let totalSeconds = max(1, mins * 60)
            targetEndDate = Date().addingTimeInterval(TimeInterval(totalSeconds))
            remainingSeconds = totalSeconds
            remainingMinutesBadge = max(1, mins)
            let scheduled = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick(expectedGeneration: generation) }
            }
            scheduled.tolerance = 0.15
            self.timer = scheduled
            RunLoop.main.add(scheduled, forMode: .common)
        }
    }

    func cancel() {
        sessionGeneration &+= 1
        timer?.invalidate(); timer = nil
        fadeTimer?.invalidate(); fadeTimer = nil
        targetEndDate = nil
        isFadingOut = false

        player?.sleepFadeGain = 1.0
        if activeOption != .off { activeOption = .off }
        if remainingSeconds != 0 { remainingSeconds = 0 }
        if remainingMinutesBadge != 0 { remainingMinutesBadge = 0 }
    }

    func handleSongEnded() {
        guard activeOption == .endOfSong, let playerInstance = player else { return }
        playerInstance.pause()
        cancel()
    }

    private func tick(expectedGeneration: UInt64) {
        guard isActive,
              sessionGeneration == expectedGeneration,
              case .minutes = activeOption,
              let endDate = targetEndDate else { return }

        let remaining = max(0, Int(ceil(endDate.timeIntervalSinceNow)))
        if remainingSeconds != remaining {
            remainingSeconds = remaining
        }
        let mins = max(1, Int(ceil(Double(remaining) / 60.0)))
        if remainingMinutesBadge != mins {
            remainingMinutesBadge = mins
        }

        if remaining <= 10 && remaining > 0 && !isFadingOut {
            startSmoothFadeOut(totalFadeSeconds: TimeInterval(remaining), expectedGeneration: expectedGeneration)
        }

        if remaining <= 0 {
            player?.pause()
            cancel()
        }
    }

    #if DEBUG
    func simulateTickForTesting() {
        tick(expectedGeneration: sessionGeneration)
    }

    func startFadeOutForTesting(duration: TimeInterval = 0.25, stepInterval: TimeInterval = 0.05) {
        sessionGeneration &+= 1
        activeOption = .minutes(1)
        startSmoothFadeOut(totalFadeSeconds: duration, stepInterval: stepInterval, expectedGeneration: sessionGeneration)
    }
    #endif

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
                pInstance.sleepFadeGain = max(0.0, 1.0 - min(1.0, Double(step) / Double(totalSteps)))
                if step >= totalSteps {
                    self.fadeTimer?.invalidate()
                    self.fadeTimer = nil
                }
            }
        }
        fadeTimer = scheduled
        RunLoop.main.add(scheduled, forMode: .common)
    }
}
