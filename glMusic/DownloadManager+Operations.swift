//
//  DownloadManager+Operations.swift
//  glMusic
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

        if !waitingSongIds.contains(song.id) {
            waitingQueue.append(song)
            waitingSongIds.insert(song.id)
            updateDownloadingSongIds()
        }
        processQueue()
    }

    func downloadAll(_ songs: [APISong]) {
        let toQueue = songs.filter { !isDownloaded($0.id) && !isDownloading($0.id) }
        guard !toQueue.isEmpty else { return }

        for song in toQueue {
            if !waitingSongIds.contains(song.id) {
                waitingQueue.append(song)
                waitingSongIds.insert(song.id)
            }
        }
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
        lastProgressReportTime.removeValue(forKey: songId)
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
            // 1. 获取音频 URL（优先 lossless → exhigh → standard，songURLWithSpec 内部已含 VIP 换源匹配）
            var urlStr = try await NetworkManager.shared.songURL(id: song.id, level: "lossless")
            if (urlStr == nil || urlStr?.isEmpty == true) && !Task.isCancelled {
                urlStr = try await NetworkManager.shared.songURL(id: song.id, level: "exhigh")
            }
            if (urlStr == nil || urlStr?.isEmpty == true) && !Task.isCancelled {
                urlStr = try await NetworkManager.shared.songURL(id: song.id, level: "standard")
            }

            guard !Task.isCancelled, activeSongIds.contains(song.id) else { return }

            guard let finalUrl = urlStr, !finalUrl.isEmpty,
                  let remoteAudioURL = URL(string: finalUrl),
                  let scheme = remoteAudioURL.scheme?.lowercased(),
                  scheme == "https" || scheme == "http" else {
                throw NSError(
                    domain: "DownloadManager",
                    code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "无法获取可下载的音频播放源"]
                )
            }

            // 2. 推断音频文件扩展名
            let ext = remoteAudioURL.pathExtension.isEmpty ? "mp3" : remoteAudioURL.pathExtension
            let safeTitle = sanitizeFileName("\(song.id)_\(song.name) - \(song.displayArtist)")
            let audioFileName = "\(safeTitle).\(ext)"
            let audioDestination = downloadsDirectory.appendingPathComponent(audioFileName)

            // 3. 并行拉取歌词与封面，不串行阻塞下载队列槽位
            let dirURL = downloadsDirectory
            let songName = song.name
            let coverUrlStr = song.coverUrl
            async let lyricTask: String? = {
                guard let lyricResp = try? await NetworkManager.shared.lyrics(id: song.id),
                      !Task.isCancelled,
                      let lrcText = lyricResp.lrc?.lyric, !lrcText.isEmpty else {
                    return nil
                }
                let lrcName = "\(song.id)_\(Self.sanitizeFileName(songName)).lrc"
                let lrcURL = dirURL.appendingPathComponent(lrcName)
                try? lrcText.write(to: lrcURL, atomically: true, encoding: .utf8)
                if let transText = lyricResp.tlyric?.lyric, !transText.isEmpty {
                    let transURL = dirURL.appendingPathComponent("\(song.id)_trans.lrc")
                    try? transText.write(to: transURL, atomically: true, encoding: .utf8)
                }
                return lrcName
            }()
            async let coverTask: String? = {
                guard let coverUrlStr, let coverRemoteURL = URL(string: coverUrlStr),
                      let (coverData, _) = try? await URLSession.shared.data(from: coverRemoteURL),
                      !Task.isCancelled else {
                    return nil
                }
                let covName = "\(song.id)_cover.jpg"
                let covURL = dirURL.appendingPathComponent(covName)
                try? coverData.write(to: covURL, options: .atomic)
                return covName
            }()

            let (lyricFileName, coverFileName) = await (lyricTask, coverTask)

            // 再次检查在此异步网络阶段是否已被用户取消
            guard !Task.isCancelled, activeSongIds.contains(song.id) else { return }

            // 5. 构建元数据模型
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
                downloadedAt: Date()
            )

            // 6. 创建后台下载任务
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

    func cancelDownload(_ songId: Int) {
        if waitingQueueHeadIndex < waitingQueue.count {
            let activeSlice = waitingQueue[waitingQueueHeadIndex...]
            if activeSlice.contains(where: { $0.id == songId }) {
                waitingQueue = activeSlice.filter { $0.id != songId }
                waitingQueueHeadIndex = 0
            }
        }
        waitingSongIds.remove(songId)
        updateDownloadingSongIds()
        lastProgressReportTime.removeValue(forKey: songId)
        _ = delegateProgressThrottle.withLock { $0.removeValue(forKey: songId) }

        setupTasks.removeValue(forKey: songId)?.cancel()
        let task = downloadTasks.removeValue(forKey: songId)
        pendingItems.removeValue(forKey: songId)
        task?.cancel()

        activeDownloads.removeValue(forKey: songId)
        clearDownloadError(for: songId)
        finishActiveTask(for: songId)
    }

    // MARK: - Deletion & Management

    func deleteDownload(_ songId: Int) {
        if let song = downloadedSongsById[songId] {
            // 删除音频
            let audioURL = downloadsDirectory.appendingPathComponent(song.fileName)
            try? FileManager.default.removeItem(at: audioURL)
            // 删除歌词及翻译
            if let lrc = song.localLyricName {
                try? FileManager.default.removeItem(at: downloadsDirectory.appendingPathComponent(lrc))
                let transLrc = downloadsDirectory.appendingPathComponent("\(song.id)_trans.lrc")
                try? FileManager.default.removeItem(at: transLrc)
            }
            // 删除封面
            if let cov = song.localCoverName {
                try? FileManager.default.removeItem(at: downloadsDirectory.appendingPathComponent(cov))
            }
            removeDownloadedSong(id: songId)
            saveMetadata()
        }
    }

    func clearAllDownloads() {
        for song in downloadedSongs {
            let audioURL = downloadsDirectory.appendingPathComponent(song.fileName)
            try? FileManager.default.removeItem(at: audioURL)
            if let lrc = song.localLyricName {
                try? FileManager.default.removeItem(at: downloadsDirectory.appendingPathComponent(lrc))
                let transLrc = downloadsDirectory.appendingPathComponent("\(song.id)_trans.lrc")
                try? FileManager.default.removeItem(at: transLrc)
            }
            if let cov = song.localCoverName {
                try? FileManager.default.removeItem(at: downloadsDirectory.appendingPathComponent(cov))
            }
        }
        clearDownloadedSongs()
        saveMetadata()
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
