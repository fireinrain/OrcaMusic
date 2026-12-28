//
//  UpdateManager.swift
//  OrcaMusic
//
//  Created by go love on 11/8/26.
//

import SwiftUI
import Foundation
import AppKit
import CryptoKit
import os

// MARK: - Models

struct GitHubRelease: Codable, Identifiable {
    var id: String { tagName }
    let tagName: String
    let name: String?
    let body: String?
    let htmlUrl: String
    let publishedAt: String?
    let assets: [GitHubAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlUrl = "html_url"
        case publishedAt = "published_at"
        case assets
    }

    private static let versionTrimChars = CharacterSet(charactersIn: "vV")

    var versionString: String {
        tagName.trimmingCharacters(in: Self.versionTrimChars)
    }

    var zipAsset: GitHubAsset? {
        assets.first { $0.name.lowercased().hasSuffix(".zip") }
    }

    var dmgAsset: GitHubAsset? {
        assets.first { $0.name.lowercased().hasSuffix(".dmg") }
    }

    var checksumsAsset: GitHubAsset? {
        assets.first { $0.name == "SHA256SUMS.txt" }
    }
}

struct GitHubAsset: Codable {
    let id: Int?
    let name: String
    let size: Int
    let url: String?
    let browserDownloadUrl: String
    let digest: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case size
        case url
        case browserDownloadUrl = "browser_download_url"
        case digest
    }
}

// MARK: - Update Manager

@MainActor
@Observable
final class UpdateManager {
    static let shared = UpdateManager()

    var isChecking: Bool = false
    var showUpdateDialog: Bool = false
    var latestRelease: GitHubRelease?

    var isDownloading: Bool = false
    var downloadProgress: Double = 0.0
    var downloadedBytes: Int64 = 0
    var totalBytes: Int64 = 0
    var statusMessage: String = ""
    var errorMessage: String?

    // 手动检查时若已是最新版本弹出的提示
    var showUpToDateAlert: Bool = false

    @ObservationIgnored private let repoOwner = "golove"
    @ObservationIgnored private let repoName = "OrcaMusic"
    @ObservationIgnored private var downloadSession: URLSession?
    @ObservationIgnored private var downloadTask: URLSessionDownloadTask?
    @ObservationIgnored private var downloadDelegate: UpdateDownloadDelegate?
    @ObservationIgnored private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useKB]
        formatter.countStyle = .file
        return formatter
    }()

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    private init() {}

    /// 检查 GitHub Releases 是否有新版本
    /// - Parameter isUserInitiated: 是否为用户主动点击（手动检查）。后台检查时会节流以避免消耗 GitHub 配额。
    func checkForUpdates(isUserInitiated: Bool = false) async {
        guard !isChecking else { return }

        // 非用户主动发起的检查，控制 4 小时间隔
        if !isUserInitiated {
            let lastCheck = UserDefaults.standard.object(forKey: "last_update_check_time") as? Date ?? .distantPast
            if Date().timeIntervalSince(lastCheck) < 4 * 3600 {
                return
            }
        }

        isChecking = true
        errorMessage = nil

        do {
            guard let apiURL = URL(string: "https://api.github.com/repos/\(repoOwner)/\(repoName)/releases/latest") else {
                isChecking = false
                return
            }
            var request = URLRequest(url: apiURL)
            request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
            request.setValue("OrcaMusic/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 10

            let (data, httpResponse) = try await NetworkResilience.fetchData(
                for: request,
                session: NetworkResilience.apiSession
            )
            guard (200...299).contains(httpResponse.statusCode) else {
                if isUserInitiated {
                    errorMessage = "检查更新失败，请稍后重试".localized
                }
                isChecking = false
                return
            }

            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            UserDefaults.standard.set(Date(), forKey: "last_update_check_time")

            let newVer = release.versionString
            let curVer = currentVersion

            if Self.isVersion(newVer, greaterThan: curVer) {
                self.latestRelease = release
                self.showUpdateDialog = true
            } else if isUserInitiated {
                self.showUpToDateAlert = true
            }
        } catch {
            AppLogger.updater.error("检查更新异常: \(error.localizedDescription, privacy: .public)")
            if isUserInitiated {
                self.errorMessage = String(format: "%@: %@", "检查更新失败".localized, error.localizedDescription)
            }
        }

        isChecking = false
    }

    /// 开始下载并自动替换重启
    func startDownloadAndInstall(useFallbackBrowserUrl: Bool = false) {
        guard let release = latestRelease, let asset = release.zipAsset ?? release.dmgAsset else {
            errorMessage = "未找到可供安装的更新文件".localized
            return
        }

        let isZip = asset.name.lowercased().hasSuffix(".zip")
        let isDmg = asset.name.lowercased().hasSuffix(".dmg")
        let fileExt = isZip ? "zip" : (isDmg ? "dmg" : (URL(string: asset.name)?.pathExtension ?? "zip"))

        var request: URLRequest
        if !useFallbackBrowserUrl,
           let assetUrlString = asset.url,
           let assetApiUrl = URL(string: assetUrlString),
           Self.isTrustedGitHubURL(assetApiUrl) {
            request = URLRequest(url: assetApiUrl)
            request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        } else if !useFallbackBrowserUrl,
                  let assetId = asset.id,
                  let assetApiUrl = URL(
                      string: "https://api.github.com/repos/\(repoOwner)/\(repoName)/releases/assets/\(assetId)"
                  ),
                  Self.isTrustedGitHubURL(assetApiUrl) {
            request = URLRequest(url: assetApiUrl)
            request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        } else if let browserUrl = URL(string: asset.browserDownloadUrl),
                  Self.isTrustedGitHubURL(browserUrl) {
            request = URLRequest(url: browserUrl)
        } else {
            errorMessage = "下载地址不受信任或无效".localized
            return
        }

        request.setValue("OrcaMusic/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 120

        downloadTask?.cancel()
        downloadSession?.invalidateAndCancel()

        isDownloading = true
        downloadProgress = 0.0
        downloadedBytes = 0
        totalBytes = Int64(asset.size)
        statusMessage = "正在连接下载服务器...".localized
        errorMessage = nil

        let delegate = UpdateDownloadDelegate(fileExtension: fileExt, expectedSize: Int64(asset.size))
        self.downloadDelegate = delegate

        delegate.onProgress = { [weak self] progress, current, total in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.downloadProgress = progress
                self.downloadedBytes = current
                self.totalBytes = total
                self.statusMessage = String(
                    format: "%@ (%@ / %@)".localized,
                    "正在下载更新包".localized,
                    self.formatBytes(current),
                    self.formatBytes(total)
                )
            }
        }

        delegate.onComplete = { [weak self] localURL, error in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.downloadSession?.finishTasksAndInvalidate()
                self.downloadSession = nil

                if let error = error {
                    // 如果使用 API 路线失败，且尚未尝试过浏览器直链，自动降级尝试浏览器路线
                    if !useFallbackBrowserUrl,
                       let fallbackURL = URL(string: asset.browserDownloadUrl),
                       Self.isTrustedGitHubURL(fallbackURL) {
                        AppLogger.updater.warning("API 资产下载失败，自动尝试备用下载路线: \(error.localizedDescription, privacy: .public)")
                        self.startDownloadAndInstall(useFallbackBrowserUrl: true)
                        return
                    }

                    self.isDownloading = false
                    self.errorMessage = String(format: "%@: %@", "下载更新失败".localized, error.localizedDescription)
                    return
                }

                guard let localURL = localURL else {
                    self.isDownloading = false
                    self.errorMessage = "下载文件为空".localized
                    return
                }

                self.statusMessage = "正在校验并解压安装...".localized

                let checksumsAsset = release.checksumsAsset
                Task.detached(priority: .userInitiated) {
                    let expectedSHA256 = await self.resolveExpectedSHA256(
                        for: asset,
                        checksumsAsset: checksumsAsset
                    )
                    await self.processAndRelaunch(
                        downloadedFile: localURL,
                        isZip: isZip,
                        expectedSHA256: expectedSHA256
                    )
                }
            }
        }

        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        self.downloadSession = session
        let task = session.downloadTask(with: request)
        self.downloadTask = task
        task.resume()
    }

    /// 取消下载
    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        downloadSession?.invalidateAndCancel()
        downloadSession = nil
        isDownloading = false
        statusMessage = ""
    }

    /// 仅允许来自 GitHub 官方域名的 HTTPS 更新链接
    nonisolated static func isTrustedGitHubURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "github.com"
            || host == "api.github.com"
            || host == "objects.githubusercontent.com"
            || host.hasSuffix(".githubusercontent.com")
    }

    /// 解析 SHA256SUMS.txt 中的校验值映射
    nonisolated static func parseSHA256Sums(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2 else { continue }
            let digest = String(parts[0]).lowercased()
            guard digest.count == 64, digest.allSatisfy(\.isHexDigit) else { continue }
            var fileName = String(parts[1]).trimmingCharacters(in: .whitespaces)
            if fileName.hasPrefix("*") {
                fileName.removeFirst()
            }
            let baseName = URL(fileURLWithPath: fileName).lastPathComponent
            result[baseName] = digest
        }
        return result
    }

    /// 提取预期 SHA-256（优先读取 Release Asset digest，其次查询 SHA256SUMS.txt）
    nonisolated static func extractSHA256Digest(from asset: GitHubAsset, checksums: [String: String]) -> String? {
        if let rawDigest = asset.digest?.lowercased(), rawDigest.hasPrefix("sha256:") {
            let hex = String(rawDigest.dropFirst("sha256:".count))
            if hex.count == 64, hex.allSatisfy(\.isHexDigit) {
                return hex
            }
        }
        return checksums[asset.name]
    }

    private nonisolated func resolveExpectedSHA256(for asset: GitHubAsset, checksumsAsset: GitHubAsset?) async -> String? {
        if let direct = Self.extractSHA256Digest(from: asset, checksums: [:]) {
            return direct
        }
        guard let checksumsAsset,
              let url = URL(string: checksumsAsset.browserDownloadUrl),
              Self.isTrustedGitHubURL(url) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, httpResp) = try? await NetworkResilience.fetchData(
                  for: request,
                  session: NetworkResilience.apiSession
              ),
              (200...299).contains(httpResp.statusCode),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        let map = Self.parseSHA256Sums(text)
        return Self.extractSHA256Digest(from: asset, checksums: map)
    }

    private func formatBytes(_ bytes: Int64) -> String {
        Self.byteFormatter.string(fromByteCount: bytes)
    }

    /// 比较两个语义化版本号，若 v1 > v2 则返回 true
    static func isVersion(_ version1: String, greaterThan version2: String) -> Bool {
        let parts1 = version1.split(separator: ".").compactMap { Int($0) }
        let parts2 = version2.split(separator: ".").compactMap { Int($0) }
        let maxCount = max(parts1.count, parts2.count)
        for index in 0..<maxCount {
            let num1 = index < parts1.count ? parts1[index] : 0
            let num2 = index < parts2.count ? parts2[index] : 0
            if num1 > num2 { return true }
            if num1 < num2 { return false }
        }
        return false
    }
}

