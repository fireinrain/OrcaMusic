//
//  AudioSourceManager.swift
//  glMusic
//
//  Created by go love on 12/14/26.
//

import Foundation
import SwiftUI
import os
@preconcurrency import NeteaseCloudMusicAPI

nonisolated enum AudioSourceError: LocalizedError, Equatable {
    case invalidURL
    case emptyScript
    case unreadableFile

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "请输入有效的 http 或 https 服务地址".localized
        case .emptyScript:
            return "脚本内容为空，无法导入".localized
        case .unreadableFile:
            return "无法读取所选脚本文件".localized
        }
    }
}

/// 持久化音源配置模型（值类型 + 求和类型，消除非法状态组合）
nonisolated struct UnblockSourceConfig: Identifiable, Codable, Equatable, Sendable {
    enum SourceKind: Codable, Equatable, Sendable {
        case builtInGD
        case serverMatch(name: String, serverUrl: String)
        case serverNcmget(name: String, serverUrl: String)
        case customHTTP(name: String, baseURL: String, urlTemplate: String?)
        case jsScript(name: String, script: String)
    }

    let id: UUID
    var isEnabled: Bool
    var kind: SourceKind

    static let builtInGDId = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    static let builtInGD = UnblockSourceConfig(id: builtInGDId, isEnabled: true, kind: .builtInGD)
    static let builtInQLMId = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    static let builtInQLM = UnblockSourceConfig(
        id: builtInQLMId,
        isEnabled: true,
        kind: .serverMatch(name: "七零喵", serverUrl: "https://api.qlm.org.cn")
    )

    var isBuiltIn: Bool {
        if case .builtInGD = kind { return true }
        return false
    }

    @MainActor var displayName: String {
        switch kind {
        case .builtInGD:
            return "GD音乐台".localized
        case .serverMatch(let name, _),
             .serverNcmget(let name, _),
             .customHTTP(let name, _, _),
             .jsScript(let name, _):
            return name
        }
    }

    @MainActor var typeBadge: String {
        switch kind {
        case .builtInGD:
            return "内置".localized
        case .serverMatch, .serverNcmget:
            return "后端".localized
        case .customHTTP:
            return "HTTP"
        case .jsScript:
            return "JS"
        }
    }

    @MainActor var detailDescription: String {
        switch kind {
        case .builtInGD:
            return ServerUnblockSource.gdDefaultURL
        case .serverMatch(_, let serverUrl):
            return "\(serverUrl) (/song/url/match)"
        case .serverNcmget(_, let serverUrl):
            return "\(serverUrl) (/song/url/ncmget)"
        case .customHTTP(_, let baseURL, let urlTemplate):
            if let urlTemplate, !urlTemplate.isEmpty {
                return urlTemplate
            }
            return baseURL
        case .jsScript(_, let script):
            let isLx = script.contains("globalThis.lx") || script.contains("EVENT_NAMES")
            return isLx
                ? "洛雪插件格式 (%d 字符)".localized(with: script.count)
                : "通用 JS 脚本 (%d 字符)".localized(with: script.count)
        }
    }

    nonisolated func makeSDKSource() -> NCMUnblockSource {
        switch kind {
        case .builtInGD:
            return ServerUnblockSource.gd(name: "GD音乐台")
        case .serverMatch(let name, let serverUrl):
            return ServerUnblockSource(name: name, serverUrl: serverUrl, mode: .match)
        case .serverNcmget(let name, let serverUrl):
            return ServerUnblockSource(name: name, serverUrl: serverUrl, mode: .ncmget)
        case .customHTTP(let name, let baseURL, let urlTemplate):
            return CustomURLSource(name: name, baseURL: baseURL, urlTemplate: urlTemplate)
        case .jsScript(let name, let script):
            return JSScriptSource(name: name, script: script)
        }
    }
}

/// 音源配置与优先级管理器
@MainActor
@Observable
final class AudioSourceManager {
    static let shared = AudioSourceManager()
    nonisolated static let autoUnblockDefaultsKey = "audio_auto_unblock_enabled"

    var autoUnblockEnabled: Bool {
        didSet {
            guard !isApplyingLoadedState else { return }
            defaults.set(autoUnblockEnabled, forKey: Self.autoUnblockDefaultsKey)
            syncIfNeeded()
        }
    }

    var sources: [UnblockSourceConfig] {
        didSet {
            guard !isApplyingLoadedState else { return }
            persistSources()
            syncIfNeeded()
        }
    }

    @ObservationIgnored private let storageFileURL: URL
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let syncToNetwork: Bool
    @ObservationIgnored private var isApplyingLoadedState = false

    private convenience init() {
        self.init(
            storageFileURL: AppPaths.appSupportFile("audio_sources.json"),
            defaults: .standard,
            syncToNetwork: !AppPaths.isPreview && !AppPaths.isRunningTests
        )
    }

    init(storageFileURL: URL, defaults: UserDefaults = .standard, syncToNetwork: Bool = false) {
        self.storageFileURL = storageFileURL
        self.defaults = defaults
        self.syncToNetwork = syncToNetwork
        self.isApplyingLoadedState = true
        self.autoUnblockEnabled = Self.loadAutoUnblockEnabled(from: defaults)
        self.sources = Self.loadConfigsSync(from: storageFileURL)
        self.isApplyingLoadedState = false
        syncIfNeeded()
    }

    // MARK: - Boundary Load & Save

    nonisolated static func loadAutoUnblockEnabled(from defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: autoUnblockDefaultsKey) == nil {
            return true
        }
        return defaults.bool(forKey: autoUnblockDefaultsKey)
    }

    nonisolated static func loadConfigsSync(from fileURL: URL) -> [UnblockSourceConfig] {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([UnblockSourceConfig].self, from: data),
              !decoded.isEmpty else {
            return [.builtInQLM, .builtInGD]
        }
        // 内置七零喵源不在配置里时自动补到队列最前
        if !decoded.contains(where: { $0.id == UnblockSourceConfig.builtInQLMId }) {
            return [.builtInQLM] + decoded
        }
        return decoded
    }

    nonisolated static func buildSDKManager(from configs: [UnblockSourceConfig]) -> UnblockManager {
        let manager = UnblockManager()
        for config in configs where config.isEnabled {
            manager.register(config.makeSDKSource())
        }
        return manager
    }

    nonisolated static func normalizedHTTPURL(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            throw AudioSourceError.invalidURL
        }
        let withoutTrailingSlash = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        return withoutTrailingSlash
    }

    // MARK: - Mutations

    @discardableResult
    func addJSScript(from fileURL: URL) async throws -> UnblockSourceConfig {
        let fallbackName = fileURL.deletingPathExtension().lastPathComponent
        let (resolvedName, scriptContent): (String, String) = try await Task.detached(priority: .userInitiated) {
            let needsSecurityScope = fileURL.startAccessingSecurityScopedResource()
            defer {
                if needsSecurityScope { fileURL.stopAccessingSecurityScopedResource() }
            }
            guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else {
                throw AudioSourceError.unreadableFile
            }
            guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AudioSourceError.emptyScript
            }
            let probe = JSScriptSource(name: fallbackName.isEmpty ? "JS音源" : fallbackName, script: content)
            return (probe.name, content)
        }.value

        let config = UnblockSourceConfig(
            id: UUID(),
            isEnabled: true,
            kind: .jsScript(name: resolvedName, script: scriptContent)
        )
        // 用户新增的自定义脚本优先排在内置源之前，便于立即生效
        sources.insert(config, at: 0)
        return config
    }

    @discardableResult
    func addCustomHTTP(name: String, baseURL: String, urlTemplate: String? = nil) throws -> UnblockSourceConfig {
        let validBase = try Self.normalizedHTTPURL(baseURL)
        let trimmedTemplate = urlTemplate?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTemplate = (trimmedTemplate?.isEmpty == false) ? trimmedTemplate : nil
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty ? "自定义音源".localized : trimmedName

        let config = UnblockSourceConfig(
            id: UUID(),
            isEnabled: true,
            kind: .customHTTP(name: resolvedName, baseURL: validBase, urlTemplate: cleanTemplate)
        )
        sources.insert(config, at: 0)
        return config
    }

    @discardableResult
    func addServerBackend(name: String, serverUrl: String, mode: ServerUnblockSource.Mode) throws -> UnblockSourceConfig {
        let validURL = try Self.normalizedHTTPURL(serverUrl)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let config: UnblockSourceConfig
        switch mode {
        case .match:
            let resolvedName = trimmedName.isEmpty ? "后端解灰 (match)" : trimmedName
            config = UnblockSourceConfig(id: UUID(), isEnabled: true, kind: .serverMatch(name: resolvedName, serverUrl: validURL))
        case .ncmget:
            let resolvedName = trimmedName.isEmpty ? "后端解灰 (GD)" : trimmedName
            config = UnblockSourceConfig(id: UUID(), isEnabled: true, kind: .serverNcmget(name: resolvedName, serverUrl: validURL))
        case .gdDirect:
            config = .builtInGD
        }
        if config.isBuiltIn {
            if !sources.contains(where: \.isBuiltIn) {
                sources.append(config)
            }
        } else {
            sources.insert(config, at: 0)
        }
        return config
    }

    func toggleSource(id: UUID) {
        guard let idx = sources.firstIndex(where: { $0.id == id }) else { return }
        sources[idx].isEnabled.toggle()
    }

    func moveSources(fromOffsets: IndexSet, toOffset: Int) {
        sources.move(fromOffsets: fromOffsets, toOffset: toOffset)
    }

    func removeSource(id: UUID) {
        sources.removeAll { $0.id == id && !$0.isBuiltIn }
    }

    func resetToDefault() {
        autoUnblockEnabled = true
        sources = [.builtInGD]
    }

    // MARK: - Persistence & Network Sync

    private func persistSources() {
        let snapshot = sources
        let targetURL = storageFileURL
        do {
            let data = try JSONEncoder().encode(snapshot)
            try FileManager.default.createDirectory(
                at: targetURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: targetURL, options: .atomic)
        } catch {
            AppLogger.storage.error("保存音源配置失败: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func syncIfNeeded() {
        guard syncToNetwork else { return }
        let enabled = autoUnblockEnabled
        let configs = sources
        Task.detached(priority: .userInitiated) {
            let sdkManager = AudioSourceManager.buildSDKManager(from: configs)
            await MainActor.run {
                NetworkManager.shared.applyUnblockConfiguration(enabled: enabled, manager: sdkManager)
            }
        }
    }
}
