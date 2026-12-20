//
//  CustomPlaylistManager.swift
//  OrcaMusic
//
//  Created by go love on 11/10/26.
//

import Foundation
import SwiftUI
import AppKit
import os

struct CustomPlaylist: Identifiable, Codable, Hashable {
    let id: String
    var name: String
    var description: String
    var coverUrl: String?
    var createdAt: Date
    var updatedAt: Date
    var songs: [APISong]

    var trackCount: Int { songs.count }
}

@MainActor
@Observable
final class CustomPlaylistManager {
    static let shared = CustomPlaylistManager()

    var playlists: [CustomPlaylist] = []

    @ObservationIgnored private var songIdCache: [String: Set<Int>] = [:]
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let storageFileURL: URL

    private convenience init() {
        let targetURL = AppPaths.appSupportFile("custom_playlists.json")
        self.init(storageFileURL: targetURL, loadOnInit: false, observeTermination: !AppPaths.isRunningTests)
        if !AppPaths.isRunningTests && !AppPaths.isPreview {
            let url = targetURL
            Task.detached(priority: .userInitiated) { [weak self] in
                guard let items = Self.decodeOrBackup(from: url) else { return }
                await MainActor.run { [weak self] in
                    guard let self, self.playlists.isEmpty else { return }
                    self.applyLoadedPlaylists(items)
                }
            }
        }
    }

    init(storageFileURL: URL, loadOnInit: Bool = true, observeTermination: Bool = false) {
        self.storageFileURL = storageFileURL
        if loadOnInit { loadFromDisk() }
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

    // MARK: - CRUD (O(1) 增量维护 songIdCache，消除全表重建)

    @discardableResult
    func createPlaylist(name: String, description: String = "") -> CustomPlaylist {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date()
        let playlist = CustomPlaylist(
            id: UUID().uuidString,
            name: trimmed.isEmpty ? "新建歌单" : trimmed,
            description: description,
            coverUrl: nil,
            createdAt: now,
            updatedAt: now,
            songs: []
        )
        playlists.insert(playlist, at: 0)
        songIdCache[playlist.id] = []
        scheduleSave()
        return playlist
    }

    func deletePlaylist(id: String) {
        playlists.removeAll { $0.id == id }
        songIdCache.removeValue(forKey: id)
        scheduleSave()
    }

    func renamePlaylist(id: String, newName: String, newDescription: String? = nil) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        var updated = playlists[idx]
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { updated.name = trimmed }
        if let desc = newDescription { updated.description = desc }
        updated.updatedAt = Date()
        playlists[idx] = updated
        scheduleSave()
    }

    func addSong(_ song: APISong, toPlaylistId id: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        // O(1) 去重检查与增量插入，单次数组写回只触发 1 次 @Observable 通知
        if songIdCache[id]?.contains(song.id) == true { return }
        var updated = playlists[idx]
        updated.songs.append(song)
        updated.updatedAt = Date()
        if updated.coverUrl == nil, let cover = song.coverUrl, !cover.isEmpty {
            updated.coverUrl = cover
        }
        songIdCache[id, default: []].insert(song.id)
        playlists[idx] = updated
        scheduleSave()
    }

    func removeSong(songId: Int, fromPlaylistId id: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        var updated = playlists[idx]
        updated.songs.removeAll { $0.id == songId }
        updated.updatedAt = Date()
        songIdCache[id]?.remove(songId)
        playlists[idx] = updated
        scheduleSave()
    }

    func isSongInPlaylist(songId: Int, playlistId: String) -> Bool {
        songIdCache[playlistId]?.contains(songId) ?? false
    }

    func playlist(withId id: String) -> CustomPlaylist? {
        playlists.first { $0.id == id }
    }

    // MARK: - Persistence

    private func applyLoadedPlaylists(_ items: [CustomPlaylist]) {
        var dict: [String: Set<Int>] = Dictionary(minimumCapacity: items.count)
        for p in items {
            dict[p.id] = Set(p.songs.map(\.id))
        }
        self.songIdCache = dict
        self.playlists = items
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let items = self.playlists
        let fileURL = self.storageFileURL
        saveTask = Task.detached(priority: .utility) {
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard !Task.isCancelled else { return }
            JSONFileIO.writeAtomic(items, to: fileURL, logLabel: "保存自建歌单")
        }
    }

    func flushPendingSaveSync() {
        saveTask?.cancel()
        saveTask = nil
        JSONFileIO.writeAtomic(playlists, to: storageFileURL, logLabel: "保存自建歌单")
    }

    private func loadFromDisk() {
        if let items = Self.decodeOrBackup(from: storageFileURL) {
            applyLoadedPlaylists(items)
        }
    }

    private nonisolated static func decodeOrBackup(from fileURL: URL) -> [CustomPlaylist]? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: fileURL)
            guard !data.isEmpty else { return nil }
            return try JSONDecoder().decode([CustomPlaylist].self, from: data)
        } catch {
            let backupURL = fileURL.deletingLastPathComponent().appendingPathComponent(
                "\(fileURL.lastPathComponent).corrupt.\(Int(Date().timeIntervalSince1970)).bak"
            )
            if !FileManager.default.fileExists(atPath: backupURL.path) {
                try? FileManager.default.copyItem(at: fileURL, to: backupURL)
            }
            AppLogger.storage.warning("读取自建歌单失败（已备份损坏文件）: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
