//
//  NetworkManager.swift
//  OrcaMusic
//
//  Created by go love on 10/23/26.
//  Updated to Native Swift SDK direct connection + VIP Smart Unblock.
//

import Foundation
import os
@preconcurrency import NeteaseCloudMusicAPI

// MARK: - Network Manager (原生直连 + 智能解灰 + 内存 Cookie 缓存)

final class NetworkManager: @unchecked Sendable {
    static let shared = NetworkManager()

    /// UnblockManager 内部在构造阶段注册完音源后仅做只读遍历，且 JSScriptSource 自带线程隔离
    struct UnblockSnapshot: @unchecked Sendable {
        var enabled: Bool
        var manager: UnblockManager
    }

    public private(set) var client: NCMClient
    nonisolated private let unblockLock: OSAllocatedUnfairLock<UnblockSnapshot>

    nonisolated var autoUnblockEnabled: Bool {
        unblockLock.withLock { $0.enabled }
    }

    /// 内存缓存 Cookie，避免每次 isLoggedIn / cookie 读取都触发同步 Keychain XPC (~5.6ms/次 -> <0.0001ms)
    nonisolated let cookieCacheLock = OSAllocatedUnfairLock<String?>(initialState: nil)

    static func makeClient() -> NCMClient {
        let newClient = NCMClient(session: NetworkResilience.apiSession)
        newClient.autoUnblock = false
        return newClient
    }

    func resetClientSession() {
        client = Self.makeClient()
    }

    private init() {
        self.client = Self.makeClient()
        let initialEnabled = AudioSourceManager.loadAutoUnblockEnabled()
        let initialConfigs = AudioSourceManager.loadConfigsSync(from: AppPaths.appSupportFile("audio_sources.json"))
        let initialManager = AudioSourceManager.buildSDKManager(from: initialConfigs)
        self.unblockLock = OSAllocatedUnfairLock(
            initialState: UnblockSnapshot(enabled: initialEnabled, manager: initialManager)
        )

        if let savedCookie = KeychainHelper.loadCookie(), !savedCookie.isEmpty {
            cookieCacheLock.withLock { $0 = savedCookie }
            self.client.setCookie(savedCookie)
        } else if let legacyCookie = UserDefaults.standard.string(forKey: "netease_cookie"), !legacyCookie.isEmpty {
            KeychainHelper.saveCookie(legacyCookie)
            UserDefaults.standard.removeObject(forKey: "netease_cookie")
            cookieCacheLock.withLock { $0 = legacyCookie }
            self.client.setCookie(legacyCookie)
        }
    }

    nonisolated func applyUnblockConfiguration(enabled: Bool, manager: UnblockManager) {
        unblockLock.withLock { state in
            state.enabled = enabled
            state.manager = manager
        }
    }

    nonisolated func currentUnblockConfiguration() -> (enabled: Bool, manager: UnblockManager) {
        unblockLock.withLock { ($0.enabled, $0.manager) }
    }

    func clearCache() async {
        await APICache.shared.clearAll()
        await StreamingCacheManager.shared.clearAll()
    }

    // MARK: - 通用缓存拉取与解码辅助

    nonisolated func decodeResponse<T: Decodable>(_ response: APIResponse, requireSuccessCode: Bool = true) throws -> T {
        if requireSuccessCode, let code = response.body["code"] as? Int, code != 200 {
            throw APIError.serverError(statusCode: code)
        }
        let data = try JSONSerialization.data(withJSONObject: response.body)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decodingFailed(underlying: error)
        }
    }

    func cachedList<Response: Decodable & Sendable, Item: Codable & Sendable>(
        _ key: String,
        ttl: TimeInterval = 300,
        forceRefresh: Bool = false,
        request: @Sendable @escaping () async throws -> APIResponse,
        extract: @Sendable @escaping (Response) -> [Item]
    ) async throws -> [Item] {
        try await APICache.shared.getOrFetch(
            key,
            ttl: ttl,
            forceRefresh: forceRefresh,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await request()
            let decoded: Response = try self.decodeResponse(resp)
            return extract(decoded)
        }
    }

    func cachedValue<Response: Decodable & Sendable, Value: Codable & Sendable>(
        _ key: String,
        ttl: TimeInterval = 300,
        forceRefresh: Bool = false,
        shouldCache: (@Sendable (Value) -> Bool)? = nil,
        request: @Sendable @escaping () async throws -> APIResponse,
        extract: @Sendable @escaping (Response) -> Value
    ) async throws -> Value {
        try await APICache.shared.getOrFetch(
            key,
            ttl: ttl,
            forceRefresh: forceRefresh,
            shouldCache: shouldCache
        ) {
            let resp = try await request()
            let decoded: Response = try self.decodeResponse(resp)
            return extract(decoded)
        }
    }

    // MARK: - Error

    enum APIError: Error, LocalizedError {
        case serverError(statusCode: Int)
        case decodingFailed(underlying: Error)
        case noData

        var errorDescription: String? {
            switch self {
            case .serverError(let code): return "服务器响应异常 (状态码: \(code))"
            case .decodingFailed:        return "数据解析异常"
            case .noData:                return "未获取到有效数据"
            }
        }
    }
}
