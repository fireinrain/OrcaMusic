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

    @MainActor private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()
    @MainActor private static let monthDayFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm"; return f
    }()
    @MainActor private static let fullFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f
    }()

    @MainActor
    var relativeTimeText: String {
        let now = Date()
        let interval = now.timeIntervalSince(playedAt)
        if interval < 60 { return "刚刚".localized }
        if interval < 3600 { return "%d分钟前".localized(with: max(1, Int(interval / 60))) }

        let calendar = Calendar.current
        if calendar.isDateInToday(playedAt) {
            return "今天 %@".localized(with: Self.timeFormatter.string(from: playedAt))
        } else if calendar.isDateInYesterday(playedAt) {
            return "昨天 %@".localized(with: Self.timeFormatter.string(from: playedAt))
        } else if calendar.isDate(playedAt, equalTo: now, toGranularity: .year) {
            return Self.monthDayFormatter.string(from: playedAt)
        } else {
            return Self.fullFormatter.string(from: playedAt)
        }
    }

    func hash(into hasher: inout Hasher) { hasher.combine(song.id) }
    static func == (lhs: PlayHistoryItem, rhs: PlayHistoryItem) -> Bool {
        lhs.song.id == rhs.song.id && lhs.playedAt == rhs.playedAt
    }
}

/// 通用原子防抖 JSON 持久化辅助（统一 HistoryManager / CustomPlaylistManager）
nonisolated enum JSONFileIO {
    static func writeAtomic<T: Encodable>(_ value: T, to targetURL: URL, logLabel: String) {
        do {
            let parent = targetURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            let data = try JSONEncoder().encode(value)
            try data.write(to: targetURL, options: [.atomic])
        } catch {
            AppLogger.storage.error("\(logLabel, privacy: .public)写入失败: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// 全局播放历史管理器（响应式更新 + 防抖异步持久化）
@MainActor
@Observable
final class HistoryManager {
    static let shared = HistoryManager()

    var historyItems: [PlayHistoryItem] = []

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let maxHistoryCount = 300
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    private convenience init() {
        let targetURL = AppPaths.appSupportFile("play_history.json")
        if !AppPaths.isRunningTests, !FileManager.default.fileExists(atPath: targetURL.path),
           let legacyDocs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            let legacyURL = legacyDocs.appendingPathComponent("play_history.json")
            if FileManager.default.fileExists(atPath: legacyURL.path) {
                try? FileManager.default.copyItem(at: legacyURL, to: targetURL)
            }
        }
        self.init(fileURL: targetURL, loadOnInit: false, observeTermination: !AppPaths.isRunningTests)
        if !AppPaths.isRunningTests && !AppPaths.isPreview {
            let url = targetURL
            Task.detached(priority: .userInitiated) { [weak self] in
                guard let data = try? Data(contentsOf: url),
                      let items = try? JSONDecoder().decode([PlayHistoryItem].self, from: data) else { return }
                await MainActor.run { [weak self] in
                    guard let self, self.historyItems.isEmpty else { return }
                    self.historyItems = items
                }
            }
        }
    }

    init(fileURL: URL, loadOnInit: Bool = true, observeTermination: Bool = false) {
        self.fileURL = fileURL
        if loadOnInit { loadHistory() }
        if observeTermination {
            NotificationCenter.default.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.flushPendingSaveSync() }
            }
        }
    }

    func record(song: APISong) {
        let now = Date()
        if let first = historyItems.first, first.song.id == song.id,
           now.timeIntervalSince(first.playedAt) < 3 {
            return
        }

        if let existingIndex = historyItems.firstIndex(where: { $0.song.id == song.id }) {
            let existing = historyItems.remove(at: existingIndex)
            historyItems.insert(PlayHistoryItem(song: song, playedAt: now, playCount: existing.playCount + 1), at: 0)
        } else {
            historyItems.insert(PlayHistoryItem(song: song, playedAt: now, playCount: 1), at: 0)
        }

        if historyItems.count > maxHistoryCount {
            historyItems.removeLast(historyItems.count - maxHistoryCount)
        }
        saveHistory()
    }

    func remove(item: PlayHistoryItem) {
        historyItems.removeAll { $0.song.id == item.song.id }
        saveHistory()
    }

    func clearAll() {
        historyItems.removeAll()
        saveHistory()
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: fileURL),
              let items = try? JSONDecoder().decode([PlayHistoryItem].self, from: data) else { return }
        self.historyItems = items
    }

    private func saveHistory() {
        let itemsToSave = historyItems
        let targetURL = fileURL
        saveTask?.cancel()
        saveTask = Task.detached(priority: .utility) {
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard !Task.isCancelled else { return }
            JSONFileIO.writeAtomic(itemsToSave, to: targetURL, logLabel: "保存播放历史")
        }
    }

    func flushPendingSaveSync() {
        saveTask?.cancel()
        saveTask = nil
        JSONFileIO.writeAtomic(historyItems, to: fileURL, logLabel: "保存播放历史")
    }
}
