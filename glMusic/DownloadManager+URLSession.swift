//
//  DownloadManager+URLSession.swift
//  glMusic
//
//  Created by go love on 10/29/26.
//

import Foundation
import SwiftUI
import AppKit
import QuartzCore
import os

extension DownloadManager {
    // MARK: - Download Lifecycle Handlers (MainActor Isolated)

    func handleDownloadFinished(songId: Int, stagedFile: URL, actualFileSize: Int64) {
        defer {
            try? FileManager.default.removeItem(at: stagedFile)
            finishActiveTask(for: songId)
        }

        guard let item = pendingItems.removeValue(forKey: songId) else {
            AppLogger.download.warning("未找到 songId=\(songId) 的待保存下载信息")
            return
        }

        var song = item.song
        let destination = item.destination

        do {
            let targetDir = destination.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: targetDir.path) {
                try FileManager.default.createDirectory(
                    at: targetDir,
                    withIntermediateDirectories: true,
                    attributes: nil
                )
            }

            if FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.removeItem(at: destination)
            }

            do {
                try FileManager.default.moveItem(at: stagedFile, to: destination)
            } catch {
                try FileManager.default.copyItem(at: stagedFile, to: destination)
            }

            song.fileSize = actualFileSize

            if let oldSong = downloadedSongsById[songId], oldSong.fileName != song.fileName {
                try? FileManager.default.removeItem(at: downloadsDirectory.appendingPathComponent(oldSong.fileName))
            }

            upsertDownloadedSong(song)
            saveMetadata()
            activeDownloads.removeValue(forKey: songId)
            clearDownloadError(for: songId)
            AppLogger.download.info("歌曲下载完成: \(destination.lastPathComponent, privacy: .private) (\(song.fileSizeText, privacy: .public))")
        } catch {
            AppLogger.download.error("移动已下载音频失败 (songId=\(songId)): \(error.localizedDescription, privacy: .public)")
            activeDownloads.removeValue(forKey: songId)
            setDownloadError(error.localizedDescription, for: songId)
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
        let progress: Double
        if totalBytesExpectedToWrite > 0 {
            progress = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0.05), 0.99)
        } else {
            progress = 0.5
        }

        // 先在委托线程内加锁节流，过滤掉 95% 以上的冗余进度帧后再派发至 @MainActor，避免高频 Task 分配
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
            guard let self = self, self.activeSongIds.contains(songId) else { return }
            self.lastProgressReportTime[songId] = now
            self.activeDownloads[songId] = progress
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let idStr = downloadTask.taskDescription, let songId = Int(idStr) else { return }

        // 1. 校验 HTTP 状态码
        if let httpResponse = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            let errorMsg = "下载服务器响应错误 (HTTP \(httpResponse.statusCode))"
            Task { @MainActor [weak self] in
                self?.handleDownloadFailed(songId: songId, error: errorMsg)
            }
            return
        }

        // 2. 校验文件实际大小（防止 HTML 403/404 伪装错误页或空文件）
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? Int64) ?? 0
        if fileSize < 1024 {
            let isHtml = (try? String(contentsOf: location, encoding: .utf8))?.contains("<html") ?? false
            let errorMsg = isHtml ? "下载音频防盗链拦截或链接失效" : "下载音频文件损坏或不完整"
            Task { @MainActor [weak self] in
                self?.handleDownloadFailed(songId: songId, error: errorMsg)
            }
            return
        }

        // 3. 在 delegate 返回前，立即将 location 移动到独立的暂存区，防止 URLSession 退出时自动删除临时文件
        let stageName = "dl_stage_\(songId)_\(UUID().uuidString)"
        let stagingURL = FileManager.default.temporaryDirectory.appendingPathComponent(stageName)
        do {
            try FileManager.default.moveItem(at: location, to: stagingURL)
        } catch {
            Task { @MainActor [weak self] in
                self?.handleDownloadFailed(songId: songId, error: error.localizedDescription)
            }
            return
        }

        // 4. 派发给主线程完成原子落盘与状态更新
        Task { @MainActor [weak self] in
            self?.handleDownloadFinished(songId: songId, stagedFile: stagingURL, actualFileSize: fileSize)
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let idStr = task.taskDescription, let songId = Int(idStr) else { return }

        if let error = error {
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
}
