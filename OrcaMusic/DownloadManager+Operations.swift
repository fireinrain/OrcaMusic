//
//  DownloadManager+Operations.swift
//  OrcaMusic
//
//  Created by go love on 10/29/26.
//

import Foundation
import SwiftUI
import os

extension DownloadManager {
    // MARK: - Download Operations & Queue Control

    func downloadSong(_ song: APISong) {
        if isDownloaded(song.id) || isDownloading(song.id) { return }
        if waitingSongIds.insert(song.id).inserted {
            waitingQueue.append(song)
            updateDownloadingSongIds()
        }
        processQueue()
    }

    func downloadAll(_ songs: [APISong]) {
        var added = false
        for song in songs where !isDownloaded(song.id) && !isDownloading(song.id) {
            if waitingSongIds.insert(song.id).inserted {
                waitingQueue.append(song)
                added = true
            }
        }
        guard added else { return }
        updateDownloadingSongIds()
        processQueue()
    }

    func processQueue() {
        while activeSongIds.count < maxConcurrentDownloads && waitingQueueHeadIndex < waitingQueue.count {
            let song = waitingQueue[waitingQueueHeadIndex]
            waitingQueueHeadIndex += 1
            if waitingQueueHeadIndex >= waitingQueue.count {
                waitingQueue.removeAll(keepingCapacity: false)
                waitingQueueHeadIndex = 0
            } else if waitingQueueHeadIndex > 64 {
                waitingQueue.removeFirst(waitingQueueHeadIndex)
                waitingQueueHeadIndex = 0
            }

            waitingSongIds.remove(song.id)
            activeSongIds.insert(song.id)
            updateDownloadingSongIds()

            self.activeDownloads[song.id] = 0.02
            clearDownloadError(for: song.id)

            setupTasks[song.id]?.cancel()
            setupTasks[song.id] = Task { [weak self] in
                await self?.startDownloadTask(for: song)
            }
        }
    }

    func finishActiveTask(for songId: Int) {
        _ = delegateProgressThrottle.withLock { $0.removeValue(forKey: songId) }
        setupTasks.removeValue(forKey: songId)
        guard activeSongIds.remove(songId) != nil else { return }
        updateDownloadingSongIds()
        pendingItems.removeValue(forKey: songId)
        downloadTasks.removeValue(forKey: songId)
        processQueue()
    }

    func startDownloadTask(for song: APISong) async {
        defer { setupTasks.removeValue(forKey: song.id) }
        do {
            // songURLWithSpec 内部已包含 VIP 换源与 320K 回退；仅在 lossless 失败时降级一次 standard
            var resolved = try await NetworkManager.shared.songURLWithSpec(
                id: song.id,
                level: "lossless",
                title: song.name,
                artist: song.displayArtist
            )
            if (resolved.url == nil || resolved.url?.isEmpty == true) && !Task.isCancelled {
                resolved = try await NetworkManager.shared.songURLWithSpec(
                    id: song.id,
                    level: "standard",
                    title: song.name,
                    artist: song.displayArtist
                )
            }

            guard !Task.isCancelled, activeSongIds.contains(song.id) else { return }

            if resolved.spec.isTrial {
                throw NSError(
                    domain: "DownloadManager",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "该歌曲仅支持试听片段，暂无完整可下载音源".localized]
                )
            }

            guard let finalUrl = resolved.url, !finalUrl.isEmpty,
                  let remoteAudioURL = URL(string: finalUrl),
                  let scheme = remoteAudioURL.scheme?.lowercased(),
                  scheme == "https" || scheme == "http" else {
                throw NSError(
                    domain: "DownloadManager",
                    code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "无法获取可下载的音频播放源"]
                )
            }

            let ext = remoteAudioURL.pathExtension.isEmpty ? "mp3" : remoteAudioURL.pathExtension
            let safeTitle = Self.sanitizeFileName("\(song.id)_\(song.name) - \(song.displayArtist)")
            let audioFileName = "\(safeTitle).\(ext)"
            let audioDestination = downloadsDirectory.appendingPathComponent(audioFileName)

            // 附属歌词与封面在后台并发拉取并落盘，不阻塞主线程磁盘写
            let dirURL = downloadsDirectory
            let songId = song.id
            let songName = song.name
            let coverUrlStr = song.coverUrl

            async let lyricTask: String? = Self.fetchAndSaveLyrics(songId: songId, songName: songName, to: dirURL)
            async let coverTask: String? = Self.fetchAndSaveCover(songId: songId, coverUrlStr: coverUrlStr, to: dirURL)
            let (lyricFileName, coverFileName) = await (lyricTask, coverTask)

            guard !Task.isCancelled, activeSongIds.contains(song.id) else { return }

            let downloadedSong = DownloadedSong(
                id: song.id,
                name: song.name,
                artist: song.displayArtist,
                album: song.displayAlbum,
                coverUrl: song.coverUrl,
                durationMs: song.durationMs,
                fileName: audioFileName,
                localCoverName: coverFileName,
                localLyricName: lyricFileName,
                fileSize: 0,
                downloadedAt: Date(),
                artistId: song.artists?.first?.id,
                albumId: song.album?.id
            )

            let task = urlSession.downloadTask(with: remoteAudioURL)
            task.taskDescription = "\(song.id)"

            pendingItems[song.id] = (downloadedSong, audioDestination)
            downloadTasks[song.id] = task
            task.resume()
        } catch {
            guard !Task.isCancelled, activeSongIds.contains(song.id) else { return }
            self.activeDownloads.removeValue(forKey: song.id)
            setDownloadError(error.localizedDescription, for: song.id)
            finishActiveTask(for: song.id)
        }
    }

    private nonisolated static func fetchAndSaveLyrics(songId: Int, songName: String, to dirURL: URL) async -> String? {
        guard let lyricResp = try? await NetworkManager.shared.lyrics(id: songId),
              !Task.isCancelled,
              let lrcText = lyricResp.lrc?.lyric, !lrcText.isEmpty else {
            return nil
        }
        let lrcName = "\(songId)_\(Self.sanitizeFileName(songName)).lrc"
        try? lrcText.write(to: dirURL.appendingPathComponent(lrcName), atomically: true, encoding: .utf8)
        if let transText = lyricResp.tlyric?.lyric, !transText.isEmpty {
            try? transText.write(to: dirURL.appendingPathComponent("\(songId)_trans.lrc"), atomically: true, encoding: .utf8)
        }
        return lrcName
    }

    private nonisolated static func fetchAndSaveCover(songId: Int, coverUrlStr: String?, to dirURL: URL) async -> String? {
        guard let coverUrlStr, let coverRemoteURL = URL(string: coverUrlStr),
              let (coverData, coverResponse) = try? await NetworkResilience.fetchData(
                  from: coverRemoteURL,
                  session: NetworkResilience.imageSession
              ),
              (200...299).contains(coverResponse.statusCode),
              !Task.isCancelled else {
            return nil
        }
        let covName = "\(songId)_cover.jpg"
        try? coverData.write(to: dirURL.appendingPathComponent(covName), options: .atomic)
        return covName
    }

    func cancelDownload(_ songId: Int) {
        if waitingSongIds.remove(songId) != nil, waitingQueueHeadIndex < waitingQueue.count {
            waitingQueue = waitingQueue[waitingQueueHeadIndex...].filter { $0.id != songId }
            waitingQueueHeadIndex = 0
        }
        updateDownloadingSongIds()
        _ = delegateProgressThrottle.withLock { $0.removeValue(forKey: songId) }

        setupTasks.removeValue(forKey: songId)?.cancel()
        let task = downloadTasks.removeValue(forKey: songId)
        pendingItems.removeValue(forKey: songId)
        task?.cancel()

        activeDownloads.removeValue(forKey: songId)
        clearDownloadError(for: songId)
        finishActiveTask(for: songId)
    }

    // MARK: - Deletion & Management (文件删除卸载至后台线程)

    private nonisolated static func removeFiles(for songs: [DownloadedSong], in directory: URL) {
        let fm = FileManager()
        for song in songs {
            try? fm.removeItem(at: directory.appendingPathComponent(song.fileName))
            if let lrc = song.localLyricName {
                try? fm.removeItem(at: directory.appendingPathComponent(lrc))
                try? fm.removeItem(at: directory.appendingPathComponent("\(song.id)_trans.lrc"))
            }
            if let cov = song.localCoverName {
                try? fm.removeItem(at: directory.appendingPathComponent(cov))
            }
        }
    }

    func deleteDownload(_ songId: Int) {
        guard let song = downloadedSongsById[songId] else { return }
        let dir = downloadsDirectory
        removeDownloadedSong(id: songId)
        saveMetadata()
        Task.detached(priority: .utility) {
            Self.removeFiles(for: [song], in: dir)
        }
    }

    func clearAllDownloads() {
        let songsToRemove = downloadedSongs
        let dir = downloadsDirectory
        clearDownloadedSongs()
        saveMetadata()
        Task.detached(priority: .utility) {
            Self.removeFiles(for: songsToRemove, in: dir)
        }
    }

    func revealInFinder(_ songId: Int) {
        if let song = downloadedSongsById[songId] {
            let fileURL = downloadsDirectory.appendingPathComponent(song.fileName)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                return
            }
        }
        openDownloadsFolder()
    }

    func openDownloadsFolder() {
        NSWorkspace.shared.open(downloadsDirectory)
    }
}
