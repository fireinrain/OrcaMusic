//
//  HistoryManager.swift
//  glMusic
//
//  Created by go love on 11/8/26.
//

import SwiftUI
import AppKit
import Foundation
import os

/// 播放历史条目
struct PlayHistoryItem: Identifiable, Codable, Equatable, Hashable {
    var id: String { "\(song.id)_\(Int(playedAt.timeIntervalSince1970))" }
    let song: APISong
    var playedAt: Date
    var playCount: Int

    init(song: APISong, playedAt: Date = Date(), playCount: Int = 1) {
        self.song = song
        self.playedAt = playedAt
        self.playCount = playCount
    }

    @MainActor
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    @MainActor
    private static let monthDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    @MainActor
    private static let fullFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// 相对播放时间展示，例如“刚刚”、“15分钟前”、“今天 14:30”、“昨天 09:12”、“11-04 12:00”
    @MainActor
    var relativeTimeText: String {
        let now = Date()
        let interval = now.timeIntervalSince(playedAt)

        if interval < 60 {
            return "刚刚".localized
        } else if interval < 3600 {
            let minutes = max(1, Int(interval / 60))
            return "%d分钟前".localized(with: minutes)
        }

        let calendar = Calendar.current
        let timeString = Self.timeFormatter.string(from: playedAt)

        if calendar.isDateInToday(playedAt) {
            return "今天 %@".localized(with: timeString)
        } else if calendar.isDateInYesterday(playedAt) {
            return "昨天 %@".localized(with: timeString)
        } else if calendar.isDate(playedAt, equalTo: now, toGranularity: .year) {
            return Self.monthDayFormatter.string(from: playedAt)
        } else {
            return Self.fullFormatter.string(from: playedAt)
        }
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(song.id)
    }

    static func == (lhs: PlayHistoryItem, rhs: PlayHistoryItem) -> Bool {
        lhs.song.id == rhs.song.id && lhs.playedAt == rhs.playedAt
    }
}

/// 全局播放历史管理器（支持响应式更新与磁盘持久化）
@MainActor
@Observable
final class HistoryManager {
    static let shared = HistoryManager()

    var historyItems: [PlayHistoryItem] = []

    var songs: [APISong] {
        historyItems.map(\.song)
    }

    private let fileURL: URL
    private let maxHistoryCount = 300 // 最多保留 300 条最近播放记录

    private convenience init() {
        let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let targetURL: URL
        if isRunningTests {
            let baseDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("glMusic_tests_\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
            try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
            targetURL = baseDir.appendingPathComponent("play_history.json")
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let appDir = appSupport.appendingPathComponent("glMusic", isDirectory: true)
            try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
            targetURL = appDir.appendingPathComponent("play_history.json")

            // 一次性平滑迁移旧版 ~/Documents/play_history.json 至 Application Support/glMusic
            if !FileManager.default.fileExists(atPath: targetURL.path),
               let legacyDocs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                let legacyURL = legacyDocs.appendingPathComponent("play_history.json")
                if FileManager.default.fileExists(atPath: legacyURL.path) {
                    try? FileManager.default.copyItem(at: legacyURL, to: targetURL)
                }
            }
        }
        self.init(fileURL: targetURL, loadOnInit: !isRunningTests, observeTermination: !isRunningTests)
    }

    init(fileURL: URL, loadOnInit: Bool = true, observeTermination: Bool = false) {
        self.fileURL = fileURL
        if loadOnInit {
            loadHistory()
        }
        if observeTermination {
            NotificationCenter.default.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.flushPendingSaveSync()
                }
            }
        }
    }

    /// 记录歌曲播放（若已在历史中，则移到最前并更新时间和听歌次数）
    func record(song: APISong) {
        // 过滤 3 秒内同一首歌的重复触发
        if let first = historyItems.first, first.song.id == song.id,
           Date().timeIntervalSince(first.playedAt) < 3 {
            return
        }

        if let existingIndex = historyItems.firstIndex(where: { $0.song.id == song.id }) {
            let existing = historyItems[existingIndex]
            let updated = PlayHistoryItem(
                song: song,
                playedAt: Date(),
                playCount: existing.playCount + 1
            )
            historyItems.remove(at: existingIndex)
            historyItems.insert(updated, at: 0)
        } else {
            let newItem = PlayHistoryItem(
                song: song,
                playedAt: Date(),
                playCount: 1
            )
            historyItems.insert(newItem, at: 0)
        }

        if historyItems.count > maxHistoryCount {
            historyItems = Array(historyItems.prefix(maxHistoryCount))
        }

        saveHistory()
    }

    /// 移除单条历史记录
    func remove(item: PlayHistoryItem) {
        historyItems.removeAll { $0.id == item.id || $0.song.id == item.song.id }
        saveHistory()
    }

    /// 移除某首歌曲的历史
    func remove(songId: Int) {
        historyItems.removeAll { $0.song.id == songId }
        saveHistory()
    }

    /// 清空所有播放历史
    func clearAll() {
        historyItems.removeAll()
        saveHistory()
    }

    private func loadHistory() {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let items = try? JSONDecoder().decode([PlayHistoryItem].self, from: data) else {
            return
        }
        self.historyItems = items
    }

    private var saveTask: Task<Void, Never>?

    private func saveHistory() {
        let itemsToSave = historyItems
        let targetURL = fileURL
        saveTask?.cancel()
        saveTask = Task.detached(priority: .background) {
            do {
                try await Task.sleep(for: .milliseconds(500))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            Self.writeHistoryData(itemsToSave, to: targetURL)
        }
    }

    func flushPendingSaveSync() {
        saveTask?.cancel()
        saveTask = nil
        Self.writeHistoryData(historyItems, to: fileURL)
    }

    private nonisolated static func writeHistoryData(_ items: [PlayHistoryItem], to targetURL: URL) {
        do {
            let parent = targetURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            let data = try JSONEncoder().encode(items)
            try data.write(to: targetURL, options: [.atomic])
        } catch {
            AppLogger.storage.error("保存播放历史异步写入失败: \(error.localizedDescription, privacy: .public)")
        }
    }
}
