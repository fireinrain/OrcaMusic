//
//  DownloadManager+URLSession.swift
//  OrcaMusic
//
//  Created by go love on 10/29/26.
//

import Foundation
import SwiftUI
import AppKit
import QuartzCore
import os

extension DownloadManager {
    // MARK: - Download Lifecycle Handlers (文件搬移在后台线程完成，主线程仅更新内存状态)

    func handleDownloadFinished(songId: Int, stagedFile: URL, actualFileSize: Int64) {
        guard let item = pendingItems.removeValue(forKey: songId) else {
            try? FileManager.default.removeItem(at: stagedFile)
            AppLogger.download.warning("未找到 songId=\(songId) 的待保存下载信息")
            finishActiveTask(for: songId)
            return
        }

        let baseSong = item.song
        let destination = item.destination
        let oldFileURL: URL? = {
            if let oldSong = downloadedSongsById[songId], oldSong.fileName != baseSong.fileName {
                return downloadsDirectory.appendingPathComponent(oldSong.fileName)
            }
            return nil
        }()

        Task.detached(priority: .userInitiated) { [weak self] in
            let moveError: Error? = {
                let fm = FileManager()
                defer { try? fm.removeItem(at: stagedFile) }
                do {
                    let targetDir = destination.deletingLastPathComponent()
                    if !fm.fileExists(atPath: targetDir.path) {
                        try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
                    }
                    if fm.fileExists(atPath: destination.path) {
                        try? fm.removeItem(at: destination)
                    }
                    do {
                        try fm.moveItem(at: stagedFile, to: destination)
                    } catch {
                        try fm.copyItem(at: stagedFile, to: destination)
                    }
                    if let oldFileURL { try? fm.removeItem(at: oldFileURL) }
                    return nil
                } catch {
                    return error
                }
            }()

            await MainActor.run { [weak self] in
                guard let self else { return }
                defer { self.finishActiveTask(for: songId) }
                if let moveError {
                    AppLogger.download.error("移动已下载音频失败 (songId=\(songId)): \(moveError.localizedDescription, privacy: .public)")
                    self.activeDownloads.removeValue(forKey: songId)
                    self.setDownloadError(moveError.localizedDescription, for: songId)
                } else {
                    var completedSong = baseSong
                    completedSong.fileSize = actualFileSize
                    self.upsertDownloadedSong(completedSong)
                    self.saveMetadata()
                    self.activeDownloads.removeValue(forKey: songId)
                    self.clearDownloadError(for: songId)
                    AppLogger.download.info("歌曲下载完成: \(destination.lastPathComponent, privacy: .private) (\(completedSong.fileSizeText, privacy: .public))")
                }
            }
        }
    }

    func handleDownloadFailed(songId: Int, error: String) {
        activeDownloads.removeValue(forKey: songId)
        setDownloadError(error, for: songId)
        AppLogger.download.error("下载任务出错 (songId=\(songId)): \(error, privacy: .private)")
        finishActiveTask(for: songId)
    }
}

// MARK: - URLSessionDownloadDelegate

extension DownloadManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let idStr = downloadTask.taskDescription, let songId = Int(idStr) else { return }
        let progress = totalBytesExpectedToWrite > 0
            ? min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0.05), 0.99)
            : 0.5

        let now = CACurrentMediaTime()
        let shouldDispatch = delegateProgressThrottle.withLock { table in
            let last = table[songId] ?? (time: 0, progress: 0)
            if abs(progress - last.progress) >= 0.02 || (now - last.time) >= 0.20 || progress >= 0.98 {
                table[songId] = (time: now, progress: progress)
                return true
            }
            return false
        }
        guard shouldDispatch else { return }

        Task { @MainActor [weak self] in
            guard let self, self.activeSongIds.contains(songId) else { return }
            self.activeDownloads[songId] = progress
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let idStr = downloadTask.taskDescription, let songId = Int(idStr) else { return }

        if let httpResponse = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            let errorMsg = "下载服务器响应错误 (HTTP \(httpResponse.statusCode))"
            Task { @MainActor [weak self] in self?.handleDownloadFailed(songId: songId, error: errorMsg) }
            return
        }

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? Int64) ?? 0
        if fileSize < 1024 {
            let isHtml = (try? String(contentsOf: location, encoding: .utf8))?.contains("<html") ?? false
            let errorMsg = isHtml ? "下载音频防盗链拦截或链接失效" : "下载音频文件损坏或不完整"
            Task { @MainActor [weak self] in self?.handleDownloadFailed(songId: songId, error: errorMsg) }
            return
        }

        let stagingURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dl_stage_\(songId)_\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: location, to: stagingURL)
        } catch {
            Task { @MainActor [weak self] in
                self?.handleDownloadFailed(songId: songId, error: error.localizedDescription)
            }
            return
        }

        Task { @MainActor [weak self] in
            self?.handleDownloadFinished(songId: songId, stagedFile: stagingURL, actualFileSize: fileSize)
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let idStr = task.taskDescription, let songId = Int(idStr), let error else { return }
        if (error as NSError).code != NSURLErrorCancelled {
            Task { @MainActor [weak self] in
                self?.handleDownloadFailed(songId: songId, error: error.localizedDescription)
            }
        } else {
            Task { @MainActor [weak self] in
                self?.finishActiveTask(for: songId)
            }
        }
    }
}
